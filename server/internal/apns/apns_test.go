package apns

import (
	"context"
	"crypto/ecdsa"
	"crypto/elliptic"
	"crypto/rand"
	"crypto/sha256"
	"crypto/x509"
	"encoding/base64"
	"encoding/json"
	"encoding/pem"
	"errors"
	"io"
	"math/big"
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"
	"time"
)

func testKey(t *testing.T) (*ecdsa.PrivateKey, string) {
	t.Helper()
	key, err := ecdsa.GenerateKey(elliptic.P256(), rand.Reader)
	if err != nil {
		t.Fatal(err)
	}
	der, err := x509.MarshalPKCS8PrivateKey(key)
	if err != nil {
		t.Fatal(err)
	}
	return key, string(pem.EncodeToMemory(&pem.Block{Type: "PRIVATE KEY", Bytes: der}))
}

func TestParseKey(t *testing.T) {
	key, pemText := testKey(t)
	for name, raw := range map[string]string{
		"pem":    pemText,
		"base64": base64.StdEncoding.EncodeToString([]byte(pemText)) + "\n",
	} {
		got, err := ParseKey(raw)
		if err != nil {
			t.Fatalf("%s: %v", name, err)
		}
		if !got.Equal(key) {
			t.Errorf("%s: parsed another key", name)
		}
	}
	for name, raw := range map[string]string{
		"empty":   "",
		"garbage": "not a key",
		"not pem": base64.StdEncoding.EncodeToString([]byte("hello")),
	} {
		if _, err := ParseKey(raw); err == nil {
			t.Errorf("%s: no error", name)
		}
	}
}

type recorded struct {
	path   string
	header http.Header
	body   map[string]any
}

func testClient(t *testing.T, status int, reason string) (*Client, *ecdsa.PrivateKey, *[]recorded) {
	t.Helper()
	var got []recorded
	srv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		raw, _ := io.ReadAll(r.Body)
		rec := recorded{path: r.URL.Path, header: r.Header.Clone()}
		json.Unmarshal(raw, &rec.body)
		got = append(got, rec)
		w.WriteHeader(status)
		if reason != "" {
			json.NewEncoder(w).Encode(map[string]string{"reason": reason})
		}
	}))
	t.Cleanup(srv.Close)
	key, _ := testKey(t)
	c := New(key, "KEYID12345", "TEAMID6789", "fi.example.app")
	c.urls = map[Environment]string{Production: srv.URL, Sandbox: srv.URL}
	return c, key, &got
}

