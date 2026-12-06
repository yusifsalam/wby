package config

import (
	"bytes"
	"crypto/ecdsa"
	"crypto/elliptic"
	"crypto/rand"
	"crypto/x509"
	"encoding/base64"
	"encoding/pem"
	"log/slog"
	"strings"
	"testing"
	"time"
)

func setValidEnv(t *testing.T) {
	t.Helper()
	for _, key := range []string{
		"PORT", "DATABASE_URL", "FMI_BASE_URL", "FMI_API_KEY", "GRIB_FETCH_ENABLE", "RADAR_FETCH_ENABLE",
		"GRIB_STEP", "GRIB_BBOX", "RADAR_BBOX", "REQUEST_TIMEOUT_SECONDS", "OBSERVATION_INTERVAL_MINUTES",
		"FORECAST_CACHE_TTL_MINUTES", "GRIB_INTERVAL_MINUTES", "GRIBSVC_URL",
		"RADAR_SOURCE", "RADAR_COMPARE_SOURCE", "RADAR_S3_URL", "RADAR_ZR_A", "RADAR_ZR_B",
		"AURORA_FETCH_ENABLE", "NOAA_SWPC_URL", "WARNINGS_FETCH_ENABLE", "FMI_ALERTS_URL", "AIR_QUALITY_FETCH_ENABLE",
		"PUSH_ENABLE", "APNS_KEY", "APNS_KEY_ID", "APNS_TEAM_ID", "APNS_TOPIC",
	} {
		t.Setenv(key, "")
	}
	t.Setenv("CLIENT_SECRETS", "web:dev-secret, ios : other-secret")
}

func TestLoadDefaults(t *testing.T) {
	setValidEnv(t)
	cfg, err := Load()
	if err != nil {
		t.Fatal(err)
	}
	if cfg.Port != "8080" || cfg.ObservationInterval != 10*time.Minute || cfg.ForecastCacheTTL != 10*time.Minute ||
		cfg.RequestTimeout != 12*time.Second || cfg.GribInterval != time.Hour {
		t.Errorf("unexpected defaults: %+v", cfg)
	}
	if cfg.GribFetchEnable || cfg.RadarFetchEnable || cfg.AuroraFetchEnable || cfg.WarningsFetchEnable || cfg.AirQualityFetchEnable {
		t.Error("fetch loops should be off unless enabled")
	}
	if cfg.RadarSource != "wms" || cfg.RadarCompareSource != "" || cfg.RadarZRA != 200 || cfg.RadarZRB != 1.6 {
		t.Errorf("radar defaults: source %q compare %q zr %v/%v", cfg.RadarSource, cfg.RadarCompareSource, cfg.RadarZRA, cfg.RadarZRB)
	}
	if cfg.ClientSecrets["web"] != "dev-secret" || cfg.ClientSecrets["ios"] != "other-secret" {
		t.Errorf("client secrets = %v", cfg.ClientSecrets)
	}
}

func TestLoadAcceptsBooleanSpellings(t *testing.T) {
	for raw, want := range map[string]bool{"1": true, "true": true, "0": false, "false": false} {
		setValidEnv(t)
		t.Setenv("GRIB_FETCH_ENABLE", raw)
		cfg, err := Load()
		if err != nil {
			t.Fatalf("GRIB_FETCH_ENABLE=%q: %v", raw, err)
		}
		if cfg.GribFetchEnable != want {
			t.Errorf("GRIB_FETCH_ENABLE=%q loaded as %v, want %v", raw, cfg.GribFetchEnable, want)
		}
	}
}

func TestLoadRejectsInvalidSettings(t *testing.T) {
	cases := map[string]string{
		"PORT":                         "eighty",
		"GRIB_STEP":                    "0",
		"GRIB_INTERVAL_MINUTES":        "hourly",
		"REQUEST_TIMEOUT_SECONDS":      "-5",
		"GRIB_FETCH_ENABLE":            "yes please",
		"FMI_BASE_URL":                 "opendata.fmi.fi/wfs",
		"GRIBSVC_URL":                  "ftp://gribsvc",
		"GRIB_BBOX":                    "10,56.5,37.6",
		"RADAR_BBOX":                   "32,59,19,71.5",
		"OBSERVATION_INTERVAL_MINUTES": "ten",
		"RADAR_SOURCE":                 "opera",
		"RADAR_COMPARE_SOURCE":         "wms",
		"RADAR_ZR_A":                   "-200",
		"RADAR_ZR_B":                   "NaN",
		"RADAR_S3_URL":                 "s3://bucket",
	}
	for key, value := range cases {
		setValidEnv(t)
		t.Setenv(key, value)
		_, err := Load()
		if err == nil || !strings.Contains(err.Error(), key) {
			t.Errorf("%s=%q: err = %v, want one naming the variable", key, value, err)
		}
	}
}

