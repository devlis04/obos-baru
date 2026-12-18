-- Jadwal kunjungan 2 minggu sekali per toko.
-- frekuensi_minggu 1 = tiap minggu (default); 2 = 2 minggu sekali dengan anchor Senin minggu_awal.
-- Visit%/target toko: toko frekuensi 2 hanya dihitung di minggu on.
-- Jalankan SETELAH 179. Boleh diulang.

ALTER TABLE public.pelanggan
  ADD COLUMN IF NOT EXISTS frekuensi_minggu smallint NOT NULL DEFAULT 1;
ALTER TABLE public.pelanggan
  ADD COLUMN IF NOT EXISTS minggu_awal date;

ALTER TABLE public.pelanggan
  DROP CONSTRAINT IF EXISTS pelanggan_frekuensi_minggu_chk;
ALTER TABLE public.pelanggan
  ADD CONSTRAINT pelanggan_frekuensi_minggu_chk
  CHECK (frekuensi_minggu IN (1, 2));

COMMENT ON COLUMN public.pelanggan.frekuensi_minggu IS
  '1 = tiap minggu; 2 = 2 minggu sekali (pakai minggu_awal).';
COMMENT ON COLUMN public.pelanggan.minggu_awal IS
  'Senin awal minggu on bila frekuensi_minggu = 2.';

UPDATE public.pelanggan
SET frekuensi_minggu = 1
WHERE frekuensi_minggu IS NULL OR frekuensi_minggu NOT IN (1, 2);

CREATE OR REPLACE FUNCTION public.toko_minggu_on(
  p_frekuensi smallint,
  p_minggu_awal date,
  p_hari date
)
RETURNS boolean
LANGUAGE sql
IMMUTABLE
AS $$
  SELECT CASE
    WHEN COALESCE(p_frekuensi, 1) <= 1 THEN true
    WHEN p_minggu_awal IS NULL OR p_hari IS NULL THEN false
    ELSE (
      (
        public.gaji_minggu_senin(p_hari)
        - public.gaji_minggu_senin(p_minggu_awal)
      ) / 7
    ) % 2 = 0
  END;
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
      AND public.toko_minggu_on(p.frekuensi_minggu, p.minggu_awal, p_hari)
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
    )) = v_kode
    AND public.toko_minggu_on(p.frekuensi_minggu, p.minggu_awal, v_senin);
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
    )
    AND public.toko_minggu_on(p.frekuensi_minggu, p.minggu_awal, v_senin);
  RETURN GREATEST(COALESCE(v_n, 0), 0);
END;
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
    AND public.toko_jadwal_pada(p.id_pelanggan, p_hari, p_rute);

  v_m := public._admin_dashboard_capaian(p_rute, p_senin, p_sabtu, v_toko);
  v_h := public._admin_dashboard_capaian(p_rute, p_hari, p_hari, v_toko_hari);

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
    AND public.toko_jadwal_pada(p.id_pelanggan, p_hari, NULL)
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

CREATE OR REPLACE FUNCTION public.admin_dashboard_toko(p_hari date, p_rute text)
RETURNS jsonb
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = public
SET row_security = off
AS $$
DECLARE
  v_hari date;
  v_rute text;
  v_toko jsonb;
