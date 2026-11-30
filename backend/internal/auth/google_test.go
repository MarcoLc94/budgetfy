package auth

import (
	"context"
	"crypto/rand"
	"crypto/rsa"
	"encoding/base64"
	"encoding/json"
	"math/big"
	"net/http"
	"net/http/httptest"
	"testing"
	"time"

	"github.com/golang-jwt/jwt/v5"
)

func TestGoogleVerifier(t *testing.T) {
	key, err := rsa.GenerateKey(rand.Reader, 2048)
	if err != nil {
		t.Fatal(err)
	}
	other, _ := rsa.GenerateKey(rand.Reader, 2048)
	certs := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, _ *http.Request) {
		w.Header().Set("Cache-Control", "public, max-age=3600")
		json.NewEncoder(w).Encode(map[string]any{"keys": []map[string]string{{
			"kid": "k1", "kty": "RSA", "alg": "RS256",
			"n": base64.RawURLEncoding.EncodeToString(key.N.Bytes()),
			"e": base64.RawURLEncoding.EncodeToString(big.NewInt(int64(key.E)).Bytes()),
		}}})
	}))
	defer certs.Close()

	v := NewGoogleVerifier([]string{"web-client-id"})
	v.CertsURL = certs.URL

	sign := func(k *rsa.PrivateKey, kid string, edit func(jwt.MapClaims)) string {
		c := jwt.MapClaims{
			"iss": "https://accounts.google.com", "aud": "web-client-id",
			"sub": "123", "email": "ana@mail.com", "email_verified": true,
			"name": "Ana", "exp": time.Now().Add(time.Hour).Unix(),
		}
		if edit != nil {
			edit(c)
		}
		tok := jwt.NewWithClaims(jwt.SigningMethodRS256, c)
		tok.Header["kid"] = kid
		s, err := tok.SignedString(k)
		if err != nil {
			t.Fatal(err)
		}
		return s
	}

	id, err := v.Verify(context.Background(), sign(key, "k1", nil))
	if err != nil || id.Subject != "123" || id.Email != "ana@mail.com" || id.Name != "Ana" {
		t.Fatalf("token válido: %+v %v", id, err)
	}

	bad := map[string]string{
		"otra audiencia":     sign(key, "k1", func(c jwt.MapClaims) { c["aud"] = "otra-app" }),
		"otro emisor":        sign(key, "k1", func(c jwt.MapClaims) { c["iss"] = "https://evil.com" }),
		"vencido":            sign(key, "k1", func(c jwt.MapClaims) { c["exp"] = time.Now().Add(-time.Hour).Unix() }),
		"sin expiración":     sign(key, "k1", func(c jwt.MapClaims) { delete(c, "exp") }),
		"correo sin validar": sign(key, "k1", func(c jwt.MapClaims) { c["email_verified"] = false }),
		"firmado con otra":   sign(other, "k1", nil),
		"llave desconocida":  sign(key, "k2", nil),
		"basura":             "no.es.jwt",
	}
	for name, tok := range bad {
		if _, err := v.Verify(context.Background(), tok); err == nil {
			t.Errorf("%s: se aceptó un token inválido", name)
		}
	}

	// HS256 firmado con la llave pública como secreto (ataque clásico de
	// confusión de algoritmo) debe rechazarse.
	hs := jwt.NewWithClaims(jwt.SigningMethodHS256, jwt.MapClaims{
		"iss": "accounts.google.com", "aud": "web-client-id", "sub": "1",
		"email": "x@y.com", "email_verified": true, "exp": time.Now().Add(time.Hour).Unix(),
	})
	hs.Header["kid"] = "k1"
	hsTok, _ := hs.SignedString([]byte("secret"))
	if _, err := v.Verify(context.Background(), hsTok); err == nil {
		t.Error("se aceptó un token HS256")
	}
}

func TestTokens(t *testing.T) {
	now := time.Now()
	tk := Tokens{Secret: []byte("0123456789abcdef0123456789abcdef"), TTL: time.Minute}
	s, _, err := tk.Issue("user-1", now)
	if err != nil {
		t.Fatal(err)
	}
	if uid, err := tk.Parse(s); err != nil || uid != "user-1" {
		t.Fatalf("parse: %q %v", uid, err)
	}
	other := Tokens{Secret: []byte("ffffffffffffffffffffffffffffffff"), TTL: time.Minute}
	if _, err := other.Parse(s); err == nil {
		t.Error("se aceptó un token con otro secreto")
	}
	late := tk
	late.Now = func() time.Time { return now.Add(2 * time.Minute) }
	if _, err := late.Parse(s); err == nil {
		t.Error("se aceptó un token vencido")
	}
}
