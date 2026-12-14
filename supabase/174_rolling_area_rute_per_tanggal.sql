-- Rolling area: rute toko menurut TANGGAL, bukan rute toko hari ini.
-- Jalankan SETELAH 173. Boleh diulang. Tidak UPDATE data. Minggu yang sudah
-- dikunci (gaji_minggu_patokan / gaji_minggu_rute) tidak berubah: tetap dibaca
-- dari snapshot.
--
-- Aturan:
-- 1. Order dan scan salesman tetap live: pelanggan.rute (tidak disentuh di sini).
-- 2. pelanggan_rute_riwayat (165) tetap berlaku_dari = BESOK saat rute diubah.
-- 3. Pembagi toko, visit mingguan, dan EC mingguan per rute memakai rute toko
--    pada hari SELASA minggu itu (toko_rute_minggu). Pindah rute paling lambat
--    Senin berlaku untuk minggu itu; mulai Selasa berlaku minggu depan.
--    Satu toko hanya dihitung di satu rute per minggu (tidak ganda).
-- 4. Kartu harian dan extra call (toko_jadwal_pada) memakai rute toko pada
--    tanggal yang dinilai.
-- Omset, net, nota, dan kolom rute di nota/kunjungan tidak diubah.

CREATE OR REPLACE FUNCTION public.toko_rute_pada(
  p_id_pelanggan text,
  p_tanggal date
)
RETURNS text
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public
SET row_security = off
AS $$
  SELECT COALESCE(
    (
      SELECT btrim(r.rute)
      FROM public.pelanggan_rute_riwayat r
      WHERE r.id_pelanggan = btrim(COALESCE(p_id_pelanggan, ''))
        AND r.berlaku_dari <= COALESCE(
          p_tanggal,
          (timezone('Asia/Jakarta', clock_timestamp()))::date
        )
      ORDER BY r.berlaku_dari DESC
      LIMIT 1
    ),
    (
      SELECT btrim(r.rute)
      FROM public.pelanggan_rute_riwayat r
      WHERE r.id_pelanggan = btrim(COALESCE(p_id_pelanggan, ''))
      ORDER BY r.berlaku_dari ASC
      LIMIT 1
    ),
    (
      SELECT nullif(btrim(p.rute), '')
      FROM public.pelanggan p
      WHERE p.id_pelanggan = btrim(COALESCE(p_id_pelanggan, ''))
    )
  );
$$;

CREATE OR REPLACE FUNCTION public.toko_rute_minggu(
  p_id_pelanggan text,
  p_senin date
)
RETURNS text
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public
SET row_security = off
AS $$
  SELECT public.toko_rute_pada(
    p_id_pelanggan,
    (
      COALESCE(p_senin, (timezone('Asia/Jakarta', clock_timestamp()))::date)
      - (EXTRACT(ISODOW FROM COALESCE(
          p_senin,
          (timezone('Asia/Jakarta', clock_timestamp()))::date
        ))::integer - 1)
      + 1
    )
  );
$$;

CREATE OR REPLACE FUNCTION public.toko_jadwal_pada(
  p_id_pelanggan text,
  p_hari date,
  p_rute text DEFAULT NULL
)
RETURNS boolean
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public
SET row_security = off
AS $$
  SELECT EXISTS (
    SELECT 1
    FROM public.pelanggan p
    WHERE p.id_pelanggan = btrim(COALESCE(p_id_pelanggan, ''))
      AND COALESCE(p.aktif, true)
      AND (
        p_rute IS NULL
        OR btrim(COALESCE(public.toko_rute_pada(p.id_pelanggan, p_hari), ''))
          = btrim(p_rute)
      )
      AND btrim(COALESCE(p.visit, '')) = public.hari_visit_nama(p_hari)
  );
$$;

CREATE OR REPLACE FUNCTION public.gaji_n_toko_rute(p_rute text, p_senin date)
RETURNS integer
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = public
SET row_security = off
AS $$
DECLARE
  v_n integer;
  v_hari date;
  v_senin date;
  v_kode text;
