package api

import (
	"errors"
	"net/http"

	"github.com/budgetfy/backend/internal/auth"
	"github.com/budgetfy/backend/internal/store"
)

type session struct {
	AccessToken  string     `json:"access_token"`
	ExpiresAt    string     `json:"access_expires_at"`
	RefreshToken string     `json:"refresh_token"`
	User         store.User `json:"user"`
}

func (s *Server) issue(w http.ResponseWriter, r *http.Request, u store.User, family string, status int) {
	now := s.now()
	access, exp, err := s.Tokens.Issue(u.ID, now)
	if err != nil {
		s.storeErr(w, r, err)
		return
	}
	refresh, hash, err := auth.NewRefreshToken()
	if err != nil {
		s.storeErr(w, r, err)
		return
	}
	if err := s.Store.CreateRefresh(r.Context(), u.ID, family, hash, now.Add(s.RefreshTTL)); err != nil {
		s.storeErr(w, r, err)
		return
	}
	writeJSON(w, status, session{
		AccessToken: access, ExpiresAt: exp.UTC().Format("2006-01-02T15:04:05Z"),
		RefreshToken: refresh, User: u,
	})
}

func (s *Server) loginGoogle(w http.ResponseWriter, r *http.Request) {
	var in struct {
		IDToken string `json:"id_token"`
	}
	if !decode(w, r, &in) {
		return
	}
	id, err := s.Google.Verify(r.Context(), in.IDToken)
	if err != nil {
		writeErr(w, http.StatusUnauthorized, "no se pudo verificar la cuenta de Google")
		return
	}
	u, err := s.Store.UpsertGoogleUser(r.Context(), id)
	if err != nil {
		s.storeErr(w, r, err)
		return
	}
	s.issue(w, r, u, "", http.StatusOK)
}

func (s *Server) refresh(w http.ResponseWriter, r *http.Request) {
	var in struct {
		RefreshToken string `json:"refresh_token"`
	}
	if !decode(w, r, &in) {
		return
	}
	now := s.now()
	newToken, newHash, err := auth.NewRefreshToken()
	if err != nil {
		s.storeErr(w, r, err)
		return
	}
	uid, err := s.Store.RotateRefresh(r.Context(), auth.HashRefresh(in.RefreshToken), newHash, now, now.Add(s.RefreshTTL))
	if errors.Is(err, store.ErrNotFound) || errors.Is(err, store.ErrTokenReuse) {
		writeErr(w, http.StatusUnauthorized, "sesión vencida; vuelve a iniciar sesión")
		return
	}
	if err != nil {
		s.storeErr(w, r, err)
		return
	}
	u, err := s.Store.GetUser(r.Context(), uid)
	if err != nil {
		s.storeErr(w, r, err)
		return
	}
	access, exp, err := s.Tokens.Issue(uid, now)
	if err != nil {
		s.storeErr(w, r, err)
		return
	}
	writeJSON(w, http.StatusOK, session{
		AccessToken: access, ExpiresAt: exp.UTC().Format("2006-01-02T15:04:05Z"),
		RefreshToken: newToken, User: u,
	})
}

func (s *Server) logout(w http.ResponseWriter, r *http.Request) {
	var in struct {
		RefreshToken string `json:"refresh_token"`
	}
	if !decode(w, r, &in) {
		return
	}
	if err := s.Store.RevokeSession(r.Context(), auth.HashRefresh(in.RefreshToken), s.now()); err != nil {
		s.storeErr(w, r, err)
		return
	}
	w.WriteHeader(http.StatusNoContent)
}

func (s *Server) me(w http.ResponseWriter, r *http.Request) {
	u, err := s.Store.GetUser(r.Context(), userID(r))
	if err != nil {
		s.storeErr(w, r, err)
		return
	}
	writeJSON(w, http.StatusOK, u)
}

func (s *Server) deleteMe(w http.ResponseWriter, r *http.Request) {
	if err := s.Store.DeleteUser(r.Context(), userID(r)); err != nil {
		s.storeErr(w, r, err)
		return
	}
	w.WriteHeader(http.StatusNoContent)
}
