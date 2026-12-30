-- Patokan EC %, Insentif, Net % boleh 0.
-- Simpan patokan (admin_gaji_setelan_simpan) tidak memaksa minimal 1 / 80.
-- CHECK gaji_setelan.ec_target dan net_min: > 0 → >= 0.
-- HP salesman: EC % / Net % 0 tidak diangkat jadi 1.
-- Insentif 0 sudah diizinkan sebelumnya.
-- Jangan UPDATE pelanggan. Jangan Run 183. Snapshot 21/12 tidak diubah.
-- Jalankan SETELAH 167. Boleh diulang. Merge tidak menjalankan SQL.

DO $$
DECLARE
  r record;
BEGIN
  FOR r IN
    SELECT c.conname
    FROM pg_constraint c
    JOIN pg_class t ON t.oid = c.conrelid
    JOIN pg_namespace n ON n.oid = t.relnamespace
    WHERE n.nspname = 'public'
      AND t.relname = 'gaji_setelan'
      AND c.contype = 'c'
      AND (
        pg_get_constraintdef(c.oid) ILIKE '%ec_target%'
        OR pg_get_constraintdef(c.oid) ILIKE '%net_min%'
      )
  LOOP
    EXECUTE format('ALTER TABLE public.gaji_setelan DROP CONSTRAINT %I', r.conname);
  END LOOP;
END;
$$;

ALTER TABLE public.gaji_setelan
  ADD CONSTRAINT gaji_setelan_ec_target_chk CHECK (ec_target >= 0);
ALTER TABLE public.gaji_setelan
  ADD CONSTRAINT gaji_setelan_net_min_chk CHECK (net_min >= 0);

COMMENT ON COLUMN public.gaji_setelan.ec_target IS
  'Target EC %. 0 = Ben. EC 0.';
COMMENT ON COLUMN public.gaji_setelan.net_min IS
  'Syarat minimum net% untuk insentif. 0 = tidak ada batas bawah.';
COMMENT ON COLUMN public.gaji_setelan.insentif IS
  'Plafon benefit insentif. 0 = insentif 0.';

CREATE OR REPLACE FUNCTION public.admin_gaji_setelan_simpan(
  p_bop_mobil bigint,
  p_ongkir_semua bigint,
  p_sales_net bigint,
  p_sales_visit bigint,
  p_sales_ec bigint,
  p_pengirim bigint,
  p_gudang bigint,
  p_gudang_slot integer,
  p_admin bigint,
  p_omset_semua bigint,
  p_rasio_sales numeric,
  p_visit_target numeric,
  p_ec_target numeric,
  p_insentif bigint,
  p_net_min numeric
)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
SET row_security = off
AS $$
BEGIN
  IF NOT public.admin_sedang_login() THEN
    RAISE EXCEPTION 'Hanya akun admin yang boleh masuk web ini.';
  END IF;
  INSERT INTO public.gaji_setelan (
    id, bop_mobil, ongkir_semua, sales_net, sales_visit, sales_ec,
    pengirim, gudang, gudang_slot, admin, omset_semua, rasio_sales,
    visit_target, ec_target, insentif, net_min
  )
  VALUES (
    1, GREATEST(p_bop_mobil, 0), GREATEST(p_ongkir_semua, 0),
    GREATEST(p_sales_net, 0), GREATEST(p_sales_visit, 0),
    GREATEST(p_sales_ec, 0), GREATEST(p_pengirim, 0),
    GREATEST(p_gudang, 0), GREATEST(p_gudang_slot, 1), GREATEST(p_admin, 0),
    GREATEST(p_omset_semua, 0), GREATEST(p_rasio_sales, 0),
    GREATEST(COALESCE(p_visit_target, 100), 1),
    GREATEST(COALESCE(p_ec_target, 0), 0),
    GREATEST(COALESCE(p_insentif, 0), 0),
    GREATEST(COALESCE(p_net_min, 0), 0)
  )
  ON CONFLICT (id) DO UPDATE SET
    bop_mobil = EXCLUDED.bop_mobil,
    ongkir_semua = EXCLUDED.ongkir_semua,
    sales_net = EXCLUDED.sales_net,
    sales_visit = EXCLUDED.sales_visit,
    sales_ec = EXCLUDED.sales_ec,
    pengirim = EXCLUDED.pengirim,
    gudang = EXCLUDED.gudang,
    gudang_slot = EXCLUDED.gudang_slot,
    admin = EXCLUDED.admin,
    omset_semua = EXCLUDED.omset_semua,
    rasio_sales = EXCLUDED.rasio_sales,
    visit_target = EXCLUDED.visit_target,
    ec_target = EXCLUDED.ec_target,
    insentif = EXCLUDED.insentif,
    net_min = EXCLUDED.net_min;