BEGIN
  IF NOT public.admin_sedang_login() THEN
    RAISE EXCEPTION 'Hanya akun admin yang boleh masuk web ini.';
  END IF;

  v_hari := COALESCE(p_hari, (timezone('Asia/Jakarta', now()))::date);
  v_rute := nullif(btrim(coalesce(p_rute, '')), '');
  IF v_rute IS NULL THEN
    RAISE EXCEPTION 'Rute sales wajib.';
  END IF;

  WITH kunci AS (
    SELECT btrim(p.id_pelanggan) AS id_pelanggan
    FROM public.pelanggan p
    WHERE public.toko_jadwal_pada(p.id_pelanggan, v_hari, v_rute)
      AND btrim(p.id_pelanggan) <> ''
      AND p.id_pelanggan NOT LIKE 'TMP%'
    UNION
    SELECT btrim(k.id_pelanggan)
    FROM public.kunjungan_sales k
    WHERE btrim(k.rute) = v_rute
      AND k.tanggal = v_hari
      AND btrim(COALESCE(k.id_pelanggan, '')) <> ''
    UNION
    SELECT btrim(t.id_pelanggan)
    FROM public.v_transaksi_hari_label t
    WHERE btrim(t.rute) = v_rute
      AND btrim(COALESCE(t.id_pelanggan, '')) <> ''
      AND t.hari_label = v_hari
  ),
  nota AS (
    SELECT
      t.id_transaksi,
      btrim(t.id_pelanggan) AS id_pelanggan,
      t.nama_pelanggan,
      t.status,
      t.pending,
      t.waktu_order,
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
    WHERE btrim(t.rute) = v_rute
      AND btrim(COALESCE(t.id_pelanggan, '')) <> ''
      AND t.hari_label = v_hari
  ),
  omset AS (
    SELECT
      n.id_transaksi,
      n.id_pelanggan,
      n.nama_pelanggan,
      n.status,
      n.pending,
      n.waktu_order,
      n.punya_packed,
      n.batal_gudang,
      coalesce(sum(i.subtotal_jual_order), 0)::bigint AS jual_order,
      coalesce(sum(i.subtotal_jual_packed) FILTER (
        WHERE n.punya_packed AND NOT n.batal_gudang
      ), 0)::bigint AS jual_packed,
      coalesce(sum(i.subtotal_jual_actual) FILTER (
        WHERE n.status = 'terkirim'
      ), 0)::bigint AS jual_actual,
      coalesce(sum(i.subtotal_beli_order), 0)::bigint AS beli_order,
      coalesce(sum(i.subtotal_beli_packed) FILTER (
        WHERE n.punya_packed AND NOT n.batal_gudang
      ), 0)::bigint AS beli_packed,
      coalesce(sum(i.subtotal_beli_actual) FILTER (
        WHERE n.status = 'terkirim'
      ), 0)::bigint AS beli_actual
    FROM nota n
    JOIN public.v_transaksi_item i ON i.id_transaksi = n.id_transaksi
    GROUP BY
      n.id_transaksi, n.id_pelanggan, n.nama_pelanggan, n.status, n.pending,
      n.waktu_order, n.punya_packed, n.batal_gudang
  ),
  sku_nota AS (
    SELECT
      x.id_transaksi,
      jsonb_agg(x.sku ORDER BY x.sku->>'id_barang') AS sku
    FROM (
      SELECT
        n.id_transaksi,
        jsonb_build_object(
          'id_barang', i.id_barang,
          'nama', max(i.nama_barang),
          'qty', sum(coalesce(i.qty_order, 0))::integer,
          'nilai', sum(coalesce(i.subtotal_jual_order, 0))::bigint,
          'qty_order', sum(coalesce(i.qty_order, 0))::integer,
          'order', sum(coalesce(i.subtotal_jual_order, 0))::bigint,
          'modal_order', sum(coalesce(i.subtotal_beli_order, 0))::bigint,
          'qty_packed', sum(coalesce(i.qty_packed, 0))::integer,
          'packed', sum(coalesce(i.subtotal_jual_packed, 0))::bigint,
          'modal_packed', sum(coalesce(i.subtotal_beli_packed, 0))::bigint,
          'qty_batal', sum(
            CASE
              WHEN o.status = 'batal' THEN coalesce(i.qty_packed, i.qty_order, 0)
              WHEN o.status = 'terkirim'
                THEN greatest(
                  coalesce(i.qty_packed, 0) - coalesce(i.qty_actual, 0),
                  0
                )
              ELSE 0
            END
          )::integer,
          'batal', sum(
            CASE
              WHEN o.status = 'batal' THEN coalesce(i.subtotal_jual_packed, i.subtotal_jual_order, 0)
              WHEN o.status = 'terkirim'
                THEN greatest(
                  coalesce(i.subtotal_jual_packed, 0)
                    - coalesce(i.subtotal_jual_actual, 0),
                  0
                )
              ELSE 0
            END
          )::bigint,
          'qty_actual', sum(coalesce(i.qty_actual, 0))::integer,
          'actual', sum(coalesce(i.subtotal_jual_actual, 0))::bigint,
          'modal_actual', sum(coalesce(i.subtotal_beli_actual, 0))::bigint
        ) AS sku
      FROM nota n
      JOIN omset o ON o.id_transaksi = n.id_transaksi
      JOIN public.v_transaksi_item i ON i.id_transaksi = n.id_transaksi
      GROUP BY n.id_transaksi, i.id_barang
    ) x
    GROUP BY x.id_transaksi
  ),
  sku_toko AS (
    SELECT
      x.id_pelanggan,
      jsonb_agg(
        jsonb_build_object(
          'id_barang', x.id_barang,
          'nama', x.nama_barang,
          'qty', x.qty,
          'nilai', x.nilai
        )
        ORDER BY x.id_barang
      ) AS sku
    FROM (
      SELECT
        n.id_pelanggan,
        i.id_barang,
        max(i.nama_barang) AS nama_barang,
        sum(coalesce(i.qty_order, 0))::integer AS qty,
        sum(coalesce(i.subtotal_jual_order, 0))::bigint AS nilai
      FROM nota n
      JOIN public.v_transaksi_item i ON i.id_transaksi = n.id_transaksi
      GROUP BY n.id_pelanggan, i.id_barang
    ) x
    GROUP BY x.id_pelanggan
  ),
  nota_toko AS (
    SELECT
      o.id_pelanggan,
      jsonb_agg(
        jsonb_build_object(
          'id', o.id_transaksi,
          'rute', v_rute,
          'order', o.jual_order,
          'packed', o.jual_packed,
          'batal', CASE
            WHEN o.status = 'batal' THEN o.jual_packed
            WHEN o.status = 'terkirim'
              THEN greatest(o.jual_packed - o.jual_actual, 0)
            ELSE 0
          END,
          'pending', CASE WHEN o.pending THEN o.jual_packed ELSE 0 END,
          'actual', o.jual_actual,
          'retur', 0,
          'modal_order', o.beli_order,
          'modal_packed', o.beli_packed,
          'modal_pending', CASE WHEN o.pending THEN o.beli_packed ELSE 0 END,
          'modal_actual', o.beli_actual,
          'status', CASE WHEN o.pending THEN 'pending' ELSE o.status END,
          'sku', coalesce(sn.sku, '[]'::jsonb)
        )
        ORDER BY o.id_transaksi
      ) AS nota_list
    FROM omset o
    LEFT JOIN sku_nota sn ON sn.id_transaksi = o.id_transaksi
    GROUP BY o.id_pelanggan
  ),
  visit AS (
    SELECT DISTINCT ON (btrim(k.id_pelanggan))
      btrim(k.id_pelanggan) AS id_pelanggan,
      k.waktu_masuk,
      k.waktu_keluar
    FROM public.kunjungan_sales k
    WHERE btrim(k.rute) = v_rute
      AND k.tanggal = v_hari
    ORDER BY btrim(k.id_pelanggan), k.waktu_masuk NULLS LAST
  ),
  jadwal AS (
    SELECT btrim(p.id_pelanggan) AS id_pelanggan
    FROM public.pelanggan p
    WHERE public.toko_jadwal_pada(p.id_pelanggan, v_hari, v_rute)
      AND p.id_pelanggan NOT LIKE 'TMP%'
  ),
  baris AS (
    SELECT
      k.id_pelanggan,
      coalesce(
        nullif(btrim(p.nama_pelanggan), ''),
        nullif(max(o.nama_pelanggan), ''),
        k.id_pelanggan
      ) AS nama,
      coalesce(sum(o.jual_order), 0)::bigint AS jual_order,
      count(DISTINCT o.id_transaksi)::integer AS n_nota,
      coalesce(sum(o.jual_packed), 0)::bigint AS jual_packed,
      coalesce(sum(
        CASE
          WHEN o.status = 'batal' THEN o.jual_packed
          WHEN o.status = 'terkirim'
            THEN greatest(o.jual_packed - o.jual_actual, 0)
          ELSE 0
        END
      ), 0)::bigint AS jual_batal,
      coalesce(sum(
        CASE WHEN o.pending THEN o.jual_packed ELSE 0 END
      ), 0)::bigint AS jual_pending,
      coalesce(sum(o.jual_actual), 0)::bigint AS jual_actual,
      coalesce(sum(o.beli_order), 0)::bigint AS beli_order,
      coalesce(sum(o.beli_packed), 0)::bigint AS beli_packed,
      coalesce(sum(
        CASE WHEN o.pending THEN o.beli_packed ELSE 0 END
      ), 0)::bigint AS beli_pending,
      coalesce(sum(o.beli_actual), 0)::bigint AS beli_actual,
      CASE
        WHEN bool_or(o.status = 'diproses') THEN 'diproses'
        WHEN bool_or(o.status = 'dikirim' AND NOT o.pending) THEN 'dikirim'
        WHEN bool_or(o.pending) THEN 'pending'
        WHEN bool_or(o.status = 'terkirim') THEN 'terkirim'
        WHEN bool_or(o.status = 'batal') THEN 'batal'
        ELSE '—'
      END AS status,
      v.waktu_masuk,
      v.waktu_keluar,
      (j.id_pelanggan IS NOT NULL) AS jadwal,
      CASE
        WHEN count(o.id_transaksi) > 0
          AND max((o.waktu_order AT TIME ZONE 'Asia/Jakarta')::date) < v_hari
        THEN min((o.waktu_order AT TIME ZONE 'Asia/Jakarta')::date)
      END AS sisa_dari,
      CASE
        WHEN count(o.id_transaksi) FILTER (
          WHERE o.punya_packed AND NOT o.batal_gudang
        ) > 0
          AND min((o.waktu_order AT TIME ZONE 'Asia/Jakarta')::date) FILTER (
            WHERE o.punya_packed AND NOT o.batal_gudang
          ) > v_hari
        THEN min((o.waktu_order AT TIME ZONE 'Asia/Jakarta')::date) FILTER (
          WHERE o.punya_packed AND NOT o.batal_gudang
        )
      END AS tambah_dari,
      (
        j.id_pelanggan IS NULL
        AND count(DISTINCT o.id_transaksi) > 0
        AND (
          max((o.waktu_order AT TIME ZONE 'Asia/Jakarta')::date) IS NULL
          OR max((o.waktu_order AT TIME ZONE 'Asia/Jakarta')::date) >= v_hari
        )
      ) AS extra,
      coalesce(st.sku, '[]'::jsonb) AS sku,
      coalesce(nb.nota_list, '[]'::jsonb) AS nota_list
    FROM kunci k
    LEFT JOIN public.pelanggan p ON p.id_pelanggan = k.id_pelanggan
    LEFT JOIN omset o ON o.id_pelanggan = k.id_pelanggan
    LEFT JOIN visit v ON v.id_pelanggan = k.id_pelanggan
    LEFT JOIN jadwal j ON j.id_pelanggan = k.id_pelanggan
    LEFT JOIN sku_toko st ON st.id_pelanggan = k.id_pelanggan
    LEFT JOIN nota_toko nb ON nb.id_pelanggan = k.id_pelanggan
    GROUP BY
      k.id_pelanggan,
      p.nama_pelanggan,
      v.waktu_masuk,
      v.waktu_keluar,
      j.id_pelanggan,
      st.sku,
      nb.nota_list
  )
  SELECT coalesce(
    jsonb_agg(
      jsonb_build_object(
        'id_pelanggan', b.id_pelanggan,
        'nama', b.nama,
        'rute_pengirim', v_rute,
        'nilai', b.jual_order,
        'nota', b.n_nota,
        'order', b.jual_order,
        'packed', b.jual_packed,
        'batal', b.jual_batal,
        'pending', b.jual_pending,
        'actual', b.jual_actual,
        'modal_order', b.beli_order,
        'modal_packed', b.beli_packed,
        'modal_pending', b.beli_pending,
        'modal_actual', b.beli_actual,
        'retur', 0,
        'status', b.status,
        'visit_masuk', b.waktu_masuk,
        'visit_keluar', b.waktu_keluar,
        'jadwal', b.jadwal,
        'extra', b.extra,
        'sisa_dari', b.sisa_dari,
        'tambah_dari', b.tambah_dari,
        'sku', b.sku,
        'nota_list', b.nota_list
      )
      ORDER BY
        CASE
          WHEN b.jadwal THEN 0
          WHEN b.sisa_dari IS NOT NULL THEN 1
          WHEN b.tambah_dari IS NOT NULL THEN 2
          WHEN b.extra THEN 3
          ELSE 4
        END,
        b.nama,
        b.id_pelanggan
    ),
    '[]'::jsonb
  )
  INTO v_toko
  FROM baris b;

  RETURN jsonb_build_object(
    'hari', v_hari,
    'rute', v_rute,
    'toko', coalesce(v_toko, '[]'::jsonb)
  );
