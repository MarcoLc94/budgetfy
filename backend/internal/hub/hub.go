// Package hub reparte avisos de cambios a las conexiones SSE abiertas. Vive
// en memoria: sirve para una sola instancia de la API.
package hub

import "sync"

// Event: "change" (cambió un espacio: hacer pull) o "invite" (te invitaron
// a un espacio).
type Event struct {
	Type    string `json:"type"`
	SpaceID string `json:"space_id"`
	Seq     int64  `json:"seq,omitempty"`
}

type Hub struct {
	mu   sync.Mutex
	subs map[string]map[chan Event]struct{}
}

func New() *Hub { return &Hub{subs: map[string]map[chan Event]struct{}{}} }

// Subscribe devuelve un canal con los avisos del usuario y la función para
// darse de baja.
func (h *Hub) Subscribe(userID string) (<-chan Event, func()) {
	ch := make(chan Event, 16)
	h.mu.Lock()
	if h.subs[userID] == nil {
		h.subs[userID] = map[chan Event]struct{}{}
	}
	h.subs[userID][ch] = struct{}{}
	h.mu.Unlock()
	return ch, func() {
		h.mu.Lock()
		delete(h.subs[userID], ch)
		if len(h.subs[userID]) == 0 {
			delete(h.subs, userID)
		}
		h.mu.Unlock()
	}
}

// Publish avisa a los usuarios. Si un cliente va lento se descarta el aviso:
// basta con que reciba uno para hacer pull.
func (h *Hub) Publish(userIDs []string, ev Event) {
	h.mu.Lock()
	defer h.mu.Unlock()
	for _, u := range userIDs {
		for ch := range h.subs[u] {
			select {
			case ch <- ev:
			default:
			}
		}
	}
}
