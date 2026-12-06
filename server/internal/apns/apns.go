// Package apns sends alert notifications through Apple's push service with
// token authentication.
package apns

import (
	"bytes"
	"context"
	"crypto/ecdsa"
	"crypto/rand"
	"crypto/sha256"
	"crypto/x509"
	"encoding/base64"
	"encoding/json"
	"encoding/pem"
	"errors"
	"fmt"
	"io"
	"net/http"
	"strconv"
	"strings"
	"sync"
	"time"
)

// Environment is the Apple push service a device token belongs to: builds
// run from Xcode get sandbox tokens, TestFlight and App Store builds
// production ones.
type Environment string

const (
	Production Environment = "production"
	Sandbox    Environment = "sandbox"
)

func ParseEnvironment(s string) (Environment, bool) {
	switch Environment(s) {
	case Production, Sandbox:
		return Environment(s), true
	}
	return "", false
}

const (
	productionURL = "https://api.push.apple.com"
	sandboxURL    = "https://api.sandbox.push.apple.com"

	// Apple accepts a provider token for an hour and rejects ones refreshed
	// more often than every 20 minutes.
	providerTokenLifetime = 50 * time.Minute

	maxResponseBytes = 4 << 10
)

// ErrBadToken means Apple no longer delivers to the device token: the app
// was removed, or the token belongs to another environment or app.
var ErrBadToken = errors.New("apns: device token not valid")

// Error is any other refusal by Apple.
type Error struct {
	Status int
	Reason string
}

func (e *Error) Error() string {
	return fmt.Sprintf("apns: status %d %s", e.Status, e.Reason)
}

// Notification is one alert.
type Notification struct {
	Title    string
	Subtitle string
	Body     string
	// Thread groups notifications in Notification Center.
	Thread string
	// CollapseID makes the notification replace an earlier one with the same
	// ID; 64 bytes at most.
	CollapseID string
	// Expires is when Apple stops trying to deliver to a device that is
	// offline; zero means a single attempt.
	Expires time.Time
	// Data is added to the payload beside aps.
	Data map[string]string
}

func (n Notification) payload() map[string]any {
	alert := map[string]string{"title": n.Title, "body": n.Body}
	if n.Subtitle != "" {
		alert["subtitle"] = n.Subtitle
	}
	aps := map[string]any{"alert": alert, "sound": "default"}
	if n.Thread != "" {
		aps["thread-id"] = n.Thread
	}
	out := map[string]any{"aps": aps}
	for k, v := range n.Data {
		out[k] = v
	}
	return out
}

type Client struct {
	http   *http.Client
	urls   map[Environment]string
	key    *ecdsa.PrivateKey
	keyID  string
	teamID string
	topic  string

	mu       sync.Mutex
	token    string
	issuedAt time.Time
}

// New returns a client that signs with key, the .p8 key keyID of teamID, and
// sends to the app with bundle identifier topic.
func New(key *ecdsa.PrivateKey, keyID, teamID, topic string) *Client {
	return &Client{
		http: &http.Client{
			Timeout:   15 * time.Second,
			Transport: &http.Transport{ForceAttemptHTTP2: true, IdleConnTimeout: 10 * time.Minute},
		},
		urls:   map[Environment]string{Production: productionURL, Sandbox: sandboxURL},
		key:    key,
		keyID:  keyID,
		teamID: teamID,
		topic:  topic,
	}
}

// ParseKey reads an APNs auth key: the contents of the .p8 file, or those
// contents in base64 for settings that cannot hold line breaks.
func ParseKey(raw string) (*ecdsa.PrivateKey, error) {
	raw = strings.TrimSpace(raw)
	if !strings.HasPrefix(raw, "-----BEGIN") {
		decoded, err := base64.StdEncoding.DecodeString(raw)
		if err != nil {
			return nil, errors.New("neither PEM nor base64")
		}
		raw = string(decoded)
	}
	block, _ := pem.Decode([]byte(raw))
	if block == nil {
		return nil, errors.New("no PEM block")
	}
	parsed, err := x509.ParsePKCS8PrivateKey(block.Bytes)
	if err != nil {
		return nil, errors.New("not a PKCS#8 private key")
	}
	key, ok := parsed.(*ecdsa.PrivateKey)
	if !ok || key.Curve.Params().BitSize != 256 {
		return nil, errors.New("not a P-256 key")
	}
	return key, nil
}

