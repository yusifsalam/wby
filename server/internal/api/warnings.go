package api

import (
	"encoding/json"
	"errors"
	"log/slog"
	"net/http"
	"strings"
	"time"
	"unicode"

	"wby/internal/warnings"
	"wby/internal/weather"
)

type warningJSON struct {
	ID                  string            `json:"id"`
	Event               string            `json:"event"`
	Severity            warnings.Severity `json:"severity"`
	Marine              bool              `json:"marine"`
	Title               string            `json:"title"`
	Headline            string            `json:"headline"`
	Description         string            `json:"description"`
	Impacts             *string           `json:"impacts"`
	Onset               time.Time         `json:"onset"`
	Expires             time.Time         `json:"expires"`
	IssuedAt            time.Time         `json:"issued_at"`
	Probability         *float64          `json:"probability"`
	Causes              []string          `json:"causes"`
	WindSpeed           *float64          `json:"wind_speed"`
	WindDirection       *float64          `json:"wind_direction"`
	Precipitation       *float64          `json:"precipitation"`
	PrecipitationPeriod *string           `json:"precipitation_period"`
	Temperature         *float64          `json:"temperature"`
	WaveHeight          *float64          `json:"wave_height"`
	UVIndex             *float64          `json:"uv_index"`
}

type placeWarningJSON struct {
	warningJSON
	Area string `json:"area"`
}

type warningsJSON struct {
	UpdatedAt *time.Time         `json:"updated_at"`
	Timezone  string             `json:"timezone"`
	Warnings  []placeWarningJSON `json:"warnings"`
}

type warningAreaJSON struct {
	Name     string      `json:"name"`
	Polygons [][]float64 `json:"polygons"`
}

type mapWarningJSON struct {
	warningJSON
	Area  string            `json:"area"`
	Areas []warningAreaJSON `json:"areas"`
}

type warningsMapJSON struct {
	UpdatedAt *time.Time       `json:"updated_at"`
	Timezone  string           `json:"timezone"`
	Warnings  []mapWarningJSON `json:"warnings"`
}

func buildWarningJSON(a warnings.Alert, lang string) warningJSON {
	text := a.Text(lang)
	p := a.Parameters
	out := warningJSON{
		ID:            a.RootID,
		Event:         snakeCase(a.Event),
		Severity:      a.Severity,
		Marine:        a.Marine(),
		Title:         text.Event,
		Headline:      text.Headline,
		Description:   text.Description,
		Onset:         a.Onset.UTC(),
		Expires:       a.Expires.UTC(),
		IssuedAt:      a.Sent.UTC(),
		Probability:   p.Probability,
		Causes:        make([]string, 0, len(p.Causes)),
		WindSpeed:     p.WindSpeed,
		WindDirection: p.WindDirection,
		Precipitation: p.Precipitation,
		Temperature:   p.Temperature,
		WaveHeight:    p.WaveHeight,
		UVIndex:       p.UVIndex,
	}
	if text.Impacts != "" {
		out.Impacts = &text.Impacts
	}
	if p.PrecipitationPeriod != "" {
		out.PrecipitationPeriod = &p.PrecipitationPeriod
	}
	for _, c := range p.Causes {
		out.Causes = append(out.Causes, snakeCase(c))
	}
	return out
}

// snakeCase turns FMI's camelCase codes, such as "trafficWeather", into the
// API's snake_case.
func snakeCase(code string) string {
	var b strings.Builder
	for i, r := range code {
		if unicode.IsUpper(r) {
			if i > 0 {
				b.WriteByte('_')
			}
			r = unicode.ToLower(r)
		}
		b.WriteRune(r)
	}
	return b.String()
}

// parseWarningLanguage reads the optional lang query parameter, English by
// default. For any other value it writes a 400 response and returns ok false.
func parseWarningLanguage(w http.ResponseWriter, r *http.Request) (string, bool) {
	switch lang := r.URL.Query().Get("lang"); lang {
	case "":
		return warnings.English, true
	case warnings.English, warnings.Finnish, warnings.Swedish:
		return lang, true
	}
	writeJSONError(w, "invalid lang parameter", http.StatusBadRequest)
	return "", false
}

// getWarnings serves FMI's warnings in force or coming for one place: those
// whose area contains it and marine ones for sea areas close by, land
// warnings first and the most severe of each first.
func (h *Handler) getWarnings(w http.ResponseWriter, r *http.Request) {
	lat, lon, ok := parseLatLon(w, r)
	if !ok {
		return
	}
	lang, ok := parseWarningLanguage(w, r)
	if !ok {
		return
	}

	result, err := h.service.GetWarnings(r.Context(), lat, lon)
	if err != nil {
		switch {
		case errors.Is(err, weather.ErrOutOfCoverage):
			writeJSONError(w, "no weather coverage for this location", http.StatusNotFound)
		case errors.Is(err, weather.ErrWarningsDisabled):
			writeJSONError(w, "warnings not available", http.StatusNotFound)
		case isClientCanceled(r, err):
		default:
			slog.Error("get warnings failed", "err", err, "lat", lat, "lon", lon)
			writeJSONError(w, "internal server error", serverErrorStatus(err))
		}
		return
	}

	resp := warningsJSON{
		UpdatedAt: timeOrNil(result.UpdatedAt),
		Timezone:  result.Timezone,
		Warnings:  make([]placeWarningJSON, 0, len(result.Warnings)),
	}
	for _, pw := range result.Warnings {
		resp.Warnings = append(resp.Warnings, placeWarningJSON{
			warningJSON: buildWarningJSON(pw.Alert, lang),
			Area:        pw.AreaName(lang),
		})
	}

	w.Header().Set("Content-Type", "application/json")
	w.Header().Set("Cache-Control", "public, max-age=120")
	json.NewEncoder(w).Encode(resp)
}

// getWarningsMap serves every warning in force or coming with the polygons
// of its areas, each a ring of lat, lon pairs laid out flat. area names all
// of a warning's areas.
func (h *Handler) getWarningsMap(w http.ResponseWriter, r *http.Request) {
	lang, ok := parseWarningLanguage(w, r)
	if !ok {
		return
	}

	result, err := h.service.GetWarningsMap(r.Context())
	if err != nil {
		switch {
		case errors.Is(err, weather.ErrWarningsDisabled):
			writeJSONError(w, "warnings not available", http.StatusNotFound)
		case isClientCanceled(r, err):
		default:
			slog.Error("get warnings map failed", "err", err)
			writeJSONError(w, "internal server error", serverErrorStatus(err))
		}
		return
	}

	resp := warningsMapJSON{
		UpdatedAt: timeOrNil(result.UpdatedAt),
		Timezone:  result.Timezone,
		Warnings:  make([]mapWarningJSON, 0, len(result.Warnings)),
	}
	for _, a := range result.Warnings {
		out := mapWarningJSON{
			warningJSON: buildWarningJSON(a, lang),
			Areas:       make([]warningAreaJSON, 0, len(a.Areas)),
		}
		names := make([]string, 0, len(a.Areas))
		for _, area := range a.Areas {
			name := area.Name(lang)
			names = append(names, name)
			out.Areas = append(out.Areas, warningAreaJSON{Name: name, Polygons: area.Polygons})
		}
		out.Area = strings.Join(names, ", ")
		resp.Warnings = append(resp.Warnings, out)
	}

	w.Header().Set("Content-Type", "application/json")
	w.Header().Set("Cache-Control", "public, max-age=120")
	json.NewEncoder(w).Encode(resp)
}
