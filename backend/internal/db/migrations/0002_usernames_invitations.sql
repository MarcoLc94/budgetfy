-- @usuario único (se guarda en minúsculas) para invitar por nombre.
ALTER TABLE users ADD COLUMN username text;
CREATE UNIQUE INDEX users_username ON users(username) WHERE username IS NOT NULL;

-- Invitaciones directas a un usuario: quedan pendientes hasta que el
-- invitado las acepta o las rechaza.
CREATE TABLE member_invites (
    id          uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    space_id    uuid NOT NULL REFERENCES spaces(id) ON DELETE CASCADE,
    from_user   uuid NOT NULL REFERENCES users(id) ON DELETE CASCADE,
    to_user     uuid NOT NULL REFERENCES users(id) ON DELETE CASCADE,
    status      text NOT NULL DEFAULT 'pending'
                CHECK (status IN ('pending', 'accepted', 'declined', 'canceled')),
    created_at  timestamptz NOT NULL DEFAULT now(),
    answered_at timestamptz
);
-- Una sola invitación pendiente por espacio y persona.
CREATE UNIQUE INDEX member_invites_pending ON member_invites(space_id, to_user)
    WHERE status = 'pending';
CREATE INDEX member_invites_to ON member_invites(to_user, status);