BEGIN
  v_kode := btrim(COALESCE(p_rute, ''));
  IF v_kode = '' THEN
    RETURN 0;
  END IF;

  v_hari := (timezone('Asia/Jakarta', clock_timestamp()))::date;
  v_senin := public.gaji_minggu_senin(COALESCE(p_senin, v_hari));

  IF v_senin < DATE '2026-10-12' THEN
    SELECT s.n_toko INTO v_n
    FROM public.gaji_toko_rute_snap s
    WHERE s.rute = v_kode;
    IF FOUND THEN
      RETURN GREATEST(COALESCE(v_n, 0), 0);
    END IF;
  END IF;

  SELECT s.toko INTO v_n
  FROM public.gaji_minggu_rute s
  WHERE s.senin = v_senin AND s.rute = v_kode;
  IF FOUND THEN
    RETURN GREATEST(COALESCE(v_n, 0), 0);
  END IF;

  SELECT count(*)::integer INTO v_n
  FROM public.pelanggan p
  WHERE COALESCE(p.aktif, true)
    AND btrim(p.id_pelanggan) <> ''
    AND p.id_pelanggan NOT LIKE 'TMP%'
    AND btrim(COALESCE(
      public.toko_rute_minggu(p.id_pelanggan, v_senin),
      ''
    )) = v_kode;
  RETURN GREATEST(COALESCE(v_n, 0), 0);
END;
$$;

CREATE OR REPLACE FUNCTION public.gaji_n_toko_semua(p_senin date)
RETURNS integer
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = public
SET row_security = off
AS $$
DECLARE
  v_n integer;
  v_hari date;
  v_senin date;
BEGIN
  v_hari := (timezone('Asia/Jakarta', clock_timestamp()))::date;
  v_senin := public.gaji_minggu_senin(COALESCE(p_senin, v_hari));

  IF v_senin < DATE '2026-10-12' THEN
    SELECT coalesce(sum(s.n_toko), 0)::integer INTO v_n
    FROM public.gaji_toko_rute_snap s
    WHERE s.rute IN (
      SELECT btrim(u.rute) FROM public.users u
      WHERE u.peran = 'sales' AND nullif(btrim(u.rute), '') IS NOT NULL
    );
    IF COALESCE(v_n, 0) > 0 THEN
      RETURN v_n;
    END IF;
  END IF;

  SELECT coalesce(sum(s.toko), 0)::integer INTO v_n
  FROM public.gaji_minggu_rute s
  WHERE s.senin = v_senin;
  IF COALESCE(v_n, 0) > 0 THEN
    RETURN v_n;
  END IF;

  SELECT count(*)::integer INTO v_n
  FROM public.pelanggan p
  WHERE COALESCE(p.aktif, true)
    AND btrim(p.id_pelanggan) <> ''
    AND p.id_pelanggan NOT LIKE 'TMP%'
    AND btrim(COALESCE(
      public.toko_rute_minggu(p.id_pelanggan, v_senin),
      ''
    )) IN (
      SELECT btrim(u.rute) FROM public.users u
      WHERE u.peran = 'sales' AND nullif(btrim(u.rute), '') IS NOT NULL
    );
  RETURN GREATEST(COALESCE(v_n, 0), 0);
END;
$$;

