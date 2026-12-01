// Package config lee la configuración desde variables de entorno.
package config

import (
	"errors"
	"os"
	"strings"
	"time"
)

type Config struct {
	// Dirección donde escucha la API (p. ej. ":8080").
	Addr string
	// Cadena de conexión de Postgres.
	DatabaseURL string
	// Secreto para firmar los access tokens (mínimo 32 caracteres).
	JWTSecret []byte
	// Client IDs de Google aceptados como audiencia del ID token (el
	// "Web client ID" que la app usa como serverClientId).
	GoogleClientIDs []string
	AccessTTL       time.Duration
	RefreshTTL      time.Duration
}

func Load() (Config, error) {
	c := Config{
		// ADDR explícito, o el PORT que asignan plataformas como Railway.
		Addr:        env("ADDR", ":"+env("PORT", "8080")),
		DatabaseURL: os.Getenv("DATABASE_URL"),
		JWTSecret:   []byte(os.Getenv("JWT_SECRET")),
		AccessTTL:   15 * time.Minute,
		RefreshTTL:  30 * 24 * time.Hour,
	}
	for _, id := range strings.Split(os.Getenv("GOOGLE_CLIENT_IDS"), ",") {
		if id = strings.TrimSpace(id); id != "" {
			c.GoogleClientIDs = append(c.GoogleClientIDs, id)
		}
	}
	switch {
	case c.DatabaseURL == "":
		return c, errors.New("falta DATABASE_URL")
	case len(c.JWTSecret) < 32:
		return c, errors.New("JWT_SECRET debe tener al menos 32 caracteres")
	case len(c.GoogleClientIDs) == 0:
		return c, errors.New("falta GOOGLE_CLIENT_IDS")
	}
	return c, nil
}

func env(key, def string) string {
	if v := os.Getenv(key); v != "" {
		return v
	}
	return def
}
