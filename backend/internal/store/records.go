package store

import (
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"regexp"
	"time"

	"github.com/jackc/pgx/v5"
	"github.com/jackc/pgx/v5/pgconn"
)

// Querier: lo que comparten el pool y una transacción.
type Querier interface {
	QueryRow(ctx context.Context, sql string, args ...any) pgx.Row
	Query(ctx context.Context, sql string, args ...any) (pgx.Rows, error)
	Exec(ctx context.Context, sql string, args ...any) (pgconn.CommandTag, error)
}

const (
	MaxRecordBytes = 64 << 10
	MaxPushChanges = 1000
	MaxPullLimit   = 1000
	// Tolerancia de reloj: un cambio "del futuro" más allá de esto se rechaza
	// (si no, ganaría todas las ediciones siguientes).
	MaxClockSkew = 24 * time.Hour
)

var (
	entityRe = regexp.MustCompile(`^[a-z][a-z0-9_]{0,63}$`)
	uuidRe   = regexp.MustCompile(`^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$`)
)

func ValidUUID(s string) bool { return uuidRe.MatchString(s) }

// Change es un cambio de un registro, tal como lo manda la app.
type Change struct {
	SpaceID   string          `json:"space_id"`
	Entity    string          `json:"entity"`
	ID        string          `json:"id"`
	Data      json.RawMessage `json:"data,omitempty"`
	Deleted   bool            `json:"deleted"`
	UpdatedAt time.Time       `json:"updated_at"`
	// Solo en pull:
	UpdatedBy string `json:"updated_by,omitempty"`
	Seq       int64  `json:"seq,omitempty"`
}

// Resultado de cada cambio subido.
const (
	StatusOK        = "ok"        // aplicado
	StatusStale     = "stale"     // el servidor ya tenía algo más nuevo
	StatusForbidden = "forbidden" // no eres miembro del espacio
	StatusInvalid   = "invalid"   // datos mal formados
)

type PushResult struct {
	ID     string `json:"id"`
	Entity string `json:"entity"`
	Status string `json:"status"`
	Seq    int64  `json:"seq,omitempty"`
	Error  string `json:"error,omitempty"`
}

func (c Change) validate(now time.Time) error {
	switch {
	case !ValidUUID(c.SpaceID):
		return errors.New("space_id inválido")
	case !entityRe.MatchString(c.Entity):
		return errors.New("entity inválida")
	case !ValidUUID(c.ID):
		return errors.New("id inválido")
	case c.UpdatedAt.IsZero():
		return errors.New("falta updated_at")
	case c.UpdatedAt.After(now.Add(MaxClockSkew)):
		return errors.New("updated_at en el futuro (revisa la hora del teléfono)")
	case len(c.Data) > MaxRecordBytes:
		return fmt.Errorf("data mayor a %d bytes", MaxRecordBytes)
	}
	if !c.Deleted {
		var obj map[string]any
		if err := json.Unmarshal(c.Data, &obj); err != nil {
			return errors.New("data debe ser un objeto JSON")
		}
	}
	return nil
}

