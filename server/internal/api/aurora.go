package api

import (
	"encoding/json"
	"errors"
	"log/slog"
	"math"
	"net/http"
	"time"

	"wby/internal/aurora"
	"wby/internal/weather"
)

type auroraJSON struct {
	GeomagneticLatitude float64             `json:"geomagnetic_latitude"`
	KpThreshold         int                 `json:"kp_threshold"`
	Timezone            string              `json:"timezone"`
	Now                 *auroraNowJSON      `json:"now"`
	NextHour            *auroraNextHourJSON `json:"next_hour"`
	Nights              []auroraNightJSON   `json:"nights"`
	History             *auroraHistoryJSON  `json:"history"`
}

type auroraSkyJSON struct {
	SunElevation float64  `json:"sun_elevation"`
	CloudCover   *float64 `json:"cloud_cover"`
}

type auroraStationJSON struct {
	Code       string    `json:"code"`
	Name       string    `json:"name"`
	R          float64   `json:"r"`
	Lower      float64   `json:"lower_threshold"`
	Upper      float64   `json:"upper_threshold"`
	ObservedAt time.Time `json:"observed_at"`
}

type auroraNowJSON struct {
	ObservedAt time.Time           `json:"observed_at"`
	Activity   aurora.Level        `json:"activity"`
	Chance     aurora.Level        `json:"chance"`
	Sky        auroraSkyJSON       `json:"sky"`
	Stations   []auroraStationJSON `json:"stations"`
}

type auroraNextHourJSON struct {
	ObservedAt  time.Time     `json:"observed_at"`
	ForecastAt  time.Time     `json:"forecast_at"`
	Probability float64       `json:"probability"`
	Activity    aurora.Level  `json:"activity"`
	Chance      aurora.Level  `json:"chance"`
	Sky         auroraSkyJSON `json:"sky"`
}

type auroraNightJSON struct {
	Date      string           `json:"date"`
	DarkHours int              `json:"dark_hours"`
	Activity  aurora.Level     `json:"activity"`
	Chance    aurora.Level     `json:"chance"`
	BestHour  *time.Time       `json:"best_hour"`
	Hours     []auroraHourJSON `json:"hours"`
}

type auroraHourJSON struct {
	Time      time.Time     `json:"time"`
	Kp        float64       `json:"kp"`
	Predicted bool          `json:"predicted"`
	Activity  aurora.Level  `json:"activity"`
	Chance    aurora.Level  `json:"chance"`
	Sky       auroraSkyJSON `json:"sky"`
}

type auroraHistoryJSON struct {
	Station auroraHistoryStationJSON `json:"station"`
	Values  []auroraHistoryValueJSON `json:"values"`
}

type auroraHistoryStationJSON struct {
	Code  string  `json:"code"`
	Name  string  `json:"name"`
	Lower float64 `json:"lower_threshold"`
	Upper float64 `json:"upper_threshold"`
}

type auroraHistoryValueJSON struct {
	Time time.Time `json:"time"`
	R    float64   `json:"r"`
}

func round1(v float64) float64 {
	return math.Round(v*10) / 10
}

func skyJSON(s aurora.Sky) auroraSkyJSON {
	out := auroraSkyJSON{SunElevation: round1(s.SunElevation)}
	if s.CloudCover != nil {
		c := math.Round(*s.CloudCover)
		out.CloudCover = &c
	}
	return out
}

