package fmi

import (
	"bytes"
	"context"
	"errors"
	"net/http"
	"net/http/httptest"
	"regexp"
	"strconv"
	"strings"
	"testing"
	"time"
)

var sldEntry = regexp.MustCompile(`<ColorMapEntry color="#([0-9A-F]{2})[0-9A-F]{4}" quantity="([^"]+)"( opacity="0")?/>`)

func TestRateSLDBinsMatchLUT(t *testing.T) {
	sld := rateSLD("Radar:radar_finland_cappi_rate")
	if !strings.Contains(sld, "<Name>Radar:radar_finland_cappi_rate</Name>") || !strings.Contains(sld, `type="intervals"`) {
		t.Fatalf("sld lacks layer name or intervals map")
	}
	entries := sldEntry.FindAllStringSubmatch(sld, -1)
	if len(entries) != 255 {
		t.Fatalf("entries = %d, want 255 (more turn the GeoTIFF into a 16-bit palette)", len(entries))
	}
	if entries[0][3] == "" || entries[0][2] != "-0.5" {
		t.Fatalf("first entry %q should be the transparent -0.5 floor", entries[0][0])
	}

	lut := RateLUT()
	if len(lut) != 256 || lut[0] != nil || lut[255] != nil || lut[1] == nil || *lut[1] != 0 {
		t.Fatalf("lut ends/dry slot wrong")
	}
	for i := 1; i < len(entries); i++ {
		gray, _ := strconv.ParseUint(entries[i][1], 16, 8)
		lower, _ := strconv.ParseFloat(entries[i-1][2], 64)
		upper, _ := strconv.ParseFloat(entries[i][2], 64)
		if int(gray) != i {
			t.Fatalf("entry %d has gray %d", i, gray)
		}
		v := lut[gray]
		if v == nil || *v < lower || *v >= upper {
			t.Fatalf("gray %d decodes to %v, outside its interval [%v, %v)", gray, v, lower, upper)
		}
	}
}

func TestRadarWMSFetchFramePostsSLD(t *testing.T) {
	at := time.Date(2026, 12, 1, 13, 40, 0, 0, time.UTC)
	srv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		if r.Method != http.MethodPost {
			t.Errorf("method = %s", r.Method)
		}
		if err := r.ParseForm(); err != nil {
			t.Fatal(err)
		}
		want := map[string]string{
			"request": "GetMap",
			"layers":  "Radar:radar_finland_cappi_rate",
			"crs":     "EPSG:4326",
			"bbox":    "59,19,71.5,32",
			"width":   "512",
			"height":  "1024",
			"format":  "image/geotiff",
			"time":    "2026-12-01T13:40:00Z",
		}
		for k, v := range want {
			if got := r.PostForm.Get(k); got != v {
				t.Errorf("%s = %q, want %q", k, got, v)
			}
		}
		if !strings.Contains(r.PostForm.Get("sld_body"), "radar_finland_cappi_rate") {
			t.Error("sld_body missing or for another layer")
		}
		w.Header().Set("Content-Type", "image/geotiff")
		w.Write([]byte("II*\x00tiff"))
	}))
	defer srv.Close()

	c := NewRadarWMSClient(srv.URL, "Radar:radar_finland_cappi_rate", "19,59,32,71.5", 512, 1024)
	var buf bytes.Buffer
	if err := c.FetchFrame(context.Background(), at, &buf); err != nil {
		t.Fatal(err)
	}
	if buf.String() != "II*\x00tiff" {
		t.Fatalf("body = %q", buf.String())
	}
}

func TestRadarWMSFetchFrameMissingTimeIsUnavailable(t *testing.T) {
	srv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		w.Header().Set("Content-Type", "text/xml;charset=UTF-8")
		w.Write([]byte(`<ServiceExceptionReport><ServiceException code="InvalidDimensionValue" locator="time"/></ServiceExceptionReport>`))
	}))
	defer srv.Close()

	c := NewRadarWMSClient(srv.URL, "Radar:radar_finland_cappi_rate", "19,59,32,71.5", 4, 4)
	err := c.FetchFrame(context.Background(), time.Now(), &bytes.Buffer{})
	if !errors.Is(err, ErrRadarFrameUnavailable) {
		t.Fatalf("err = %v, want ErrRadarFrameUnavailable", err)
	}
}

func TestRadarS3Key(t *testing.T) {
	at := time.Date(2026, 12, 1, 15, 40, 0, 0, time.FixedZone("EET", 2*3600))
	want := "2026/12/01/finrad/202612011340_finland_cappi_600_dbzh_finrad_qc.tif"
	if got := RadarS3Key(at); got != want {
		t.Fatalf("key = %q, want %q", got, want)
	}
}

func TestRadarS3FetchFrame(t *testing.T) {
	at := time.Date(2026, 12, 1, 13, 40, 0, 0, time.UTC)
	srv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		switch r.URL.Path {
		case "/" + RadarS3Key(at):
			w.Write([]byte("tiff"))
		case "/" + RadarS3Key(at.Add(5*time.Minute)):
			http.Error(w, "<Error><Code>NoSuchKey</Code></Error>", http.StatusNotFound)
		default:
			http.Error(w, "boom", http.StatusInternalServerError)
		}
	}))
	defer srv.Close()

	c := NewRadarS3Client(srv.URL+"/", 200, 1.6)
	var buf bytes.Buffer
	if err := c.FetchFrame(context.Background(), at, &buf); err != nil || buf.String() != "tiff" {
		t.Fatalf("FetchFrame = %q, %v", buf.String(), err)
	}
	if err := c.FetchFrame(context.Background(), at.Add(5*time.Minute), &bytes.Buffer{}); !errors.Is(err, ErrRadarFrameUnavailable) {
		t.Fatalf("missing object err = %v, want ErrRadarFrameUnavailable", err)
	}
	var status *StatusError
	if err := c.FetchFrame(context.Background(), at.Add(10*time.Minute), &bytes.Buffer{}); !errors.As(err, &status) || status.Code != 500 {
		t.Fatalf("server error = %v, want a 500 StatusError", err)
	}

	enc, ok := c.Encoding().(DBZEncoding)
	if !ok || enc.Kind != "dbz_tm35fin" || enc.ZRA != 200 || enc.ZRB != 1.6 || enc.Nodata != 255 {
		t.Fatalf("encoding = %#v", c.Encoding())
	}
}
