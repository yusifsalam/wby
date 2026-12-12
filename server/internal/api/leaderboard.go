package api

import (
	"encoding/json"
	"log/slog"
	"net/http"
	"time"

	"wby/internal/weather"
)

type leaderboardJSON struct {
	Timeframe   string                 `json:"timeframe"`
	Leaderboard []leaderboardEntryJSON `json:"leaderboard"`
}

type leaderboardEntryJSON struct {
	Type         string     `json:"type"`
	StationName  string     `json:"station_name"`
	Municipality string     `json:"municipality"`
	Lat          float64    `json:"lat"`
	Lon          float64    `json:"lon"`
	Value        float64    `json:"value"`
	Unit         string     `json:"unit"`
	DistanceKM   float64    `json:"distance_km"`
	ObservedAt   time.Time  `json:"observed_at"`
	Low          *float64   `json:"low,omitempty"`
	High         *float64   `json:"high,omitempty"`
	LowAt        *time.Time `json:"low_at,omitempty"`
	HighAt       *time.Time `json:"high_at,omitempty"`

	RunnersUp []leaderboardEntryJSON `json:"runners_up,omitempty"`
}

var supportedTimeframes = map[string]bool{
	"now": true,
	"1h":  true,
	"24h": true,
	"3d":  true,
	"7d":  true,
}

func (h *Handler) getLeaderboard(w http.ResponseWriter, r *http.Request) {
	lat, lon, ok := parseLatLon(w, r)
	if !ok {
		return
	}

	timeframe := r.URL.Query().Get("timeframe")
	if timeframe == "" {
		timeframe = "now"
	}
	if !supportedTimeframes[timeframe] {
		writeJSONError(w, "unsupported timeframe: "+timeframe, http.StatusBadRequest)
		return
	}

	entries, err := h.service.GetLeaderboard(r.Context(), lat, lon, timeframe)
	if err != nil {
		if isClientCanceled(r, err) {
			return
		}
		slog.Error("get leaderboard failed", "err", err, "lat", lat, "lon", lon)
		writeJSONError(w, "internal server error", serverErrorStatus(err))
		return
	}

	resp := leaderboardJSON{
		Timeframe:   timeframe,
		Leaderboard: make([]leaderboardEntryJSON, len(entries)),
	}
	for i, e := range entries {
		resp.Leaderboard[i] = newLeaderboardEntryJSON(e)
		for _, r := range e.RunnersUp {
			resp.Leaderboard[i].RunnersUp = append(resp.Leaderboard[i].RunnersUp, newLeaderboardEntryJSON(r))
		}
	}

	w.Header().Set("Content-Type", "application/json")
	w.Header().Set("Cache-Control", "public, max-age=120")
	json.NewEncoder(w).Encode(resp)
}

func newLeaderboardEntryJSON(e weather.LeaderboardEntry) leaderboardEntryJSON {
	return leaderboardEntryJSON{
		Type:         e.StatType,
		StationName:  e.StationName,
		Municipality: e.Municipality,
		Lat:          e.Lat,
		Lon:          e.Lon,
		Value:        e.Value,
		Unit:         e.Unit,
		DistanceKM:   e.DistanceKM,
		ObservedAt:   e.ObservedAt,
		Low:          e.Low,
		High:         e.High,
		LowAt:        e.LowAt,
		HighAt:       e.HighAt,
	}
}