// Send delivers n to one device. ErrBadToken means the token should be
// forgotten.
func (c *Client) Send(ctx context.Context, env Environment, deviceToken string, n Notification) error {
	base, ok := c.urls[env]
	if !ok {
		return fmt.Errorf("apns: unknown environment %q", env)
	}
	body, err := json.Marshal(n.payload())
	if err != nil {
		return fmt.Errorf("apns: encode payload: %w", err)
	}
	bearer, err := c.providerToken(time.Now())
	if err != nil {
		return err
	}
	req, err := http.NewRequestWithContext(ctx, http.MethodPost, base+"/3/device/"+deviceToken, bytes.NewReader(body))
	if err != nil {
		return fmt.Errorf("apns: build request: %w", err)
	}
	req.Header.Set("Authorization", "bearer "+bearer)
	req.Header.Set("Content-Type", "application/json")
	req.Header.Set("apns-topic", c.topic)
	req.Header.Set("apns-push-type", "alert")
	req.Header.Set("apns-priority", "10")
	expiration := "0"
	if !n.Expires.IsZero() {
		expiration = strconv.FormatInt(n.Expires.Unix(), 10)
	}
	req.Header.Set("apns-expiration", expiration)
	if n.CollapseID != "" {
		req.Header.Set("apns-collapse-id", n.CollapseID)
	}

	resp, err := c.http.Do(req)
	if err != nil {
		return fmt.Errorf("apns: %w", err)
	}
	defer resp.Body.Close()
	if resp.StatusCode == http.StatusOK {
		io.Copy(io.Discard, io.LimitReader(resp.Body, maxResponseBytes))
		return nil
	}

	var refusal struct {
		Reason string `json:"reason"`
	}
	json.NewDecoder(io.LimitReader(resp.Body, maxResponseBytes)).Decode(&refusal)
	switch {
	case resp.StatusCode == http.StatusGone,
		refusal.Reason == "BadDeviceToken",
		refusal.Reason == "DeviceTokenNotForTopic":
		return fmt.Errorf("%w: %s", ErrBadToken, refusal.Reason)
	case refusal.Reason == "ExpiredProviderToken", refusal.Reason == "InvalidProviderToken":
		c.mu.Lock()
		c.token = ""
		c.mu.Unlock()
	}
	return &Error{Status: resp.StatusCode, Reason: refusal.Reason}
}

// providerToken returns the JWT that authenticates the server to Apple,
// signing a new one when the last is about to run out.
func (c *Client) providerToken(now time.Time) (string, error) {
	c.mu.Lock()
	defer c.mu.Unlock()
	if c.token != "" && now.Sub(c.issuedAt) < providerTokenLifetime {
		return c.token, nil
	}
	header, err := json.Marshal(map[string]string{"alg": "ES256", "kid": c.keyID})
	if err != nil {
		return "", fmt.Errorf("apns: encode token: %w", err)
	}
	claims, err := json.Marshal(map[string]any{"iss": c.teamID, "iat": now.Unix()})
	if err != nil {
		return "", fmt.Errorf("apns: encode token: %w", err)
	}
	enc := base64.RawURLEncoding
	signing := enc.EncodeToString(header) + "." + enc.EncodeToString(claims)
	digest := sha256.Sum256([]byte(signing))
	r, s, err := ecdsa.Sign(rand.Reader, c.key, digest[:])
	if err != nil {
		return "", fmt.Errorf("apns: sign token: %w", err)
	}
	sig := make([]byte, 64)
	r.FillBytes(sig[:32])
	s.FillBytes(sig[32:])
	c.token = signing + "." + enc.EncodeToString(sig)
	c.issuedAt = now
	return c.token, nil
}
