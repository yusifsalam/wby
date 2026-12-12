package api

import (
	"encoding/json"
	"errors"
	"fmt"
	"log/slog"
	"net/http"
	"time"

	"wby/internal/airquality"
	"wby/internal/weather"
)

type airQualityPollutantsJSON struct {
	PM25 *float64 `json:"pm25,omitempty"`
	PM10 *float64 `json:"pm10,omitempty"`
	NO2  *float64 `json:"no2,omitempty"`
	O3   *float64 `json:"o3,omitempty"`
	SO2  *float64 `json:"so2,omitempty"`
}

type airQualityStationJSON struct {
	FMISID     int     `json:"fmisid"`
	Name       string  `json:"name"`
	DistanceKm float64 `json:"distance_km"`
}

type airQualityCurrentJSON struct {
	Source     string                   `json:"source"`
	Index      int                      `json:"index"`
	Level      string                   `json:"level"`
	Dominant   airquality.Pollutant     `json:"dominant,omitempty"`
	ObservedAt time.Time                `json:"observed_at"`
	Station    *airQualityStationJSON   `json:"station,omitempty"`
	Pollutants airQualityPollutantsJSON `json:"pollutants"`
}

type airQualityHourJSON struct {
	Time     time.Time            `json:"time"`
	Index    int                  `json:"index"`
	Level    string               `json:"level"`
	Dominant airquality.Pollutant `json:"dominant,omitempty"`
	airQualityPollutantsJSON
}

type airQualityDayJSON struct {
	Date     string               `json:"date"`
	Index    int                  `json:"index"`
	Level    string               `json:"level"`
	Dominant airquality.Pollutant `json:"dominant,omitempty"`
}

type airQualityJSON struct {
	Timezone          string                `json:"timezone"`
	Current           airQualityCurrentJSON `json:"current"`
	ForecastFetchedAt *time.Time            `json:"forecast_fetched_at"`
	Hourly            []airQualityHourJSON  `json:"hourly"`
	Days              []airQualityDayJSON   `json:"days"`
}

func pollutantsJSON(c airquality.Concentrations) airQualityPollutantsJSON {
	round := func(v *float64) *float64 {
		if v == nil {
			return nil
		}
		r := round1(*v)
		return &r
	}
	return airQualityPollutantsJSON{
		PM25: round(c.PM25),
		PM10: round(c.PM10),
		NO2:  round(c.NO2),
		O3:   round(c.O3),
		SO2:  round(c.SO2),
	}
}

// getAirQuality serves FMI's air quality index (1 good to 5 very poor) at one
// place: measured at the nearest station when one is close, the SILAM model's
// current hour otherwise, with the model's hourly forecast and the worst hour
// of each day. Concentrations are µg/m³.
func (h *Handler) getAirQuality(w http.ResponseWriter, r *http.Request) {
	lat, lon, ok := parseLatLon(w, r)
	if !ok {
		return
	}

	result, err := h.service.GetAirQuality(r.Context(), lat, lon)
	if err != nil {
		switch {
		case errors.Is(err, weather.ErrOutOfCoverage):
			writeJSONError(w, "no weather coverage for this location", http.StatusNotFound)
		case errors.Is(err, weather.ErrAirQualityDisabled):
			writeJSONError(w, "air quality not available", http.StatusNotFound)
		case errors.Is(err, weather.ErrAirQualityUnavailable):
			writeJSONError(w, "air quality data not available", http.StatusServiceUnavailable)
		case isClientCanceled(r, err):
		default:
			slog.Error("get air quality failed", "err", err, "lat", lat, "lon", lon)
			writeJSONError(w, "internal server error", serverErrorStatus(err))
		}
		return
	}

	current := result.Current
	resp := airQualityJSON{
		Timezone: result.Timezone,
		Current: airQualityCurrentJSON{
			Source:     "model",
			Index:      int(current.Index),
			Level:      current.Index.String(),
			Dominant:   current.Dominant,
			ObservedAt: current.Time,
			Pollutants: pollutantsJSON(current.Concentrations),
		},
		ForecastFetchedAt: timeOrNil(result.ForecastFetchedAt),
		Hourly:            make([]airQualityHourJSON, 0, len(result.Hourly)),
		Days:              make([]airQualityDayJSON, 0, len(result.Days)),
	}
	if st := result.Station; st != nil {
		resp.Current.Source = "station"
		resp.Current.Station = &airQualityStationJSON{FMISID: st.FMISID, Name: st.Name, DistanceKm: round1(st.DistanceKm)}
	}
	for _, hour := range result.Hourly {
		resp.Hourly = append(resp.Hourly, airQualityHourJSON{
			Time:                     hour.Time,
			Index:                    int(hour.Index),
			Level:                    hour.Index.String(),
			Dominant:                 hour.Dominant,
			airQualityPollutantsJSON: pollutantsJSON(hour.Concentrations),
		})
	}
	for _, day := range result.Days {
		resp.Days = append(resp.Days, airQualityDayJSON{
			Date:     day.Date.Format(time.DateOnly),
			Index:    int(day.Index),
			Level:    day.Index.String(),
			Dominant: day.Dominant,
		})
	}

	w.Header().Set("Content-Type", "application/json")
	w.Header().Set("Cache-Control", "public, max-age=600")
	json.NewEncoder(w).Encode(resp)
}

