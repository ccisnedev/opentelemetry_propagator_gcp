import 'package:dartastic_opentelemetry_api/dartastic_opentelemetry_api.dart';
import 'package:opentelemetry_propagator_gcp/opentelemetry_propagator_gcp.dart';
import 'package:test/test.dart';

/// The read-only variant exists so a composite chain can accept Google's header
/// on the way in while emitting W3C `traceparent` on the way out. These tests
/// pin the two halves of that: extraction behaves exactly as the read-write
/// propagator, and injection does nothing at all.
///
/// Extraction itself is covered exhaustively in
/// `cloud_trace_format_propagator_test.dart`; repeating that table here would
/// test the shared function twice. What is tested here is that this class routes
/// to it, and that it writes nothing.
void main() {
  const traceIdHex = '4bf92f3577b34da6a3ce929d0e0e4736';
  const propagator = CloudTraceOneWayPropagator<Map<String, String>>();

  setUp(OTelAPI.reset);

  group('CloudTraceOneWayPropagator', () {
    test('advertises no fields, because it sets none', () {
      // The OpenTelemetry contract defines fields() as the keys inject writes.
      // Reporting the header here would make a composite propagator believe this
      // one participates in injection.
      expect(propagator.fields(), isEmpty);
    });

    test('extracts the same span context as the read-write propagator', () {
      final carrier = {cloudTraceContextHeader: '$traceIdHex/1234567890;o=1'};

      final oneWay = propagator
          .extract(OTelAPI.context(), carrier, _MapGetter(carrier))
          .spanContext;
      final readWrite =
          const CloudTraceFormatPropagator<Map<String, String>>()
              .extract(OTelAPI.context(), carrier, _MapGetter(carrier))
              .spanContext;

      expect(oneWay!.traceId.hexString, equals(readWrite!.traceId.hexString));
      expect(oneWay.spanId.hexString, equals(readWrite.spanId.hexString));
      expect(oneWay.traceFlags.isSampled, equals(readWrite.traceFlags.isSampled));
      expect(oneWay.isRemote, isTrue);
    });

    test('leaves the context untouched on a malformed header', () {
      final carrier = {cloudTraceContextHeader: 'not-a-trace-context'};

      expect(
        propagator
            .extract(OTelAPI.context(), carrier, _MapGetter(carrier))
            .spanContext,
        isNull,
      );
    });

    test('writes nothing even when a valid span context is active', () {
      final carrier = <String, String>{};

      propagator.inject(
        OTelAPI.context().withSpanContext(
          OTelAPI.spanContext(
            traceId: OTelAPI.traceIdFrom(traceIdHex),
            spanId: OTelAPI.spanIdFrom('00000000499602d2'),
            traceFlags: OTelAPI.traceFlags(TraceFlags.SAMPLED_FLAG),
          ),
        ),
        carrier,
        _MapSetter(carrier),
      );

      expect(carrier, isEmpty);
    });

    test('does not disturb a carrier that already holds the header', () {
      // A composite chain may run several propagators over one carrier. This one
      // must not clear or rewrite what another wrote.
      final carrier = {cloudTraceContextHeader: 'left-by-someone-else'};

      propagator.inject(
        OTelAPI.context().withSpanContext(
          OTelAPI.spanContext(
            traceId: OTelAPI.traceIdFrom(traceIdHex),
            spanId: OTelAPI.spanIdFrom('0000000000000001'),
          ),
        ),
        carrier,
        _MapSetter(carrier),
      );

      expect(carrier[cloudTraceContextHeader], equals('left-by-someone-else'));
    });
  });
}

/// A carrier reader with HTTP semantics: header names are case-insensitive.
class _MapGetter implements TextMapGetter<String> {
  const _MapGetter(this._carrier);

  final Map<String, String> _carrier;

  @override
  String? get(String key) {
    final wanted = key.toLowerCase();
    for (final entry in _carrier.entries) {
      if (entry.key.toLowerCase() == wanted) return entry.value;
    }
    return null;
  }

  @override
  Iterable<String> keys() => _carrier.keys;
}

class _MapSetter extends TextMapSetter<String> {
  _MapSetter(this._carrier);

  final Map<String, String> _carrier;

  @override
  void set(String key, String value) => _carrier[key] = value;
}