END;
$$;

DROP FUNCTION IF EXISTS public.admin_pelanggan_semua();
DROP FUNCTION IF EXISTS public.admin_pelanggan_simpan(jsonb);
DROP FUNCTION IF EXISTS public.admin_pelanggan_csv(jsonb);

CREATE FUNCTION public.admin_pelanggan_semua()
RETURNS TABLE (
  id_pelanggan text,
  nama_pelanggan text,
  rute text,
  visit text,
  urutan integer,
  latitude double precision,
  longitude double precision,
  aktif boolean,
  frekuensi_minggu smallint,
  minggu_awal date
)
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = public
SET row_security = off
AS $$
BEGIN
  IF NOT public.admin_sedang_login() THEN
    RAISE EXCEPTION 'Hanya akun admin yang boleh masuk web ini.';
  END IF;
  RETURN QUERY
  SELECT
    p.id_pelanggan,
    p.nama_pelanggan,
    p.rute,
    p.visit,
    p.urutan,
    p.latitude,
    p.longitude,
    COALESCE(p.aktif, true),
    COALESCE(p.frekuensi_minggu, 1)::smallint,
    p.minggu_awal
  FROM public.pelanggan p
  WHERE btrim(p.id_pelanggan) <> ''
  ORDER BY COALESCE(p.aktif, true) DESC, lower(p.nama_pelanggan), p.id_pelanggan;
