package api

import (
	"context"
	"errors"
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"
	"time"

	"wby/internal/apns"
	"wby/internal/aurora"
	"wby/internal/push"
	"wby/internal/warnings"
)

type pushRegistryStub struct {
	replaced []push.Device
	deleted  []string
	err      error
}

func (s *pushRegistryStub) ReplacePushDevice(_ context.Context, d push.Device, _ time.Time) error {
	s.replaced = append(s.replaced, d)
	return s.err
}

func (s *pushRegistryStub) DeletePushDevice(_ context.Context, token string) error {
	s.deleted = append(s.deleted, token)
	return s.err
}

const testDeviceToken = "0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef"

func putPushDevice(t *testing.T, registry PushRegistry, body string) *httptest.ResponseRecorder {
	t.Helper()
	h := NewHandler(weatherServiceStub{})
	if registry != nil {
		h.SetPush(registry)
	}
	mux := http.NewServeMux()
	h.RegisterRoutes(mux)
	rec := httptest.NewRecorder()
	mux.ServeHTTP(rec, httptest.NewRequest(http.MethodPut, "/v1/push/device", strings.NewReader(body)))
	return rec
}

func TestPutPushDevice(t *testing.T) {
	registry := &pushRegistryStub{}
	rec := putPushDevice(t, registry, `{
		"token": "`+strings.ToUpper(testDeviceToken)+`",
		"environment": "sandbox",
		"places": [
			{"id": "gps", "name": " Kallio ", "lat": 60.18, "lon": 24.95,
			 "warning_severity": "orange", "warning_marine": true, "rain_start": true},
			{"id": "f1", "name": "Inari", "lat": 68.91, "lon": 27.03, "aurora_level": "medium", "summary_minute": 450},
			{"id": "off", "name": "Turku", "lat": 60.45, "lon": 22.27},
			{"id": "abroad", "name": "Stockholm", "lat": 59.33, "lon": 18.07, "rain_stop": true}
		]
	}`)
	if rec.Code != http.StatusNoContent {
		t.Fatalf("status = %d, body %s", rec.Code, rec.Body)
	}
	if len(registry.replaced) != 1 || len(registry.deleted) != 0 {
		t.Fatalf("replaced = %v, deleted = %v", registry.replaced, registry.deleted)
	}
	d := registry.replaced[0]
	if d.Token != testDeviceToken || d.Environment != apns.Sandbox || len(d.Places) != 2 {
		t.Fatalf("device = %+v", d)
	}
	gps, inari := d.Places[0], d.Places[1]
	if gps.ID != "gps" || gps.Name != "Kallio" || gps.Lat != 60.18 || gps.Lon != 24.95 ||
		gps.WarningSeverity != warnings.Orange || !gps.WarningMarine || !gps.RainStart || gps.RainStop ||
		gps.AuroraLevel != aurora.None || gps.SummaryMinute != nil {
		t.Errorf("gps = %+v", gps)
	}
	if inari.ID != "f1" || inari.AuroraLevel != aurora.Medium || inari.SummaryMinute == nil || *inari.SummaryMinute != 450 ||
		inari.WarningSeverity != 0 {
		t.Errorf("inari = %+v", inari)
	}
}

func TestPutPushDeviceWithNothingToFollowForgetsIt(t *testing.T) {
	for _, places := range []string{`[]`, `[{"id": "gps", "name": "Kallio", "lat": 60.18, "lon": 24.95}]`} {
		registry := &pushRegistryStub{}
		rec := putPushDevice(t, registry, `{"token": "`+testDeviceToken+`", "environment": "production", "places": `+places+`}`)
		if rec.Code != http.StatusNoContent || len(registry.replaced) != 0 || len(registry.deleted) != 1 || registry.deleted[0] != testDeviceToken {
			t.Errorf("places %s: status %d, replaced %v, deleted %v", places, rec.Code, registry.replaced, registry.deleted)
		}
	}
}