CREATE OR REPLACE FUNCTION public._admin_dashboard_capaian(
  p_rute text,
  p_dari date,
  p_sampai date,
  p_toko integer
)
RETURNS jsonb
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public
SET row_security = off
AS $$
  WITH nota AS (
    SELECT
      t.id_transaksi,
      t.id_pelanggan,
      t.status,
      t.hari_label AS hari_buku,
      (t.waktu_order AT TIME ZONE 'Asia/Jakarta')::date AS hari_ketik,
      (
        p_dari IS NOT DISTINCT FROM p_sampai
        OR COALESCE(
          public.toko_rute_minggu(t.id_pelanggan, p_dari),
          btrim(t.rute)
        ) = btrim(t.rute)
      ) AS milik_minggu,
      (
        t.waktu_packed IS NOT NULL
        OR EXISTS (
          SELECT 1
          FROM public.transaksi_items x
          WHERE x.id_transaksi = t.id_transaksi
            AND x.qty_packed IS NOT NULL
        )
      ) AS punya_packed,
      (
        t.status = 'batal'
        AND t.waktu_packed IS NOT NULL
        AND NOT EXISTS (
          SELECT 1
          FROM public.transaksi_items x
          WHERE x.id_transaksi = t.id_transaksi
            AND coalesce(x.qty_packed, 0) > 0
        )
      ) AS batal_gudang
    FROM public.v_transaksi_hari_label t
    WHERE btrim(t.rute) = p_rute
      AND t.hari_label >= p_dari
      AND t.hari_label <= p_sampai
  ),
  nota_batal AS (
    SELECT
      t.id_pelanggan,
      t.hari_label AS hari_buku
    FROM public.v_transaksi_hari_label t
    WHERE t.status = 'batal'
      AND btrim(t.rute) = p_rute
      AND t.hari_label >= p_dari
      AND t.hari_label <= p_sampai
  ),
  uang AS (
    SELECT
      COALESCE(sum(i.subtotal_jual_order), 0)::bigint AS omset_order,
      COALESCE(sum(i.subtotal_beli_order), 0)::bigint AS modal_order,
      COALESCE(sum(i.subtotal_jual_packed) FILTER (
        WHERE n.punya_packed AND NOT n.batal_gudang
      ), 0)::bigint AS omset_kiriman,
      COALESCE(sum(i.subtotal_beli_packed) FILTER (
        WHERE n.punya_packed AND NOT n.batal_gudang
      ), 0)::bigint AS modal_kiriman,
      COALESCE(sum(i.subtotal_jual_actual) FILTER (
        WHERE n.status = 'terkirim'
      ), 0)::bigint AS omset_actual,
      COALESCE(sum(i.subtotal_beli_actual) FILTER (
        WHERE n.status = 'terkirim'
      ), 0)::bigint AS modal_actual
    FROM nota n
    JOIN public.v_transaksi_item i ON i.id_transaksi = n.id_transaksi
  ),
  kirim AS (
    SELECT DISTINCT n.id_transaksi, n.id_pelanggan, n.hari_buku, n.hari_ketik, n.milik_minggu
    FROM nota n
    WHERE n.punya_packed AND NOT n.batal_gudang
  ),
  hitung AS (
    SELECT
      count(DISTINCT n.id_pelanggan) FILTER (
        WHERE n.milik_minggu
          AND btrim(COALESCE(n.id_pelanggan, '')) <> ''
          AND (
            p_dari IS DISTINCT FROM p_sampai
            OR public.toko_jadwal_pada(n.id_pelanggan, n.hari_buku, p_rute)
          )
      )::integer AS ec_order,
      (
        SELECT count(DISTINCT k.id_pelanggan)::integer
        FROM kirim k
        WHERE k.milik_minggu
          AND btrim(COALESCE(k.id_pelanggan, '')) <> ''
          AND (
            p_dari IS DISTINCT FROM p_sampai
            OR public.toko_jadwal_pada(k.id_pelanggan, k.hari_buku, p_rute)
          )
      ) AS ec_kiriman,
      count(DISTINCT n.id_pelanggan) FILTER (
        WHERE n.status = 'terkirim'
          AND n.milik_minggu
          AND btrim(COALESCE(n.id_pelanggan, '')) <> ''
          AND (
            p_dari IS DISTINCT FROM p_sampai
            OR public.toko_jadwal_pada(n.id_pelanggan, n.hari_buku, p_rute)
          )
      )::integer AS ec_actual,
      count(DISTINCT n.id_pelanggan) FILTER (
        WHERE NOT public.toko_jadwal_pada(n.id_pelanggan, n.hari_buku, p_rute)
          AND coalesce(n.hari_ketik, n.hari_buku) >= n.hari_buku
      )::integer AS xc_order,
      (
        SELECT count(DISTINCT k.id_pelanggan)::integer
        FROM kirim k
        WHERE NOT public.toko_jadwal_pada(k.id_pelanggan, k.hari_buku, p_rute)
          AND coalesce(k.hari_ketik, k.hari_buku) >= k.hari_buku
      ) AS xc_kiriman,
      count(DISTINCT n.id_pelanggan) FILTER (
        WHERE n.status = 'terkirim'
          AND NOT public.toko_jadwal_pada(n.id_pelanggan, n.hari_buku, p_rute)
          AND coalesce(n.hari_ketik, n.hari_buku) >= n.hari_buku
      )::integer AS xc_actual,
      (
        SELECT count(DISTINCT b.id_pelanggan)::integer
        FROM nota_batal b
        WHERE NOT public.toko_jadwal_pada(b.id_pelanggan, b.hari_buku, p_rute)
      ) AS xc_batal,
      count(*)::integer AS nota_order,
      (SELECT count(*)::integer FROM kirim) AS nota_kiriman,
      count(*) FILTER (WHERE n.status = 'terkirim')::integer AS nota_actual
    FROM nota n
  ),
  visit AS (
    SELECT count(DISTINCT k.id_pelanggan)::integer AS n
    FROM public.kunjungan_sales k
    WHERE btrim(k.rute) = p_rute
      AND k.tanggal >= p_dari
      AND k.tanggal <= p_sampai
      AND btrim(COALESCE(k.id_pelanggan, '')) <> ''
      AND (
        p_dari IS NOT DISTINCT FROM p_sampai
        OR COALESCE(
          public.toko_rute_minggu(k.id_pelanggan, p_dari),
          btrim(k.rute)
        ) = btrim(k.rute)
      )
  )
  SELECT jsonb_build_object(
    'omset_order', u.omset_order,
    'laba_order', u.omset_order - u.modal_order,
    'omset_kiriman', u.omset_kiriman,
    'laba_kiriman', u.omset_kiriman - u.modal_kiriman,
    'omset_actual', u.omset_actual,
    'laba_actual', u.omset_actual - u.modal_actual,
    'ec_order', e.ec_order,
    'ec_kiriman', e.ec_kiriman,
    'ec_actual', e.ec_actual,
    'xc_order', e.xc_order,
    'xc_kiriman', e.xc_kiriman,
    'xc_actual', e.xc_actual,
    'xc_batal', e.xc_batal,
    'nota_order', e.nota_order,
    'nota_kiriman', e.nota_kiriman,
    'nota_actual', e.nota_actual,
    'visit', v.n,
    'target_visit', GREATEST(p_toko, 1),
    'target_ec', GREATEST(p_toko, 1)
  )
  FROM uang u, hitung e, visit v;
