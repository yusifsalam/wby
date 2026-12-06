package api

import (
	"context"
	"encoding/json"
	"log/slog"
	"math"
	"net/http"
	"strings"
	"time"
	"unicode/utf8"

	"wby/internal/apns"
	"wby/internal/aurora"
	"wby/internal/push"
	"wby/internal/warnings"
	"wby/internal/weather"
)

const (
	maxPushBodyBytes  = 64 << 10
	maxPushPlaces     = 50
	maxPushTokenLen   = 200
	maxPushPlaceIDLen = 48
	maxPushNameRunes  = 80
)

// PushRegistry keeps the devices that asked for notifications.
type PushRegistry interface {
	ReplacePushDevice(ctx context.Context, d push.Device, now time.Time) error
	DeletePushDevice(ctx context.Context, token string) error
}

// SetPush enables device registration.
func (h *Handler) SetPush(registry PushRegistry) {
	h.push = registry
}

type pushPlaceJSON struct {
	ID              string   `json:"id"`
	Name            string   `json:"name"`
	Lat             *float64 `json:"lat"`
	Lon             *float64 `json:"lon"`
	WarningSeverity *string  `json:"warning_severity"`
	WarningMarine   bool     `json:"warning_marine"`
	RainStart       bool     `json:"rain_start"`
	RainStop        bool     `json:"rain_stop"`
	AuroraLevel     *string  `json:"aurora_level"`
	SummaryMinute   *int     `json:"summary_minute"`
}

type pushDeviceJSON struct {
	Token       string          `json:"token"`
	Environment string          `json:"environment"`
	Places      []pushPlaceJSON `json:"places"`
}

// putPushDevice registers a device for notifications about the places in the
// body, replacing what it followed before. Places outside coverage or with
// nothing switched on are left out, and a device left with no place is
// forgotten.
func (h *Handler) putPushDevice(w http.ResponseWriter, r *http.Request) {
	if h.push == nil {
		writeJSONError(w, "push notifications not available", http.StatusNotFound)
		return
	}
	var body pushDeviceJSON
	if err := json.NewDecoder(http.MaxBytesReader(w, r.Body, maxPushBodyBytes)).Decode(&body); err != nil {
		writeJSONError(w, "invalid request body", http.StatusBadRequest)
		return
	}
	device, problem := parsePushDevice(body)
	if problem != "" {
		writeJSONError(w, problem, http.StatusBadRequest)
		return
	}

	var err error
	if len(device.Places) == 0 {
		err = h.push.DeletePushDevice(r.Context(), device.Token)
	} else {
		err = h.push.ReplacePushDevice(r.Context(), device, time.Now())
	}
	if err != nil {
		if !isClientCanceled(r, err) {
			slog.Error("register push device failed", "err", err)
			writeJSONError(w, "internal server error", serverErrorStatus(err))
		}
		return
	}
	w.WriteHeader(http.StatusNoContent)
}

// parsePushDevice checks a registration and returns it with the places that
// can be notified about; problem is what a client got wrong, if anything.
func parsePushDevice(body pushDeviceJSON) (device push.Device, problem string) {
	token := strings.ToLower(strings.TrimSpace(body.Token))
	if !isDeviceToken(token) {
		return device, "invalid token"
	}
	environment, ok := apns.ParseEnvironment(body.Environment)
	if !ok {
		return device, "invalid environment"
	}
	if len(body.Places) > maxPushPlaces {
		return device, "too many places"
	}
	device = push.Device{Token: token, Environment: environment}
	seen := map[string]bool{}
	for _, in := range body.Places {
		if in.ID == "" || len(in.ID) > maxPushPlaceIDLen || seen[in.ID] {
			return device, "invalid place id"
		}
		seen[in.ID] = true
		if in.Lat == nil || in.Lon == nil || math.IsNaN(*in.Lat) || math.IsNaN(*in.Lon) {
			return device, "invalid place coordinates"
		}
		place := push.Place{
			ID:            in.ID,
			Name:          placeName(in.Name),
			Lat:           *in.Lat,
			Lon:           *in.Lon,
			WarningMarine: in.WarningMarine,
			RainStart:     in.RainStart,
			RainStop:      in.RainStop,
		}
		if in.WarningSeverity != nil {
			if place.WarningSeverity, ok = warnings.ParseSeverity(*in.WarningSeverity); !ok {
				return device, "invalid warning_severity"
			}
		}
		if in.AuroraLevel != nil {
			if place.AuroraLevel, ok = aurora.ParseLevel(*in.AuroraLevel); !ok || place.AuroraLevel == aurora.None {
				return device, "invalid aurora_level"
			}
		}
		if in.SummaryMinute != nil {
			if *in.SummaryMinute < 0 || *in.SummaryMinute >= 24*60 {
				return device, "invalid summary_minute"
			}
			place.SummaryMinute = in.SummaryMinute
		}
		if place.Name == "" {
			return device, "invalid place name"
		}
		if place.Enabled() && weather.InCoverage(place.Lat, place.Lon) {
			device.Places = append(device.Places, place)
		}
	}
	return device, ""
}

func isDeviceToken(token string) bool {
	if len(token) < 32 || len(token) > maxPushTokenLen {
		return false
	}
	for _, c := range token {
		if !(c >= '0' && c <= '9') && !(c >= 'a' && c <= 'f') {
			return false
		}
	}
	return true
}

func placeName(raw string) string {
	name := strings.TrimSpace(raw)
	if utf8.RuneCountInString(name) > maxPushNameRunes {
		name = strings.TrimSpace(string([]rune(name)[:maxPushNameRunes]))
	}
	return name
}