END;
$$;

CREATE FUNCTION public.admin_pelanggan_simpan(p_toko jsonb)
RETURNS TABLE (
  id_pelanggan text,
  nama_pelanggan text,
  rute text,
  visit text,
  urutan integer,
  latitude double precision,
  longitude double precision,
  aktif boolean,
  frekuensi_minggu smallint,
  minggu_awal date
)
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
SET row_security = off
AS $$
DECLARE
  v_id text;
  v_nama text;
  v_rute text;
  v_visit text;
  v_urutan integer;
  v_lat double precision;
  v_lng double precision;
  v_aktif boolean;
  v_frek smallint;
  v_awal date;
BEGIN
  IF NOT public.admin_sedang_login() THEN
    RAISE EXCEPTION 'Hanya akun admin yang boleh masuk web ini.';
  END IF;
  IF p_toko IS NULL OR jsonb_typeof(p_toko) <> 'object' THEN
    RAISE EXCEPTION 'Data pelanggan kosong.';
  END IF;

  v_id := btrim(COALESCE(p_toko->>'id_pelanggan', ''));
  v_nama := upper(btrim(COALESCE(p_toko->>'nama_pelanggan', p_toko->>'nama', '')));
  v_rute := nullif(btrim(COALESCE(p_toko->>'rute', '')), '');
  v_visit := nullif(btrim(COALESCE(p_toko->>'visit', '')), '');
  v_urutan := COALESCE((p_toko->>'urutan')::integer, 0);
  v_lat := NULLIF(btrim(COALESCE(p_toko->>'latitude', '')), '')::double precision;
  v_lng := NULLIF(btrim(COALESCE(p_toko->>'longitude', '')), '')::double precision;
  v_aktif := COALESCE((p_toko->>'aktif')::boolean, true);
  v_frek := COALESCE(NULLIF(btrim(COALESCE(p_toko->>'frekuensi_minggu', '')), '')::smallint, 1);
  v_awal := NULLIF(btrim(COALESCE(p_toko->>'minggu_awal', '')), '')::date;

  IF v_id = '' THEN
    RAISE EXCEPTION 'Id pelanggan wajib diisi.';
  END IF;
  IF v_nama = '' THEN
    RAISE EXCEPTION 'Nama pelanggan wajib diisi.';
  END IF;
  IF NOT EXISTS (
    SELECT 1 FROM public.pelanggan p WHERE lower(p.id_pelanggan) = lower(v_id)
  ) THEN
    RAISE EXCEPTION 'Toko baru hanya dari aplikasi salesman.';
  END IF;
  IF v_rute IS NOT NULL AND NOT EXISTS (
    SELECT 1 FROM public.users u
    WHERE u.peran = 'sales' AND btrim(u.rute) = v_rute
  ) THEN
    RAISE EXCEPTION 'Rute % bukan rute salesman.', v_rute;
  END IF;
  IF v_visit IS NOT NULL AND v_visit NOT IN (
    'Senin', 'Selasa', 'Rabu', 'Kamis', 'Jumat', 'Sabtu', 'Minggu'
  ) THEN
    RAISE EXCEPTION 'Hari visit harus Senin–Minggu.';
  END IF;
  IF v_frek NOT IN (1, 2) THEN
    RAISE EXCEPTION 'Frekuensi minggu harus 1 atau 2.';
  END IF;
  IF v_frek = 1 THEN
    v_awal := NULL;
  ELSE
    IF v_awal IS NULL THEN
      RAISE EXCEPTION 'Minggu awal wajib untuk frekuensi 2 minggu.';
    END IF;
    v_awal := public.gaji_minggu_senin(v_awal);
  END IF;

  UPDATE public.pelanggan p
  SET
    nama_pelanggan = v_nama,
    rute = v_rute,
    visit = v_visit,
    urutan = v_urutan,
    latitude = v_lat,
    longitude = v_lng,
    aktif = v_aktif,
    frekuensi_minggu = v_frek,
    minggu_awal = v_awal
  WHERE lower(p.id_pelanggan) = lower(v_id)
  RETURNING p.id_pelanggan INTO v_id;

  RETURN QUERY
  SELECT
    p.id_pelanggan,
    p.nama_pelanggan,
    p.rute,
    p.visit,
    p.urutan,
    p.latitude,
    p.longitude,
    COALESCE(p.aktif, true),
    COALESCE(p.frekuensi_minggu, 1)::smallint,
    p.minggu_awal
  FROM public.pelanggan p
  WHERE p.id_pelanggan = v_id;