func TestLoadRejectsUnusableClientSecrets(t *testing.T) {
	for _, raw := range []string{"", "just-a-secret", "web:", ":secret", "web:ok,broken"} {
		setValidEnv(t)
		t.Setenv("CLIENT_SECRETS", raw)
		_, err := Load()
		if err == nil || !strings.Contains(err.Error(), "CLIENT_SECRETS") {
			t.Errorf("CLIENT_SECRETS=%q: err = %v, want a CLIENT_SECRETS error", raw, err)
			continue
		}
		if raw != "" && strings.Contains(err.Error(), "secret") && strings.Contains(err.Error(), "just-a-secret") {
			t.Errorf("error repeats the configured value: %v", err)
		}
	}
}

func TestLoadReportsEveryProblemAtOnce(t *testing.T) {
	setValidEnv(t)
	t.Setenv("PORT", "eighty")
	t.Setenv("GRIB_STEP", "none")
	_, err := Load()
	if err == nil || !strings.Contains(err.Error(), "PORT") || !strings.Contains(err.Error(), "GRIB_STEP") {
		t.Fatalf("err = %v, want both PORT and GRIB_STEP named", err)
	}
}

func TestLogValueLeavesOutCredentials(t *testing.T) {
	setValidEnv(t)
	t.Setenv("DATABASE_URL", "postgres://weather:db-password@db:5432/weather?sslmode=disable")
	t.Setenv("FMI_API_KEY", "fmi-key-value")
	cfg, err := Load()
	if err != nil {
		t.Fatal(err)
	}

	var out bytes.Buffer
	slog.New(slog.NewJSONHandler(&out, nil)).Info("configuration loaded", "config", cfg)
	logged := out.String()
	for _, secret := range []string{"db-password", "fmi-key-value", "dev-secret", "other-secret"} {
		if strings.Contains(logged, secret) {
			t.Errorf("startup log contains %q: %s", secret, logged)
		}
	}
	for _, want := range []string{`"fmi_api_key_set":true`, `"clients":["ios","web"]`, "db:5432"} {
		if !strings.Contains(logged, want) {
			t.Errorf("startup log lacks %s: %s", want, logged)
		}
	}
}

func testAPNSKey(t *testing.T) string {
	t.Helper()
	key, err := ecdsa.GenerateKey(elliptic.P256(), rand.Reader)
	if err != nil {
		t.Fatal(err)
	}
	der, err := x509.MarshalPKCS8PrivateKey(key)
	if err != nil {
		t.Fatal(err)
	}
	return base64.StdEncoding.EncodeToString(pem.EncodeToMemory(&pem.Block{Type: "PRIVATE KEY", Bytes: der}))
}

func TestLoadPush(t *testing.T) {
	setValidEnv(t)
	cfg, err := Load()
	if err != nil {
		t.Fatal(err)
	}
	if cfg.PushEnable || cfg.APNSKey != nil || cfg.APNSTopic != "fi.yusif.wby" {
		t.Errorf("push defaults: enable %v, key %v, topic %q", cfg.PushEnable, cfg.APNSKey != nil, cfg.APNSTopic)
	}

	key := testAPNSKey(t)
	t.Setenv("PUSH_ENABLE", "1")
	t.Setenv("APNS_KEY", key)
	t.Setenv("APNS_KEY_ID", " ABC123DEFG ")
	t.Setenv("APNS_TEAM_ID", "TEAM123456")
	t.Setenv("APNS_TOPIC", "fi.example.app")
	cfg, err = Load()
	if err != nil {
		t.Fatal(err)
	}
	if !cfg.PushEnable || cfg.APNSKey == nil || cfg.APNSKeyID != "ABC123DEFG" || cfg.APNSTeamID != "TEAM123456" || cfg.APNSTopic != "fi.example.app" {
		t.Errorf("push settings: %v %v %q %q %q", cfg.PushEnable, cfg.APNSKey != nil, cfg.APNSKeyID, cfg.APNSTeamID, cfg.APNSTopic)
	}

	var out bytes.Buffer
	slog.New(slog.NewJSONHandler(&out, nil)).Info("configuration loaded", "config", cfg)
	if strings.Contains(out.String(), key[:24]) || !strings.Contains(out.String(), `"push":true`) {
		t.Errorf("startup log: %s", out.String())
	}
}

func TestLoadPushNeedsItsKey(t *testing.T) {
	setValidEnv(t)
	t.Setenv("PUSH_ENABLE", "1")
	_, err := Load()
	for _, key := range []string{"APNS_KEY:", "APNS_KEY_ID", "APNS_TEAM_ID"} {
		if err == nil || !strings.Contains(err.Error(), key) {
			t.Errorf("err = %v, want %s named", err, key)
		}
	}

	t.Setenv("APNS_KEY", "bm90IGEga2V5")
	t.Setenv("APNS_KEY_ID", "ABC123DEFG")
	t.Setenv("APNS_TEAM_ID", "TEAM123456")
	_, err = Load()
	if err == nil || !strings.Contains(err.Error(), "APNS_KEY") || strings.Contains(err.Error(), "bm90IGEga2V5") {
		t.Errorf("err = %v, want an APNS_KEY error that does not repeat the value", err)
	}

	setValidEnv(t)
	t.Setenv("APNS_KEY", "bm90IGEga2V5")
	if _, err := Load(); err != nil {
		t.Errorf("an unused APNS_KEY stopped the load: %v", err)
	}
}
