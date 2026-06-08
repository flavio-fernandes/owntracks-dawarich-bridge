// Package dawarich contains the minimal Dawarich API client used by the
// bridge.
//
// It only implements the endpoints needed for v1: OwnTracks point forwarding
// and Place list/create calls for POI dedupe. Errors are intentionally
// sanitized so callers can log or return them without leaking API keys or raw
// location payloads.
package dawarich
