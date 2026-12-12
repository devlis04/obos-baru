-- Pengali Benefit pengirim per orang per minggu (override kecil, default 1).
-- Dipakai dialog Benefit admin (admin_gaji_pengali_minggu) DAN app pengirim
-- (pengirim_gaji_minggu) supaya angkanya sama. Tidak mengubah pool pasangan,
-- jadi sisa uang tidak dialihkan ke pengirim lain.
-- Jalankan SETELAH 172. Boleh diulang.
--
-- Atur pengali (SQL Editor, sebagai postgres):
--   INSERT INTO public.gaji_pengali_benefit (senin, email, pengali, catatan)
--   VALUES ('2026-12-07', 'email@pengirim', 0.5, 'alasan')
--   ON CONFLICT (senin, email) DO UPDATE
--   SET pengali = EXCLUDED.pengali, catatan = EXCLUDED.catatan;
-- Kembalikan ke normal: DELETE FROM public.gaji_pengali_benefit
--   WHERE senin = '2026-12-07' AND email = 'email@pengirim';

CREATE TABLE IF NOT EXISTS public.gaji_pengali_benefit (
  senin date NOT NULL,
  email text NOT NULL,
  pengali numeric NOT NULL DEFAULT 1 CHECK (pengali >= 0),
  catatan text NOT NULL DEFAULT '',
  PRIMARY KEY (senin, email),
  CONSTRAINT gaji_pengali_benefit_email_chk CHECK (btrim(email) <> ''),
  CONSTRAINT gaji_pengali_benefit_senin_chk
    CHECK (EXTRACT(ISODOW FROM senin) = 1)
);

COMMENT ON TABLE public.gaji_pengali_benefit IS
  'Pengali Benefit pengirim per orang per minggu (Senin). Tidak ada baris = 1.';

ALTER TABLE public.gaji_pengali_benefit ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.gaji_pengali_benefit FORCE ROW LEVEL SECURITY;
REVOKE ALL ON TABLE public.gaji_pengali_benefit FROM PUBLIC;
REVOKE ALL ON TABLE public.gaji_pengali_benefit FROM anon;
REVOKE ALL ON TABLE public.gaji_pengali_benefit FROM authenticated;
GRANT SELECT, INSERT, UPDATE, DELETE ON TABLE public.gaji_pengali_benefit
  TO postgres, service_role;

CREATE OR REPLACE FUNCTION public.admin_gaji_pengali_minggu(p_senin date)
RETURNS TABLE (email text, pengali numeric)
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = public
SET row_security = off
AS $$
DECLARE
  v_senin date;
BEGIN
  IF NOT public.admin_sedang_login() THEN
    RAISE EXCEPTION 'Hanya akun admin yang boleh masuk web ini.';
  END IF;
  v_senin := p_senin - ((EXTRACT(ISODOW FROM p_senin)::integer) - 1);
  RETURN QUERY
  SELECT lower(btrim(g.email)), g.pengali
  FROM public.gaji_pengali_benefit g
  WHERE g.senin = v_senin;
END;
$$;

REVOKE ALL ON FUNCTION public.admin_gaji_pengali_minggu(date) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.admin_gaji_pengali_minggu(date)
  TO authenticated, postgres, service_role;

DO $$
DECLARE
  v_n integer;
BEGIN
  INSERT INTO public.gaji_pengali_benefit (senin, email, pengali, catatan)
  SELECT
    DATE '2026-12-07',
    lower(btrim(u.email)),
    0.5,
    'Elzan SBGP04D minggu 7-12/12/2026: Benefit 1/2'
  FROM public.users u
  WHERE u.peran = 'pengirim'
    AND upper(btrim(u.rute)) = 'SBGP04D'
    AND nullif(btrim(u.email), '') IS NOT NULL
  ON CONFLICT (senin, email) DO UPDATE
  SET pengali = EXCLUDED.pengali,
      catatan = EXCLUDED.catatan;
  GET DIAGNOSTICS v_n = ROW_COUNT;
  IF v_n = 0 THEN
    RAISE NOTICE 'Tidak ada pengirim rute SBGP04D. Pengali 0,5 belum diisi.';
  END IF;
END;
$$;

DROP FUNCTION IF EXISTS public.pengirim_gaji_minggu(date);