END;
$$;

REVOKE ALL ON FUNCTION public.admin_gaji_setelan_simpan(
  bigint, bigint, bigint, bigint, bigint, bigint, bigint, integer, bigint,
  bigint, numeric, numeric, numeric, bigint, numeric
) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.admin_gaji_setelan_simpan(
  bigint, bigint, bigint, bigint, bigint, bigint, bigint, integer, bigint,
  bigint, numeric, numeric, numeric, bigint, numeric
) TO authenticated, postgres, service_role;

-- HP: EC % / Insentif / Net % 0 tidak diangkat.
DROP FUNCTION IF EXISTS public.salesman_gaji_minggu(date);

CREATE FUNCTION public.salesman_gaji_minggu(p_senin date DEFAULT NULL)
RETURNS TABLE (
  senin date,
  sabtu date,
  rute text,
  nama text,
  rasio_actual numeric,
  rasio_target numeric,
  pct_rasio numeric,
  net_actual bigint,
  net_target bigint,
  pct_net numeric,
  omset_actual bigint,
  omset_target bigint,
  pct_omset numeric,
  ben_omset bigint,
  ben_insentif bigint,
  ec integer,
  ec_target integer,
  pct_ec numeric,
  ben_ec bigint,
  visit integer,
  visit_target integer,
  pct_visit numeric,
  ben_visit bigint,
  bop_pengirim bigint,
  total bigint
)
LANGUAGE plpgsql
VOLATILE
SECURITY DEFINER
SET search_path = public
SET row_security = off
AS $$
#variable_conflict use_column
DECLARE
  v_hari date;
  v_senin date;
  v_sabtu date;
  v_email text;
  v_nama text;
  v_rute text;
  v_bop_mobil bigint := 1020000;
  v_ongkir_semua bigint := 2000000;
  v_sales_net bigint := 800000;
  v_sales_visit bigint := 200000;
  v_sales_ec bigint := 300000;
  v_insentif bigint := 300000;
  v_net_min numeric := 80;
  rec record;
  alokasi record;
  v_tot_mar bigint;
  v_sisa bigint;
  v_n int;
  v_i int;
  v_v bigint;
  v_denom bigint;
  v_pool bigint;
  v_pas text;
  v_net_t bigint;
  v_pct numeric;
  v_ben_net bigint;
  v_ben_v bigint;
  v_ben_e bigint;
  v_tot bigint;
  v_net_a bigint;
  v_visit int;
  v_toko int;
  v_ec int;
  v_rasio_a numeric;
  v_rasio_t numeric;
  v_omset_a bigint;
  v_omset_t bigint;
  v_ben_ins bigint := 0;
  v_bop_p bigint;
  v_omset_pool bigint := 0;
  v_visit_tgt numeric := 90;
  v_ec_tgt numeric := 70;