END;
$$;

CREATE FUNCTION public.admin_pelanggan_csv(p_baris jsonb)
RETURNS TABLE (
  baris integer,
  id_pelanggan text,
  aksi text,
  ok boolean,
  pesan text
)
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
SET row_security = off
AS $$
DECLARE
  v_e jsonb;
  v_i integer := 0;
  v_id text;
  v_real text;
  v_hapus boolean;
  v_pakai boolean;
  v_teks text;
  v_set_nama boolean;
  v_set_rute boolean;
  v_set_visit boolean;
  v_set_urutan boolean;
  v_set_lat boolean;
  v_set_lng boolean;
  v_set_aktif boolean;
  v_set_frek boolean;
  v_set_awal boolean;
  v_nama text;
  v_rute text;
  v_visit text;
  v_urutan integer;
  v_lat double precision;
  v_lng double precision;
  v_aktif boolean;
  v_frek smallint;
  v_awal date;
BEGIN
  IF NOT public.admin_sedang_login() THEN
    RAISE EXCEPTION 'Hanya akun admin yang boleh masuk web ini.';
  END IF;
  IF p_baris IS NULL OR jsonb_typeof(p_baris) <> 'array' THEN
    RAISE EXCEPTION 'Data CSV kosong.';
  END IF;
  IF jsonb_array_length(p_baris) > 3000 THEN
    RAISE EXCEPTION 'Maksimal 3000 baris per unggah.';
  END IF;

  FOR v_e IN SELECT value FROM jsonb_array_elements(p_baris)
  LOOP
    v_i := v_i + 1;
    baris := v_i;
    id_pelanggan := btrim(COALESCE(v_e->>'id_pelanggan', ''));
    aksi := '';
    ok := false;
    pesan := '';
    BEGIN
      v_id := id_pelanggan;
      IF v_id = '' THEN
        RAISE EXCEPTION 'Id pelanggan wajib diisi.';
      END IF;
      v_hapus := COALESCE((v_e->>'hapus')::boolean, false);
      SELECT p.id_pelanggan INTO v_real
      FROM public.pelanggan p
      WHERE lower(p.id_pelanggan) = lower(v_id)
      ORDER BY (p.id_pelanggan = v_id) DESC, p.id_pelanggan
      LIMIT 1;
      IF v_real IS NULL THEN
        RAISE EXCEPTION 'Toko baru hanya dari aplikasi salesman.';
      END IF;

      IF v_hapus THEN
        SELECT EXISTS (
          SELECT 1 FROM public.transaksi t WHERE t.id_pelanggan = v_real
        ) OR EXISTS (
          SELECT 1 FROM public.kunjungan_sales k WHERE k.id_pelanggan = v_real
        ) OR EXISTS (
          SELECT 1 FROM public.kunjungan_pengirim k WHERE k.id_pelanggan = v_real
        ) OR EXISTS (
          SELECT 1 FROM public.retur_toko r WHERE r.id_pelanggan = v_real
        ) INTO v_pakai;
        IF v_pakai THEN
          UPDATE public.pelanggan p
          SET aktif = false
          WHERE p.id_pelanggan = v_real;
          aksi := 'nonaktif';
          ok := true;
          pesan := 'Sudah dipakai nota/kunjungan. Tidak dihapus, dinonaktifkan.';
        ELSE
          DELETE FROM public.pelanggan p WHERE p.id_pelanggan = v_real;
          aksi := 'hapus';
          ok := true;
          pesan := 'Dihapus.';
        END IF;
      ELSE
        v_set_nama := false;
        v_set_rute := false;
        v_set_visit := false;
        v_set_urutan := false;
        v_set_lat := false;
        v_set_lng := false;
        v_set_aktif := false;
        v_set_frek := false;
        v_set_awal := false;

        v_nama := upper(btrim(COALESCE(v_e->>'nama_pelanggan', v_e->>'nama', '')));
        IF v_nama <> '' THEN
          v_set_nama := true;
        END IF;

        IF v_e ? 'rute' THEN
          v_teks := btrim(COALESCE(v_e->>'rute', ''));
          IF v_teks IN ('-', '0') THEN
            v_set_rute := true;
            v_rute := NULL;
          ELSIF v_teks <> '' THEN
            IF NOT EXISTS (
              SELECT 1 FROM public.users u
              WHERE u.peran = 'sales' AND btrim(u.rute) = v_teks
            ) THEN
              RAISE EXCEPTION 'Rute % bukan rute salesman.', v_teks;
            END IF;
            v_set_rute := true;
            v_rute := v_teks;
          END IF;
        END IF;

        IF v_e ? 'visit' THEN
          v_teks := btrim(COALESCE(v_e->>'visit', ''));
          IF v_teks IN ('-', '0') THEN
            v_set_visit := true;
            v_visit := NULL;
          ELSIF v_teks <> '' THEN
            IF v_teks NOT IN (
              'Senin', 'Selasa', 'Rabu', 'Kamis', 'Jumat', 'Sabtu', 'Minggu'
            ) THEN
              RAISE EXCEPTION 'Hari visit harus Senin–Minggu.';
            END IF;
            v_set_visit := true;
            v_visit := v_teks;
          END IF;
        END IF;

        IF v_e ? 'urutan' AND nullif(btrim(COALESCE(v_e->>'urutan', '')), '') IS NOT NULL THEN
          v_urutan := (v_e->>'urutan')::integer;
          v_set_urutan := true;
        END IF;
        IF v_e ? 'latitude' AND nullif(btrim(COALESCE(v_e->>'latitude', '')), '') IS NOT NULL THEN
          v_lat := replace(btrim(v_e->>'latitude'), ',', '.')::double precision;
          v_set_lat := true;
        END IF;
        IF v_e ? 'longitude' AND nullif(btrim(COALESCE(v_e->>'longitude', '')), '') IS NOT NULL THEN
          v_lng := replace(btrim(v_e->>'longitude'), ',', '.')::double precision;
          v_set_lng := true;
        END IF;
        IF v_e ? 'aktif' AND nullif(btrim(COALESCE(v_e->>'aktif', '')), '') IS NOT NULL THEN
          v_aktif := (v_e->>'aktif')::boolean;
          v_set_aktif := true;
        END IF;

        IF v_e ? 'frekuensi_minggu'
          AND nullif(btrim(COALESCE(v_e->>'frekuensi_minggu', '')), '') IS NOT NULL THEN
          v_teks := btrim(v_e->>'frekuensi_minggu');
          IF v_teks IN ('-', '0') THEN
            v_frek := 1;
            v_set_frek := true;
            v_awal := NULL;
            v_set_awal := true;
          ELSE
            v_frek := v_teks::smallint;
            IF v_frek NOT IN (1, 2) THEN
              RAISE EXCEPTION 'Frekuensi minggu harus 1 atau 2.';
            END IF;
            v_set_frek := true;
            IF v_frek = 1 THEN
              v_awal := NULL;
              v_set_awal := true;
            END IF;
          END IF;
        END IF;

        IF v_e ? 'minggu_awal' THEN
          v_teks := btrim(COALESCE(v_e->>'minggu_awal', ''));
          IF v_teks IN ('-', '0', '') THEN
            v_awal := NULL;
            v_set_awal := true;
          ELSE
            v_awal := v_teks::date;
            v_awal := public.gaji_minggu_senin(v_awal);
            v_set_awal := true;
          END IF;
        END IF;

        IF v_set_frek AND v_frek = 2 AND NOT v_set_awal THEN
          SELECT p.minggu_awal INTO v_awal
          FROM public.pelanggan p
          WHERE p.id_pelanggan = v_real;
        END IF;
        IF (v_set_frek AND v_frek = 2)
          OR (NOT v_set_frek AND v_set_awal AND v_awal IS NOT NULL
            AND EXISTS (
              SELECT 1 FROM public.pelanggan p
              WHERE p.id_pelanggan = v_real AND COALESCE(p.frekuensi_minggu, 1) = 2
            ))
        THEN
          IF v_awal IS NULL THEN
            RAISE EXCEPTION 'Minggu awal wajib untuk frekuensi 2 minggu.';
          END IF;
        END IF;

        UPDATE public.pelanggan p
        SET
          nama_pelanggan = CASE WHEN v_set_nama THEN v_nama ELSE p.nama_pelanggan END,
          rute = CASE WHEN v_set_rute THEN v_rute ELSE p.rute END,
          visit = CASE WHEN v_set_visit THEN v_visit ELSE p.visit END,
          urutan = CASE WHEN v_set_urutan THEN v_urutan ELSE p.urutan END,
          latitude = CASE WHEN v_set_lat THEN v_lat ELSE p.latitude END,
          longitude = CASE WHEN v_set_lng THEN v_lng ELSE p.longitude END,
          aktif = CASE WHEN v_set_aktif THEN v_aktif ELSE p.aktif END,
          frekuensi_minggu = CASE WHEN v_set_frek THEN v_frek ELSE p.frekuensi_minggu END,
          minggu_awal = CASE
            WHEN v_set_awal THEN v_awal
            WHEN v_set_frek AND v_frek = 1 THEN NULL
            ELSE p.minggu_awal
          END
        WHERE p.id_pelanggan = v_real
          AND (
            (v_set_nama AND p.nama_pelanggan IS DISTINCT FROM v_nama)
            OR (v_set_rute AND p.rute IS DISTINCT FROM v_rute)
            OR (v_set_visit AND p.visit IS DISTINCT FROM v_visit)
            OR (v_set_urutan AND p.urutan IS DISTINCT FROM v_urutan)
            OR (v_set_lat AND p.latitude IS DISTINCT FROM v_lat)
            OR (v_set_lng AND p.longitude IS DISTINCT FROM v_lng)
            OR (v_set_aktif AND p.aktif IS DISTINCT FROM v_aktif)
            OR (v_set_frek AND p.frekuensi_minggu IS DISTINCT FROM v_frek)
            OR (
              (v_set_awal OR (v_set_frek AND v_frek = 1))
              AND p.minggu_awal IS DISTINCT FROM (
                CASE
                  WHEN v_set_awal THEN v_awal
                  WHEN v_set_frek AND v_frek = 1 THEN NULL
                  ELSE p.minggu_awal
                END
              )
            )
          );
        aksi := 'ubah';
        ok := true;
        pesan := 'Diubah.';
      END IF;
    EXCEPTION WHEN OTHERS THEN
      ok := false;
      pesan := SQLERRM;
    END;
    RETURN NEXT;
  END LOOP;
