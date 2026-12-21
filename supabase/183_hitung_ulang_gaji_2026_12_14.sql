-- Hitung ulang snapshot Benefit minggu 14–19/12/2026.
-- JANGAN jalankan otomatis. JANGAN jalankan bersama 182.
-- Jalankan HANYA jika:
--   1. SQL 182 sudah di-Run,
--   2. minggu 2026-12-14 sudah ada di gaji_minggu_rute (sudah dikunci),
--   3. Devi meminta angka minggu itu dihitung ulang.
--
-- Tidak menghapus baris. Tidak mengubah gaji_minggu_patokan.
-- Tidak mengubah omset, rasio, atau omset_actual.
-- Yang diperbarui: toko, visit, ec.
--
-- Penyebut dihitung ulang langsung dari pelanggan, bukan dari
-- gaji_n_toko_rute. Fungsi itu, jika minggu sudah dikunci, mengembalikan
-- angka snapshot lama dan tidak menghitung ulang toko minggu on.
--
-- Langkah:
--   A. Jalankan hanya blok PRATINJAU.
--   B. Jika angka baru sudah sesuai, buka komentar BLOK UPDATE lalu jalankan.
--   C. Buka lagi dialog Benefit minggu 14/12.

-- ========== PRATINJAU (aman, hanya baca) ==========
WITH toko_baru AS (
  SELECT
    s.rute,
    count(p.id_pelanggan)::integer AS n
  FROM public.gaji_minggu_rute s
  LEFT JOIN public.pelanggan p
    ON COALESCE(p.aktif, true)
   AND btrim(p.id_pelanggan) <> ''
   AND p.id_pelanggan NOT LIKE 'TMP%'
   AND btrim(COALESCE(
     public.toko_rute_minggu(p.id_pelanggan, s.senin),
     ''
   )) = btrim(s.rute)
   AND public.toko_minggu_on(p.frekuensi_minggu, p.minggu_awal, s.senin)
  WHERE s.senin = DATE '2026-12-14'
  GROUP BY s.rute
)
SELECT
  s.rute,
  s.nama,
  s.toko AS toko_kunci,
  t.n AS toko_baru,
  s.visit AS visit_kunci,
  COALESCE((c.cap->>'visit')::integer, 0) AS visit_baru,
  s.ec AS ec_kunci,
  COALESCE((c.cap->>'ec_actual')::integer, 0) AS ec_baru
FROM public.gaji_minggu_rute s
JOIN toko_baru t ON t.rute = s.rute
CROSS JOIN LATERAL (
  SELECT public._admin_dashboard_capaian(
    s.rute,
    s.senin,
    s.senin + 5,
    GREATEST(t.n, 1)
  ) AS cap
) c
WHERE s.senin = DATE '2026-12-14'
ORDER BY s.rute;

-- ========== BLOK UPDATE ==========
-- Hapus tanda komentar pembungkus hanya setelah pratinjau dicek.
-- BEGIN;
--
-- WITH toko_baru AS (
--   SELECT
--     s.rute,
--     count(p.id_pelanggan)::integer AS n
--   FROM public.gaji_minggu_rute s
--   LEFT JOIN public.pelanggan p
--     ON COALESCE(p.aktif, true)
--    AND btrim(p.id_pelanggan) <> ''
--    AND p.id_pelanggan NOT LIKE 'TMP%'
--    AND btrim(COALESCE(
--      public.toko_rute_minggu(p.id_pelanggan, s.senin),
--      ''
--    )) = btrim(s.rute)
--    AND public.toko_minggu_on(p.frekuensi_minggu, p.minggu_awal, s.senin)
--   WHERE s.senin = DATE '2026-12-14'
--   GROUP BY s.rute
-- )
-- UPDATE public.gaji_minggu_rute s
-- SET
--   toko = GREATEST(t.n, 0),
--   visit = COALESCE((
--     public._admin_dashboard_capaian(s.rute, s.senin, s.senin + 5, GREATEST(t.n, 1))
--     ->>'visit'
--   )::integer, 0),
--   ec = COALESCE((
--     public._admin_dashboard_capaian(s.rute, s.senin, s.senin + 5, GREATEST(t.n, 1))
--     ->>'ec_actual'
--   )::integer, 0)
-- FROM toko_baru t
-- WHERE s.senin = DATE '2026-12-14'
--   AND t.rute = s.rute;
--
-- COMMIT;