// getAurora serves the aurora chance at one place: the magnetometer nowcast,
// NOAA's next-hour OVATION and the Kp forecast for the coming nights, each
// rated for activity and for what darkness and cloud let through.
func (h *Handler) getAurora(w http.ResponseWriter, r *http.Request) {
	lat, lon, ok := parseLatLon(w, r)
	if !ok {
		return
	}

	result, err := h.service.GetAurora(r.Context(), lat, lon)
	if err != nil {
		switch {
		case errors.Is(err, weather.ErrOutOfCoverage):
			writeJSONError(w, "no weather coverage for this location", http.StatusNotFound)
		case errors.Is(err, weather.ErrAuroraDisabled):
			writeJSONError(w, "aurora data not available", http.StatusNotFound)
		case isClientCanceled(r, err):
		default:
			slog.Error("get aurora failed", "err", err, "lat", lat, "lon", lon)
			writeJSONError(w, "internal server error", serverErrorStatus(err))
		}
		return
	}

	resp := auroraJSON{
		GeomagneticLatitude: round1(result.GeomagneticLatitude),
		KpThreshold:         result.KpThreshold,
		Timezone:            result.Timezone,
		Nights:              make([]auroraNightJSON, 0, len(result.Nights)),
	}
	if n := result.Now; n != nil {
		now := &auroraNowJSON{
			ObservedAt: n.Time.UTC(),
			Activity:   n.Activity,
			Chance:     n.Chance,
			Sky:        skyJSON(n.Sky),
		}
		for _, s := range n.Stations {
			now.Stations = append(now.Stations, auroraStationJSON{
				Code: s.Station.Code, Name: s.Station.Name, R: round1(s.R),
				Lower: s.Station.Lower, Upper: s.Station.Upper, ObservedAt: s.Time.UTC(),
			})
		}
		resp.Now = now
	}
	if n := result.NextHour; n != nil {
		resp.NextHour = &auroraNextHourJSON{
			ObservedAt:  n.ObservedAt.UTC(),
			ForecastAt:  n.ForecastAt.UTC(),
			Probability: round1(n.Probability),
			Activity:    n.Activity,
			Chance:      n.Chance,
			Sky:         skyJSON(n.Sky),
		}
	}
	for _, n := range result.Nights {
		night := auroraNightJSON{
			Date:      n.Date.Format("2006-01-02"),
			DarkHours: n.DarkHours,
			Activity:  n.Activity,
			Chance:    n.Chance,
			BestHour:  n.BestHour,
			Hours:     make([]auroraHourJSON, 0, len(n.Hours)),
		}
		for _, hr := range n.Hours {
			night.Hours = append(night.Hours, auroraHourJSON{
				Time: hr.Time.UTC(), Kp: hr.Kp, Predicted: hr.Predicted,
				Activity: hr.Activity, Chance: hr.Chance, Sky: skyJSON(hr.Sky),
			})
		}
		resp.Nights = append(resp.Nights, night)
	}
	if hist := result.History; hist != nil {
		out := &auroraHistoryJSON{
			Station: auroraHistoryStationJSON{
				Code: hist.Station.Code, Name: hist.Station.Name,
				Lower: hist.Station.Lower, Upper: hist.Station.Upper,
			},
			Values: make([]auroraHistoryValueJSON, 0, len(hist.Values)),
		}
		for _, v := range hist.Values {
			out.Values = append(out.Values, auroraHistoryValueJSON{Time: v.Time.UTC(), R: round1(v.Value)})
		}
		resp.History = out
	}

	w.Header().Set("Content-Type", "application/json")
	w.Header().Set("Cache-Control", "public, max-age=120")
	json.NewEncoder(w).Encode(resp)
}

type auroraMapJSON struct {
	DataTime   time.Time      `json:"data_time"`
	ObservedAt time.Time      `json:"observed_at"`
	Min        float64        `json:"min"`
	Max        float64        `json:"max"`
	Grid       *fieldGridJSON `json:"grid"`
}

// getAuroraMap serves NOAA's OVATION nowcast over Finland as a grid of
// percentages, faded where the sky is not dark, in the shape of the
// precipitation grids. data_time is the time the nowcast is valid for.
func (h *Handler) getAuroraMap(w http.ResponseWriter, r *http.Request) {
	result, err := h.service.GetAuroraMap(r.Context())
	if err != nil {
		switch {
		case errors.Is(err, weather.ErrAuroraDisabled):
			writeJSONError(w, "aurora data not available", http.StatusNotFound)
		case errors.Is(err, weather.ErrAuroraMapStale):
			writeJSONError(w, "aurora nowcast unavailable", http.StatusServiceUnavailable)
		case isClientCanceled(r, err):
		default:
			slog.Error("get aurora map failed", "err", err)
			writeJSONError(w, "internal server error", serverErrorStatus(err))
		}
		return
	}

	w.Header().Set("Content-Type", "application/json")
	w.Header().Set("Cache-Control", "public, max-age=300")
	w.Header().Set("X-Data-Time", result.ForecastAt.UTC().Format(time.RFC3339))
	json.NewEncoder(w).Encode(auroraMapJSON{
		DataTime:   result.ForecastAt.UTC(),
		ObservedAt: result.ObservedAt.UTC(),
		Max:        round1(result.Max),
		Grid:       buildFieldGridJSON(result.Grid),
	})
}
