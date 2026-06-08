package bridge

import (
	"errors"
	"fmt"
	"net/http"
	"os"
	"strconv"
	"strings"
	"time"

	"github.com/flavio-fernandes/owntracks-dawarich-bridge/internal/dawarich"
)

// Config is the complete runtime configuration for the bridge.
//
// Keep this type aligned with the environment variable table in DESIGN.md.
// Secrets are stored here because handlers and clients need them, but log output
// must use Config.String instead of dumping the struct.
type Config struct {
	// ListenAddr is the HTTP server bind address. It defaults to localhost so a
	// reverse proxy can handle TLS and public exposure.
	ListenAddr        string
	OwnTracksPath     string
	DawarichURL       string
	DawarichAPIKey    string
	BridgeToken       string
	BasicAuthUsername string
	// AllowQueryToken exists only for compatibility with limited clients. Keep
	// it disabled unless there is no viable header-based auth path.
	AllowQueryToken  bool
	AuthDisabled     bool
	DedupeRadius     float64
	MaxBodyBytes     int64
	HTTPTimeout      time.Duration
	LogLevel         string
	LogExactLocation bool
}

// ConfigFromEnv builds Config from the v1 environment-only configuration
// surface documented in DESIGN.md.
func ConfigFromEnv() (Config, error) {
	cfg := Config{
		ListenAddr:        getEnv("LISTEN_ADDR", "127.0.0.1:3010"),
		OwnTracksPath:     getEnv("OWNTRACKS_PATH", "/owntracks"),
		DawarichURL:       strings.TrimSpace(os.Getenv("DAWARICH_URL")),
		DawarichAPIKey:    strings.TrimSpace(os.Getenv("DAWARICH_API_KEY")),
		BridgeToken:       os.Getenv("BRIDGE_TOKEN"),
		BasicAuthUsername: getEnv("BASIC_AUTH_USERNAME", "owntracks"),
		AllowQueryToken:   getBool("ALLOW_QUERY_TOKEN", false),
		AuthDisabled:      getBool("AUTH_DISABLED", false),
		DedupeRadius:      getFloat("DEDUPE_RADIUS_METERS", 150),
		MaxBodyBytes:      getInt64("MAX_BODY_BYTES", 65536),
		HTTPTimeout:       time.Duration(getInt64("HTTP_TIMEOUT_SECONDS", 20)) * time.Second,
		LogLevel:          strings.ToLower(getEnv("LOG_LEVEL", "info")),
		LogExactLocation:  getBool("LOG_EXACT_LOCATION", false),
	}
	return cfg, cfg.Validate()
}

// Validate checks invariants that would otherwise become insecure or confusing
// runtime behavior.
func (c Config) Validate() error {
	if c.OwnTracksPath == "" || !strings.HasPrefix(c.OwnTracksPath, "/") {
		return errors.New("OWNTRACKS_PATH must start with /")
	}
	if c.DawarichURL == "" {
		return errors.New("DAWARICH_URL is required")
	}
	if c.DawarichAPIKey == "" {
		return errors.New("DAWARICH_API_KEY is required")
	}
	if !c.AuthDisabled && c.BridgeToken == "" {
		return errors.New("BRIDGE_TOKEN is required unless AUTH_DISABLED=true")
	}
	if c.BasicAuthUsername == "" {
		return errors.New("BASIC_AUTH_USERNAME must not be empty")
	}
	if c.DedupeRadius < 0 {
		return errors.New("DEDUPE_RADIUS_METERS must be non-negative")
	}
	if c.MaxBodyBytes <= 0 {
		return errors.New("MAX_BODY_BYTES must be positive")
	}
	if c.HTTPTimeout <= 0 {
		return errors.New("HTTP_TIMEOUT_SECONDS must be positive")
	}
	return nil
}

// NewDawarichClient wires the configured timeout into the Dawarich client.
func NewDawarichClient(cfg Config) (*dawarich.Client, error) {
	return dawarich.New(cfg.DawarichURL, cfg.DawarichAPIKey, &http.Client{Timeout: cfg.HTTPTimeout})
}

func getEnv(key, fallback string) string {
	if v := os.Getenv(key); v != "" {
		return v
	}
	return fallback
}

func getBool(key string, fallback bool) bool {
	v := strings.TrimSpace(os.Getenv(key))
	if v == "" {
		return fallback
	}
	b, err := strconv.ParseBool(v)
	if err != nil {
		return fallback
	}
	return b
}

func getInt64(key string, fallback int64) int64 {
	v := strings.TrimSpace(os.Getenv(key))
	if v == "" {
		return fallback
	}
	i, err := strconv.ParseInt(v, 10, 64)
	if err != nil {
		return fallback
	}
	return i
}

func getFloat(key string, fallback float64) float64 {
	v := strings.TrimSpace(os.Getenv(key))
	if v == "" {
		return fallback
	}
	f, err := strconv.ParseFloat(v, 64)
	if err != nil {
		return fallback
	}
	return f
}

// String returns a log-safe configuration summary. Do not add secrets or exact
// location data here.
func (c Config) String() string {
	return fmt.Sprintf("listen=%s owntracks_path=%s auth_disabled=%t allow_query_token=%t", c.ListenAddr, c.OwnTracksPath, c.AuthDisabled, c.AllowQueryToken)
}
