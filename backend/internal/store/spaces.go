package store

import (
	"context"
	"errors"
	"time"

	"github.com/jackc/pgx/v5"
	"github.com/jackc/pgx/v5/pgconn"
)

type Member struct {
	UserID   string `json:"user_id"`
	Username string `json:"username"`
	Email    string `json:"email"`
	Name     string `json:"name"`
	Role     string `json:"role"`
}

type Space struct {
	ID      string   `json:"id"`
	Kind    string   `json:"kind"`
	Name    string   `json:"name"`
	OwnerID string   `json:"owner_id"`
	Role    string   `json:"role"`
	Members []Member `json:"members,omitempty"`
}

// Role devuelve el rol del usuario en el espacio o ErrForbidden si no es
// miembro.
func (s Store) Role(ctx context.Context, q Querier, spaceID, userID string) (string, error) {
	var role string
	err := q.QueryRow(ctx,
		`SELECT role FROM space_members WHERE space_id = $1 AND user_id = $2`,
		spaceID, userID).Scan(&role)
	if errors.Is(err, pgx.ErrNoRows) || isInvalidUUID(err) {
		return "", ErrForbidden
	}
	return role, err
}

func (s Store) ListSpaces(ctx context.Context, userID string) ([]Space, error) {
	rows, err := s.DB.Query(ctx, `
		SELECT sp.id, sp.kind, sp.name, sp.owner_id, m.role
		FROM spaces sp JOIN space_members m ON m.space_id = sp.id
		WHERE m.user_id = $1 ORDER BY sp.kind DESC, sp.created_at`, userID)
	if err != nil {
		return nil, err
	}
	spaces, err := pgx.CollectRows(rows, func(r pgx.CollectableRow) (Space, error) {
		var sp Space
		err := r.Scan(&sp.ID, &sp.Kind, &sp.Name, &sp.OwnerID, &sp.Role)
		return sp, err
	})
	if err != nil {
		return nil, err
	}
	for i := range spaces {
		if spaces[i].Members, err = s.members(ctx, spaces[i].ID); err != nil {
			return nil, err
		}
	}
	return spaces, nil
}

func (s Store) members(ctx context.Context, spaceID string) ([]Member, error) {
	rows, err := s.DB.Query(ctx, `
		SELECT u.id, COALESCE(u.username, ''), u.email, u.name, m.role
		FROM space_members m JOIN users u ON u.id = m.user_id
		WHERE m.space_id = $1 ORDER BY m.joined_at`, spaceID)
	if err != nil {
		return nil, err
	}
	return pgx.CollectRows(rows, func(r pgx.CollectableRow) (Member, error) {
		var m Member
		err := r.Scan(&m.UserID, &m.Username, &m.Email, &m.Name, &m.Role)
		return m, err
	})
}

// MemberIDs: usuarios de un espacio (para avisarles de cambios).
func (s Store) MemberIDs(ctx context.Context, spaceID string) ([]string, error) {
	rows, err := s.DB.Query(ctx,
		`SELECT user_id FROM space_members WHERE space_id = $1`, spaceID)
	if err != nil {
		return nil, err
	}
	return pgx.CollectRows(rows, pgx.RowTo[string])
}

func (s Store) CreateSharedSpace(ctx context.Context, userID, name string) (Space, error) {
	sp := Space{Kind: "shared", Name: name, OwnerID: userID, Role: "owner"}
	err := pgx.BeginFunc(ctx, s.DB, func(tx pgx.Tx) error {
		if err := tx.QueryRow(ctx, `
			INSERT INTO spaces (kind, name, owner_id) VALUES ('shared', $1, $2) RETURNING id`,
			name, userID).Scan(&sp.ID); err != nil {
			return err
		}
		_, err := tx.Exec(ctx,
			`INSERT INTO space_members (space_id, user_id, role) VALUES ($1, $2, 'owner')`,
			sp.ID, userID)
		return err
	})
	return sp, err
}

// CreateInvite: solo el dueño de un espacio compartido puede invitar.
func (s Store) CreateInvite(ctx context.Context, spaceID, userID, code string, exp time.Time, maxUses int) error {
	var kind, owner string
	err := s.DB.QueryRow(ctx, `SELECT kind, owner_id FROM spaces WHERE id = $1`, spaceID).
		Scan(&kind, &owner)
	if errors.Is(err, pgx.ErrNoRows) || isInvalidUUID(err) {
		return ErrNotFound
	}
	if err != nil {
		return err
	}
	if kind != "shared" || owner != userID {
		return ErrForbidden
	}
	_, err = s.DB.Exec(ctx, `
		INSERT INTO invites (code, space_id, created_by, expires_at, max_uses)
		VALUES ($1, $2, $3, $4, $5)`, code, spaceID, userID, exp, maxUses)
	return err
}

// AcceptInvite agrega al usuario como editor. Aceptar dos veces no gasta
// otro uso.
func (s Store) AcceptInvite(ctx context.Context, code, userID string, now time.Time) (string, error) {
	var spaceID string
	err := pgx.BeginFunc(ctx, s.DB, func(tx pgx.Tx) error {
		var exp time.Time
		var uses, max int
		err := tx.QueryRow(ctx, `
			SELECT space_id, expires_at, uses, max_uses FROM invites
			WHERE code = $1 FOR UPDATE`, code).Scan(&spaceID, &exp, &uses, &max)
		if errors.Is(err, pgx.ErrNoRows) {
			return ErrNotFound
		}
		if err != nil {
			return err
		}
		if _, err := s.Role(ctx, tx, spaceID, userID); err == nil {
			return nil // ya es miembro
		}
		if !now.Before(exp) || uses >= max {
			return ErrNotFound
		}
		if _, err := tx.Exec(ctx, `
			INSERT INTO space_members (space_id, user_id, role) VALUES ($1, $2, 'editor')`,
			spaceID, userID); err != nil {
			return err
		}
		_, err = tx.Exec(ctx, `UPDATE invites SET uses = uses + 1 WHERE code = $1`, code)
		return err
	})
	return spaceID, err
}

// RemoveMember: el dueño quita a otros; cualquiera puede salirse. El dueño
// no puede salirse de su propio espacio (debe borrarlo).
func (s Store) RemoveMember(ctx context.Context, spaceID, actorID, targetID string) error {
	role, err := s.Role(ctx, s.DB, spaceID, actorID)
	if err != nil {
		return err
	}
	if actorID != targetID && role != "owner" {
		return ErrForbidden
	}
	if actorID == targetID && role == "owner" {
		return ErrForbidden
	}
	tag, err := s.DB.Exec(ctx,
		`DELETE FROM space_members WHERE space_id = $1 AND user_id = $2`, spaceID, targetID)
	if err != nil {
		return err
	}
	if tag.RowsAffected() == 0 {
		return ErrNotFound
	}
	return nil
}

func isInvalidUUID(err error) bool {
	var pgErr *pgconn.PgError
	return errors.As(err, &pgErr) && pgErr.Code == "22P02"
}
