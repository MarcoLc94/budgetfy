package api

import (
	"net/http"

	"github.com/go-chi/chi/v5"

	"github.com/budgetfy/backend/internal/hub"
	"github.com/budgetfy/backend/internal/store"
)

func (s *Server) setUsername(w http.ResponseWriter, r *http.Request) {
	var in struct {
		Username string `json:"username"`
	}
	if !decode(w, r, &in) {
		return
	}
	u, err := s.Store.SetUsername(r.Context(), userID(r), in.Username)
	if err != nil {
		s.storeErr(w, r, err)
		return
	}
	writeJSON(w, http.StatusOK, map[string]string{"username": u})
}

// findUser: para confirmar a quién se va a invitar (sin correo).
func (s *Server) findUser(w http.ResponseWriter, r *http.Request) {
	u, err := s.Store.FindByUsername(r.Context(), chi.URLParam(r, "username"))
	if err != nil {
		s.storeErr(w, r, err)
		return
	}
	writeJSON(w, http.StatusOK, u)
}

// inviteUser: el dueño invita a @usuario; el invitado recibe un aviso y
// la invitación queda pendiente hasta que la acepte o la rechace.
func (s *Server) inviteUser(w http.ResponseWriter, r *http.Request) {
	spaceID := chi.URLParam(r, "id")
	if !store.ValidUUID(spaceID) {
		writeErr(w, http.StatusNotFound, "no encontrado")
		return
	}
	var in struct {
		Username string `json:"username"`
	}
	if !decode(w, r, &in) {
		return
	}
	inv, err := s.Store.InviteUser(r.Context(), spaceID, userID(r), in.Username)
	if err != nil {
		s.storeErr(w, r, err)
		return
	}
	s.Hub.Publish([]string{inv.To.ID}, hub.Event{Type: "invite", SpaceID: spaceID})
	writeJSON(w, http.StatusCreated, inv)
}

func (s *Server) pendingInvites(w http.ResponseWriter, r *http.Request) {
	list, err := s.Store.PendingInvites(r.Context(), userID(r))
	if err != nil {
		s.storeErr(w, r, err)
		return
	}
	if list == nil {
		list = []store.MemberInvite{}
	}
	writeJSON(w, http.StatusOK, map[string]any{"invites": list})
}

func (s *Server) answerInvite(accept bool) http.HandlerFunc {
	return func(w http.ResponseWriter, r *http.Request) {
		spaceID, err := s.Store.AnswerInvite(r.Context(), chi.URLParam(r, "id"), userID(r), accept, s.now())
		if err != nil {
			s.storeErr(w, r, err)
			return
		}
		if accept {
			if members, err := s.Store.MemberIDs(r.Context(), spaceID); err == nil {
				s.Hub.Publish(members, hub.Event{Type: "change", SpaceID: spaceID})
			}
		}
		writeJSON(w, http.StatusOK, map[string]any{"space_id": spaceID, "accepted": accept})
	}
}