END;
$$;

REVOKE ALL ON FUNCTION public.toko_minggu_on(smallint, date, date) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.toko_minggu_on(smallint, date, date)
  TO authenticated, postgres, service_role;
REVOKE ALL ON FUNCTION public.toko_jadwal_pada(text, date, text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.toko_jadwal_pada(text, date, text)
  TO authenticated, postgres, service_role;
REVOKE ALL ON FUNCTION public.gaji_n_toko_rute(text, date) FROM PUBLIC;
REVOKE ALL ON FUNCTION public.gaji_n_toko_rute(text, date) FROM anon;
GRANT EXECUTE ON FUNCTION public.gaji_n_toko_rute(text, date)
  TO authenticated, postgres, service_role;
REVOKE ALL ON FUNCTION public.gaji_n_toko_semua(date) FROM PUBLIC;
REVOKE ALL ON FUNCTION public.gaji_n_toko_semua(date) FROM anon;
GRANT EXECUTE ON FUNCTION public.gaji_n_toko_semua(date)
  TO authenticated, postgres, service_role;
REVOKE ALL ON FUNCTION public.admin_pelanggan_semua() FROM PUBLIC;
REVOKE ALL ON FUNCTION public.admin_pelanggan_simpan(jsonb) FROM PUBLIC;
REVOKE ALL ON FUNCTION public.admin_pelanggan_csv(jsonb) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.admin_pelanggan_semua()
  TO authenticated, postgres, service_role;
GRANT EXECUTE ON FUNCTION public.admin_pelanggan_simpan(jsonb)
  TO authenticated, postgres, service_role;
GRANT EXECUTE ON FUNCTION public.admin_pelanggan_csv(jsonb)
  TO authenticated, postgres, service_role;
REVOKE ALL ON FUNCTION public.admin_dashboard_toko(date, text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.admin_dashboard_toko(date, text)
  TO authenticated, postgres, service_role;

COMMENT ON FUNCTION public.toko_minggu_on(smallint, date, date) IS
  'True bila toko masuk minggu on (frekuensi 1 selalu; frekuensi 2 tiap 2 minggu dari minggu_awal).';
COMMENT ON FUNCTION public.toko_jadwal_pada(text, date, text) IS
  'Toko terjadwal pada hari: aktif, rute (rolling), hari visit, dan minggu on.';

NOTIFY pgrst, 'reload schema';
