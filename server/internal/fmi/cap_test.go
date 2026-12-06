package fmi

import (
	"context"
	"errors"
	"net/http"
	"net/http/httptest"
	"os"
	"strings"
	"testing"
	"time"

	"wby/internal/warnings"
)

func readCAPFixture(t *testing.T, name string) *CAPFeed {
	t.Helper()
	data, err := os.ReadFile("testdata/" + name)
	if err != nil {
		t.Fatal(err)
	}
	feed, err := ParseCAPFeed(data)
	if err != nil {
		t.Fatal(err)
	}
	return feed
}

func TestParseCAPFeed(t *testing.T) {
	feed := readCAPFixture(t, "cap_feed.xml")
	if want := time.Date(2026, 6, 9, 2, 5, 17, 0, time.UTC); !feed.Updated.Equal(want) {
		t.Errorf("updated = %v, want %v", feed.Updated, want)
	}
	if len(feed.Alerts) != 2 || feed.Skipped != 0 {
		t.Fatalf("alerts = %d, skipped = %d", len(feed.Alerts), feed.Skipped)
	}

	fire := feed.Alerts[0]
	if fire.Event != "forestFireWeather" || fire.Severity != warnings.Yellow || fire.Marine() {
		t.Errorf("fire = %s %v marine %v", fire.Event, fire.Severity, fire.Marine())
	}
	helsinki := time.FixedZone("EEST", 3*3600)
	if !fire.Onset.Equal(time.Date(2026, 6, 9, 5, 5, 17, 0, helsinki)) || !fire.Expires.Equal(time.Date(2026, 6, 10, 0, 0, 0, 0, helsinki)) {
		t.Errorf("fire validity = %v to %v", fire.Onset, fire.Expires)
	}
	if !fire.Sent.Equal(feed.Updated) || len(fire.References) != 1 || !strings.HasPrefix(fire.References[0], "urn:oid:") {
		t.Errorf("fire sent %v, references %v", fire.Sent, fire.References)
	}
	if got := fire.Text(warnings.English); got.Event != "Wildfire warning" || got.Description != "A wildfire warning is in force." ||
		!strings.HasPrefix(got.Headline, "Yellow wildfire warning: Satakunta") {
		t.Errorf("fire english = %+v", got)
	}
	if got := fire.Text(warnings.Finnish).Event; got != "Maastopalovaroitus" {
		t.Errorf("fire finnish event = %q", got)
	}
	if len(fire.Areas) != 1 {
		t.Fatalf("fire areas = %d", len(fire.Areas))
	}
	area := fire.Areas[0]
	if area.Name(warnings.English) != "Satakunta" || area.GeocodeKind != "ISO 3166-2" || area.Geocode != "FI-17" {
		t.Errorf("fire area = %v %s %s", area.Names, area.GeocodeKind, area.Geocode)
	}
	ring := area.Polygons[0]
	if len(area.Polygons) != 1 || len(ring) != 2*317 || ring[0] != ring[len(ring)-2] || ring[1] != ring[len(ring)-1] {
		t.Errorf("fire polygons = %d, ring of %d values", len(area.Polygons), len(ring))
	}
	if ring[0] < 60 || ring[0] > 63 || ring[1] < 20 || ring[1] > 24 {
		t.Errorf("ring starts at %v, %v: want lat, lon in Satakunta", ring[0], ring[1])
	}

	wind := feed.Alerts[1]
	if wind.Event != "seaWind" || !wind.Marine() || wind.Areas[0].GeocodeKind != "METAREA" {
		t.Errorf("wind = %s marine %v geocode %s", wind.Event, wind.Marine(), wind.Areas[0].GeocodeKind)
	}
	if wind.Parameters.WindSpeed == nil || wind.Parameters.WindDirection == nil {
		t.Errorf("wind parameters = %+v", wind.Parameters)
	}
}

func TestParseCAPFeedMixed(t *testing.T) {
	feed := readCAPFixture(t, "cap_feed_mixed.xml")
	if len(feed.Alerts) != 3 {
		t.Fatalf("alerts = %d", len(feed.Alerts))
	}
	sea, traffic, waves := feed.Alerts[0], feed.Alerts[1], feed.Alerts[2]

	if len(sea.Areas) != 2 || len(sea.Areas[0].Polygons) != 2 || len(sea.Areas[1].Polygons) != 1 {
		t.Fatalf("sea areas = %+v", sea.Areas)
	}
	if sea.Areas[0].Name(warnings.Swedish) != "Södra Bottenhavet" || sea.Areas[0].Name(warnings.English) != "Southern Sea of Bothnia" ||
		sea.Areas[0].Geocode != "B3S" {
		t.Errorf("sea area = %v %s", sea.Areas[0].Names, sea.Areas[0].Geocode)
	}
	if p := sea.Parameters.Probability; p == nil || *p != 60 {
		t.Errorf("sea probability = %v", p)
	}
	if len(sea.References) != 15 {
		t.Errorf("sea references = %d", len(sea.References))
	}

	if traffic.Event != "trafficWeather" || traffic.Marine() || len(traffic.Parameters.Causes) != 1 || traffic.Parameters.Causes[0] != "snow" {
		t.Errorf("traffic = %s causes %v", traffic.Event, traffic.Parameters.Causes)
	}
	if len(traffic.Areas) != 2 || traffic.Areas[0].GeocodeKind != "FI-kuntanumero" || traffic.Areas[0].Geocode != "890" ||
		traffic.Areas[1].Name(warnings.Swedish) != "Kajanaland" {
		t.Errorf("traffic areas = %+v", traffic.Areas)
	}
	if got := traffic.Text(warnings.English).Impacts; got == "" {
		t.Error("traffic has no typical impacts")
	}

	if waves.Event != "seaWaveHeight" || waves.Severity != warnings.Orange {
		t.Errorf("waves = %s %v", waves.Event, waves.Severity)
	}
	if h := waves.Parameters.WaveHeight; h == nil || *h != 4 {
		t.Errorf("wave height = %v", h)
	}
}

