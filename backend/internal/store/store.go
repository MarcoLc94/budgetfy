// Package store contiene las consultas a Postgres.
package store

import (
	"context"
	"errors"
	"time"

	"github.com/jackc/pgx/v5"
	"github.com/jackc/pgx/v5/pgxpool"

	"github.com/budgetfy/backend/internal/auth"
)

var (
	ErrNotFound  = errors.New("no encontrado")
	ErrForbidden = errors.New("sin permiso")
	// ErrTokenReuse: se presentó un refresh token ya usado; la sesión se
	// revocó completa.
	ErrTokenReuse = errors.New("refresh token reutilizado")
)

type Store struct{ DB *pgxpool.Pool }

type User struct {
	ID              string    `json:"id"`
	Email           string    `json:"email"`
	Name            string    `json:"name"`
	Username        string    `json:"username"`
	PersonalSpaceID string    `json:"personal_space_id"`
	CreatedAt       time.Time `json:"created_at"`
}

// UpsertGoogleUser devuelve el usuario de esa cuenta de Google, creándolo
// (con su espacio personal) si es la primera vez.
func (s Store) UpsertGoogleUser(ctx context.Context, id auth.GoogleIdentity) (User, error) {
	var u User
	err := pgx.BeginFunc(ctx, s.DB, func(tx pgx.Tx) error {
		if err := tx.QueryRow(ctx, `
			INSERT INTO users (google_sub, email, name) VALUES ($1, $2, $3)
			ON CONFLICT (google_sub) DO UPDATE SET email = EXCLUDED.email,
				name = CASE WHEN EXCLUDED.name = '' THEN users.name ELSE EXCLUDED.name END
			RETURNING id, email, name, COALESCE(username, ''), created_at`,
			id.Subject, id.Email, id.Name,
		).Scan(&u.ID, &u.Email, &u.Name, &u.Username, &u.CreatedAt); err != nil {
			return err
		}
		err := tx.QueryRow(ctx,
			`SELECT id FROM spaces WHERE owner_id = $1 AND kind = 'personal'`, u.ID,
		).Scan(&u.PersonalSpaceID)
		if errors.Is(err, pgx.ErrNoRows) {
			if err := tx.QueryRow(ctx, `
				INSERT INTO spaces (kind, name, owner_id) VALUES ('personal', 'Personal', $1)
				RETURNING id`, u.ID).Scan(&u.PersonalSpaceID); err != nil {
				return err
			}
			_, err = tx.Exec(ctx,
				`INSERT INTO space_members (space_id, user_id, role) VALUES ($1, $2, 'owner')`,
				u.PersonalSpaceID, u.ID)
		}
		return err
	})
	return u, err
}

func (s Store) GetUser(ctx context.Context, userID string) (User, error) {
	var u User
	err := s.DB.QueryRow(ctx, `
		SELECT u.id, u.email, u.name, COALESCE(u.username, ''), u.created_at,
		       COALESCE(p.id::text, '')
		FROM users u LEFT JOIN spaces p ON p.owner_id = u.id AND p.kind = 'personal'
		WHERE u.id = $1`, userID,
	).Scan(&u.ID, &u.Email, &u.Name, &u.Username, &u.CreatedAt, &u.PersonalSpaceID)
	if errors.Is(err, pgx.ErrNoRows) {
		return u, ErrNotFound
	}
	return u, err
}

// DeleteUser borra la cuenta y, en cascada, sus sesiones, sus espacios (los
// que es dueño, con todos sus registros) y sus membresías.
func (s Store) DeleteUser(ctx context.Context, userID string) error {
	_, err := s.DB.Exec(ctx, `DELETE FROM users WHERE id = $1`, userID)
	return err
}

// ─── Refresh tokens ──────────────────────────────────────────────────────────

func (s Store) CreateRefresh(ctx context.Context, userID, family string, hash []byte, exp time.Time) error {
	var fam any = family
	if family == "" {
		fam = nil
	}
	_, err := s.DB.Exec(ctx, `
		INSERT INTO refresh_tokens (user_id, family, token_hash, expires_at)
		VALUES ($1, COALESCE($2::uuid, gen_random_uuid()), $3, $4)`,
		userID, fam, hash, exp)
	return err
}

// RotateRefresh marca como usado el token y crea el siguiente de la misma
// sesión. Si el token ya se había usado, revoca toda la sesión.
func (s Store) RotateRefresh(ctx context.Context, hash, newHash []byte, now, exp time.Time) (string, error) {
	var userID string
	err := pgx.BeginFunc(ctx, s.DB, func(tx pgx.Tx) error {
		var family string
		var usedAt, revokedAt *time.Time
		var expiresAt time.Time
		err := tx.QueryRow(ctx, `
			SELECT user_id, family, used_at, revoked_at, expires_at
			FROM refresh_tokens WHERE token_hash = $1 FOR UPDATE`, hash,
		).Scan(&userID, &family, &usedAt, &revokedAt, &expiresAt)
		if errors.Is(err, pgx.ErrNoRows) {
			return ErrNotFound
		}
		if err != nil {
			return err
		}
		if usedAt != nil || revokedAt != nil {
			return ErrTokenReuse // se revoca la sesión abajo, fuera de la tx
		}
		if !now.Before(expiresAt) {
			return ErrNotFound
		}
		if _, err := tx.Exec(ctx,
			`UPDATE refresh_tokens SET used_at = $2 WHERE token_hash = $1`, hash, now); err != nil {
			return err
		}
		_, err = tx.Exec(ctx, `
			INSERT INTO refresh_tokens (user_id, family, token_hash, expires_at)
			VALUES ($1, $2, $3, $4)`, userID, family, newHash, exp)
		return err
	})
	// BeginFunc hace rollback ante error: la revocación por reuso se guarda
	// en su propia sentencia.
	if errors.Is(err, ErrTokenReuse) {
		if _, e := s.DB.Exec(ctx, `
			UPDATE refresh_tokens SET revoked_at = $2
			WHERE family = (SELECT family FROM refresh_tokens WHERE token_hash = $1)
			  AND revoked_at IS NULL`, hash, now); e != nil {
			return "", e
		}
	}
	return userID, err
}

// RevokeSession revoca la sesión a la que pertenece el token.
func (s Store) RevokeSession(ctx context.Context, hash []byte, now time.Time) error {
	_, err := s.DB.Exec(ctx, `
		UPDATE refresh_tokens SET revoked_at = $2
		WHERE family = (SELECT family FROM refresh_tokens WHERE token_hash = $1)
		  AND revoked_at IS NULL`, hash, now)
	return err
}
