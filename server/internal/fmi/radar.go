package fmi

import (
	"bytes"
	"context"
	"errors"
	"fmt"
	"io"
	"math"
	"net/http"
	"net/url"
	"strings"
	"time"
)

// ErrRadarFrameUnavailable marks a frame the source has not published (yet or
// anymore). Callers treat it as a soft miss rather than a fetch failure.
var ErrRadarFrameUnavailable = errors.New("radar frame unavailable")

const (
	maxRadarWMSBody = 32 << 20
	maxRadarS3Body  = 64 << 20
)

// RadarWMSClient downloads FMI's open rain-rate composite from the keyless
// GeoServer WMS at openwms.fmi.fi. The layer's built-in styles render display
// colors, so each request carries an SLD that puts every rain-rate interval on
// its own gray level; RateLUT maps those gray levels back to mm/h.
type RadarWMSClient struct {
	baseURL    string
	layer      string
	bbox       string
	width      int
	height     int
	sld        string
	httpClient *http.Client
}

// NewRadarWMSClient builds a client for the given layer and output grid. bbox
// is "minLon,minLat,maxLon,maxLat" in EPSG:4326 degrees.
func NewRadarWMSClient(baseURL, layer, bbox string, width, height int) *RadarWMSClient {
	return &RadarWMSClient{
		baseURL:    baseURL,
		layer:      layer,
		bbox:       bbox,
		width:      width,
		height:     height,
		sld:        rateSLD(layer),
		httpClient: &http.Client{Timeout: 60 * time.Second},
	}
}

func (c *RadarWMSClient) Name() string { return "wms" }

// PaletteLUTEncoding tells gribsvc how to decode a WMS frame: the gray level
// of each pixel's palette entry indexes LUT (mm/h, nil = no data).
type PaletteLUTEncoding struct {
	Kind string     `json:"kind"`
	LUT  []*float64 `json:"lut"`
}

func (c *RadarWMSClient) Encoding() any {
	return PaletteLUTEncoding{Kind: "palette_lut", LUT: RateLUT()}
}

// FetchFrame streams the composite valid at the given instant into w. at must
// land on the composite's 5-min publish cadence or the WMS rejects the time
// dimension. The SLD is too long for a URL, so the request is a form POST.
func (c *RadarWMSClient) FetchFrame(ctx context.Context, at time.Time, w io.Writer) error {
	parts := strings.Split(c.bbox, ",")
	if len(parts) != 4 {
		return fmt.Errorf("radar bbox %q: want minLon,minLat,maxLon,maxLat", c.bbox)
	}
	// WMS 1.3.0 with EPSG:4326 uses lat,lon axis order.
	bbox13 := fmt.Sprintf("%s,%s,%s,%s",
		strings.TrimSpace(parts[1]), strings.TrimSpace(parts[0]),
		strings.TrimSpace(parts[3]), strings.TrimSpace(parts[2]))

	form := url.Values{
		"service":  {"WMS"},
		"version":  {"1.3.0"},
		"request":  {"GetMap"},
		"layers":   {c.layer},
		"crs":      {"EPSG:4326"},
		"bbox":     {bbox13},
		"width":    {fmt.Sprintf("%d", c.width)},
		"height":   {fmt.Sprintf("%d", c.height)},
		"format":   {"image/geotiff"},
		"time":     {at.UTC().Format(time.RFC3339)},
		"sld_body": {c.sld},
	}

	req, err := http.NewRequestWithContext(ctx, http.MethodPost, c.baseURL, strings.NewReader(form.Encode()))
	if err != nil {
		return fmt.Errorf("build radar request: %w", err)
	}
	req.Header.Set("Content-Type", "application/x-www-form-urlencoded")

	resp, err := c.httpClient.Do(req)
	if err != nil {
		return fmt.Errorf("fetch radar frame: %w", err)
	}
	defer resp.Body.Close()

	if resp.StatusCode != http.StatusOK {
		body, _ := io.ReadAll(io.LimitReader(resp.Body, errorBodyLimit))
		if bytes.Contains(body, []byte("InvalidDimensionValue")) {
			return fmt.Errorf("%w: %s", ErrRadarFrameUnavailable, at.UTC().Format(time.RFC3339))
		}
		return &StatusError{Service: "radar WMS", Code: resp.StatusCode, Body: string(body)}
	}

	// GeoServer reports errors as 200 + XML ServiceException (e.g. a time
	// outside the layer's published dimension). Sniff before streaming.
	head := make([]byte, 512)
	n, _ := io.ReadFull(resp.Body, head)
	head = head[:n]
	if isWMSException(resp.Header.Get("Content-Type"), head) {
		if bytes.Contains(head, []byte("InvalidDimensionValue")) {
			return fmt.Errorf("%w: %s", ErrRadarFrameUnavailable, at.UTC().Format(time.RFC3339))
		}
		rest, _ := io.ReadAll(io.LimitReader(resp.Body, errorBodyLimit))
		return fmt.Errorf("radar WMS exception: %s", string(append(head, rest...)))
	}

	if _, err := w.Write(head); err != nil {
		return fmt.Errorf("write radar frame: %w", err)
	}
	return copyLimited(w, resp.Body, maxRadarWMSBody-int64(len(head)), "radar WMS")
}

func isWMSException(contentType string, head []byte) bool {
	if strings.Contains(contentType, "xml") {
		return true
	}
	return bytes.Contains(head, []byte("ServiceException"))
}

// Rate bins: gray 1 is dry, grays 2..253 split rateBinLow..rateBinHigh mm/h
// into log-spaced intervals (~4.4% wide), gray 254 is everything heavier.
// Gray 0 / transparent is outside radar coverage (the layer's -1).
const (
	rateBinLow  = 0.005
	rateBinHigh = 250.0
	rateBins    = 252
)

