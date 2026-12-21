-- Peta pengirim ke tiga rute salesman sisa.
-- SBGS01 → SBGP01, SBGS02 → SBGP02, SBGS03 → SBGP03.
-- Nota tidak menyimpan pengirim: kartu/scan/setoran JOIN rute_peta dari transaksi.rute.
-- Seed lama: SBGS01+SBGS02 → SBGP01, SBGS03+SBGS04 → SBGP02 (dua sales satu mobil).
-- 1) UPDATE rute_peta tiga baris itu.
-- 2) UPDATE transaksi.rute nota sisa (Actual kosong) toko yang master-nya
--    SBGS01/SBGS02/SBGS03 supaya ikut pengirim baru. Termasuk TK YUDI / TK KEIRA.
-- Status, qty, Actual, pending tidak diubah. Tidak batal nota.
-- Master pelanggan tidak diubah (190 sudah TK YUDI → SBGS01, TK KEIRA → SBGS02).
-- Rute_peta SBGS04–SBGS08 tidak dihapus.
-- Merge / agen tidak menjalankan file ini. SQL Editor → Run. Boleh diulang.
-- Jalankan SETELAH 025 (tabel rute_peta) dan 190 (rute YUDI/KEIRA).
-- Jangan unggah CSV. Jangan Run 183. Jangan batal nota.

-- Bagian A. Peta sekarang vs tujuan, akun, master YUDI/KEIRA.

SELECT
  rp.rute_sales,
  rp.rute_pengirim AS pengirim_sekarang,
  CASE btrim(rp.rute_sales)
    WHEN 'SBGS01' THEN 'SBGP01'
    WHEN 'SBGS02' THEN 'SBGP02'
    WHEN 'SBGS03' THEN 'SBGP03'
    ELSE rp.rute_pengirim
  END AS pengirim_tujuan,
  (btrim(rp.rute_sales) IN ('SBGS01', 'SBGS02', 'SBGS03')
    AND btrim(rp.rute_pengirim) IS DISTINCT FROM
      CASE btrim(rp.rute_sales)
        WHEN 'SBGS01' THEN 'SBGP01'
        WHEN 'SBGS02' THEN 'SBGP02'
        WHEN 'SBGS03' THEN 'SBGP03'
      END) AS peta_akan_diubah
FROM public.rute_peta rp
ORDER BY rp.rute_sales;

SELECT
  u.peran,
  btrim(u.rute) AS rute,
  u.nama,
  u.email,
  COALESCE(u.aktif, true) AS aktif
FROM public.users u
WHERE (u.peran = 'sales' AND btrim(u.rute) IN ('SBGS01', 'SBGS02', 'SBGS03'))
   OR (u.peran = 'pengirim'
       AND regexp_replace(upper(btrim(COALESCE(u.rute, ''))), '[DH]$', '')
         IN ('SBGP01', 'SBGP02', 'SBGP03'))
ORDER BY u.peran, btrim(u.rute), u.nama;

SELECT
  p.id_pelanggan,
  p.nama_pelanggan,
  p.rute,
  p.aktif,
  (btrim(p.nama_pelanggan) = 'TK YUDI' AND btrim(p.rute) = 'SBGS01')
    OR (btrim(p.nama_pelanggan) = 'TK KEIRA' AND btrim(p.rute) = 'SBGS02')
    AS master_sudah_benar
FROM public.pelanggan p
WHERE btrim(p.nama_pelanggan) IN ('TK YUDI', 'TK KEIRA')
ORDER BY p.nama_pelanggan, p.id_pelanggan;

-- Bagian B. Nota sisa (Actual kosong) toko rute SBGS01/02/03, plus YUDI/KEIRA.
-- Kartu pengirim memakai transaksi.rute → rute_peta, bukan rute master.

SELECT
  t.id_transaksi,
  t.id_pelanggan,
  t.nama_pelanggan,
  t.rute AS rute_nota,
  btrim(p.rute) AS rute_master,
  rp_nota.rute_pengirim AS pengirim_dari_nota,
  CASE btrim(COALESCE(p.rute, ''))
    WHEN 'SBGS01' THEN 'SBGP01'
    WHEN 'SBGS02' THEN 'SBGP02'
    WHEN 'SBGS03' THEN 'SBGP03'
    ELSE rp_nota.rute_pengirim
  END AS pengirim_tujuan,
  t.status,
  t.pending,
  t.waktu_packed IS NOT NULL AS sudah_pack,
  (t.waktu_order AT TIME ZONE 'Asia/Jakarta')::date AS hari_ketik,
  (btrim(COALESCE(t.rute, '')) IS DISTINCT FROM btrim(COALESCE(p.rute, ''))
    AND btrim(COALESCE(p.rute, '')) IN ('SBGS01', 'SBGS02', 'SBGS03'))
    AS nota_akan_dipindah
