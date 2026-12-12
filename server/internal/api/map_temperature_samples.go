package api

import (
	"crypto/sha256"
	"encoding/json"
	"errors"
	"fmt"
	"log/slog"
	"math"
	"net/http"
	"strconv"
	"time"

	"wby/internal/weather"
)

type temperatureSamplesJSON struct {
	DataTime time.Time               `json:"data_time"`
	MinTemp  float64                 `json:"min_temp"`
	MaxTemp  float64                 `json:"max_temp"`
	Samples  []temperatureSampleJSON `json:"samples"`
	Grid     *fieldGridJSON          `json:"grid,omitempty"`
}

type temperatureSampleJSON struct {
	Lat        float64   `json:"lat"`
	Lon        float64   `json:"lon"`
	Temp       float64   `json:"temp"`
	ObservedAt time.Time `json:"observed_at"`
}

// fieldGridJSON is a dense GRIB raster the client uploads as a texture: a
// regular lat/lon grid, row-major north-to-south (row 0 = max_lat), west-to-east,
// length rows*cols, in the field's units (°C or mm/h); null = masked.
type fieldGridJSON struct {
	Rows   int            `json:"rows"`
	Cols   int            `json:"cols"`
	MinLat float64        `json:"min_lat"`
	MaxLat float64        `json:"max_lat"`
	MinLon float64        `json:"min_lon"`
	MaxLon float64        `json:"max_lon"`
	Values gridValuesJSON `json:"values"`
}

// gridValuesJSON encodes a FieldGrid's cells as a JSON array of numbers rounded
// to 0.1 (plenty for an overlay, and roughly halves the payload) with null for
// masked (NaN) cells.
type gridValuesJSON []float32

func (v gridValuesJSON) MarshalJSON() ([]byte, error) {
	return marshalGridValues(v, 10)
}

// fineGridValuesJSON is gridValuesJSON rounded to 0.001, for fields whose
// small steps matter, like the air quality index.
type fineGridValuesJSON []float32

func (v fineGridValuesJSON) MarshalJSON() ([]byte, error) {
	return marshalGridValues(v, 1000)
}

func marshalGridValues(v []float32, scale float64) ([]byte, error) {
	buf := make([]byte, 0, 1+len(v)*6)
	buf = append(buf, '[')
	for i, cell := range v {
		if i > 0 {
			buf = append(buf, ',')
		}
		if cell != cell {
			buf = append(buf, "null"...)
			continue
		}
		buf = strconv.AppendFloat(buf, math.Round(float64(cell)*scale)/scale, 'f', -1, 64)
	}
	return append(buf, ']'), nil
}

func (h *Handler) getTemperatureSamples(w http.ResponseWriter, r *http.Request) {
	var (
		at         time.Time
		atProvided bool
	)
	if raw := r.URL.Query().Get("at"); raw != "" {
		parsed, err := time.Parse(time.RFC3339, raw)
		if err != nil {
			writeJSONError(w, "invalid at parameter (expected RFC3339)", http.StatusBadRequest)
			return
		}
		// Don't snap here: rounding 12:31 to 13:00 can flip a historical
		// request into the future-forecast path. The forecast store
		// truncates to hour internally; observation queries use a ±30min
		// window around the requested instant.
		at = parsed.UTC()
		atProvided = true

		// Cap future requests at the map forecast horizon (backed by the GRIB
		// field). Beyond it there's no data, so reject up-front.
		horizon := time.Duration(weather.MapForecastHorizon) * time.Hour
		if at.After(time.Now().Add(horizon)) {
			writeJSONError(w, "at exceeds forecast horizon", http.StatusBadRequest)
			return
		}
	}

	var (
		resp *weather.TemperatureSamplesResponse
		err  error
	)
	if atProvided {
		resp, err = h.service.GetTemperatureSamplesAt(r.Context(), at)
	} else {
		resp, err = h.service.GetTemperatureSamples(r.Context())
	}
	if err != nil {
		if isClientCanceled(r, err) {
			return
		}
		if errors.Is(err, weather.ErrForecastGridUnavailable) {
			w.Header().Set("Cache-Control", "public, max-age=30")
			writeJSONError(w, "forecast frame not available", http.StatusNotFound)
			return
		}
		slog.Error("get temperature samples failed", "err", err, "at", at)
		writeJSONError(w, "samples unavailable", upstreamStatus(err))
		return
	}

	payload := buildTemperatureSamplesJSON(resp)
	body, err := json.Marshal(payload)
	if err != nil {
		slog.Error("marshal temperature samples failed", "err", err)
		writeJSONError(w, "samples unavailable", http.StatusBadGateway)
		return
	}

	digest := sha256.Sum256(body)
	etag := fmt.Sprintf(`"%x"`, digest)
	w.Header().Set("ETag", etag)
	if atProvided {
		w.Header().Set("Cache-Control", "public, max-age=300, stale-while-revalidate=900")
	} else {
		w.Header().Set("Cache-Control", "public, max-age=60, stale-while-revalidate=300")
	}
	if match := r.Header.Get("If-None-Match"); match != "" && match == etag {
		w.WriteHeader(http.StatusNotModified)
		return
	}

	w.Header().Set("Content-Type", "application/json")
	w.Write(body)
}

func buildTemperatureSamplesJSON(resp *weather.TemperatureSamplesResponse) temperatureSamplesJSON {
	samples := make([]temperatureSampleJSON, len(resp.Samples))
	for i, sample := range resp.Samples {
		samples[i] = temperatureSampleJSON{
			Lat:        sample.Lat,
			Lon:        sample.Lon,
			Temp:       sample.Temperature,
			ObservedAt: sample.ObservedAt.UTC().Truncate(time.Second),
		}
	}
	return temperatureSamplesJSON{
		DataTime: resp.DataTime,
		MinTemp:  resp.MinTemp,
		MaxTemp:  resp.MaxTemp,
		Samples:  samples,
		Grid:     buildFieldGridJSON(resp.Grid),
	}
}

// buildFieldGridJSON converts a FieldGrid to its wire form.
func buildFieldGridJSON(grid *weather.FieldGrid) *fieldGridJSON {
	if grid == nil {
		return nil
	}
	return &fieldGridJSON{
		Rows:   grid.Rows,
		Cols:   grid.Cols,
		MinLat: grid.MinLat,
		MaxLat: grid.MaxLat,
		MinLon: grid.MinLon,
		MaxLon: grid.MaxLon,
		Values: gridValuesJSON(grid.Values),
	}
}
