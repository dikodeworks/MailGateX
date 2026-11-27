-- ============================================================================
--  MAILGATE - SKEMA POSTGRESQL                                         v1.15
-- ----------------------------------------------------------------------------
--  Pusat data MailGate v2: Core v2.17, Dashboard v4.36, Simulation v2.7 (server x - Hostinger).
--  v1.15: users.reset_code (lupa password: hash password sementara|berlaku s/d|percobaan|dikirim).
--  v1.14: partners.department (Departement anggota partner).
--  v1.13: restore_backup memakai DELETE (+ ulang id bila diizinkan), bukan TRUNCATE dengan reset identity yang
--        hanya boleh dijalankan pemilik tabel ("must be owner of sequence").
--  v1.12: Partner default (departments.is_default = TRUE, bawaan "DikodeWorks", namanya bisa diubah); anggota
--        partner tanpa Partner = Partner default. Customer Service / Technical Support tidak lagi diisi ulang
--        setiap skema dijalankan (perbaikan: Partner yang dihapus muncul lagi).
--  v1.11: customers.department (Departement) & customers.position (Posisi) - form Add / Edit Customer.
--  v1.10: istilah Departement -> Partner (tabel tetap bernama departments); kolom baru signature_html,
--        logo_type, logo_data (base64), logo_key (32 hex, alamat publik /logo/<key>) untuk signature HTML per Partner.
--  v1.9: fitur eskalasi dihapus -> tabel departments (daftar Departement); tabel escalation /
--        escalation_log tidak dibuat lagi (data lama dipakai untuk mengisi departments, lalu boleh di-DROP manual).
--  v1.8: ID Pelanggan kosong diisi otomatis per perusahaan (MG-00001, ...).
--  v1.7: customers.customer_id (Customer ID untuk autentikasi tiket portal / form).
--  v1.6: divisi team (Customer Service / Technical Support): partners.division,
--        threads.division, escalation per divisi (unik division+level, 6 baris; dihapus di v1.9);
--        users.email + 2FA email (twofa, twofa_code, twofa_sessions).
--  v1.5: tabel escalation (3 level eskalasi) & escalation_log (eskalasi terkirim).
--  v1.4: index upper(btrim(ticket_id)) di guest & messages untuk Baca Riwayat (Core v2.3).
--  v1.3: fungsi mailgate.restore_backup(json) untuk Restore di Dashboard (Platform Details).
--  v1.2: tabel service_status (heartbeat & versi tiap layanan, menu Deployment).
--  Satu schema `mailgate`, 9 tabel baru (tanpa migrasi dari Google Sheet);
--  nama kolom sama dengan tab Google Sheet MailGate v1 supaya logika workflow
--  tidak berubah. Data awal: db/mailgate_seed.sql.
--
--  Semua kolom data bertipe TEXT, sama seperti isi sel Google Sheet (tanggal
--  disimpan sebagai teks yang ditulis MailGate, TRUE/FALSE sebagai teks).
--  Tambahan per tabel: id (urutan baris, pengganti row_number) dan
--  inserted_at / updated_at (audit; tidak dibaca workflow).
--
--  Jalankan sekali (aman diulang):
--    psql "postgresql://USER:PASS@HOST:5432/DBNAME" -f db/mailgate_schema.sql
--  Lalu beri hak ke user yang dipakai credential n8n (lihat bagian akhir),
--  dan jalankan db/mailgate_seed.sql untuk gateway + admin dashboard.
-- ============================================================================

SET client_min_messages = warning;
CREATE SCHEMA IF NOT EXISTS mailgate;
SET search_path TO mailgate;

-- updated_at otomatis
CREATE OR REPLACE FUNCTION mailgate.touch_updated_at() RETURNS trigger AS $$
BEGIN NEW.updated_at := now(); RETURN NEW; END; $$ LANGUAGE plpgsql;