func rateEdge(k int) float64 {
	return rateBinLow * math.Pow(rateBinHigh/rateBinLow, float64(k)/rateBins)
}

// rateSLD builds the SLD for the rain-rate layer. In an "intervals" ColorMap
// entry i colors [quantity(i-1), quantity(i)) and values below the first
// quantity are not drawn. GeoServer adds a palette slot of its own for no
// data, so more than 255 entries turn the GeoTIFF into a 16-bit palette.
func rateSLD(layer string) string {
	var b strings.Builder
	b.WriteString(`<StyledLayerDescriptor version="1.0.0" xmlns="http://www.opengis.net/sld"><NamedLayer><Name>`)
	b.WriteString(layer)
	b.WriteString(`</Name><UserStyle><FeatureTypeStyle><Rule><RasterSymbolizer><ColorMap type="intervals">`)
	b.WriteString(`<ColorMapEntry color="#000000" quantity="-0.5" opacity="0"/>`)
	fmt.Fprintf(&b, `<ColorMapEntry color="#010101" quantity="%.6g"/>`, rateEdge(0))
	for gray := 2; gray <= 253; gray++ {
		fmt.Fprintf(&b, `<ColorMapEntry color="#%02X%02X%02X" quantity="%.6g"/>`, gray, gray, gray, rateEdge(gray-1))
	}
	b.WriteString(`<ColorMapEntry color="#FEFEFE" quantity="65534"/>`)
	b.WriteString(`</ColorMap></RasterSymbolizer></Rule></FeatureTypeStyle></UserStyle></NamedLayer></StyledLayerDescriptor>`)
	return b.String()
}

// RateLUT maps each gray level of rateSLD back to mm/h: the geometric center
// of its interval, the lower bound for the open top bin, nil where no data.
func RateLUT() []*float64 {
	lut := make([]*float64, 256)
	set := func(i int, v float64) { lut[i] = &v }
	set(1, 0)
	for gray := 2; gray <= 253; gray++ {
		set(gray, math.Sqrt(rateEdge(gray-2)*rateEdge(gray-1)))
	}
	set(254, rateBinHigh)
	return lut
}

// RadarS3Client downloads FMI's national reflectivity composite (5-min, 250 m
// EPSG:3067 GeoTIFF) from the public open-data S3 bucket.
type RadarS3Client struct {
	baseURL    string
	zrA, zrB   float64
	httpClient *http.Client
}

// NewRadarS3Client builds a client for the bucket at baseURL. zrA and zrB are
// the Z = a*R^b coefficients gribsvc uses to turn reflectivity into rain rate.
func NewRadarS3Client(baseURL string, zrA, zrB float64) *RadarS3Client {
	return &RadarS3Client{
		baseURL:    strings.TrimSuffix(baseURL, "/"),
		zrA:        zrA,
		zrB:        zrB,
		httpClient: &http.Client{Timeout: 60 * time.Second},
	}
}

func (c *RadarS3Client) Name() string { return "s3" }

// DBZEncoding tells gribsvc how to decode an S3 composite: uint8 dBZ =
// Offset + Gain*value on a TM35FIN grid, converted with Z = ZRA * R^ZRB.
type DBZEncoding struct {
	Kind     string  `json:"kind"`
	Gain     float64 `json:"gain"`
	Offset   float64 `json:"offset"`
	Nodata   int     `json:"nodata"`
	Undetect int     `json:"undetect"`
	ZRA      float64 `json:"zr_a"`
	ZRB      float64 `json:"zr_b"`
}

func (c *RadarS3Client) Encoding() any {
	return DBZEncoding{
		Kind:     "dbz_tm35fin",
		Gain:     0.5,
		Offset:   -32,
		Nodata:   255,
		Undetect: 0,
		ZRA:      c.zrA,
		ZRB:      c.zrB,
	}
}

// RadarS3Key is the object key of the composite valid at the given instant.
func RadarS3Key(at time.Time) string {
	at = at.UTC()
	return at.Format("2006/01/02") + "/finrad/" + at.Format("200601021504") + "_finland_cappi_600_dbzh_finrad_qc.tif"
}

// FetchFrame streams the composite valid at the given instant into w. A
// missing object (S3 answers 403 or 404) is ErrRadarFrameUnavailable.
func (c *RadarS3Client) FetchFrame(ctx context.Context, at time.Time, w io.Writer) error {
	req, err := http.NewRequestWithContext(ctx, http.MethodGet, c.baseURL+"/"+RadarS3Key(at), nil)
	if err != nil {
		return fmt.Errorf("build radar request: %w", err)
	}
	resp, err := c.httpClient.Do(req)
	if err != nil {
		return fmt.Errorf("fetch radar frame: %w", err)
	}
	defer resp.Body.Close()

	switch resp.StatusCode {
	case http.StatusOK:
	case http.StatusNotFound, http.StatusForbidden:
		return fmt.Errorf("%w: %s", ErrRadarFrameUnavailable, at.UTC().Format(time.RFC3339))
	default:
		body, _ := io.ReadAll(io.LimitReader(resp.Body, errorBodyLimit))
		return &StatusError{Service: "radar S3", Code: resp.StatusCode, Body: string(body)}
	}
	return copyLimited(w, resp.Body, maxRadarS3Body, "radar S3")
}

func copyLimited(w io.Writer, r io.Reader, limit int64, service string) error {
	n, err := io.Copy(w, io.LimitReader(r, limit+1))
	if err != nil {
		return fmt.Errorf("stream %s frame: %w", service, err)
	}
	if n > limit {
		return fmt.Errorf("%s response exceeds %d bytes", service, limit)
	}
	return nil
}