BEGIN
  IF NOT public.sales_sedang_login() THEN
    RAISE EXCEPTION 'Hanya akun sales yang boleh melihat gaji ini.';
  END IF;

  v_hari := (timezone('Asia/Jakarta', clock_timestamp()))::date;
  v_senin := COALESCE(p_senin, v_hari - ((EXTRACT(ISODOW FROM v_hari)::int) - 1));
  v_senin := v_senin - ((EXTRACT(ISODOW FROM v_senin)::int) - 1);
  v_sabtu := v_senin + 5;

  SELECT
    lower(btrim(u.email)),
    coalesce(nullif(btrim(u.nama), ''), btrim(u.email)),
    btrim(u.rute)
  INTO v_email, v_nama, v_rute
  FROM public.users u
  WHERE u.peran = 'sales'
    AND lower(btrim(u.email)) = public.email_jwt()
  LIMIT 1;

  IF v_rute IS NULL OR v_rute = '' THEN
    RAISE EXCEPTION 'Akun sales belum punya rute.';
  END IF;

  SELECT
    g.bop_mobil, g.ongkir_semua, g.sales_net, g.sales_visit, g.sales_ec,
    g.omset_semua, g.visit_target, g.ec_target, g.insentif, g.net_min
  INTO v_bop_mobil, v_ongkir_semua, v_sales_net, v_sales_visit, v_sales_ec,
       v_omset_pool, v_visit_tgt, v_ec_tgt, v_insentif, v_net_min
  FROM public.gaji_baca_patokan(v_senin) g;
  v_bop_mobil := GREATEST(COALESCE(v_bop_mobil, 1000000), 0);
  v_ongkir_semua := GREATEST(COALESCE(v_ongkir_semua, 1600000), 0);
  v_sales_net := GREATEST(COALESCE(v_sales_net, 600000), 0);
  v_sales_visit := GREATEST(COALESCE(v_sales_visit, 300000), 0);
  v_sales_ec := GREATEST(COALESCE(v_sales_ec, 300000), 0);
  v_omset_pool := GREATEST(COALESCE(v_omset_pool, 0), 0);
  v_visit_tgt := GREATEST(COALESCE(v_visit_tgt, 100), 1);
  v_ec_tgt := GREATEST(COALESCE(v_ec_tgt, 0), 0);
  v_insentif := GREATEST(COALESCE(v_insentif, 0), 0);
  v_net_min := GREATEST(COALESCE(v_net_min, 0), 0);

  DROP TABLE IF EXISTS _sg_draf;
  CREATE TEMP TABLE _sg_draf (
    rute text PRIMARY KEY,
    nama text,
    pengirim text,
    omset bigint,
    rasio numeric,
    mar bigint,
    ongkir_t bigint DEFAULT 0,
    bop_t bigint DEFAULT 0,
    omset_act bigint DEFAULT 0,
    modal_act bigint DEFAULT 0,
    mar_act bigint DEFAULT 0,
    retur_act bigint DEFAULT 0,
    bop_a bigint DEFAULT 0,
    ongkir_a bigint DEFAULT 0,
    selisih_a bigint DEFAULT 0
  ) ON COMMIT DROP;

  INSERT INTO _sg_draf (rute, nama, pengirim, omset, rasio, mar)
  SELECT
    btrim(u.rute),
    coalesce(nullif(btrim(u.nama), ''), btrim(u.email)),
    coalesce(p.rute_pengirim, ''),
    GREATEST(COALESCE(tg.omset, 0), 0),
    GREATEST(COALESCE(tg.rasio, 0), 0),
    0
  FROM public.users u
  LEFT JOIN LATERAL public.gaji_target_pada(btrim(u.rute), v_senin) tg ON true
  LEFT JOIN LATERAL (
    SELECT btrim(rp.rute_pengirim) AS rute_pengirim
    FROM public.rute_peta rp
    WHERE btrim(rp.rute_sales) = btrim(u.rute)
      AND btrim(rp.rute_pengirim) <> ''
    ORDER BY btrim(rp.rute_pengirim)
    LIMIT 1
  ) p ON true
  WHERE u.peran = 'sales'
    AND nullif(btrim(u.rute), '') IS NOT NULL
  ON CONFLICT (rute) DO NOTHING;

  UPDATE _sg_draf d
  SET mar = CASE
    WHEN d.omset <= 0 OR d.rasio <= 0 THEN 0
    ELSE round(d.omset * d.rasio / (100 + d.rasio))
  END
  WHERE TRUE;

  SELECT coalesce(sum(mar), 0) INTO v_tot_mar FROM _sg_draf;
  SELECT count(*) INTO v_n FROM _sg_draf;
  v_sisa := v_ongkir_semua;
  v_i := 0;
  FOR rec IN SELECT * FROM _sg_draf d ORDER BY d.rute
  LOOP
    v_i := v_i + 1;
    IF v_i = v_n THEN
      v_v := v_sisa;
    ELSIF v_tot_mar <= 0 THEN
      v_v := v_ongkir_semua / GREATEST(v_n, 1);
    ELSE
      v_v := round((rec.mar::numeric / v_tot_mar) * v_ongkir_semua);
    END IF;
    v_sisa := v_sisa - v_v;
    UPDATE _sg_draf d SET ongkir_t = v_v WHERE d.rute = rec.rute;
  END LOOP;

  FOR v_pas IN
    SELECT DISTINCT pengirim FROM _sg_draf WHERE pengirim <> ''
  LOOP
    SELECT coalesce(sum(mar), 0), count(*)
    INTO v_denom, v_n
    FROM _sg_draf WHERE pengirim = v_pas;
    v_sisa := v_bop_mobil;
    v_i := 0;
    FOR rec IN
      SELECT * FROM _sg_draf d WHERE d.pengirim = v_pas ORDER BY d.rute
    LOOP
      v_i := v_i + 1;
      IF v_i = v_n THEN
        v_v := v_sisa;
      ELSIF v_denom <= 0 THEN
        v_v := v_bop_mobil / GREATEST(v_n, 1);
      ELSE
        v_v := round((rec.mar::numeric / v_denom) * v_bop_mobil);
      END IF;
      v_sisa := v_sisa - v_v;
      UPDATE _sg_draf d SET bop_t = v_v WHERE d.rute = rec.rute;
    END LOOP;
  END LOOP;

  IF public.gaji_pakai_excel(v_senin) THEN
    FOR v_pas IN
      SELECT DISTINCT pengirim FROM _sg_draf WHERE pengirim <> ''
    LOOP
      SELECT coalesce(sum(mar - ongkir_t), 0), count(*)
      INTO v_denom, v_n
      FROM _sg_draf WHERE pengirim = v_pas;
      v_sisa := v_bop_mobil;
      v_i := 0;
      FOR rec IN
        SELECT * FROM _sg_draf d WHERE d.pengirim = v_pas ORDER BY d.rute
      LOOP
        v_i := v_i + 1;
        IF v_i = v_n THEN
          v_v := v_sisa;
        ELSIF v_denom <= 0 THEN
          v_v := v_bop_mobil / GREATEST(v_n, 1);
        ELSE
          v_v := round(((rec.mar - rec.ongkir_t)::numeric / v_denom) * v_bop_mobil);
        END IF;
        v_sisa := v_sisa - v_v;
        UPDATE _sg_draf d SET bop_t = v_v WHERE d.rute = rec.rute;
      END LOOP;
    END LOOP;
  END IF;

  WITH uang AS (
    SELECT
      t.id_setoran_buku AS id_buku,
      btrim(t.rute) AS rute,
      coalesce(sum(i.subtotal_jual_actual), 0)::bigint AS omset,
      coalesce(sum(i.subtotal_beli_actual), 0)::bigint AS modal
    FROM public.transaksi t
    JOIN public.v_transaksi_item i ON i.id_transaksi = t.id_transaksi
    JOIN public.setoran_buku b ON b.id = t.id_setoran_buku
    WHERE t.status = 'terkirim'
      AND t.id_setoran_buku IS NOT NULL
      AND btrim(t.rute) <> ''
      AND b.tanggal >= v_senin AND b.tanggal <= v_sabtu
    GROUP BY t.id_setoran_buku, btrim(t.rute)
  ),
  retur AS (
    SELECT
      r.id_setoran_buku AS id_buku,
      btrim(r.rute_sales) AS rute,
      coalesce(sum(
        (r.qty::bigint * r.harga_jual::bigint)
        - (r.qty::bigint * coalesce(beli.harga_beli, 0)::bigint)
      ), 0)::bigint AS margin_retur
    FROM public.retur_toko r
    JOIN public.setoran_buku b ON b.id = r.id_setoran_buku
    LEFT JOIN LATERAL (
      SELECT i.harga_beli
      FROM public.transaksi t
      JOIN public.transaksi_items i ON i.id_transaksi = t.id_transaksi
      WHERE t.id_setoran_buku = r.id_setoran_buku
        AND i.id_barang = r.kode_barang
      ORDER BY
        CASE WHEN t.id_pelanggan = r.id_pelanggan THEN 0 ELSE 1 END,
        i.id DESC
      LIMIT 1
    ) beli ON true
    WHERE btrim(COALESCE(r.rute_sales, '')) <> ''
      AND b.tanggal >= v_senin AND b.tanggal <= v_sabtu
    GROUP BY r.id_setoran_buku, btrim(r.rute_sales)
  ),
  gabung AS (
    SELECT
      coalesce(u.rute, rt.rute) AS rute,
      coalesce(u.omset, 0)::bigint AS omset,
      coalesce(u.modal, 0)::bigint AS modal,
      (coalesce(u.omset, 0) - coalesce(u.modal, 0))::bigint AS margin,
      coalesce(rt.margin_retur, 0)::bigint AS margin_retur
    FROM uang u
    FULL JOIN retur rt ON rt.id_buku = u.id_buku AND rt.rute = u.rute
  ),
  tot AS (
    SELECT
      rute,
      sum(omset) AS omset,
      sum(modal) AS modal,
      sum(margin) AS margin,
      sum(margin_retur) AS margin_retur
    FROM gabung
    GROUP BY rute
  )
  UPDATE _sg_draf d
  SET
    omset_act = coalesce(t.omset, 0),
    modal_act = coalesce(t.modal, 0),
    mar_act = coalesce(t.margin, 0),
    retur_act = coalesce(t.margin_retur, 0)
  FROM tot t
  WHERE t.rute = d.rute;

  FOR rec IN
    SELECT
      btrim(s.rute_pengirim) AS pengirim,
      coalesce(sum(s.jumlah_bop::bigint), 0) AS pool
    FROM public.setoran_pengirim s
    JOIN public.setoran_buku b ON b.id = s.id_setoran_buku
    WHERE b.tanggal >= v_senin AND b.tanggal <= v_sabtu
      AND btrim(s.rute_pengirim) <> ''
    GROUP BY btrim(s.rute_pengirim)
  LOOP
    v_pas := rec.pengirim;
    v_pool := rec.pool;
    SELECT coalesce(sum(mar_act - retur_act), 0), count(*)
    INTO v_denom, v_n
    FROM _sg_draf WHERE pengirim = v_pas;
    v_sisa := v_pool;
    v_i := 0;
    FOR alokasi IN
      SELECT * FROM _sg_draf d WHERE d.pengirim = v_pas ORDER BY d.rute
    LOOP
      v_i := v_i + 1;
      IF v_i = v_n THEN
        v_v := v_sisa;
      ELSIF v_denom <= 0 THEN
        v_v := v_pool / GREATEST(v_n, 1);
      ELSE
        v_v := round(((alokasi.mar_act - alokasi.retur_act)::numeric / v_denom) * v_pool);
      END IF;
      v_sisa := v_sisa - v_v;
      UPDATE _sg_draf d SET bop_a = v_v WHERE d.rute = alokasi.rute;
    END LOOP;
  END LOOP;

  SELECT coalesce(sum(o.jumlah::bigint), 0) INTO v_pool
  FROM public.ongkir o
  JOIN public.setoran_buku b ON b.id = o.id_setoran_buku
  WHERE b.ditutup
    AND b.tanggal >= v_senin AND b.tanggal <= v_sabtu;

  SELECT coalesce(sum(mar_act - retur_act), 0), count(*)
  INTO v_denom, v_n FROM _sg_draf;
  v_sisa := v_pool;
  v_i := 0;
  FOR rec IN SELECT * FROM _sg_draf d ORDER BY d.rute
  LOOP
    v_i := v_i + 1;
    IF v_i = v_n THEN
      v_v := v_sisa;
    ELSIF v_denom <= 0 THEN
      v_v := v_pool / GREATEST(v_n, 1);
    ELSE
      v_v := round(((rec.mar_act - rec.retur_act)::numeric / v_denom) * v_pool);
    END IF;
    v_sisa := v_sisa - v_v;
    UPDATE _sg_draf d SET ongkir_a = v_v WHERE d.rute = rec.rute;
  END LOOP;

  SELECT coalesce(sum(
    coalesce(b.selisih_opname, coalesce(op.hitung, 0))
  ), 0) INTO v_pool
  FROM public.setoran_buku b
  LEFT JOIN LATERAL (
    SELECT (
      coalesce(sum(
        CASE
          WHEN so.putusan = 'margin_plus' THEN so.nilai_putusan
          WHEN so.putusan IS NULL
            AND so.stok_fisik IS NOT NULL
            AND coalesce(so.selisih, 0) > 0
          THEN round(so.selisih * coalesce(br.harga_beli, 0))::integer
          ELSE 0
        END
      ), 0)
      - coalesce(sum(
        CASE WHEN so.putusan = 'beban' THEN so.nilai_putusan ELSE 0 END
      ), 0)
    )::bigint AS hitung
    FROM public.stok_opname so
    LEFT JOIN public.barang br ON br.id_barang = so.id_barang
    WHERE so.id_setoran_buku = b.id
  ) op ON true
  WHERE b.ditutup
    AND b.tanggal >= v_senin AND b.tanggal <= v_sabtu;

  v_sisa := v_pool;
  v_i := 0;
  FOR rec IN SELECT * FROM _sg_draf d ORDER BY d.rute
  LOOP
    v_i := v_i + 1;
    IF v_i = v_n THEN
      v_v := v_sisa;
    ELSIF v_denom <= 0 THEN
      v_v := v_pool / GREATEST(v_n, 1);
    ELSE
      v_v := round(((rec.mar_act - rec.retur_act)::numeric / v_denom) * v_pool);
    END IF;
    v_sisa := v_sisa - v_v;
    UPDATE _sg_draf d SET selisih_a = v_v WHERE d.rute = rec.rute;
  END LOOP;

  SELECT * INTO rec FROM _sg_draf d WHERE d.rute = v_rute;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Rute sales tidak ditemukan.';
  END IF;

  v_net_t := rec.mar - rec.bop_t - rec.ongkir_t;
  v_net_a := rec.mar_act - rec.retur_act - rec.bop_a - rec.ongkir_a + rec.selisih_a;
  v_pct := CASE WHEN v_net_t = 0 THEN 0 ELSE v_net_a::numeric / v_net_t END;

  SELECT x.visit, x.ec, x.toko
  INTO v_visit, v_ec, v_toko
  FROM public.gaji_visit_ec_toko(v_rute, v_senin) x
  LIMIT 1;
  v_visit := COALESCE(v_visit, 0);
  v_ec := COALESCE(v_ec, 0);
  v_toko := COALESCE(v_toko, 0);

  IF public.gaji_pakai_excel(v_senin) THEN
    v_ben_net := public.gaji_mround(v_pct * v_sales_net, 500);
    IF v_toko <= 0 OR COALESCE(v_visit_tgt, 0) <= 0 THEN
      v_ben_v := 0;
    ELSE
      v_ben_v := public.gaji_mround(
        v_sales_visit * ((v_visit::numeric * 100 / v_toko) / v_visit_tgt),
        500
      );
    END IF;
    IF v_toko <= 0 OR COALESCE(v_ec_tgt, 0) <= 0 THEN
      v_ben_e := 0;
    ELSE
      v_ben_e := public.gaji_mround(
        v_sales_ec * ((v_ec::numeric * 100 / v_toko) / v_ec_tgt),
        500
      );
    END IF;
  ELSE
    v_ben_net := round(v_sales_net * v_pct);
    IF v_toko <= 0 THEN
      v_ben_v := 0;
      v_ben_e := 0;
    ELSE
      v_ben_v := round((v_sales_visit::numeric * v_visit) / v_toko);
      v_ben_e := round((v_sales_ec::numeric * v_ec) / v_toko);
    END IF;
  END IF;

  v_omset_a := rec.omset_act;
  v_omset_t := rec.omset;
  v_ben_ins := 0;
  IF public.gaji_pakai_excel(v_senin)
     AND v_insentif > 0
     AND v_pct * 100 >= v_net_min THEN
    v_ben_ins := round(v_pct * v_insentif);
  END IF;
  v_tot := v_ben_net + v_ben_v + v_ben_e + v_ben_ins;
  v_rasio_t := rec.rasio;
  v_rasio_a := CASE
    WHEN rec.modal_act <= 0 THEN 0
    ELSE ((rec.omset_act - rec.modal_act)::numeric / rec.modal_act) * 100
  END;

  v_bop_p := 0;
  IF rec.pengirim <> '' THEN
    SELECT coalesce(sum(s.jumlah_bop::bigint), 0) INTO v_bop_p
    FROM public.setoran_pengirim s
    JOIN public.setoran_buku b ON b.id = s.id_setoran_buku
    WHERE b.tanggal >= v_senin AND b.tanggal <= v_sabtu
      AND btrim(s.rute_pengirim) = rec.pengirim;
  END IF;

  senin := v_senin;
  sabtu := v_sabtu;
  rute := v_rute;
  nama := v_nama;
  rasio_actual := v_rasio_a;
  rasio_target := v_rasio_t;
  pct_rasio := CASE WHEN v_rasio_t = 0 THEN 0 ELSE v_rasio_a / v_rasio_t END;
  net_actual := v_net_a;
  net_target := v_net_t;
  pct_net := v_pct;
  omset_actual := v_omset_a;
  omset_target := v_omset_t;
  pct_omset := CASE WHEN v_omset_t = 0 THEN 0 ELSE v_omset_a::numeric / v_omset_t END;
  ben_omset := v_ben_net;
  ben_insentif := v_ben_ins;
  ec := v_ec;
  ec_target := GREATEST(v_toko, 1);
  pct_ec := CASE WHEN v_toko <= 0 THEN 0 ELSE v_ec::numeric / v_toko END;
  ben_ec := v_ben_e;
  visit := v_visit;
  visit_target := GREATEST(v_toko, 1);
  pct_visit := CASE WHEN v_toko <= 0 THEN 0 ELSE v_visit::numeric / v_toko END;
  ben_visit := v_ben_v;
  bop_pengirim := v_bop_p;
  total := v_tot;
  RETURN NEXT;
END;
$$;

REVOKE ALL ON FUNCTION public.salesman_gaji_minggu(date) FROM PUBLIC;
REVOKE ALL ON FUNCTION public.salesman_gaji_minggu(date) FROM anon;
GRANT EXECUTE ON FUNCTION public.salesman_gaji_minggu(date)
  TO authenticated, postgres, service_role;

COMMENT ON FUNCTION public.salesman_gaji_minggu(date) IS
  'Visit/EC/kolam dari snapshot buku Sabtu jika beku; selain itu hidup.';

NOTIFY pgrst, 'reload schema';