-- ---------------------------------------------------------------- Gateway (1 baris)
CREATE TABLE IF NOT EXISTS gateway (
  id            bigserial PRIMARY KEY,
  gateway_email text NOT NULL DEFAULT '',
  gateway_name  text NOT NULL DEFAULT '',
  admin_email   text NOT NULL DEFAULT '',
  inserted_at   timestamptz NOT NULL DEFAULT now(),
  updated_at    timestamptz NOT NULL DEFAULT now()
);

-- ---------------------------------------------------------------- Customers
CREATE TABLE IF NOT EXISTS customers (
  id            bigserial PRIMARY KEY,
  name          text NOT NULL DEFAULT '',
  email         text NOT NULL DEFAULT '',
  company       text NOT NULL DEFAULT '',
  service_start text NOT NULL DEFAULT '',   -- YYYY-MM-DD, kosong = tanpa batas
  service_end   text NOT NULL DEFAULT '',
  customer_id   text NOT NULL DEFAULT '',   -- v1.7: Customer ID (huruf besar; boleh dipakai bersama satu perusahaan)
  inserted_at   timestamptz NOT NULL DEFAULT now(),
  updated_at    timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX IF NOT EXISTS customers_email_idx ON customers (lower(email));

-- ---------------------------------------------------------------- Partners
CREATE TABLE IF NOT EXISTS partners (
  id            bigserial PRIMARY KEY,
  name          text NOT NULL DEFAULT '',
  email         text NOT NULL DEFAULT '',
  company       text NOT NULL DEFAULT '',
  signature     text NOT NULL DEFAULT '',
  division      text NOT NULL DEFAULT '',   -- v1.6 Partner anggota; v1.12: kosong = Partner default
  inserted_at   timestamptz NOT NULL DEFAULT now(),
  updated_at    timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX IF NOT EXISTS partners_email_idx ON partners (lower(email));

-- ---------------------------------------------------------------- Threads (tiket)
CREATE TABLE IF NOT EXISTS threads (
  id             bigserial PRIMARY KEY,
  ticket_id      text NOT NULL,
  customer_email text NOT NULL DEFAULT '',
  customer_name  text NOT NULL DEFAULT '',
  thread_subject text NOT NULL DEFAULT '',
  created_at     text NOT NULL DEFAULT '',
  status         text NOT NULL DEFAULT '',  -- '' / open / closed
  closed_at      text NOT NULL DEFAULT '',
  closed_by      text NOT NULL DEFAULT '',
  division       text NOT NULL DEFAULT '',  -- v1.6: divisi tujuan tiket (kosong = semua team)
  inserted_at    timestamptz NOT NULL DEFAULT now(),
  updated_at     timestamptz NOT NULL DEFAULT now(),
  CONSTRAINT threads_ticket_uq UNIQUE (ticket_id)
);
CREATE INDEX IF NOT EXISTS threads_customer_idx ON threads (lower(customer_email));

-- ---------------------------------------------------------------- Guest (CC per tiket)
CREATE TABLE IF NOT EXISTS guest (
  id          bigserial PRIMARY KEY,
  ticket_id   text NOT NULL DEFAULT '',
  email       text NOT NULL DEFAULT '',
  name        text NOT NULL DEFAULT '',
  added_by    text NOT NULL DEFAULT '',
  added_at    text NOT NULL DEFAULT '',
  active      text NOT NULL DEFAULT '',     -- TRUE / FALSE (kosong = aktif)
  last_cc_at  text NOT NULL DEFAULT '',
  guest_key   text NOT NULL,                -- TICKET|email
  inserted_at timestamptz NOT NULL DEFAULT now(),
  updated_at  timestamptz NOT NULL DEFAULT now(),
  CONSTRAINT guest_key_uq UNIQUE (guest_key)
);
CREATE INDEX IF NOT EXISTS guest_ticket_idx ON guest (ticket_id);
CREATE INDEX IF NOT EXISTS guest_ticket_up_idx ON guest (upper(btrim(ticket_id)));   -- v1.4

-- ---------------------------------------------------------------- Messages (riwayat)
CREATE TABLE IF NOT EXISTS messages (
  id           bigserial PRIMARY KEY,
  ticket_id    text NOT NULL DEFAULT '',
  msg_id       text NOT NULL DEFAULT '',
  role         text NOT NULL DEFAULT '',
  sender_email text NOT NULL DEFAULT '',
  subject      text NOT NULL DEFAULT '',
  body         text NOT NULL DEFAULT '',
  created_at   text NOT NULL DEFAULT '',
  cc           text NOT NULL DEFAULT '',
  inserted_at  timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX IF NOT EXISTS messages_ticket_idx ON messages (ticket_id);
CREATE INDEX IF NOT EXISTS messages_msgid_idx ON messages (msg_id);
CREATE INDEX IF NOT EXISTS messages_ticket_up_idx ON messages (upper(btrim(ticket_id)));   -- v1.4

-- ---------------------------------------------------------------- Users (dashboard)
CREATE TABLE IF NOT EXISTS users (
  id             bigserial PRIMARY KEY,
  username       text NOT NULL,
  password       text NOT NULL DEFAULT '',  -- sha256:<hex>
  name           text NOT NULL DEFAULT '',
  role           text NOT NULL DEFAULT 'viewer',
  active         text NOT NULL DEFAULT 'TRUE',
  approval       text NOT NULL DEFAULT '',
  requested_by   text NOT NULL DEFAULT '',
  customer_email text NOT NULL DEFAULT '',
  email          text NOT NULL DEFAULT '',  -- v1.6: email user (tujuan kode 2FA)
  twofa          text NOT NULL DEFAULT 'FALSE',  -- v1.6: TRUE = login wajib kode email
  twofa_code     text NOT NULL DEFAULT '',  -- v1.6: hash kode|berlaku s/d|percobaan|dikirim (bukan kode asli)
  reset_code     text NOT NULL DEFAULT '',  -- v1.15: lupa password - hash password sementara|berlaku s/d|percobaan|dikirim
  twofa_sessions text NOT NULL DEFAULT '',  -- v1.6: JSON [{h: hash token, exp}] sesi 2FA aktif (maks 5)
  inserted_at    timestamptz NOT NULL DEFAULT now(),
  updated_at     timestamptz NOT NULL DEFAULT now()
);
CREATE UNIQUE INDEX IF NOT EXISTS users_username_uq ON users (lower(username));

-- ---------------------------------------------------------------- Simulasi (log uji)
CREATE TABLE IF NOT EXISTS simulasi (
  id             bigserial PRIMARY KEY,
  run_id         text NOT NULL,
  source         text NOT NULL DEFAULT '',
  started_by     text NOT NULL DEFAULT '',
  started_at     text NOT NULL DEFAULT '',
  finished_at    text NOT NULL DEFAULT '',
  status         text NOT NULL DEFAULT '',
  lulus          text NOT NULL DEFAULT '',
  total          text NOT NULL DEFAULT '',
  ticket         text NOT NULL DEFAULT '',
  customer_email text NOT NULL DEFAULT '',
  partner_email  text NOT NULL DEFAULT '',
  cc_1           text NOT NULL DEFAULT '',
  cc_2           text NOT NULL DEFAULT '',
  detail         text NOT NULL DEFAULT '',
  step           text NOT NULL DEFAULT '',
  step_at        text NOT NULL DEFAULT '',
  inserted_at    timestamptz NOT NULL DEFAULT now(),
  updated_at     timestamptz NOT NULL DEFAULT now(),
  CONSTRAINT simulasi_run_uq UNIQUE (run_id)
);

-- ---------------------------------------------------------------- Service status (v1.2)
-- Heartbeat & versi layanan untuk menu Settings > Deployment di Dashboard.
-- core / simulation ditulis workflow masing-masing tiap 5 menit;
-- database = versi skema ini.
CREATE TABLE IF NOT EXISTS service_status (
  id            bigserial PRIMARY KEY,
  service       text NOT NULL DEFAULT '',
  version       text NOT NULL DEFAULT '',
  last_seen     text NOT NULL DEFAULT '',
  info          text NOT NULL DEFAULT '',
  inserted_at   timestamptz NOT NULL DEFAULT now(),
  updated_at    timestamptz NOT NULL DEFAULT now()
);
CREATE UNIQUE INDEX IF NOT EXISTS service_status_service_uq ON service_status (service);
INSERT INTO service_status (service, version, last_seen, info)
VALUES ('database', '1.15', to_char(now() AT TIME ZONE 'UTC', 'YYYY-MM-DD"T"HH24:MI:SS"Z"'), 'db/mailgate_schema.sql')
ON CONFLICT (service) DO UPDATE SET version = EXCLUDED.version, last_seen = EXCLUDED.last_seen, info = EXCLUDED.info;

-- ---------------------------------------------------------------- Restore backup (v1.3)
-- Dipakai Dashboard > Platform Details > Restore. Mengganti isi 9 tabel data dengan isi file
-- backup (JSON dari tombol Backup). Dashboard juga membuat ulang fungsi ini sebelum restore.
CREATE OR REPLACE FUNCTION mailgate.restore_backup(data json) RETURNS json LANGUAGE plpgsql AS $fn$
DECLARE t text; cols text; vals text; n int; res jsonb := '{}'::jsonb;
BEGIN
  IF data IS NULL OR json_typeof(data->'tables') IS DISTINCT FROM 'object' THEN RAISE EXCEPTION 'Format backup tidak valid'; END IF;
  FOREACH t IN ARRAY ARRAY['gateway', 'customers', 'partners', 'threads', 'guest', 'messages', 'users', 'simulasi', 'departments'] LOOP
    SELECT string_agg(quote_ident(column_name), ', ' ORDER BY ordinal_position),
           string_agg('coalesce(r.' || quote_ident(column_name) || ', '''')', ', ' ORDER BY ordinal_position)
      INTO cols, vals FROM information_schema.columns
     WHERE table_schema = 'mailgate' AND table_name = t AND column_name NOT IN ('id', 'inserted_at', 'updated_at');
    n := 0;
    IF json_typeof(data->'tables'->t) = 'array' THEN
      EXECUTE format('DELETE FROM mailgate.%I', t);   -- v4.16: hanya tabel yang ada di backup; v1.13: DELETE (tanpa hak pemilik)
      BEGIN PERFORM setval(pg_get_serial_sequence('mailgate.' || quote_ident(t), 'id'), 1, false); EXCEPTION WHEN others THEN NULL; END;
      EXECUTE format('INSERT INTO mailgate.%I (%s) SELECT %s FROM json_populate_recordset(NULL::mailgate.%I, %L::json) r', t, cols, vals, t, (data->'tables'->t)::text);
      GET DIAGNOSTICS n = ROW_COUNT;
    END IF;
    res := res || jsonb_build_object(t, n);
  END LOOP;
  RETURN res::json;
END $fn$;

-- ---------------------------------------------------------------- Partner (v1.9: Departement; v1.10: + signature & logo)
-- Daftar Partner (Partner default DikodeWorks + yang dibuat admin di Dashboard > Management > Partners).
-- Anggota partner masuk ke Partner lewat kolom partners.division; customer memilih Partner tujuan saat membuka tiket.
CREATE TABLE IF NOT EXISTS departments (
  id            bigserial PRIMARY KEY,
  name          text NOT NULL DEFAULT '',
  inserted_at   timestamptz NOT NULL DEFAULT now(),
  updated_at    timestamptz NOT NULL DEFAULT now()
);
CREATE UNIQUE INDEX IF NOT EXISTS departments_name_uq ON departments (lower(btrim(name)));
-- v1.10: signature HTML & logo per Partner (Dashboard > Management > Partners; dipakai MailGate Core v2.12)
ALTER TABLE departments ADD COLUMN IF NOT EXISTS signature_html text NOT NULL DEFAULT '';
ALTER TABLE departments ADD COLUMN IF NOT EXISTS logo_type text NOT NULL DEFAULT '';
ALTER TABLE departments ADD COLUMN IF NOT EXISTS logo_data text NOT NULL DEFAULT '';
ALTER TABLE departments ADD COLUMN IF NOT EXISTS logo_key text NOT NULL DEFAULT '';
ALTER TABLE departments ADD COLUMN IF NOT EXISTS is_default text NOT NULL DEFAULT '';   -- v1.12: Partner default (TRUE)
CREATE INDEX IF NOT EXISTS messages_ticket_up_id_idx ON messages (upper(btrim(ticket_id)), id);   -- v1.5: pesan terakhir per tiket

-- ---------------------------------------------------------------- v1.11: Departement & Posisi customer (aman diulang)
ALTER TABLE customers ADD COLUMN IF NOT EXISTS department text NOT NULL DEFAULT '';
ALTER TABLE customers ADD COLUMN IF NOT EXISTS position text NOT NULL DEFAULT '';
ALTER TABLE partners ADD COLUMN IF NOT EXISTS department text NOT NULL DEFAULT '';   -- v1.14: Departement anggota partner

-- ---------------------------------------------------------------- v1.7: Customer ID (aman diulang)
ALTER TABLE customers ADD COLUMN IF NOT EXISTS customer_id text NOT NULL DEFAULT '';
CREATE INDEX IF NOT EXISTS customers_customer_id_idx ON customers (upper(btrim(customer_id)));
-- v1.8: isi ID Pelanggan yang masih kosong - perusahaan sama = ID sama; perusahaan baru / tanpa perusahaan = MG-xxxxx berikutnya
DO $$
DECLARE r record; n int; cid text;
BEGIN
  SELECT coalesce(max(substring(upper(btrim(customer_id)) from '^MG-([0-9]+)$')::int), 0) INTO n FROM customers;
  FOR r IN SELECT id, company FROM customers WHERE btrim(customer_id) = '' ORDER BY id LOOP
    cid := NULL;
    IF btrim(r.company) <> '' THEN
      SELECT upper(btrim(c.customer_id)) INTO cid FROM customers c
        WHERE lower(btrim(c.company)) = lower(btrim(r.company)) AND btrim(c.customer_id) <> '' ORDER BY c.id LIMIT 1;
    END IF;
    IF cid IS NULL THEN n := n + 1; cid := 'MG-' || lpad(n::text, 5, '0'); END IF;
    UPDATE customers SET customer_id = cid WHERE id = r.id;
  END LOOP;
END $$;

-- ---------------------------------------------------------------- v1.6: divisi team & 2FA (aman diulang, untuk database v1.5 lama)
ALTER TABLE partners ADD COLUMN IF NOT EXISTS division text NOT NULL DEFAULT '';
ALTER TABLE partners ALTER COLUMN division SET DEFAULT '';   -- v1.12: kosong = Partner default
ALTER TABLE threads ADD COLUMN IF NOT EXISTS division text NOT NULL DEFAULT '';
ALTER TABLE users ADD COLUMN IF NOT EXISTS email text NOT NULL DEFAULT '';
ALTER TABLE users ADD COLUMN IF NOT EXISTS twofa text NOT NULL DEFAULT 'FALSE';
ALTER TABLE users ADD COLUMN IF NOT EXISTS twofa_code text NOT NULL DEFAULT '';
ALTER TABLE users ADD COLUMN IF NOT EXISTS reset_code text NOT NULL DEFAULT '';   -- v1.15 lupa password
ALTER TABLE users ADD COLUMN IF NOT EXISTS twofa_sessions text NOT NULL DEFAULT '';

-- ---------------------------------------------------------------- v1.9 / v1.12: daftar Partner (aman diulang)
-- Migrasi SEKALI (selama belum ada Partner default): anggota tanpa Partner = Customer Service (arti lama),
-- Partner dari tabel eskalasi lama, lalu Partner default "DikodeWorks". Setelah itu tidak ada Partner yang diisi ulang,
-- jadi Partner yang dihapus di Dashboard tidak muncul lagi.
DO $$
BEGIN
  IF NOT EXISTS (SELECT 1 FROM mailgate.departments WHERE is_default = 'TRUE') THEN
    UPDATE mailgate.partners SET division = 'Customer Service' WHERE btrim(division) = '';
    IF to_regclass('mailgate.escalation') IS NOT NULL THEN   -- Partner yang dulu dibuat di menu Eskalasi (v1.6 - v1.8)
      EXECUTE 'INSERT INTO mailgate.departments (name) SELECT DISTINCT ON (lower(btrim(division))) btrim(division) FROM mailgate.escalation WHERE btrim(division) <> '''' ORDER BY lower(btrim(division)), id ON CONFLICT DO NOTHING';
    END IF;
    INSERT INTO mailgate.departments (name) VALUES ('DikodeWorks') ON CONFLICT DO NOTHING;
    UPDATE mailgate.departments SET is_default = 'TRUE' WHERE lower(btrim(name)) = 'dikodeworks';
  END IF;
END $$;
-- Partner yang dipakai anggota selalu terdaftar
INSERT INTO departments (name) SELECT DISTINCT ON (lower(btrim(division))) btrim(division) FROM partners
  WHERE btrim(division) <> '' ORDER BY lower(btrim(division)), id ON CONFLICT DO NOTHING;
-- Fitur eskalasi sudah dihapus (Core v2.11 / Dashboard v4.25). Tabel lama tidak dipakai lagi; hapus manual bila tidak perlu:
-- DROP TABLE IF EXISTS mailgate.escalation_log;
-- DROP TABLE IF EXISTS mailgate.escalation;

-- trigger updated_at
DO $$
DECLARE t text;
BEGIN
  FOREACH t IN ARRAY ARRAY['gateway','customers','partners','threads','guest','users','simulasi','service_status','departments'] LOOP
    EXECUTE format('DROP TRIGGER IF EXISTS %I_touch ON mailgate.%I', t, t);
    EXECUTE format('CREATE TRIGGER %I_touch BEFORE UPDATE ON mailgate.%I FOR EACH ROW EXECUTE FUNCTION mailgate.touch_updated_at()', t, t);
  END LOOP;
END $$;

-- ---------------------------------------------------------------- Hak akses
-- Paling sederhana: jalankan file ini SEBAGAI user database yang dipakai credential
-- Postgres di n8n (user itu menjadi pemilik schema & tabel = semua hak, termasuk
-- TRUNCATE untuk Reset data dan ALTER untuk "Perbaiki struktur" di Dashboard).
-- Bila dijalankan oleh user lain, beri hak ke user n8n (ganti n8n_mailgate):
-- CREATE ROLE n8n_mailgate LOGIN PASSWORD '...';            -- bila belum ada
-- GRANT USAGE, CREATE ON SCHEMA mailgate TO n8n_mailgate;
-- GRANT SELECT, INSERT, UPDATE, DELETE, TRUNCATE ON ALL TABLES IN SCHEMA mailgate TO n8n_mailgate;
-- GRANT USAGE, SELECT ON ALL SEQUENCES IN SCHEMA mailgate TO n8n_mailgate;
-- ALTER DEFAULT PRIVILEGES IN SCHEMA mailgate GRANT SELECT, INSERT, UPDATE, DELETE, TRUNCATE ON TABLES TO n8n_mailgate;
-- ALTER DEFAULT PRIVILEGES IN SCHEMA mailgate GRANT USAGE, SELECT ON SEQUENCES TO n8n_mailgate;
-- (Tambah kolom lewat "Perbaiki struktur" butuh user n8n sebagai pemilik tabel;
--  bila tidak, jalankan ulang file ini untuk tabel baru.)

-- Data awal (gateway + admin dashboard): db/mailgate_seed.sql
