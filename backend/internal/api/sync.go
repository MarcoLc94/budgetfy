package api

import (
	"encoding/json"
	"fmt"
	"net/http"
	"time"

	"github.com/go-chi/chi/v5"

	"github.com/budgetfy/backend/internal/auth"
	"github.com/budgetfy/backend/internal/hub"
	"github.com/budgetfy/backend/internal/store"
)

func (s *Server) push(w http.ResponseWriter, r *http.Request) {
	var in struct {
		DeviceID string         `json:"device_id"`
		Changes  []store.Change `json:"changes"`
	}
	if !decode(w, r, &in) {
		return
	}
	if in.DeviceID == "" || len(in.DeviceID) > 100 {
		writeErr(w, http.StatusBadRequest, "device_id requerido (máx. 100)")
		return
	}
	if len(in.Changes) > store.MaxPushChanges {
		writeErr(w, http.StatusRequestEntityTooLarge,
			fmt.Sprintf("máximo %d cambios por envío", store.MaxPushChanges))
		return
	}
	results, touched, err := s.Store.Push(r.Context(), userID(r), in.DeviceID, in.Changes, s.now())
	if err != nil {
		s.storeErr(w, r, err)
		return
	}
	for spaceID, seq := range touched {
		if members, err := s.Store.MemberIDs(r.Context(), spaceID); err == nil {
			s.Hub.Publish(members, hub.Event{Type: "change", SpaceID: spaceID, Seq: seq})
		}
	}
	writeJSON(w, http.StatusOK, map[string]any{"results": results})
}

func (s *Server) pull(w http.ResponseWriter, r *http.Request) {
	var in struct {
		Cursors map[string]int64 `json:"cursors"`
		Limit   int              `json:"limit"`
	}
	if !decode(w, r, &in) {
		return
	}
	res, err := s.Store.Pull(r.Context(), userID(r), in.Cursors, in.Limit)
	if err != nil {
		s.storeErr(w, r, err)
		return
	}
	spaces, err := s.Store.ListSpaces(r.Context(), userID(r))
	if err != nil {
		s.storeErr(w, r, err)
		return
	}
	writeJSON(w, http.StatusOK, map[string]any{
		"spaces": spaces, "changes": res.Changes,
		"cursors": res.Cursors, "has_more": res.HasMore,
	})
}

// events mantiene abierta una conexión SSE y avisa cuando cambian los
// espacios del usuario. Manda un comentario cada 25 s para que proxies y
// redes móviles no corten la conexión.
func (s *Server) events(w http.ResponseWriter, r *http.Request) {
	flusher, ok := w.(http.Flusher)
	if !ok {
		writeErr(w, http.StatusInternalServerError, "streaming no soportado")
		return
	}
	w.Header().Set("Content-Type", "text/event-stream")
	w.Header().Set("Cache-Control", "no-cache")
	w.Header().Set("X-Accel-Buffering", "no")
	ch, unsubscribe := s.Hub.Subscribe(userID(r))
	defer unsubscribe()
	fmt.Fprint(w, ": ok\n\n")
	flusher.Flush()
	ping := time.NewTicker(25 * time.Second)
	defer ping.Stop()
	for {
		select {
		case <-r.Context().Done():
			return
		case <-ping.C:
			fmt.Fprint(w, ": ping\n\n")
		case ev := <-ch:
			b, _ := json.Marshal(ev)
			typ := ev.Type
			if typ == "" {
				typ = "change"
			}
			fmt.Fprintf(w, "event: %s\ndata: %s\n\n", typ, b)
		}
		flusher.Flush()
	}
}

// ─── Espacios ────────────────────────────────────────────────────────────────

func (s *Server) listSpaces(w http.ResponseWriter, r *http.Request) {
	spaces, err := s.Store.ListSpaces(r.Context(), userID(r))
	if err != nil {
		s.storeErr(w, r, err)
		return
	}
	writeJSON(w, http.StatusOK, map[string]any{"spaces": spaces})
}

func (s *Server) createSpace(w http.ResponseWriter, r *http.Request) {
	var in struct {
		Name string `json:"name"`
	}
	if !decode(w, r, &in) {
		return
	}
	if in.Name == "" || len(in.Name) > 100 {
		writeErr(w, http.StatusBadRequest, "nombre requerido (máx. 100)")
		return
	}
	sp, err := s.Store.CreateSharedSpace(r.Context(), userID(r), in.Name)
	if err != nil {
		s.storeErr(w, r, err)
		return
	}
	writeJSON(w, http.StatusCreated, sp)
}

func (s *Server) createInvite(w http.ResponseWriter, r *http.Request) {
	spaceID := chi.URLParam(r, "id")
	if !store.ValidUUID(spaceID) {
		writeErr(w, http.StatusNotFound, "no encontrado")
		return
	}
	code, err := auth.RandomCode(8)
	if err != nil {
		s.storeErr(w, r, err)
		return
	}
	exp := s.now().Add(7 * 24 * time.Hour)
	if err := s.Store.CreateInvite(r.Context(), spaceID, userID(r), code, exp, 5); err != nil {
		s.storeErr(w, r, err)
		return
	}
	writeJSON(w, http.StatusCreated, map[string]any{"code": code, "expires_at": exp.UTC()})
}

func (s *Server) acceptInvite(w http.ResponseWriter, r *http.Request) {
	spaceID, err := s.Store.AcceptInvite(r.Context(), chi.URLParam(r, "code"), userID(r), s.now())
	if err != nil {
		s.storeErr(w, r, err)
		return
	}
	if members, err := s.Store.MemberIDs(r.Context(), spaceID); err == nil {
		s.Hub.Publish(members, hub.Event{Type: "change", SpaceID: spaceID})
	}
	writeJSON(w, http.StatusOK, map[string]string{"space_id": spaceID})
}

func (s *Server) removeMember(w http.ResponseWriter, r *http.Request) {
	spaceID, target := chi.URLParam(r, "id"), chi.URLParam(r, "user")
	if !store.ValidUUID(spaceID) || !store.ValidUUID(target) {
		writeErr(w, http.StatusNotFound, "no encontrado")
		return
	}
	if err := s.Store.RemoveMember(r.Context(), spaceID, userID(r), target); err != nil {
		s.storeErr(w, r, err)
		return
	}
	w.WriteHeader(http.StatusNoContent)
}
