// Package bridge contains the HTTP boundary for OwnTracks ingest.
//
// The package is deliberately small and explicit because it handles sensitive
// live-location data. Handlers return sanitized JSON, avoid logging request
// bodies or secrets, and delegate Dawarich-specific HTTP behavior to the
// dawarich package.
package bridge
