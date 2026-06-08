// Package owntracks parses the subset of OwnTracks HTTP payloads needed by the
// bridge.
//
// Parsing preserves the original JSON bytes so location payloads can be
// forwarded to Dawarich without lossy re-encoding.
package owntracks
