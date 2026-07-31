# Changelog

All notable changes to this project will be documented in this file.

The format loosely follows [Keep a Changelog](https://keepachangelog.com/) and the project adheres to
[Semantic Versioning](https://semver.org/).

## [0.0.1] - 2026-07-30

First release.

### Added

- **`CloudTraceFormatPropagator`** — reads and writes Google Cloud's
  `X-Cloud-Trace-Context` header.
- **`CloudTraceOneWayPropagator`** — reads the header and never writes it, for composite chains that
  should accept the legacy format on the way in while emitting W3C `traceparent` on the way out. Its
  `fields()` returns an empty list, because the OpenTelemetry contract defines `fields` as the keys
  `inject` writes.
- Both propagators are generic over the carrier type and depend on the OpenTelemetry **API** only,
  never an SDK, so a library can depend on this package without forcing an SDK choice on its consumers.

### Notes

- The span id in this header is **decimal**, not hex, unlike every other id in tracing. Parsing goes
  through `BigInt` because an unsigned 64-bit value does not fit Dart's signed `int`; `2^64-1` is
  accepted and `2^64` is rejected.
- A malformed header never throws — `extract` returns the context it was given, because a broken header
  from an upstream caller must not fail a request.
- Extracted span contexts are marked remote. Trace ids are accepted case-insensitively, as Google
  documents them, and normalised to lowercase.
- Extracted from production tracing work on the `modular_api` framework, where it runs against Cloud
  Run. 28 tests, including the decimal/hex confusion asserted both positively and negatively.
