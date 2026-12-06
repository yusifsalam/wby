package push

import (
	"fmt"
	"math"
	"strconv"
	"strings"
	"unicode"
	"unicode/utf8"

	"wby/internal/aurora"
	"wby/internal/warnings"
	"wby/internal/weather"
)

const maxBodyRunes = 400

// warningTitle is FMI's own name for the warning with its color, such as
// "Yellow wind warning": the start of its headline, or the color and event
// where the headline has another shape.
func warningTitle(a warnings.Alert) string {
	text := a.Text(warnings.English)
	if title, _, ok := strings.Cut(text.Headline, ": "); ok && title != "" {
		return title
	}
	color := a.Severity.String()
	return strings.ToUpper(color[:1]) + color[1:] + " " + lowerFirst(text.Event)
}

func warningBody(a warnings.Alert) string {
	text := a.Text(warnings.English)
	body := text.Description
	if body == "" {
		body = text.Headline
	}
	return truncate(body, maxBodyRunes)
}

// lowerFirst lowercases the first letter of a phrase, leaving an
// abbreviation such as "UV" alone.
func lowerFirst(s string) string {
	first, size := utf8.DecodeRuneInString(s)
	if size == 0 {
		return s
	}
	if second, _ := utf8.DecodeRuneInString(s[size:]); unicode.IsUpper(second) {
		return s
	}
	return string(unicode.ToLower(first)) + s[size:]
}

func truncate(s string, limit int) string {
	if utf8.RuneCountInString(s) <= limit {
		return s
	}
	runes := []rune(s)
	return strings.TrimRightFunc(string(runes[:limit-1]), unicode.IsSpace) + "…"
}

// placeList names the places a notification is about: the first, and how
// many more.
func placeList(names []string) string {
	switch len(names) {
	case 0:
		return ""
	case 1:
		return names[0]
	case 2:
		return names[0] + " and " + names[1]
	}
	return fmt.Sprintf("%s and %d other places", names[0], len(names)-1)
}

func auroraTitle(chance aurora.Level) string {
	switch chance {
	case aurora.Low:
		return "Low chance of aurora"
	case aurora.Medium:
		return "Medium chance of aurora"
	case aurora.High:
		return "High chance of aurora"
	}
	return "Very high chance of aurora"
}

// degrees writes a temperature rounded to whole degrees with a true minus
// sign.
func degrees(v float64) string {
	r := int(math.Round(v))
	if r < 0 {
		return "−" + strconv.Itoa(-r) + "°"
	}
	return strconv.Itoa(r) + "°"
}

// summaryBody describes a day's forecast in a few short sentences; empty
// when the forecast holds nothing to say.
func summaryBody(day weather.DailyForecast) string {
	var parts []string
	if day.Symbol != nil {
		if text := symbolText(*day.Symbol); text != "" {
			parts = append(parts, text+".")
		}
	}
	switch {
	case day.TempHigh != nil && day.TempLow != nil:
		parts = append(parts, fmt.Sprintf("High %s, low %s.", degrees(*day.TempHigh), degrees(*day.TempLow)))
	case day.TempHigh != nil:
		parts = append(parts, fmt.Sprintf("High %s.", degrees(*day.TempHigh)))
	}
	if day.WindSpeed != nil {
		parts = append(parts, fmt.Sprintf("Wind %d m/s.", int(math.Round(*day.WindSpeed))))
	}
	if day.PoPMax != nil && *day.PoPMax >= 10 {
		parts = append(parts, fmt.Sprintf("%d%% chance of precipitation.", int(math.Round(*day.PoPMax))))
	}
	return strings.Join(parts, " ")
}

// symbolText describes an FMI SmartSymbol code in the app's words.
func symbolText(symbol string) string {
	code, err := strconv.Atoi(symbol)
	if err != nil {
		return ""
	}
	return symbolTexts[code%100]
}

var symbolTexts = map[int]string{
	1:  "Clear",
	2:  "Mostly clear",
	4:  "Partly cloudy",
	6:  "Mostly cloudy",
	7:  "Cloudy",
	9:  "Fog",
	11: "Drizzle",
	14: "Freezing drizzle",
	17: "Freezing rain",
	21: "Isolated showers",
	24: "Scattered showers",
	27: "Showers",
	31: "Isolated light showers",
	32: "Isolated showers",
	33: "Isolated heavy showers",
	34: "Scattered light showers",
	35: "Scattered showers",
	36: "Scattered heavy showers",
	37: "Light rain",
	38: "Rain",
	39: "Heavy rain",
	41: "Isolated light sleet showers",
	42: "Isolated sleet showers",
	43: "Isolated heavy sleet showers",
	44: "Scattered light sleet showers",
	45: "Scattered sleet showers",
	46: "Scattered heavy sleet showers",
	47: "Light sleet",
	48: "Sleet",
	49: "Heavy sleet",
	51: "Isolated light snow showers",
	52: "Isolated snow showers",
	53: "Isolated heavy snow showers",
	54: "Scattered light snow showers",
	55: "Scattered snow showers",
	56: "Scattered heavy snow showers",
	57: "Light snow",
	58: "Snow",
	59: "Heavy snow",
	61: "Isolated hail showers",
	64: "Scattered hail showers",
	67: "Hail showers",
	71: "Isolated thundershowers",
	74: "Scattered thundershowers",
	77: "Thundershowers",
}