type airQualityMapStationJSON struct {
	FMISID     int       `json:"fmisid"`
	Name       string    `json:"name"`
	Lat        float64   `json:"lat"`
	Lon        float64   `json:"lon"`
	Index      int       `json:"index"`
	Level      string    `json:"level"`
	ObservedAt time.Time `json:"observed_at"`
}

type airQualityGridJSON struct {
	Rows   int                `json:"rows"`
	Cols   int                `json:"cols"`
	MinLat float64            `json:"min_lat"`
	MaxLat float64            `json:"max_lat"`
	MinLon float64            `json:"min_lon"`
	MaxLon float64            `json:"max_lon"`
	Values fineGridValuesJSON `json:"values"`
}

type airQualityMapJSON struct {
	DataTime    time.Time                  `json:"data_time"`
	ForecastRun time.Time                  `json:"forecast_run"`
	Grid        airQualityGridJSON         `json:"grid"`
	Stations    []airQualityMapStationJSON `json:"stations"`
}

// getAirQualityMap serves the SILAM model's air quality index over Finland
// for one hour as a grid in the shape of the precipitation grids. A cell's
// whole part is the index (1 good to 5 very poor) and its fraction how far
// the worst pollutant has come toward the next level. Past and current hours
// carry the index the stations measured; without a time, the current hour
// with each station's newest index.
func (h *Handler) getAirQualityMap(w http.ResponseWriter, r *http.Request) {
	var at time.Time
	if raw := r.URL.Query().Get("time"); raw != "" {
		t, err := time.Parse(time.RFC3339, raw)
		if err != nil {
			writeJSONError(w, "invalid time parameter", http.StatusBadRequest)
			return
		}
		at = t
	}

	result, err := h.service.GetAirQualityMap(r.Context(), at)
	if err != nil {
		switch {
		case errors.Is(err, weather.ErrAirQualityDisabled):
			writeJSONError(w, "air quality not available", http.StatusNotFound)
		case errors.Is(err, weather.ErrAirQualityMapUnavailable):
			writeJSONError(w, "air quality map not available for this time", http.StatusNotFound)
		case isClientCanceled(r, err):
		default:
			slog.Error("get air quality map failed", "err", err, "time", at)
			writeJSONError(w, "internal server error", serverErrorStatus(err))
		}
		return
	}

	resp := airQualityMapJSON{
		DataTime:    result.Time,
		ForecastRun: result.Origin,
		Grid: airQualityGridJSON{
			Rows:   result.Grid.Rows,
			Cols:   result.Grid.Cols,
			MinLat: result.Grid.MinLat,
			MaxLat: result.Grid.MaxLat,
			MinLon: result.Grid.MinLon,
			MaxLon: result.Grid.MaxLon,
			Values: fineGridValuesJSON(result.Grid.Values),
		},
		Stations: make([]airQualityMapStationJSON, 0, len(result.Stations)),
	}
	for _, s := range result.Stations {
		resp.Stations = append(resp.Stations, airQualityMapStationJSON{
			FMISID:     s.FMISID,
			Name:       s.Name,
			Lat:        s.Lat,
			Lon:        s.Lon,
			Index:      int(s.Index),
			Level:      s.Index.String(),
			ObservedAt: s.Time,
		})
	}

	maxAge := 600
	if at.IsZero() {
		maxAge = 300
	}
	w.Header().Set("Content-Type", "application/json")
	w.Header().Set("Cache-Control", fmt.Sprintf("public, max-age=%d", maxAge))
	json.NewEncoder(w).Encode(resp)
}
