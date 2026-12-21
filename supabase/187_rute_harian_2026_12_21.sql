-- Kartu harian Senin 21/12/2026 memakai rute yang sudah ada di master.
-- Pindah rute biasanya berlaku besok, jadi Senin masih rute lama.
-- File ini memajukan pindah rute itu ke 21/12/2026 hanya jika rute Selasa
-- 22/12/2026 sudah sama dengan master. Rute sebelum 21/12/2026 tidak diubah,
-- termasuk Selasa 15/12/2026 untuk Benefit minggu 14/12.
-- Tidak mengubah pelanggan. Tidak menulis gaji_minggu_rute. Tidak mengunci minggu.
-- Tidak mengubah fungsi hitungan. Boleh diulang.
-- Jalankan SETELAH 174. Jangan unggah CSV. Jangan jalankan 183.

WITH calon AS (
  SELECT
    p.id_pelanggan,
    btrim(p.rute) AS rute_master
  FROM public.pelanggan p
  WHERE btrim(COALESCE(p.rute, '')) <> ''
    AND btrim(COALESCE(
      public.toko_rute_pada(p.id_pelanggan, DATE '2026-12-21'),
      ''
    )) IS DISTINCT FROM btrim(p.rute)
    AND btrim(COALESCE(
      public.toko_rute_pada(p.id_pelanggan, DATE '2026-12-22'),
      ''
    )) = btrim(p.rute)
)
INSERT INTO public.pelanggan_rute_riwayat (id_pelanggan, rute, berlaku_dari)
SELECT c.id_pelanggan, c.rute_master, DATE '2026-12-21'
FROM calon c
ON CONFLICT (id_pelanggan, berlaku_dari) DO UPDATE
SET rute = EXCLUDED.rute
WHERE public.pelanggan_rute_riwayat.rute IS DISTINCT FROM EXCLUDED.rute;