$$;

CREATE OR REPLACE FUNCTION public._admin_dashboard_capaian_semua(
  p_dari date,
  p_sampai date,
  p_toko integer
)
RETURNS jsonb
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public
SET row_security = off
AS $$
  WITH sales AS (
    SELECT btrim(u.rute) AS rute
    FROM public.users u
    WHERE u.peran = 'sales'
      AND nullif(btrim(u.rute), '') IS NOT NULL
  ),
  nota AS (
    SELECT
      t.id_transaksi,
      t.id_pelanggan,
      t.status,
      t.hari_label AS hari_buku,
      btrim(t.rute) AS rute,
      (t.waktu_order AT TIME ZONE 'Asia/Jakarta')::date AS hari_ketik,
      (
        p_dari IS NOT DISTINCT FROM p_sampai
        OR COALESCE(
          public.toko_rute_minggu(t.id_pelanggan, p_dari),
          btrim(t.rute)
        ) = btrim(t.rute)
      ) AS milik_minggu,
      (
        t.waktu_packed IS NOT NULL
        OR EXISTS (
          SELECT 1
          FROM public.transaksi_items x
          WHERE x.id_transaksi = t.id_transaksi
            AND x.qty_packed IS NOT NULL
        )
      ) AS punya_packed,
      (
        t.status = 'batal'
        AND t.waktu_packed IS NOT NULL
        AND NOT EXISTS (
          SELECT 1
          FROM public.transaksi_items x
          WHERE x.id_transaksi = t.id_transaksi
            AND coalesce(x.qty_packed, 0) > 0
        )
      ) AS batal_gudang
    FROM public.v_transaksi_hari_label t
    WHERE btrim(t.rute) IN (SELECT rute FROM sales)
      AND t.hari_label >= p_dari
      AND t.hari_label <= p_sampai
  ),
  nota_batal AS (
    SELECT
      t.id_pelanggan,
      t.hari_label AS hari_buku,
      btrim(t.rute) AS rute
    FROM public.v_transaksi_hari_label t
    WHERE t.status = 'batal'
      AND btrim(t.rute) IN (SELECT rute FROM sales)
      AND t.hari_label >= p_dari
      AND t.hari_label <= p_sampai
  ),
  uang AS (
    SELECT
      COALESCE(sum(i.subtotal_jual_order), 0)::bigint AS omset_order,
      COALESCE(sum(i.subtotal_beli_order), 0)::bigint AS modal_order,
      COALESCE(sum(i.subtotal_jual_packed) FILTER (
        WHERE n.punya_packed AND NOT n.batal_gudang
      ), 0)::bigint AS omset_kiriman,
      COALESCE(sum(i.subtotal_beli_packed) FILTER (
        WHERE n.punya_packed AND NOT n.batal_gudang
      ), 0)::bigint AS modal_kiriman,
      COALESCE(sum(i.subtotal_jual_actual) FILTER (
        WHERE n.status = 'terkirim'
      ), 0)::bigint AS omset_actual,
      COALESCE(sum(i.subtotal_beli_actual) FILTER (
        WHERE n.status = 'terkirim'
      ), 0)::bigint AS modal_actual
    FROM nota n
    JOIN public.v_transaksi_item i ON i.id_transaksi = n.id_transaksi
  ),
  kirim AS (
    SELECT DISTINCT n.id_transaksi, n.id_pelanggan, n.hari_buku, n.rute, n.hari_ketik, n.milik_minggu
    FROM nota n
    WHERE n.punya_packed AND NOT n.batal_gudang
  ),
  hitung AS (
    SELECT
      count(DISTINCT n.id_pelanggan) FILTER (
        WHERE n.milik_minggu
          AND btrim(COALESCE(n.id_pelanggan, '')) <> ''
          AND (
            p_dari IS DISTINCT FROM p_sampai
            OR public.toko_jadwal_pada(n.id_pelanggan, n.hari_buku, n.rute)
          )
      )::integer AS ec_order,
      (
        SELECT count(DISTINCT k.id_pelanggan)::integer
        FROM kirim k
        WHERE k.milik_minggu
          AND btrim(COALESCE(k.id_pelanggan, '')) <> ''
          AND (
            p_dari IS DISTINCT FROM p_sampai
            OR public.toko_jadwal_pada(k.id_pelanggan, k.hari_buku, k.rute)
          )
      ) AS ec_kiriman,
      count(DISTINCT n.id_pelanggan) FILTER (
        WHERE n.status = 'terkirim'
          AND n.milik_minggu
          AND btrim(COALESCE(n.id_pelanggan, '')) <> ''
          AND (
            p_dari IS DISTINCT FROM p_sampai
            OR public.toko_jadwal_pada(n.id_pelanggan, n.hari_buku, n.rute)
          )
      )::integer AS ec_actual,
      count(DISTINCT n.id_pelanggan) FILTER (
        WHERE NOT public.toko_jadwal_pada(n.id_pelanggan, n.hari_buku, n.rute)
          AND coalesce(n.hari_ketik, n.hari_buku) >= n.hari_buku
      )::integer AS xc_order,
      (
        SELECT count(DISTINCT k.id_pelanggan)::integer
        FROM kirim k
        WHERE NOT public.toko_jadwal_pada(k.id_pelanggan, k.hari_buku, k.rute)
          AND coalesce(k.hari_ketik, k.hari_buku) >= k.hari_buku
      ) AS xc_kiriman,
      count(DISTINCT n.id_pelanggan) FILTER (
        WHERE n.status = 'terkirim'
          AND NOT public.toko_jadwal_pada(n.id_pelanggan, n.hari_buku, n.rute)
          AND coalesce(n.hari_ketik, n.hari_buku) >= n.hari_buku
      )::integer AS xc_actual,
      (
        SELECT count(DISTINCT b.id_pelanggan)::integer
        FROM nota_batal b
        WHERE NOT public.toko_jadwal_pada(b.id_pelanggan, b.hari_buku, b.rute)
      ) AS xc_batal,
      count(*)::integer AS nota_order,
      (SELECT count(*)::integer FROM kirim) AS nota_kiriman,
      count(*) FILTER (WHERE n.status = 'terkirim')::integer AS nota_actual
    FROM nota n
  ),
  visit AS (
    SELECT count(DISTINCT k.id_pelanggan)::integer AS n
    FROM public.kunjungan_sales k
    WHERE k.tanggal >= p_dari
      AND k.tanggal <= p_sampai
      AND btrim(k.rute) IN (SELECT rute FROM sales)
      AND btrim(COALESCE(k.id_pelanggan, '')) <> ''
      AND (
        p_dari IS NOT DISTINCT FROM p_sampai
        OR COALESCE(
          public.toko_rute_minggu(k.id_pelanggan, p_dari),
          btrim(k.rute)
        ) = btrim(k.rute)
      )
  )
  SELECT jsonb_build_object(
    'omset_order', u.omset_order,
    'laba_order', u.omset_order - u.modal_order,
    'omset_kiriman', u.omset_kiriman,
    'laba_kiriman', u.omset_kiriman - u.modal_kiriman,
    'omset_actual', u.omset_actual,
    'laba_actual', u.omset_actual - u.modal_actual,
    'ec_order', e.ec_order,
    'ec_kiriman', e.ec_kiriman,
    'ec_actual', e.ec_actual,
    'xc_order', e.xc_order,
    'xc_kiriman', e.xc_kiriman,
    'xc_actual', e.xc_actual,
    'xc_batal', e.xc_batal,
    'nota_order', e.nota_order,
    'nota_kiriman', e.nota_kiriman,
    'nota_actual', e.nota_actual,
    'visit', v.n,
    'target_visit', GREATEST(p_toko, 1),
    'target_ec', GREATEST(p_toko, 1)
  )
  FROM uang u, hitung e, visit v;
