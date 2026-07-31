import 'package:dartastic_opentelemetry_api/dartastic_opentelemetry_api.dart';

/// The carrier key both propagators read, and that
/// [CloudTraceFormatPropagator] writes.
const String cloudTraceContextHeader = 'x-cloud-trace-context';

final RegExp _traceIdPattern = RegExp(r'^[0-9a-f]{32}$');
final RegExp _decimalPattern = RegExp(r'^[0-9]+$');
final String _invalidTraceId = '0' * 32;

/// 2^64-1. The span id is an unsigned 64-bit integer, which Dart's signed `int`
/// cannot hold, so the bound is compared as a [BigInt].
final BigInt _maxUnsigned64 = BigInt.parse('ffffffffffffffff', radix: 16);

/// Reads and writes Google Cloud's `X-Cloud-Trace-Context` header.
///
/// Format: `TRACE_ID/SPAN_ID;o=OPTIONS`, where
///
/// - `TRACE_ID` is 32 hex characters, case-insensitive per Google's
///   documentation, and normalised to lowercase here;
/// - **`SPAN_ID` is the decimal representation of an unsigned 64-bit integer** —
///   not hex. Reading it as hex produces a wrong parent and a silently broken
///   trace, which is the single most common way to get this format wrong;
/// - `OPTIONS` carries `o=1` when the parent was sampled and `o=0` when it was
///   not. Other options are tolerated and ignored.
///
/// A malformed header never throws: [extract] returns the context it was given,
/// because a broken header from an upstream caller must not fail a request.
///
/// Header-name casing is not this class's concern. HTTP header semantics belong
/// to the carrier, so [fields] reports the lowercase canonical name and lookup
/// goes through the supplied [TextMapGetter].
///
/// Use [CloudTraceOneWayPropagator] instead when composing a chain that should
/// accept this header but emit W3C `traceparent` only.
class CloudTraceFormatPropagator<C>
    implements TextMapPropagator<C, String> {
  /// Creates a propagator that both reads and writes the header.
  const CloudTraceFormatPropagator();

  @override
  List<String> fields() => const <String>[cloudTraceContextHeader];

  @override
  void inject(
    Context context,
    C carrier,
    TextMapSetter<String> setter,
  ) {
    final spanContext = context.spanContext;
    if (spanContext == null || !spanContext.isValid) return;

    // Back to decimal, which is what makes this header Google's and not W3C's.
    final spanId =
        BigInt.parse(spanContext.spanId.hexString, radix: 16).toString();
    final option = spanContext.traceFlags.isSampled ? '1' : '0';

    setter.set(
      cloudTraceContextHeader,
      '${spanContext.traceId.hexString}/$spanId;o=$option',
    );
  }

  @override
  Context extract(
    Context context,
    C carrier,
    TextMapGetter<String> getter,
  ) =>
      extractCloudTraceContext(context, getter);
}

/// Reads Google Cloud's `X-Cloud-Trace-Context` header but never writes it.
///
/// Intended for a composite propagator: a service running on Google Cloud must
/// accept the header the platform injects, while its own outbound calls should
/// speak W3C `traceparent` rather than advertising a vendor format to services
/// that never asked for it.
///
/// [fields] returns an empty list, because the OpenTelemetry contract defines it
/// as the keys that [inject] sets — and this propagator sets none.
///
/// Mirrors `CloudTraceOneWayPropagator` in the official Python package.
class CloudTraceOneWayPropagator<C> implements TextMapPropagator<C, String> {
  /// Creates a read-only propagator.
  const CloudTraceOneWayPropagator();

  @override
  List<String> fields() => const <String>[];

  @override
  void inject(
    Context context,
    C carrier,
    TextMapSetter<String> setter,
  ) {
    // Deliberately nothing. See the class documentation.
  }

  @override
  Context extract(
    Context context,
    C carrier,
    TextMapGetter<String> getter,
  ) =>
      extractCloudTraceContext(context, getter);
}

/// Shared extraction, used by both propagators.
///
/// Every rejection path returns [context] unchanged and the whole body is
/// guarded, so no upstream header can fail a request. The explicit validations
/// come first anyway, so common rejections happen on intent rather than by
/// catching an exception — `OTelAPI.traceIdFrom` throws a [FormatException] on
/// invalid input.
Context extractCloudTraceContext(
  Context context,
  TextMapGetter<String> getter,
) {
  try {
    final raw = getter.get(cloudTraceContextHeader);
    if (raw == null || raw.isEmpty) return context;

    final separator = raw.indexOf('/');
    if (separator <= 0) return context;

    final traceId = raw.substring(0, separator).toLowerCase();
    if (!_traceIdPattern.hasMatch(traceId) || traceId == _invalidTraceId) {
      return context;
    }

    var remainder = raw.substring(separator + 1);
    var sampled = false;

    final optionsAt = remainder.indexOf(';');
    if (optionsAt >= 0) {
      sampled = _isSampled(remainder.substring(optionsAt + 1));
      remainder = remainder.substring(0, optionsAt);
    }

    if (!_decimalPattern.hasMatch(remainder)) return context;

    final spanId = BigInt.parse(remainder);
    if (spanId <= BigInt.zero || spanId > _maxUnsigned64) return context;

    return context.withSpanContext(
      OTelAPI.spanContext(
        traceId: OTelAPI.traceIdFrom(traceId),
        spanId: OTelAPI.spanIdFrom(spanId.toRadixString(16).padLeft(16, '0')),
        traceFlags: OTelAPI.traceFlags(
          sampled ? TraceFlags.SAMPLED_FLAG : TraceFlags.NONE_FLAG,
        ),
        isRemote: true,
      ),
    );
  } catch (_) {
    return context;
  }
}

/// Reads the `o=` option, tolerating other options alongside it.
bool _isSampled(String options) {
  for (final option in options.split(';')) {
    final trimmed = option.trim();
    if (trimmed.startsWith('o=')) return trimmed.substring(2) == '1';
  }
  return false;
}
