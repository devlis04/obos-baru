-- Penyebut toko minggu 14/12/2026 dari CSV lama, tanpa mengubah master pelanggan.
-- Hanya mengganti angka penyebut. Visit, EC, dan omset tetap dihitung live.
-- Tidak menulis gaji_minggu_patokan atau gaji_minggu_rute. Tidak mengunci minggu.
-- SBGS07 dan SBGS08 tidak dioverride; penyebutnya tetap hitungan pelanggan.
-- Jika minggu ini sudah terkunci, snapshot tetap menang dan override tidak dipakai.
-- Jalankan SETELAH 180. Boleh diulang. Jangan jalankan 183 bersama file ini.

CREATE TABLE IF NOT EXISTS public.gaji_toko_minggu_override (
  senin date NOT NULL,
  rute text NOT NULL,
  toko integer NOT NULL CHECK (toko >= 0),
  catatan text NOT NULL DEFAULT '',
  PRIMARY KEY (senin, rute),
  CONSTRAINT gaji_toko_minggu_override_rute_chk CHECK (btrim(rute) <> ''),
  CONSTRAINT gaji_toko_minggu_override_senin_chk
    CHECK (EXTRACT(ISODOW FROM senin) = 1)
);

COMMENT ON TABLE public.gaji_toko_minggu_override IS
  'Penyebut toko gaji per rute per Senin. Dipakai hanya jika minggu belum terkunci di gaji_minggu_rute.';

ALTER TABLE public.gaji_toko_minggu_override ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.gaji_toko_minggu_override FORCE ROW LEVEL SECURITY;
REVOKE ALL ON TABLE public.gaji_toko_minggu_override FROM PUBLIC;
REVOKE ALL ON TABLE public.gaji_toko_minggu_override FROM anon;
REVOKE ALL ON TABLE public.gaji_toko_minggu_override FROM authenticated;
GRANT SELECT, INSERT, UPDATE, DELETE ON TABLE public.gaji_toko_minggu_override
  TO postgres, service_role;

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

  SELECT o.toko INTO v_n
  FROM public.gaji_toko_minggu_override o
  WHERE o.senin = v_senin
    AND o.rute = v_kode;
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

  IF EXISTS (
    SELECT 1
    FROM public.gaji_toko_minggu_override o
    WHERE o.senin = v_senin
  ) THEN
    SELECT coalesce(sum(public.gaji_n_toko_rute(btrim(u.rute), v_senin)), 0)::integer
    INTO v_n
    FROM public.users u
    WHERE u.peran = 'sales'
      AND nullif(btrim(u.rute), '') IS NOT NULL;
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
    )) IN (
      SELECT btrim(u.rute) FROM public.users u
      WHERE u.peran = 'sales' AND nullif(btrim(u.rute), '') IS NOT NULL
    )
    AND public.toko_minggu_on(p.frekuensi_minggu, p.minggu_awal, v_senin);
  RETURN GREATEST(COALESCE(v_n, 0), 0);
END;
$$;

REVOKE ALL ON FUNCTION public.gaji_n_toko_rute(text, date) FROM PUBLIC;
REVOKE ALL ON FUNCTION public.gaji_n_toko_rute(text, date) FROM anon;
GRANT EXECUTE ON FUNCTION public.gaji_n_toko_rute(text, date)
  TO authenticated, postgres, service_role;
REVOKE ALL ON FUNCTION public.gaji_n_toko_semua(date) FROM PUBLIC;
REVOKE ALL ON FUNCTION public.gaji_n_toko_semua(date) FROM anon;
GRANT EXECUTE ON FUNCTION public.gaji_n_toko_semua(date)
  TO authenticated, postgres, service_role;

INSERT INTO public.gaji_toko_minggu_override (senin, rute, toko, catatan)
VALUES
  (DATE '2026-12-14', 'SBGS01', 92, 'CSV lama sebelum frekuensi, aktif bukan TMP'),
  (DATE '2026-12-14', 'SBGS02', 94, 'CSV lama sebelum frekuensi, aktif bukan TMP'),
  (DATE '2026-12-14', 'SBGS03', 120, 'CSV lama sebelum frekuensi, aktif bukan TMP'),
  (DATE '2026-12-14', 'SBGS04', 110, 'CSV lama sebelum frekuensi, aktif bukan TMP'),
  (DATE '2026-12-14', 'SBGS05', 125, 'CSV lama sebelum frekuensi, aktif bukan TMP'),
  (DATE '2026-12-14', 'SBGS06', 113, 'CSV lama sebelum frekuensi, aktif bukan TMP')
ON CONFLICT (senin, rute) DO UPDATE
SET toko = EXCLUDED.toko,
    catatan = EXCLUDED.catatan;

NOTIFY pgrst, 'reload schema';
