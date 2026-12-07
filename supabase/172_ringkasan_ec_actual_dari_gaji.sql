-- Ringkasan penjualan: EC Actual minggu = EC Benefit (gaji_minggu_rute / admin_gaji).
-- Order & Kiriman tetap dari capaian live. Benefit/UI gaji tidak diubah.
-- Jalankan SETELAH 171. Boleh diulang.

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
  WHERE btrim(p.rute) = p_rute
    AND COALESCE(p.aktif, true)
    AND btrim(p.id_pelanggan) <> ''
    AND p.id_pelanggan NOT LIKE 'TMP%'
    AND btrim(COALESCE(p.visit, '')) = p_nama_hari;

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
    AND btrim(COALESCE(p.rute, '')) IN (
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

COMMENT ON FUNCTION public._admin_dashboard_rute(text, text, text, date, date, date, text) IS
  'Kartu rute Ringkasan; EC Actual minggu dari snapshot Benefit bila ada.';
COMMENT ON FUNCTION public._admin_dashboard_jumlah(jsonb, date, date, date, text) IS
  'Total Ringkasan; EC Actual minggu dari sum snapshot Benefit bila ada.';

NOTIFY pgrst, 'reload schema';