FROM public.transaksi t
LEFT JOIN public.pelanggan p ON p.id_pelanggan = t.id_pelanggan
LEFT JOIN public.rute_peta rp_nota ON rp_nota.rute_sales = btrim(t.rute)
WHERE t.waktu_actual IS NULL
  AND NOT (t.status = 'batal' AND t.waktu_packed IS NULL)
  AND (
    btrim(COALESCE(p.rute, '')) IN ('SBGS01', 'SBGS02', 'SBGS03')
    OR btrim(COALESCE(t.nama_pelanggan, '')) IN ('TK YUDI', 'TK KEIRA')
    OR t.id_pelanggan IN (
      SELECT x.id_pelanggan
      FROM public.pelanggan x
      WHERE btrim(x.nama_pelanggan) IN ('TK YUDI', 'TK KEIRA')
    )
  )
ORDER BY t.nama_pelanggan, t.id_transaksi;

-- Bagian C. Tulis peta + pindah rute nota sisa. Tidak membatalkan nota.

DO $$
DECLARE
  v_n_yudi integer;
  v_n_keira integer;
  v_rute_yudi text;
  v_rute_keira text;
  v_nota integer;
  v_peta integer;
BEGIN
  IF to_regclass('public.rute_peta') IS NULL THEN
    RAISE EXCEPTION 'Tabel public.rute_peta tidak ada. Jalankan 025 dulu.';
  END IF;

  IF NOT EXISTS (
    SELECT 1 FROM public.users u
    WHERE u.peran = 'sales' AND btrim(u.rute) = 'SBGS01'
  ) THEN
    RAISE EXCEPTION 'Rute SBGS01 bukan rute salesman.';
  END IF;
  IF NOT EXISTS (
    SELECT 1 FROM public.users u
    WHERE u.peran = 'sales' AND btrim(u.rute) = 'SBGS02'
  ) THEN
    RAISE EXCEPTION 'Rute SBGS02 bukan rute salesman.';
  END IF;
  IF NOT EXISTS (
    SELECT 1 FROM public.users u
    WHERE u.peran = 'sales' AND btrim(u.rute) = 'SBGS03'
  ) THEN
    RAISE EXCEPTION 'Rute SBGS03 bukan rute salesman.';
  END IF;

  IF NOT EXISTS (
    SELECT 1 FROM public.users u
    WHERE u.peran = 'pengirim'
      AND regexp_replace(upper(btrim(COALESCE(u.rute, ''))), '[DH]$', '') = 'SBGP01'
  ) THEN
    RAISE EXCEPTION 'Tidak ada akun pengirim grup SBGP01.';
  END IF;
  IF NOT EXISTS (
    SELECT 1 FROM public.users u
    WHERE u.peran = 'pengirim'
      AND regexp_replace(upper(btrim(COALESCE(u.rute, ''))), '[DH]$', '') = 'SBGP02'
  ) THEN
    RAISE EXCEPTION 'Tidak ada akun pengirim grup SBGP02.';
  END IF;
  IF NOT EXISTS (
    SELECT 1 FROM public.users u
    WHERE u.peran = 'pengirim'
      AND regexp_replace(upper(btrim(COALESCE(u.rute, ''))), '[DH]$', '') = 'SBGP03'
  ) THEN
    RAISE EXCEPTION 'Tidak ada akun pengirim grup SBGP03.';
  END IF;

  SELECT count(*), min(btrim(p.rute))
  INTO v_n_yudi, v_rute_yudi
  FROM public.pelanggan p
  WHERE btrim(p.nama_pelanggan) = 'TK YUDI';

  SELECT count(*), min(btrim(p.rute))
  INTO v_n_keira, v_rute_keira
  FROM public.pelanggan p
  WHERE btrim(p.nama_pelanggan) = 'TK KEIRA';

  IF v_n_yudi = 0 THEN
    RAISE EXCEPTION 'Toko TK YUDI tidak ada. Jangan lanjut.';
  END IF;
  IF v_n_yudi <> 1 THEN
    RAISE EXCEPTION
      'Nama TK YUDI harus tepat 1 baris, sekarang %.',
      v_n_yudi;
  END IF;
  IF v_rute_yudi IS DISTINCT FROM 'SBGS01' THEN
    RAISE EXCEPTION
      'TK YUDI masih rute %. Jalankan 190 dulu (master → SBGS01).',
      v_rute_yudi;
  END IF;

  IF v_n_keira = 0 THEN
    RAISE EXCEPTION 'Toko TK KEIRA tidak ada. Jangan lanjut.';
  END IF;
  IF v_n_keira <> 1 THEN
    RAISE EXCEPTION
      'Nama TK KEIRA harus tepat 1 baris, sekarang %.',
      v_n_keira;
  END IF;
  IF v_rute_keira IS DISTINCT FROM 'SBGS02' THEN
    RAISE EXCEPTION
      'TK KEIRA masih rute %. Jalankan 190 dulu (master → SBGS02).',
      v_rute_keira;
  END IF;

  UPDATE public.transaksi t
  SET rute = btrim(p.rute)
  FROM public.pelanggan p
  WHERE t.id_pelanggan = p.id_pelanggan
    AND btrim(COALESCE(p.rute, '')) IN ('SBGS01', 'SBGS02', 'SBGS03')
    AND t.waktu_actual IS NULL
    AND NOT (t.status = 'batal' AND t.waktu_packed IS NULL)
    AND btrim(COALESCE(t.rute, '')) IS DISTINCT FROM btrim(p.rute);
  GET DIAGNOSTICS v_nota = ROW_COUNT;

  INSERT INTO public.rute_peta (rute_sales, rute_pengirim) VALUES
    ('SBGS01', 'SBGP01'),
    ('SBGS02', 'SBGP02'),
    ('SBGS03', 'SBGP03')
  ON CONFLICT (rute_sales) DO UPDATE
  SET rute_pengirim = EXCLUDED.rute_pengirim
  WHERE public.rute_peta.rute_pengirim IS DISTINCT FROM EXCLUDED.rute_pengirim;
  GET DIAGNOSTICS v_peta = ROW_COUNT;

  RAISE NOTICE 'Nota sisa rute dipindah ke master SBGS01/02/03: %', v_nota;
  RAISE NOTICE 'Baris rute_peta ditulis ulang: %', v_peta;