// Push aplica los cambios con "último en escribir gana" (updated_at y, en
// empate, device_id). Cada espacio se escribe bajo un candado de fila para
// que sus seq se confirmen en orden y ningún cliente se salte cambios.
// Devuelve un resultado por cambio y el último seq escrito por espacio.
func (s Store) Push(ctx context.Context, userID, deviceID string, changes []Change, now time.Time) ([]PushResult, map[string]int64, error) {
	results := make([]PushResult, len(changes))
	bySpace := map[string][]int{}
	var order []string
	for i, c := range changes {
		results[i] = PushResult{ID: c.ID, Entity: c.Entity}
		if err := c.validate(now); err != nil {
			results[i].Status, results[i].Error = StatusInvalid, err.Error()
			continue
		}
		if _, ok := bySpace[c.SpaceID]; !ok {
			order = append(order, c.SpaceID)
		}
		bySpace[c.SpaceID] = append(bySpace[c.SpaceID], i)
	}

	touched := map[string]int64{}
	for _, spaceID := range order {
		idx := bySpace[spaceID]
		err := pgx.BeginFunc(ctx, s.DB, func(tx pgx.Tx) error {
			if _, err := s.Role(ctx, tx, spaceID, userID); err != nil {
				for _, i := range idx {
					results[i].Status = StatusForbidden
				}
				return nil
			}
			if _, err := tx.Exec(ctx, `SELECT 1 FROM spaces WHERE id = $1 FOR UPDATE`, spaceID); err != nil {
				return err
			}
			for _, i := range idx {
				c := changes[i]
				data := c.Data
				if c.Deleted || len(data) == 0 {
					data = json.RawMessage(`{}`)
				}
				var seq int64
				err := tx.QueryRow(ctx, `
					INSERT INTO records (space_id, entity, id, data, deleted, updated_at,
					                     updated_by, device_id, seq)
					VALUES ($1, $2, $3, $4, $5, $6, $7, $8, nextval('record_seq'))
					ON CONFLICT (space_id, entity, id) DO UPDATE SET
						data = EXCLUDED.data, deleted = EXCLUDED.deleted,
						updated_at = EXCLUDED.updated_at, updated_by = EXCLUDED.updated_by,
						device_id = EXCLUDED.device_id, seq = EXCLUDED.seq
					WHERE (EXCLUDED.updated_at, EXCLUDED.device_id)
					    > (records.updated_at, records.device_id)
					RETURNING seq`,
					spaceID, c.Entity, c.ID, data, c.Deleted, c.UpdatedAt.UTC(),
					userID, deviceID,
				).Scan(&seq)
				if errors.Is(err, pgx.ErrNoRows) {
					results[i].Status = StatusStale
					continue
				}
				if err != nil {
					return err
				}
				results[i].Status, results[i].Seq = StatusOK, seq
				if seq > touched[spaceID] {
					touched[spaceID] = seq
				}
			}
			return nil
		})
		if err != nil {
			return nil, nil, err
		}
	}
	return results, touched, nil
}

type PullResult struct {
	Changes []Change         `json:"changes"`
	Cursors map[string]int64 `json:"cursors"`
	HasMore bool             `json:"has_more"`
}

// Pull devuelve, en orden de seq, los cambios de los espacios del usuario
// posteriores a su cursor de cada espacio (0 si no lo conoce).
func (s Store) Pull(ctx context.Context, userID string, cursors map[string]int64, limit int) (PullResult, error) {
	if limit <= 0 || limit > MaxPullLimit {
		limit = MaxPullLimit
	}
	clean := map[string]int64{}
	for k, v := range cursors {
		if ValidUUID(k) && v > 0 {
			clean[k] = v
		}
	}
	cur, _ := json.Marshal(clean)
	rows, err := s.DB.Query(ctx, `
		SELECT r.space_id, r.entity, r.id, r.data, r.deleted, r.updated_at,
		       COALESCE(r.updated_by::text, ''), r.seq
		FROM records r
		JOIN space_members m ON m.space_id = r.space_id AND m.user_id = $1
		WHERE r.seq > COALESCE(($2::jsonb ->> r.space_id::text)::bigint, 0)
		ORDER BY r.seq
		LIMIT $3`, userID, cur, limit+1)
	if err != nil {
		return PullResult{}, err
	}
	changes, err := pgx.CollectRows(rows, func(r pgx.CollectableRow) (Change, error) {
		var c Change
		err := r.Scan(&c.SpaceID, &c.Entity, &c.ID, &c.Data, &c.Deleted,
			&c.UpdatedAt, &c.UpdatedBy, &c.Seq)
		if c.Deleted {
			c.Data = nil
		}
		return c, err
	})
	if err != nil {
		return PullResult{}, err
	}
	res := PullResult{Cursors: clean, Changes: changes}
	if len(changes) > limit {
		res.Changes, res.HasMore = changes[:limit], true
	}
	for _, c := range res.Changes {
		if c.Seq > res.Cursors[c.SpaceID] {
			res.Cursors[c.SpaceID] = c.Seq
		}
	}
	if res.Changes == nil {
		res.Changes = []Change{}
	}
	return res, nil
}