func TestSend(t *testing.T) {
	c, key, got := testClient(t, http.StatusOK, "")
	expires := time.Unix(1_800_000_000, 0)
	err := c.Send(context.Background(), Sandbox, "abc123", Notification{
		Title: "Yellow wind warning", Subtitle: "Helsinki", Body: "Strong wind.",
		Thread: "warning", CollapseID: "c1", Expires: expires,
		Data: map[string]string{"place": "gps"},
	})
	if err != nil {
		t.Fatal(err)
	}
	if len(*got) != 1 {
		t.Fatalf("requests = %d", len(*got))
	}
	req := (*got)[0]
	if req.path != "/3/device/abc123" {
		t.Errorf("path = %q", req.path)
	}
	for name, want := range map[string]string{
		"apns-topic": "fi.example.app", "apns-push-type": "alert", "apns-priority": "10",
		"apns-expiration": "1800000000", "apns-collapse-id": "c1",
	} {
		if got := req.header.Get(name); got != want {
			t.Errorf("%s = %q, want %q", name, got, want)
		}
	}
	aps, _ := req.body["aps"].(map[string]any)
	alert, _ := aps["alert"].(map[string]any)
	if alert["title"] != "Yellow wind warning" || alert["subtitle"] != "Helsinki" || alert["body"] != "Strong wind." ||
		aps["thread-id"] != "warning" || aps["sound"] != "default" || req.body["place"] != "gps" {
		t.Errorf("payload = %v", req.body)
	}

	token, ok := strings.CutPrefix(req.header.Get("Authorization"), "bearer ")
	parts := strings.Split(token, ".")
	if !ok || len(parts) != 3 {
		t.Fatalf("authorization = %q", req.header.Get("Authorization"))
	}
	var header, claims map[string]any
	for i, dst := range []*map[string]any{&header, &claims} {
		raw, err := base64.RawURLEncoding.DecodeString(parts[i])
		if err != nil {
			t.Fatal(err)
		}
		json.Unmarshal(raw, dst)
	}
	if header["alg"] != "ES256" || header["kid"] != "KEYID12345" || claims["iss"] != "TEAMID6789" {
		t.Errorf("token header %v claims %v", header, claims)
	}
	if iat, _ := claims["iat"].(float64); time.Since(time.Unix(int64(iat), 0)) > time.Minute {
		t.Errorf("iat = %v", claims["iat"])
	}
	sig, err := base64.RawURLEncoding.DecodeString(parts[2])
	if err != nil || len(sig) != 64 {
		t.Fatalf("signature: %v, %d bytes", err, len(sig))
	}
	digest := sha256.Sum256([]byte(parts[0] + "." + parts[1]))
	if !ecdsa.Verify(&key.PublicKey, digest[:], new(big.Int).SetBytes(sig[:32]), new(big.Int).SetBytes(sig[32:])) {
		t.Error("the token signature does not verify")
	}

	if err := c.Send(context.Background(), Production, "abc123", Notification{Title: "t", Body: "b"}); err != nil {
		t.Fatal(err)
	}
	second := (*got)[1]
	if second.header.Get("Authorization") != req.header.Get("Authorization") {
		t.Error("the provider token was signed again within its lifetime")
	}
	if second.header.Get("apns-expiration") != "0" || second.header.Get("apns-collapse-id") != "" {
		t.Errorf("defaults: expiration %q collapse %q", second.header.Get("apns-expiration"), second.header.Get("apns-collapse-id"))
	}
}

func TestSendRefusals(t *testing.T) {
	for _, tc := range []struct {
		status   int
		reason   string
		badToken bool
	}{
		{http.StatusGone, "Unregistered", true},
		{http.StatusBadRequest, "BadDeviceToken", true},
		{http.StatusBadRequest, "DeviceTokenNotForTopic", true},
		{http.StatusBadRequest, "PayloadEmpty", false},
		{http.StatusTooManyRequests, "TooManyRequests", false},
		{http.StatusServiceUnavailable, "", false},
	} {
		c, _, _ := testClient(t, tc.status, tc.reason)
		err := c.Send(context.Background(), Production, "abc", Notification{Title: "t", Body: "b"})
		if err == nil {
			t.Fatalf("%d %s: no error", tc.status, tc.reason)
		}
		if errors.Is(err, ErrBadToken) != tc.badToken {
			t.Errorf("%d %s: bad token = %v, want %v", tc.status, tc.reason, !tc.badToken, tc.badToken)
		}
		var refusal *Error
		if !tc.badToken && (!errors.As(err, &refusal) || refusal.Status != tc.status || refusal.Reason != tc.reason) {
			t.Errorf("%d %s: err = %v", tc.status, tc.reason, err)
		}
	}
}

func TestSendSignsAgainAfterExpiredToken(t *testing.T) {
	c, _, got := testClient(t, http.StatusForbidden, "ExpiredProviderToken")
	ctx := context.Background()
	c.Send(ctx, Production, "abc", Notification{Title: "t", Body: "b"})
	c.mu.Lock()
	cleared := c.token == ""
	c.mu.Unlock()
	if !cleared {
		t.Error("an expired provider token was kept")
	}
	if len(*got) != 1 {
		t.Errorf("requests = %d", len(*got))
	}
}

func TestSendUnknownEnvironment(t *testing.T) {
	c, _, got := testClient(t, http.StatusOK, "")
	if err := c.Send(context.Background(), Environment("staging"), "abc", Notification{}); err == nil {
		t.Error("no error")
	}
	if len(*got) != 0 {
		t.Error("a request went out")
	}
}
