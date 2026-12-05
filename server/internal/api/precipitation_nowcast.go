package api

import (
	"encoding/json"
	"errors"
	"log/slog"
	"net/http"
	"time"

	"wby/internal/weather"
)

type precipitationNowcastJSON struct {
	Origin   time.Time                  `json:"origin"`
	Coverage bool                       `json:"coverage"`
	Steps    []precipitationNowcastStep `json:"steps"`
}

type precipitationNowcastStep struct {
	Time time.Time `json:"time"`
	Rate *float64  `json:"rate"`
}

// getPrecipitationNowcast serves the next-hour rain-rate series (mm/h, 5-min
// steps) at one place, starting with the newest observed radar frame.
func (h *Handler) getPrecipitationNowcast(w http.ResponseWriter, r *http.Request) {
	lat, lon, ok := parseLatLon(w, r)
	if !ok {
		return
	}

	point, err := h.service.GetPrecipitationNowcastPoint(r.Context(), lat, lon)
	if err != nil {
		if errors.Is(err, weather.ErrPrecipitationDisabled) {
			writeJSONError(w, "precipitation nowcast not available", http.StatusNotFound)
			return
		}
		if isClientCanceled(r, err) {
			return
		}
		slog.Error("get precipitation nowcast failed", "err", err)
		writeJSONError(w, "internal server error", serverErrorStatus(err))
		return
	}

	resp := precipitationNowcastJSON{
		Origin:   point.Origin.UTC(),
		Coverage: len(point.Steps) > 0 && point.Steps[0].Rate != nil,
		Steps:    make([]precipitationNowcastStep, len(point.Steps)),
	}
	for i, step := range point.Steps {
		resp.Steps[i] = precipitationNowcastStep{Time: step.Time.UTC(), Rate: step.Rate}
	}

	w.Header().Set("Content-Type", "application/json")
	w.Header().Set("Cache-Control", "public, max-age=60")
	json.NewEncoder(w).Encode(resp)
}