func TestPutPushDeviceRejectsBadRequests(t *testing.T) {
	place := func(fields string) string {
		return `{"token": "` + testDeviceToken + `", "environment": "production", "places": [{` + fields + `}]}`
	}
	many := strings.Repeat(`{"id": "x", "name": "n", "lat": 60, "lon": 25},`, maxPushPlaces+1)
	for name, body := range map[string]string{
		"not json":          `{`,
		"no token":          `{"environment": "production", "places": []}`,
		"short token":       `{"token": "abc123", "environment": "production", "places": []}`,
		"token not hex":     `{"token": "` + strings.Repeat("z", 64) + `", "environment": "production", "places": []}`,
		"environment":       `{"token": "` + testDeviceToken + `", "environment": "staging", "places": []}`,
		"too many places":   `{"token": "` + testDeviceToken + `", "environment": "production", "places": [` + strings.TrimSuffix(many, ",") + `]}`,
		"no place id":       place(`"name": "Kallio", "lat": 60.18, "lon": 24.95, "rain_start": true`),
		"long place id":     place(`"id": "` + strings.Repeat("a", maxPushPlaceIDLen+1) + `", "name": "Kallio", "lat": 60.18, "lon": 24.95`),
		"no coordinates":    place(`"id": "gps", "name": "Kallio", "rain_start": true`),
		"no name":           place(`"id": "gps", "name": "  ", "lat": 60.18, "lon": 24.95, "rain_start": true`),
		"severity":          place(`"id": "gps", "name": "Kallio", "lat": 60.18, "lon": 24.95, "warning_severity": "green"`),
		"aurora level":      place(`"id": "gps", "name": "Kallio", "lat": 60.18, "lon": 24.95, "aurora_level": "extreme"`),
		"aurora level none": place(`"id": "gps", "name": "Kallio", "lat": 60.18, "lon": 24.95, "aurora_level": "none"`),
		"summary minute":    place(`"id": "gps", "name": "Kallio", "lat": 60.18, "lon": 24.95, "summary_minute": 1440`),
		"duplicate place id": `{"token": "` + testDeviceToken + `", "environment": "production", "places": [
			{"id": "gps", "name": "Kallio", "lat": 60.18, "lon": 24.95, "rain_start": true},
			{"id": "gps", "name": "Espoo", "lat": 60.2, "lon": 24.65, "rain_start": true}]}`,
	} {
		registry := &pushRegistryStub{}
		rec := putPushDevice(t, registry, body)
		if rec.Code != http.StatusBadRequest || len(registry.replaced)+len(registry.deleted) != 0 {
			t.Errorf("%s: status = %d, replaced %v, deleted %v", name, rec.Code, registry.replaced, registry.deleted)
		}
	}
}

func TestPutPushDeviceLongNameIsCut(t *testing.T) {
	registry := &pushRegistryStub{}
	rec := putPushDevice(t, registry, `{"token": "`+testDeviceToken+`", "environment": "production", "places": [
		{"id": "gps", "name": "`+strings.Repeat("ä", 200)+`", "lat": 60.18, "lon": 24.95, "rain_start": true}]}`)
	if rec.Code != http.StatusNoContent || len(registry.replaced) != 1 {
		t.Fatalf("status = %d", rec.Code)
	}
	if got := registry.replaced[0].Places[0].Name; got != strings.Repeat("ä", maxPushNameRunes) {
		t.Errorf("name = %q", got)
	}
}

func TestPutPushDeviceWhenPushIsOff(t *testing.T) {
	if rec := putPushDevice(t, nil, `{}`); rec.Code != http.StatusNotFound {
		t.Errorf("status = %d", rec.Code)
	}
}

func TestPutPushDeviceStoreFailure(t *testing.T) {
	registry := &pushRegistryStub{err: errors.New("database down")}
	rec := putPushDevice(t, registry, `{"token": "`+testDeviceToken+`", "environment": "production", "places": [
		{"id": "gps", "name": "Kallio", "lat": 60.18, "lon": 24.95, "rain_start": true}]}`)
	if rec.Code != http.StatusInternalServerError {
		t.Errorf("status = %d", rec.Code)
	}
}
