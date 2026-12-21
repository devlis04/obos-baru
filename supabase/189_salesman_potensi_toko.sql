-- Potensi dan riwayat halaman toko salesman: unduh nota per kode toko
-- (id_pelanggan), termasuk nota yang rutenya beda dengan rute sales yang login.
-- Satu Run file ini cukup untuk keduanya. RLS transaksi tidak diubah.
-- Daftar kunjungan, cari, gaji, admin, CSV, rincian hari, dan layar lain
-- tetap memakai saringan rute yang lama.
-- Merge tidak menjalankan file ini. SQL Editor → Run. Boleh diulang.
-- Jalankan SETELAH 007_sales_transaksi.sql (RLS nota sales).
-- p_batas: riwayat halaman toko, minimal 5 nota terbaru. Default 2000
-- supaya nota lebih dari 5 tetap tampil. Potensi tetap memakai jendela waktu.

DROP FUNCTION IF EXISTS public.salesman_potensi_toko(text, timestamptz, timestamptz);
DROP FUNCTION IF EXISTS public.salesman_potensi_toko(text, timestamptz, timestamptz, integer);

CREATE OR REPLACE FUNCTION public.salesman_potensi_toko(
  p_id_pelanggan text,
  p_dari timestamptz DEFAULT NULL,
  p_sampai timestamptz DEFAULT NULL,
  p_batas integer DEFAULT 2000
)
RETURNS jsonb
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = public
SET row_security = off
AS $$
DECLARE
  v_rute text;
  v_id text;
  v_isi jsonb;
  v_batas integer;
BEGIN
  IF NOT public.sales_sedang_login() THEN
    RAISE EXCEPTION 'Hanya akun sales yang boleh melihat nota toko ini.';
  END IF;

  v_rute := public.rute_sales_saya();
  v_id := btrim(COALESCE(p_id_pelanggan, ''));
  IF v_rute IS NULL OR v_rute = '' OR v_id = '' OR left(v_id, 3) = 'TMP' THEN
    RETURN '[]'::jsonb;
  END IF;
  IF p_dari IS NOT NULL AND p_sampai IS NOT NULL AND p_sampai < p_dari THEN
    RETURN '[]'::jsonb;
  END IF;
  v_batas := GREATEST(5, LEAST(COALESCE(NULLIF(p_batas, 0), 2000), 2000));

  -- Hanya toko yang saat ini ada di rute sales ini (layar toko).
  -- Nota diambil dari kode toko, bukan dari rute nota.
  IF NOT EXISTS (
    SELECT 1
    FROM public.pelanggan p
    WHERE p.id_pelanggan = v_id
      AND btrim(COALESCE(p.rute, '')) = v_rute
      AND COALESCE(p.aktif, true)
  ) THEN
    RETURN '[]'::jsonb;
  END IF;

  SELECT coalesce(jsonb_agg(q.baris ORDER BY q.waktu_order DESC), '[]'::jsonb)
  INTO v_isi
  FROM (
    SELECT
      t.waktu_order,
      jsonb_build_object(
        'id_transaksi', t.id_transaksi,
        'id_pelanggan', t.id_pelanggan,
        'nama_pelanggan', t.nama_pelanggan,
        'rute', t.rute,
        'status', t.status,
        'pending', t.pending,
        'waktu_order', t.waktu_order,
        'waktu_packed', t.waktu_packed,
        'waktu_actual', t.waktu_actual,
        'transaksi_items', coalesce((
          SELECT jsonb_agg(
            jsonb_build_object(
              'id_barang', i.id_barang,
              'id_grup', i.id_grup,
              'nama_barang', i.nama_barang,
              'qty_order', i.qty_order,
              'harga_jual', i.harga_jual,
              'harga_beli', i.harga_beli,
              'qty_packed', i.qty_packed,
              'qty_actual', i.qty_actual,
              'subtotal_beli_order', i.subtotal_beli_order,
              'min_strat_1', i.min_strat_1,
              'jual_strat_1', i.jual_strat_1,
              'min_strat_2', i.min_strat_2,
              'jual_strat_2', i.jual_strat_2,
              'min_strat_3', i.min_strat_3,
              'jual_strat_3', i.jual_strat_3,
              'min_strat_4', i.min_strat_4,
              'jual_strat_4', i.jual_strat_4,
              'min_strat_5', i.min_strat_5,
              'jual_strat_5', i.jual_strat_5,
              'min_strat_6', i.min_strat_6,
              'jual_strat_6', i.jual_strat_6
            )
            ORDER BY i.nama_barang
          )
          FROM public.transaksi_items i
          WHERE i.id_transaksi = t.id_transaksi
        ), '[]'::jsonb)
      ) AS baris
    FROM public.transaksi t
    WHERE t.id_pelanggan = v_id
      AND (p_dari IS NULL OR t.waktu_order >= p_dari)
      AND (p_sampai IS NULL OR t.waktu_order <= p_sampai)
    ORDER BY t.waktu_order DESC
    LIMIT v_batas
  ) q;

  RETURN coalesce(v_isi, '[]'::jsonb);
END;
$$;

REVOKE ALL ON FUNCTION public.salesman_potensi_toko(text, timestamptz, timestamptz, integer)
  FROM PUBLIC;
REVOKE ALL ON FUNCTION public.salesman_potensi_toko(text, timestamptz, timestamptz, integer)
  FROM anon;
GRANT EXECUTE ON FUNCTION public.salesman_potensi_toko(text, timestamptz, timestamptz, integer)
  TO authenticated, postgres, service_role;

COMMENT ON FUNCTION public.salesman_potensi_toko(text, timestamptz, timestamptz, integer) IS
  'Unduh nota halaman toko per id_pelanggan, termasuk nota rute lain. Potensi (jendela waktu) dan riwayat toko (minimal 5 nota terbaru). Bukan rincian hari.';

NOTIFY pgrst, 'reload schema';
