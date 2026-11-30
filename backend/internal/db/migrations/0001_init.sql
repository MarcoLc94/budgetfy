CREATE TABLE users (
    id          uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    google_sub  text NOT NULL UNIQUE,
    email       text NOT NULL,
    name        text NOT NULL DEFAULT '',
    created_at  timestamptz NOT NULL DEFAULT now()
);

-- Refresh tokens opacos (solo se guarda su hash). Rotan en cada uso; todos
-- los de una misma sesión comparten "family" para revocarla completa si un
-- token ya usado se vuelve a presentar.
CREATE TABLE refresh_tokens (
    id          uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    user_id     uuid NOT NULL REFERENCES users(id) ON DELETE CASCADE,
    family      uuid NOT NULL,
    token_hash  bytea NOT NULL UNIQUE,
    expires_at  timestamptz NOT NULL,
    used_at     timestamptz,
    revoked_at  timestamptz,
    created_at  timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX refresh_tokens_family ON refresh_tokens(family);

CREATE TABLE spaces (
    id          uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    kind        text NOT NULL CHECK (kind IN ('personal', 'shared')),
    name        text NOT NULL DEFAULT '',
    owner_id    uuid NOT NULL REFERENCES users(id) ON DELETE CASCADE,
    created_at  timestamptz NOT NULL DEFAULT now()
);
CREATE UNIQUE INDEX spaces_one_personal ON spaces(owner_id) WHERE kind = 'personal';

CREATE TABLE space_members (
    space_id    uuid NOT NULL REFERENCES spaces(id) ON DELETE CASCADE,
    user_id     uuid NOT NULL REFERENCES users(id) ON DELETE CASCADE,
    role        text NOT NULL CHECK (role IN ('owner', 'editor')),
    joined_at   timestamptz NOT NULL DEFAULT now(),
    PRIMARY KEY (space_id, user_id)
);
CREATE INDEX space_members_user ON space_members(user_id);

CREATE TABLE invites (
    code        text PRIMARY KEY,
    space_id    uuid NOT NULL REFERENCES spaces(id) ON DELETE CASCADE,
    created_by  uuid NOT NULL REFERENCES users(id) ON DELETE CASCADE,
    expires_at  timestamptz NOT NULL,
    max_uses    int NOT NULL DEFAULT 5,
    uses        int NOT NULL DEFAULT 0
);

-- Registros genéricos de la app. "seq" crece con cada escritura y es lo que
-- usan los clientes como cursor para bajar cambios.
CREATE SEQUENCE record_seq;
CREATE TABLE records (
    space_id    uuid NOT NULL REFERENCES spaces(id) ON DELETE CASCADE,
    entity      text NOT NULL,
    id          uuid NOT NULL,
    data        jsonb NOT NULL DEFAULT '{}',
    deleted     boolean NOT NULL DEFAULT false,
    updated_at  timestamptz NOT NULL,
    updated_by  uuid,
    device_id   text NOT NULL DEFAULT '',
    seq         bigint NOT NULL,
    PRIMARY KEY (space_id, entity, id)
);
CREATE INDEX records_space_seq ON records(space_id, seq);
