package push

import (
	"strings"
	"testing"
	"unicode/utf8"

	"wby/internal/warnings"
	"wby/internal/weather"
)

func TestWarningTitle(t *testing.T) {
	alert := func(headline, event string, severity warnings.Severity) warnings.Alert {
		return warnings.Alert{Severity: severity, Texts: map[string]warnings.Text{
			warnings.English: {Event: event, Headline: headline},
		}}
	}
	for _, tc := range []struct {
		alert warnings.Alert
		want  string
	}{
		{alert("Yellow wind warning for sea area: Sea of Bothnia, Mon 17.00 - Tue 0.00", "Wind warning for sea areas", warnings.Yellow), "Yellow wind warning for sea area"},
		{alert("Orange traffic weather warning", "Traffic weather warning", warnings.Orange), "Orange traffic weather warning"},
		{alert("", "UV advisory", warnings.Red), "Red UV advisory"},
		{alert(": odd", "Wind warning", warnings.Yellow), "Yellow wind warning"},
	} {
		if got := warningTitle(tc.alert); got != tc.want {
			t.Errorf("warningTitle = %q, want %q", got, tc.want)
		}
	}
}

func TestWarningBody(t *testing.T) {
	a := warnings.Alert{Texts: map[string]warnings.Text{
		warnings.English: {Headline: "Yellow wind warning: Uusimaa", Description: strings.Repeat("wind ", 200)},
		warnings.Finnish: {Description: "Tuulta."},
	}}
	body := warningBody(a)
	if n := utf8.RuneCountInString(body); n != maxBodyRunes || !strings.HasSuffix(body, "wind…") {
		t.Errorf("long body: %d runes, ends %q", n, body[len(body)-12:])
	}
	a.Texts[warnings.English] = warnings.Text{Headline: "Yellow wind warning: Uusimaa"}
	if got := warningBody(a); got != "Yellow wind warning: Uusimaa" {
		t.Errorf("body without a description = %q", got)
	}
}

func TestPlaceList(t *testing.T) {
	for want, names := range map[string][]string{
		"":                               nil,
		"Helsinki":                       {"Helsinki"},
		"Helsinki and Espoo":             {"Helsinki", "Espoo"},
		"Helsinki and 2 other places":    {"Helsinki", "Espoo", "Vantaa"},
		"Kilpisjärvi and 3 other places": {"Kilpisjärvi", "Inari", "Utsjoki", "Ivalo"},
	} {
		if got := placeList(names); got != want {
			t.Errorf("placeList(%v) = %q, want %q", names, got, want)
		}
	}
}

func TestDegrees(t *testing.T) {
	for v, want := range map[float64]string{3.4: "3°", -3.4: "−3°", -0.4: "0°", 0: "0°", -7.5: "−8°", 12.5: "13°"} {
		if got := degrees(v); got != want {
			t.Errorf("degrees(%v) = %q, want %q", v, got, want)
		}
	}
}

func TestSummaryBody(t *testing.T) {
	str := func(s string) *string { return &s }
	num := func(v float64) *float64 { return &v }
	full := weather.DailyForecast{
		Symbol: str("57"), TempHigh: num(-2.6), TempLow: num(-8.2), WindSpeed: num(4.6), PoPMax: num(62),
	}
	if got, want := summaryBody(full), "Light snow. High −3°, low −8°. Wind 5 m/s. 62% chance of precipitation."; got != want {
		t.Errorf("summaryBody = %q, want %q", got, want)
	}
	dry := weather.DailyForecast{Symbol: str("101"), TempHigh: num(21), TempLow: num(12), PoPMax: num(4)}
	if got, want := summaryBody(dry), "Clear. High 21°, low 12°."; got != want {
		t.Errorf("summaryBody = %q, want %q", got, want)
	}
	if got := summaryBody(weather.DailyForecast{Symbol: str("999")}); got != "" {
		t.Errorf("empty forecast gave %q", got)
	}
}