$$;

CREATE OR REPLACE FUNCTION public._admin_dashboard_rute(
  p_rute text,
  p_nama text,
  p_email text,
  p_senin date,
  p_sabtu date,
  p_hari date,
  p_nama_hari text
)
RETURNS jsonb
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = public
SET row_security = off
AS $$
DECLARE
  v_omset bigint := 0;
  v_persen numeric := 0;
  v_toko integer := 0;
  v_toko_hari integer := 0;
  v_m jsonb;
  v_h jsonb;
  v_ec_gaji integer;
BEGIN
  SELECT COALESCE(tg.omset, 0), COALESCE(tg.rasio, 0)
  INTO v_omset, v_persen
  FROM public.gaji_target_pada(p_rute, p_senin) tg
  LIMIT 1;

  v_toko := public.gaji_n_toko_rute(p_rute, p_senin);

  SELECT count(*)::integer
  INTO v_toko_hari
  FROM public.pelanggan p
  WHERE COALESCE(p.aktif, true)
    AND btrim(p.id_pelanggan) <> ''
    AND p.id_pelanggan NOT LIKE 'TMP%'
    AND btrim(COALESCE(p.visit, '')) = p_nama_hari
    AND btrim(COALESCE(public.toko_rute_pada(p.id_pelanggan, p_hari), '')) = btrim(p_rute);

  v_m := public._admin_dashboard_capaian(p_rute, p_senin, p_sabtu, v_toko);
  v_h := public._admin_dashboard_capaian(p_rute, p_hari, p_hari, v_toko_hari);

  -- EC Actual minggu selaras Benefit: pakai snapshot bila minggu sudah dikunci.
  SELECT s.ec
  INTO v_ec_gaji
  FROM public.gaji_minggu_rute s
  WHERE s.senin = p_senin
    AND btrim(s.rute) = btrim(p_rute)
  LIMIT 1;
  IF FOUND THEN
    v_m := v_m || jsonb_build_object('ec_actual', COALESCE(v_ec_gaji, 0));
  END IF;

  RETURN jsonb_build_object(
    'rute', p_rute,
    'nama', p_nama,
    'target_omset', v_omset,
    'target_persen', v_persen,
    'minggu', v_m,
    'hari', v_h
  );
