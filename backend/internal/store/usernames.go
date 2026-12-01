package store

import (
	"context"
	"errors"
	"regexp"
	"strings"
	"time"

	"github.com/jackc/pgx/v5"
	"github.com/jackc/pgx/v5/pgconn"
)

var (
	ErrUsernameTaken   = errors.New("ese @usuario ya existe")
	ErrUsernameInvalid = errors.New("usa 3 a 20 letras, números, punto o guion bajo")
	ErrAlreadyMember   = errors.New("ya es miembro")
	usernameRe         = regexp.MustCompile(`^[a-z0-9_.]{3,20}$`)
)

// NormalizeUsername quita la @ y pasa a minúsculas.
func NormalizeUsername(s string) string {
	return strings.ToLower(strings.TrimPrefix(strings.TrimSpace(s), "@"))
}

func (s Store) SetUsername(ctx context.Context, userID, username string) (string, error) {
	u := NormalizeUsername(username)
	if !usernameRe.MatchString(u) || strings.HasPrefix(u, ".") || strings.HasSuffix(u, ".") {
		return "", ErrUsernameInvalid
	}
	_, err := s.DB.Exec(ctx, `UPDATE users SET username = $2 WHERE id = $1`, userID, u)
	var pgErr *pgconn.PgError
	if errors.As(err, &pgErr) && pgErr.Code == "23505" {
		return "", ErrUsernameTaken
	}
	return u, err
}

// PublicUser: lo que se muestra de otra persona (sin correo).
type PublicUser struct {
	ID       string `json:"id"`
	Username string `json:"username"`
	Name     string `json:"name"`
}

func (s Store) FindByUsername(ctx context.Context, username string) (PublicUser, error) {
	var p PublicUser
	err := s.DB.QueryRow(ctx,
		`SELECT id, username, name FROM users WHERE username = $1`,
		NormalizeUsername(username)).Scan(&p.ID, &p.Username, &p.Name)
	if errors.Is(err, pgx.ErrNoRows) {
		return p, ErrNotFound
	}
	return p, err
}

type MemberInvite struct {
	ID        string     `json:"id"`
	SpaceID   string     `json:"space_id"`
	SpaceName string     `json:"space_name"`
	From      PublicUser `json:"from"`
	To        PublicUser `json:"to"`
	Status    string     `json:"status"`
	CreatedAt time.Time  `json:"created_at"`
}

// InviteUser: el dueño de un espacio compartido invita a @usuario. Queda
// pendiente hasta que la otra persona responda. Invitar de nuevo a alguien
// con invitación pendiente devuelve esa misma.
func (s Store) InviteUser(ctx context.Context, spaceID, fromID, username string) (MemberInvite, error) {
	var inv MemberInvite
	to, err := s.FindByUsername(ctx, username)
	if err != nil {
		return inv, err
	}
	var kind, owner, name string
	err = s.DB.QueryRow(ctx, `SELECT kind, owner_id, name FROM spaces WHERE id = $1`, spaceID).
		Scan(&kind, &owner, &name)
	if errors.Is(err, pgx.ErrNoRows) {
		return inv, ErrNotFound
	}
	if err != nil {
		return inv, err
	}
	if kind != "shared" || owner != fromID || to.ID == fromID {
		return inv, ErrForbidden
	}
	if _, err := s.Role(ctx, s.DB, spaceID, to.ID); err == nil {
		return inv, ErrAlreadyMember
	}
	err = s.DB.QueryRow(ctx, `
		INSERT INTO member_invites (space_id, from_user, to_user) VALUES ($1, $2, $3)
		ON CONFLICT (space_id, to_user) WHERE status = 'pending'
		DO UPDATE SET created_at = member_invites.created_at
		RETURNING id, status, created_at`, spaceID, fromID, to.ID,
	).Scan(&inv.ID, &inv.Status, &inv.CreatedAt)
	if err != nil {
		return inv, err
	}
	inv.SpaceID, inv.SpaceName, inv.To = spaceID, name, to
	return inv, nil
}

// PendingInvites: invitaciones que el usuario aún no responde.
func (s Store) PendingInvites(ctx context.Context, userID string) ([]MemberInvite, error) {
	rows, err := s.DB.Query(ctx, `
		SELECT i.id, i.space_id, sp.name, f.id, COALESCE(f.username, ''), f.name,
		       i.status, i.created_at
		FROM member_invites i
		JOIN spaces sp ON sp.id = i.space_id
		JOIN users f ON f.id = i.from_user
		WHERE i.to_user = $1 AND i.status = 'pending'
		ORDER BY i.created_at DESC`, userID)
	if err != nil {
		return nil, err
	}
	return pgx.CollectRows(rows, func(r pgx.CollectableRow) (MemberInvite, error) {
		var m MemberInvite
		err := r.Scan(&m.ID, &m.SpaceID, &m.SpaceName, &m.From.ID, &m.From.Username,
			&m.From.Name, &m.Status, &m.CreatedAt)
		return m, err
	})
}

// AnswerInvite: el invitado acepta (entra como editor) o rechaza.
func (s Store) AnswerInvite(ctx context.Context, inviteID, userID string, accept bool, now time.Time) (string, error) {
	var spaceID string
	err := pgx.BeginFunc(ctx, s.DB, func(tx pgx.Tx) error {
		var to, status string
		err := tx.QueryRow(ctx, `
			SELECT space_id, to_user, status FROM member_invites WHERE id = $1 FOR UPDATE`,
			inviteID).Scan(&spaceID, &to, &status)
		if errors.Is(err, pgx.ErrNoRows) || isInvalidUUID(err) {
			return ErrNotFound
		}
		if err != nil {
			return err
		}
		if to != userID || status != "pending" {
			return ErrNotFound
		}
		newStatus := "declined"
		if accept {
			newStatus = "accepted"
			if _, err := tx.Exec(ctx, `
				INSERT INTO space_members (space_id, user_id, role) VALUES ($1, $2, 'editor')
				ON CONFLICT DO NOTHING`, spaceID, userID); err != nil {
				return err
			}
		}
		_, err = tx.Exec(ctx,
			`UPDATE member_invites SET status = $2, answered_at = $3 WHERE id = $1`,
			inviteID, newStatus, now)
		return err
	})
	return spaceID, err
}
