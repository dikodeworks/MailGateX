-- ============================================================================
--  MAILGATE - DATA AWAL POSTGRESQL                                     v1.0
-- ----------------------------------------------------------------------------
--  Dijalankan SEKALI setelah db/mailgate_schema.sql pada database baru.
--  MailGate v2 tidak memindahkan data dari Google Sheet: semua tabel mulai
--  kosong, lalu diisi:
--    1. gateway  : akun Gmail gateway + nama pengirim + email admin (alert)
--    2. users    : 1 akun admin untuk login Dashboard v4.0
--  Customers, partners, akun lain, dan simulasi diisi dari Dashboard
--  (Management). Tiket, guest, dan messages diisi otomatis oleh MailGate Core.
--
--  SEBELUM DIJALANKAN: ganti 3 nilai bertanda GANTI di bawah.
--    psql "postgresql://USER:PASS@HOST:5432/DBNAME" -f db/mailgate_seed.sql
--  Aman diulang: baris hanya ditambahkan bila belum ada.
-- ============================================================================
SET client_min_messages = warning;

-- 1. Gateway (1 baris) ------------------------------------------------- GANTI
INSERT INTO mailgate.gateway (gateway_email, gateway_name, admin_email)
SELECT 'customs-tax@altruist-anagata.com', -- server x: alamat Gmail gateway (sama dengan credential Gmail di Core)
       'Tim Support',                      -- nama pengirim email MailGate
       'admin@perusahaan-anda.com'         -- GANTI: email admin penerima alert
WHERE NOT EXISTS (SELECT 1 FROM mailgate.gateway);

-- 2. Admin dashboard ------------------------------------------------------- GANTI
-- Password disimpan sebagai sha256:<hex>; password asli tidak tersimpan di database.
-- Setelah login pertama, ganti password dari Dashboard (Management > Users).
INSERT INTO mailgate.users (username, password, name, role, active, approval, requested_by)
SELECT 'admin',
       'sha256:' || encode(sha256(convert_to('GANTI-PASSWORD-ADMIN', 'UTF8')), 'hex'),   -- GANTI: password admin
       'Admin MailGate', 'admin', 'TRUE', 'approved', 'admin'
WHERE NOT EXISTS (SELECT 1 FROM mailgate.users WHERE lower(username) = 'admin');

-- Cek hasil
SELECT 'gateway' AS tabel, count(*) AS baris FROM mailgate.gateway
UNION ALL SELECT 'users', count(*) FROM mailgate.users;