const capEntryTemplate = `<entry><content type="text/xml"><alert xmlns="urn:oasis:names:tc:emergency:cap:1.2">
<identifier>ID</identifier><sent>2026-12-06T11:32:30+02:00</sent><status>STATUS</status><msgType>MSGTYPE</msgType>
<info><language>en-GB</language><event>Wind warning</event>
<eventCode><valueName>profile:cap:https://alerts.fmi.fi/cap/profile/v1.1.0</valueName><value>wind</value></eventCode>
<onset>ONSET</onset><expires>2026-12-07T00:00:00+02:00</expires>
<headline>h</headline><description>d</description>
<parameter><valueName>color</valueName><value>COLOR</value></parameter>
<area><areaDesc>Somewhere</areaDesc><polygon>POLYGON</polygon></area></info></alert></content></entry>`

func capEntry(id string, replace ...string) string {
	defaults := []string{
		"ID", id, "STATUS", "Actual", "MSGTYPE", "Alert", "COLOR", "yellow",
		"ONSET", "2026-12-06T12:00:00+02:00", "POLYGON", "60,24 60,25 61,25 60,24",
	}
	return strings.NewReplacer(append(replace, defaults...)...).Replace(capEntryTemplate)
}

func TestParseCAPFeedLeavesOutNonWarnings(t *testing.T) {
	doc := `<feed xmlns="http://www.w3.org/2005/Atom"><updated>2026-12-06T09:32:30Z</updated>` +
		capEntry("kept") +
		capEntry("test", "STATUS", "Test") +
		capEntry("cancel", "MSGTYPE", "Cancel") +
		capEntry("green", "COLOR", "green") +
		capEntry("bad-time", "ONSET", "tomorrow") +
		capEntry("bad-area", "POLYGON", "60,24 60,25") +
		capEntry("open-ring", "POLYGON", "60,24 60,25 61,25") +
		`<entry><content/></entry></feed>`
	feed, err := ParseCAPFeed([]byte(doc))
	if err != nil {
		t.Fatal(err)
	}
	if len(feed.Alerts) != 2 || feed.Alerts[0].ID != "kept" || feed.Alerts[1].ID != "open-ring" {
		t.Fatalf("alerts = %+v", feed.Alerts)
	}
	if feed.Skipped != 3 {
		t.Errorf("skipped = %d, want 3", feed.Skipped)
	}
	if ring := feed.Alerts[1].Areas[0].Polygons[0]; len(ring) != 8 || ring[6] != 60 || ring[7] != 24 {
		t.Errorf("open ring was not closed: %v", ring)
	}
}

func TestParseCAPFeedRejectsOtherDocuments(t *testing.T) {
	for _, doc := range []string{"", "<html><body>503</body></html>", `<feed xmlns="http://www.w3.org/2005/Atom"></feed>`} {
		if _, err := ParseCAPFeed([]byte(doc)); err == nil {
			t.Errorf("%q parsed without error", doc)
		}
	}
}

func TestCAPClientFetchWarnings(t *testing.T) {
	data, err := os.ReadFile("testdata/cap_feed.xml")
	if err != nil {
		t.Fatal(err)
	}
	status := http.StatusOK
	srv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		if status != http.StatusOK {
			http.Error(w, "down", status)
			return
		}
		if r.Header.Get("If-None-Match") == `"v1"` {
			w.WriteHeader(http.StatusNotModified)
			return
		}
		w.Header().Set("ETag", `"v1"`)
		w.Write(data)
	}))
	defer srv.Close()
	c := NewCAPClient(srv.URL)

	feed, etag, err := c.FetchWarnings(context.Background(), "")
	if err != nil || feed == nil || len(feed.Alerts) != 2 || etag != `"v1"` {
		t.Fatalf("first fetch = %v, %q, %v", feed, etag, err)
	}
	feed, etag, err = c.FetchWarnings(context.Background(), etag)
	if err != nil || feed != nil || etag != `"v1"` {
		t.Fatalf("unchanged fetch = %v, %q, %v", feed, etag, err)
	}

	status = http.StatusServiceUnavailable
	_, _, err = c.FetchWarnings(context.Background(), etag)
	var statusErr *StatusError
	if !errors.As(err, &statusErr) || statusErr.Code != http.StatusServiceUnavailable || !IsRetryable(err) {
		t.Fatalf("err = %v", err)
	}
}