END;
$$;

CREATE OR REPLACE FUNCTION public._admin_dashboard_jumlah(
  p_rute jsonb,
  p_senin date,
  p_sabtu date,
  p_hari date,
  p_nama_hari text
)
RETURNS jsonb
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = public
SET row_security = off
AS $$
DECLARE
  v_omset bigint := 0;
  v_bobot numeric := 0;
  v_persen numeric := 0;
  v_n integer := 0;
  v_toko integer := 0;
  v_toko_hari integer := 0;
  v_m jsonb;
  v_h jsonb;
  el jsonb;
  v_ec_gaji integer;
BEGIN
  FOR el IN SELECT jsonb_array_elements(COALESCE(p_rute, '[]'::jsonb))
  LOOP
    v_n := v_n + 1;
    v_omset := v_omset + COALESCE((el ->> 'target_omset')::bigint, 0);
    v_bobot := v_bobot
      + COALESCE((el ->> 'target_omset')::numeric, 0)
      * COALESCE((el ->> 'target_persen')::numeric, 0);
    v_persen := v_persen + COALESCE((el ->> 'target_persen')::numeric, 0);
  END LOOP;

  IF v_omset > 0 THEN
    v_persen := v_bobot / v_omset;
  ELSIF v_n > 0 THEN
    v_persen := v_persen / v_n;
  ELSE
    v_persen := 0;
  END IF;

  v_toko := public.gaji_n_toko_semua(p_senin);

  SELECT count(*)::integer
  INTO v_toko_hari
  FROM public.pelanggan p
  WHERE COALESCE(p.aktif, true)
    AND btrim(p.id_pelanggan) <> ''
    AND p.id_pelanggan NOT LIKE 'TMP%'
    AND btrim(COALESCE(p.visit, '')) = p_nama_hari
    AND btrim(COALESCE(public.toko_rute_pada(p.id_pelanggan, p_hari), '')) IN (
      SELECT btrim(u.rute) FROM public.users u
      WHERE u.peran = 'sales' AND nullif(btrim(u.rute), '') IS NOT NULL
    );

  v_m := public._admin_dashboard_capaian_semua(p_senin, p_sabtu, v_toko);
  v_h := public._admin_dashboard_capaian_semua(p_hari, p_hari, v_toko_hari);

  IF EXISTS (
    SELECT 1 FROM public.gaji_minggu_rute s WHERE s.senin = p_senin
  ) THEN
    SELECT COALESCE(sum(s.ec), 0)::integer
    INTO v_ec_gaji
    FROM public.gaji_minggu_rute s
    WHERE s.senin = p_senin;
    v_m := v_m || jsonb_build_object('ec_actual', COALESCE(v_ec_gaji, 0));
  END IF;

  RETURN jsonb_build_object(
    'rute', '',
    'nama', 'Total',
    'target_omset', v_omset,
    'target_persen', v_persen,
    'minggu', v_m,
    'hari', v_h
  );