END;
$$;

-- Bagian D. Peta dan nota sisa sesudah Run.

SELECT
  rp.rute_sales,
  rp.rute_pengirim,
  (btrim(rp.rute_sales) = 'SBGS01' AND btrim(rp.rute_pengirim) = 'SBGP01')
    OR (btrim(rp.rute_sales) = 'SBGS02' AND btrim(rp.rute_pengirim) = 'SBGP02')
    OR (btrim(rp.rute_sales) = 'SBGS03' AND btrim(rp.rute_pengirim) = 'SBGP03')
    AS tiga_rute_benar
FROM public.rute_peta rp
ORDER BY rp.rute_sales;

SELECT
  t.id_transaksi,
  t.id_pelanggan,
  t.nama_pelanggan,
  t.rute AS rute_nota,
  btrim(p.rute) AS rute_master,
  u.nama AS salesman_nota,
  rp.rute_pengirim,
  t.status,
  t.pending,
  t.waktu_packed IS NOT NULL AS sudah_pack,
  t.waktu_actual IS NULL AS actual_kosong
FROM public.transaksi t
LEFT JOIN public.pelanggan p ON p.id_pelanggan = t.id_pelanggan
LEFT JOIN public.users u
  ON u.peran = 'sales' AND btrim(u.rute) = btrim(t.rute)
LEFT JOIN public.rute_peta rp ON rp.rute_sales = btrim(t.rute)
WHERE t.waktu_actual IS NULL
  AND NOT (t.status = 'batal' AND t.waktu_packed IS NULL)
  AND (
    btrim(COALESCE(p.rute, '')) IN ('SBGS01', 'SBGS02', 'SBGS03')
    OR btrim(COALESCE(t.nama_pelanggan, '')) IN ('TK YUDI', 'TK KEIRA')
    OR t.id_pelanggan IN (
      SELECT x.id_pelanggan
      FROM public.pelanggan x
      WHERE btrim(x.nama_pelanggan) IN ('TK YUDI', 'TK KEIRA')
    )
  )
ORDER BY t.nama_pelanggan, t.id_transaksi;
