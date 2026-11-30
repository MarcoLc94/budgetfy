// Package auth verifica los ID tokens de Google y emite los tokens propios.
package auth

import (
	"context"
	"crypto/rsa"
	"encoding/base64"
	"encoding/json"
	"errors"
	"fmt"
	"math/big"
	"net/http"
	"slices"
	"sync"
	"time"

	"github.com/golang-jwt/jwt/v5"
)

// GoogleIdentity son los datos del usuario que trae un ID token válido.
type GoogleIdentity struct {
	Subject string
	Email   string
	Name    string
}

// Verifier valida un ID token de Google. Es una interfaz para poder usar uno
// falso en las pruebas.
type Verifier interface {
	Verify(ctx context.Context, idToken string) (GoogleIdentity, error)
}

const googleCertsURL = "https://www.googleapis.com/oauth2/v3/certs"

var googleIssuers = []string{"accounts.google.com", "https://accounts.google.com"}

// GoogleVerifier verifica la firma (RS256) con las llaves públicas de Google,
// que se descargan y se guardan en caché según su Cache-Control.
type GoogleVerifier struct {
	ClientIDs []string
	HTTP      *http.Client
	// CertsURL: de dónde bajar las llaves (por defecto, las de Google).
	CertsURL string

	mu      sync.Mutex
	keys    map[string]*rsa.PublicKey
	expires time.Time
}

func NewGoogleVerifier(clientIDs []string) *GoogleVerifier {
	return &GoogleVerifier{
		ClientIDs: clientIDs,
		HTTP:      &http.Client{Timeout: 10 * time.Second},
		CertsURL:  googleCertsURL,
	}
}

type googleClaims struct {
	Email         string `json:"email"`
	EmailVerified bool   `json:"email_verified"`
	Name          string `json:"name"`
	jwt.RegisteredClaims
}

func (v *GoogleVerifier) Verify(ctx context.Context, idToken string) (GoogleIdentity, error) {
	var claims googleClaims
	_, err := jwt.ParseWithClaims(idToken, &claims, func(t *jwt.Token) (any, error) {
		kid, _ := t.Header["kid"].(string)
		return v.key(ctx, kid)
	},
		jwt.WithValidMethods([]string{"RS256"}),
		jwt.WithExpirationRequired(),
		jwt.WithLeeway(30*time.Second),
	)
	if err != nil {
		return GoogleIdentity{}, fmt.Errorf("id token inválido: %w", err)
	}
	if !slices.Contains(googleIssuers, claims.Issuer) {
		return GoogleIdentity{}, errors.New("emisor inválido")
	}
	if !slices.ContainsFunc(claims.Audience, func(a string) bool {
		return slices.Contains(v.ClientIDs, a)
	}) {
		return GoogleIdentity{}, errors.New("audiencia inválida")
	}
	if claims.Subject == "" || claims.Email == "" || !claims.EmailVerified {
		return GoogleIdentity{}, errors.New("correo no verificado")
	}
	return GoogleIdentity{Subject: claims.Subject, Email: claims.Email, Name: claims.Name}, nil
}

func (v *GoogleVerifier) key(ctx context.Context, kid string) (*rsa.PublicKey, error) {
	v.mu.Lock()
	defer v.mu.Unlock()
	if k, ok := v.keys[kid]; ok && time.Now().Before(v.expires) {
		return k, nil
	}
	// Llave desconocida o caché vencida: volver a descargar.
	if err := v.refresh(ctx); err != nil {
		return nil, err
	}
	if k, ok := v.keys[kid]; ok {
		return k, nil
	}
	return nil, errors.New("llave de Google desconocida")
}

func (v *GoogleVerifier) refresh(ctx context.Context) error {
	req, err := http.NewRequestWithContext(ctx, http.MethodGet, v.CertsURL, nil)
	if err != nil {
		return err
	}
	res, err := v.HTTP.Do(req)
	if err != nil {
		return err
	}
	defer res.Body.Close()
	if res.StatusCode != http.StatusOK {
		return fmt.Errorf("llaves de Google: HTTP %d", res.StatusCode)
	}
	var set struct {
		Keys []struct {
			Kid string `json:"kid"`
			Kty string `json:"kty"`
			N   string `json:"n"`
			E   string `json:"e"`
		} `json:"keys"`
	}
	if err := json.NewDecoder(res.Body).Decode(&set); err != nil {
		return err
	}
	keys := map[string]*rsa.PublicKey{}
	for _, k := range set.Keys {
		if k.Kty != "RSA" {
			continue
		}
		n, err1 := base64.RawURLEncoding.DecodeString(k.N)
		e, err2 := base64.RawURLEncoding.DecodeString(k.E)
		if err1 != nil || err2 != nil {
			continue
		}
		keys[k.Kid] = &rsa.PublicKey{
			N: new(big.Int).SetBytes(n),
			E: int(new(big.Int).SetBytes(e).Int64()),
		}
	}
	if len(keys) == 0 {
		return errors.New("Google no devolvió llaves")
	}
	v.keys = keys
	// Google publica max-age; si no viene, 1 hora.
	v.expires = time.Now().Add(maxAge(res.Header.Get("Cache-Control"), time.Hour))
	return nil
}

func maxAge(cacheControl string, def time.Duration) time.Duration {
	var secs int
	for i := 0; i+8 <= len(cacheControl); i++ {
		if cacheControl[i:i+8] == "max-age=" {
			if _, err := fmt.Sscanf(cacheControl[i+8:], "%d", &secs); err == nil && secs > 0 {
				return time.Duration(secs) * time.Second
			}
		}
	}
	return def
}