CREATE FUNCTION public.pengirim_gaji_minggu(p_senin date DEFAULT NULL)
RETURNS TABLE (
  senin date,
  sabtu date,
  rute text,
  nama text,
  net_actual bigint,
  net_target bigint,
  pct_net numeric,
  rasio_actual numeric,
  rasio_target numeric,
  pct_rasio numeric,
  omset_actual bigint,
  omset_target bigint,
  pct_omset numeric,
  hari integer,
  hari_target integer,
  pct_hari numeric,
  bop_actual bigint,
  bop_target bigint,
  pct_bop numeric,
  gaji bigint,
  kasbon bigint,
  terima bigint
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
  v_grup text;
  v_bop_mobil bigint := 1020000;
  v_ongkir_semua bigint := 2000000;
  v_patokan bigint := 800000;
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
  v_net_a bigint;
  v_pct numeric;
  v_rasio_a numeric;
  v_rasio_t numeric;
  v_omset_a bigint;
  v_omset_t bigint;
  v_bop_a bigint;
  v_penuh bigint;
  v_hari_tot int;
  v_hari_saya int;
  v_gaji bigint;
  v_kb bigint;
  v_pengali numeric;
BEGIN
  IF NOT public.pengirim_sedang_login() THEN
    RAISE EXCEPTION 'Hanya akun pengirim yang boleh melihat gaji ini.';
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
  WHERE u.peran = 'pengirim'
    AND lower(btrim(u.email)) = public.email_jwt()
  LIMIT 1;

  IF v_rute IS NULL OR v_rute = '' THEN
    RAISE EXCEPTION 'Akun pengirim belum punya rute.';
  END IF;

  v_grup := public.pengirim_grup_rute(v_rute);
  IF v_grup IS NULL OR v_grup = '' THEN
    RAISE EXCEPTION 'Akun pengirim belum punya rute.';
  END IF;

  SELECT g.bop_mobil, g.ongkir_semua, g.pengirim
  INTO v_bop_mobil, v_ongkir_semua, v_patokan
  FROM public.gaji_baca_patokan(v_senin) g;
  v_bop_mobil := GREATEST(COALESCE(v_bop_mobil, 1020000), 0);
  v_ongkir_semua := GREATEST(COALESCE(v_ongkir_semua, 2000000), 0);
  v_patokan := GREATEST(COALESCE(v_patokan, 800000), 0);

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

  SELECT
    coalesce(sum(d.mar - d.bop_t - d.ongkir_t), 0),
    coalesce(sum(
      d.mar_act - d.retur_act - d.bop_a - d.ongkir_a + d.selisih_a
    ), 0),
    coalesce(sum(d.omset_act), 0),
    coalesce(sum(d.omset), 0)
  INTO v_net_t, v_net_a, v_omset_a, v_omset_t
  FROM _sg_draf d
  WHERE public.pengirim_grup_rute(d.pengirim) = v_grup;

  v_pct := CASE WHEN v_net_t = 0 THEN 0 ELSE v_net_a::numeric / v_net_t END;

  SELECT
    coalesce(avg(
      CASE
        WHEN d.modal_act <= 0 THEN 0
        ELSE ((d.omset_act - d.modal_act)::numeric / d.modal_act) * 100
      END
    ), 0),
    coalesce(avg(d.rasio), 0)
  INTO v_rasio_a, v_rasio_t
  FROM _sg_draf d
  WHERE public.pengirim_grup_rute(d.pengirim) = v_grup;

  IF public.gaji_pakai_excel(v_senin) THEN
    v_penuh := public.gaji_mround(v_patokan * v_pct, 500);
    v_pool := v_penuh;
  ELSE
    v_penuh := round(v_patokan * v_pct);
    v_pool := v_penuh * 2;
  END IF;

  SELECT coalesce(sum(s.jumlah_bop::bigint), 0) INTO v_bop_a
  FROM public.setoran_pengirim s
  JOIN public.setoran_buku b ON b.id = s.id_setoran_buku
  WHERE b.tanggal >= v_senin AND b.tanggal <= v_sabtu
    AND public.pengirim_grup_rute(s.rute_pengirim) = v_grup;

  DROP TABLE IF EXISTS _pg_orang;
  CREATE TEMP TABLE _pg_orang (
    email text PRIMARY KEY,
    nama text,
    rute text,
    hari integer DEFAULT 0,
    gaji bigint DEFAULT 0
  ) ON COMMIT DROP;

  INSERT INTO _pg_orang (email, nama, rute)
  SELECT
    lower(btrim(u.email)),
    coalesce(nullif(btrim(u.nama), ''), btrim(u.email)),
    btrim(u.rute)
  FROM public.users u
  WHERE u.peran = 'pengirim'
    AND public.pengirim_grup_rute(u.rute) = v_grup
  ON CONFLICT (email) DO NOTHING;

  UPDATE _pg_orang o
  SET hari = h.hari
  FROM (
    SELECT
      lower(btrim(a.email)) AS email,
      count(DISTINCT a.id_setoran_buku)::integer AS hari
    FROM public.absensi a
    JOIN public.setoran_buku b ON b.id = a.id_setoran_buku
    WHERE a.waktu_masuk IS NOT NULL
      AND b.tanggal >= v_senin AND b.tanggal <= v_sabtu
    GROUP BY lower(btrim(a.email))
  ) h
  WHERE h.email = o.email;

  SELECT coalesce(sum(hari), 0), count(*)
  INTO v_hari_tot, v_n
  FROM _pg_orang WHERE hari > 0;
  v_sisa := v_pool;
  v_i := 0;
  FOR rec IN
    SELECT * FROM _pg_orang o WHERE o.hari > 0 ORDER BY o.email
  LOOP
    v_i := v_i + 1;
    IF public.gaji_pakai_excel(v_senin) THEN
      IF v_hari_tot <= 0 THEN
        v_v := 0;
      ELSE
        v_v := public.gaji_mround((v_pool::numeric * rec.hari) / v_hari_tot, 500);
      END IF;
    ELSIF v_i = v_n THEN
      v_v := v_sisa;
    ELSIF v_hari_tot <= 0 THEN
      v_v := 0;
    ELSE
      v_v := round((v_pool::numeric * rec.hari) / v_hari_tot);
    END IF;
    v_sisa := v_sisa - v_v;
    UPDATE _pg_orang o SET gaji = v_v WHERE o.email = rec.email;
  END LOOP;

  SELECT o.hari, o.gaji INTO v_hari_saya, v_gaji
  FROM _pg_orang o WHERE o.email = v_email;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Rute pengirim tidak ditemukan.';
  END IF;
  v_hari_saya := COALESCE(v_hari_saya, 0);
  v_gaji := COALESCE(v_gaji, 0);

  SELECT p.pengali INTO v_pengali
  FROM public.gaji_pengali_benefit p
  WHERE p.senin = v_senin
    AND lower(btrim(p.email)) = v_email
  LIMIT 1;
  IF v_pengali IS NOT NULL AND v_pengali <> 1 THEN
    IF public.gaji_pakai_excel(v_senin) THEN
      v_gaji := public.gaji_mround(v_gaji::numeric * v_pengali, 500);
    ELSE
      v_gaji := round(v_gaji::numeric * v_pengali)::bigint;
    END IF;
  END IF;

  v_kb := COALESCE(public.gaji_kasbon_orang(v_email, v_senin), 0);

  senin := v_senin;
  sabtu := v_sabtu;
  rute := v_rute;
  nama := v_nama;
  net_actual := v_net_a;
  net_target := v_net_t;
  pct_net := v_pct;
  rasio_actual := v_rasio_a;
  rasio_target := v_rasio_t;
  pct_rasio := CASE WHEN v_rasio_t = 0 THEN 0 ELSE v_rasio_a / v_rasio_t END;
  omset_actual := v_omset_a;
  omset_target := v_omset_t;
  pct_omset := CASE WHEN v_omset_t = 0 THEN 0 ELSE v_omset_a::numeric / v_omset_t END;
  hari := v_hari_saya;
  hari_target := 6;
  pct_hari := v_hari_saya::numeric / 6;
  bop_actual := COALESCE(v_bop_a, 0);
  bop_target := v_bop_mobil;
  pct_bop := CASE WHEN v_bop_mobil = 0 THEN 0 ELSE v_bop_a::numeric / v_bop_mobil END;
  gaji := v_gaji;
  kasbon := v_kb;
  terima := v_gaji - v_kb;
  RETURN NEXT;
END;
$$;

REVOKE ALL ON FUNCTION public.pengirim_gaji_minggu(date) FROM PUBLIC;
REVOKE ALL ON FUNCTION public.pengirim_gaji_minggu(date) FROM anon;
GRANT EXECUTE ON FUNCTION public.pengirim_gaji_minggu(date)
  TO authenticated, postgres, service_role;

COMMENT ON FUNCTION public.pengirim_gaji_minggu(date) IS
  'Gaji dari net pasangan. Kartu atas: rata-rata rasio laba sales. Pengali per orang per minggu dari gaji_pengali_benefit (default 1).';

NOTIFY pgrst, 'reload schema';
