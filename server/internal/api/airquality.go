package api

import (
	"encoding/json"
	"errors"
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