END;
$$;

REVOKE ALL ON FUNCTION public.toko_rute_pada(text, date) FROM PUBLIC;
REVOKE ALL ON FUNCTION public.toko_rute_pada(text, date) FROM anon;
GRANT EXECUTE ON FUNCTION public.toko_rute_pada(text, date)
  TO authenticated, postgres, service_role;
REVOKE ALL ON FUNCTION public.toko_rute_minggu(text, date) FROM PUBLIC;
REVOKE ALL ON FUNCTION public.toko_rute_minggu(text, date) FROM anon;
GRANT EXECUTE ON FUNCTION public.toko_rute_minggu(text, date)
  TO authenticated, postgres, service_role;

COMMENT ON FUNCTION public.toko_rute_pada(text, date) IS
  'Rute toko pada tanggal (pelanggan_rute_riwayat, berlaku_dari <= tanggal).';
COMMENT ON FUNCTION public.toko_rute_minggu(text, date) IS
  'Rute toko untuk pembagi/visit/EC mingguan: rute pada hari Selasa minggu itu.';
COMMENT ON FUNCTION public._admin_dashboard_capaian(text, date, date, integer) IS
  'Visit/EC mingguan hanya untuk toko yang rutenya (toko_rute_minggu) = rute ini.';

NOTIFY pgrst, 'reload schema';
