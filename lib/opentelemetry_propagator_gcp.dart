/// OpenTelemetry propagator for Google Cloud's `X-Cloud-Trace-Context` header.
///
/// Google Cloud services — Cloud Run, App Engine, Cloud Functions and the load
/// balancer among them — inject `X-Cloud-Trace-Context` on inbound requests.
/// Honouring it is what links a service's own spans to the trace the platform
/// already started, and it is the difference between a waterfall that shows where
/// time went and one that starts after the interesting part.
///
/// Two propagators, following the official Python package:
///
/// - [CloudTraceFormatPropagator] reads and writes the header.
/// - [CloudTraceOneWayPropagator] reads it and never writes it, for composite
///   chains that should accept the legacy header on the way in while emitting
///   W3C `traceparent` on the way out.
///
/// This package depends on the OpenTelemetry **API** only, never an SDK, so a
/// library can depend on it without forcing an SDK choice on its consumers.
library;

export 'src/cloud_trace_propagator.dart'
    show
        CloudTraceFormatPropagator,
        CloudTraceOneWayPropagator,
        cloudTraceContextHeader;
