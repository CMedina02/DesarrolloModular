BEGIN;

ALTER TABLE businesses ADD COLUMN time_zone VARCHAR(100) NOT NULL DEFAULT 'America/Merida';
ALTER TABLE users ADD COLUMN password_version INTEGER NOT NULL DEFAULT 0 CHECK (password_version >= 0);

COMMIT;
