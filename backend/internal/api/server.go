// Package api expone la API HTTP.
package api

import (
	"context"
	"encoding/json"
	"errors"
	"log/slog"
	"net/http"
	"strings"
	"time"

	"github.com/go-chi/chi/v5"
	"github.com/go-chi/chi/v5/middleware"

	"github.com/budgetfy/backend/internal/auth"
	"github.com/budgetfy/backend/internal/hub"
	"github.com/budgetfy/backend/internal/store"
)

type Server struct {
	Store      store.Store
	Google     auth.Verifier
	Tokens     auth.Tokens
	RefreshTTL time.Duration
	Hub        *hub.Hub
	Log        *slog.Logger
	// Now permite fijar la hora en pruebas.
	Now func() time.Time
}

func (s *Server) now() time.Time {
	if s.Now != nil {
		return s.Now()
	}
	return time.Now()
}

func (s *Server) Routes() http.Handler {
	r := chi.NewRouter()
	r.Use(middleware.RequestID, middleware.RealIP, middleware.Recoverer)
	r.Use(middleware.Timeout(30 * time.Second))

	r.Get("/healthz", s.health)
	r.Route("/v1", func(r chi.Router) {
		r.Use(limitBody(2 << 20))
		r.Post("/auth/google", s.loginGoogle)
		r.Post("/auth/refresh", s.refresh)
		r.Post("/auth/logout", s.logout)

		r.Group(func(r chi.Router) {
			r.Use(s.requireUser)
			r.Get("/me", s.me)
			r.Delete("/me", s.deleteMe)
			r.Post("/sync/push", s.push)
			r.Post("/sync/pull", s.pull)
			r.Get("/spaces", s.listSpaces)
			r.Post("/spaces", s.createSpace)
			r.Post("/spaces/{id}/invites", s.createInvite)
			r.Delete("/spaces/{id}/members/{user}", s.removeMember)
			r.Post("/invites/{code}/accept", s.acceptInvite)
			r.Put("/me/username", s.setUsername)
			r.Get("/users/{username}", s.findUser)
			r.Post("/spaces/{id}/members", s.inviteUser)
			r.Get("/member-invites", s.pendingInvites)
			r.Post("/member-invites/{id}/accept", s.answerInvite(true))
			r.Post("/member-invites/{id}/decline", s.answerInvite(false))
		})
	})
	// SSE va fuera del Timeout: es una conexión larga.
	sse := chi.NewRouter()
	sse.Use(middleware.RequestID, middleware.RealIP, middleware.Recoverer, s.requireUser)
	sse.Get("/v1/events", s.events)

	mux := http.NewServeMux()
	mux.Handle("/v1/events", sse)
	mux.Handle("/", r)
	return mux
}

func (s *Server) health(w http.ResponseWriter, r *http.Request) {
	ctx, cancel := context.WithTimeout(r.Context(), 2*time.Second)
	defer cancel()
	if err := s.Store.DB.Ping(ctx); err != nil {
		writeErr(w, http.StatusServiceUnavailable, "bd no disponible")
		return
	}
	writeJSON(w, http.StatusOK, map[string]string{"status": "ok"})
}

// ─── Usuario autenticado ─────────────────────────────────────────────────────

type ctxKey struct{}

func userID(r *http.Request) string { return r.Context().Value(ctxKey{}).(string) }

func (s *Server) requireUser(next http.Handler) http.Handler {
	return http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		token, ok := strings.CutPrefix(r.Header.Get("Authorization"), "Bearer ")
		if !ok || token == "" {
			writeErr(w, http.StatusUnauthorized, "falta el token")
			return
		}
		uid, err := s.Tokens.Parse(token)
		if err != nil {
			writeErr(w, http.StatusUnauthorized, "token inválido o vencido")
			return
		}
		next.ServeHTTP(w, r.WithContext(context.WithValue(r.Context(), ctxKey{}, uid)))
	})
}

// ─── Utilidades ──────────────────────────────────────────────────────────────

func limitBody(n int64) func(http.Handler) http.Handler {
	return func(next http.Handler) http.Handler {
		return http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
			r.Body = http.MaxBytesReader(w, r.Body, n)
			next.ServeHTTP(w, r)
		})
	}
}

func decode(w http.ResponseWriter, r *http.Request, v any) bool {
	dec := json.NewDecoder(r.Body)
	dec.DisallowUnknownFields()
	if err := dec.Decode(v); err != nil {
		writeErr(w, http.StatusBadRequest, "JSON inválido: "+err.Error())
		return false
	}
	return true
}

func writeJSON(w http.ResponseWriter, status int, v any) {
	w.Header().Set("Content-Type", "application/json")
	w.WriteHeader(status)
	json.NewEncoder(w).Encode(v)
}

func writeErr(w http.ResponseWriter, status int, msg string) {
	writeJSON(w, status, map[string]string{"error": msg})
}

// storeErr traduce los errores del store a HTTP.
func (s *Server) storeErr(w http.ResponseWriter, r *http.Request, err error) {
	switch {
	case errors.Is(err, store.ErrNotFound):
		writeErr(w, http.StatusNotFound, "no encontrado")
	case errors.Is(err, store.ErrForbidden):
		writeErr(w, http.StatusForbidden, "sin permiso")
	case errors.Is(err, store.ErrUsernameTaken), errors.Is(err, store.ErrAlreadyMember):
		writeErr(w, http.StatusConflict, err.Error())
	case errors.Is(err, store.ErrUsernameInvalid):
		writeErr(w, http.StatusBadRequest, err.Error())
	default:
		s.Log.Error("error interno", "path", r.URL.Path, "err", err)
		writeErr(w, http.StatusInternalServerError, "error interno")
	}
}
