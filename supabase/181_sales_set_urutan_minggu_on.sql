-- Simpan urutan kunjungan salesman: hanya toko terjadwal minggu itu
-- (hari visit + minggu on). Toko 2-mingguan minggu off tidak ikut.
-- Jalankan SETELAH 180. Boleh diulang. Tidak mengubah data.

CREATE OR REPLACE FUNCTION public.sales_set_urutan(
  p_visit text,
  p_id text[]
)
RETURNS boolean
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_rute text;
  v_n integer;
  v_count integer;
  v_hari date;
BEGIN
  IF auth.uid() IS NULL OR NOT public.sales_sedang_login() THEN
    RETURN false;
  END IF;
  IF p_visit IS NULL OR btrim(p_visit) = '' THEN
    RETURN false;
  END IF;
  IF p_id IS NULL OR cardinality(p_id) IS NULL OR cardinality(p_id) = 0 THEN
    RETURN false;
  END IF;

  v_rute := public.rute_sales_saya();
  IF v_rute IS NULL THEN
    RETURN false;
  END IF;

  v_n := cardinality(p_id);
  IF (SELECT COUNT(DISTINCT k) FROM unnest(p_id) AS k) <> v_n THEN
    RETURN false;
  END IF;

  v_hari := (timezone('Asia/Jakarta', clock_timestamp()))::date;

  SELECT COUNT(*) INTO v_count
  FROM public.pelanggan
  WHERE rute = v_rute
    AND visit = p_visit
    AND COALESCE(aktif, true)
    AND public.toko_minggu_on(frekuensi_minggu, minggu_awal, v_hari);

  IF v_count <> v_n THEN
    RETURN false;
  END IF;

  IF EXISTS (
    SELECT 1
    FROM unnest(p_id) AS k
    LEFT JOIN public.pelanggan p
      ON p.id_pelanggan = k
     AND p.rute = v_rute
     AND p.visit = p_visit
     AND COALESCE(p.aktif, true)
     AND public.toko_minggu_on(p.frekuensi_minggu, p.minggu_awal, v_hari)
    WHERE p.id_pelanggan IS NULL
  ) THEN
    RETURN false;
  END IF;

  UPDATE public.pelanggan p
  SET urutan = x.ord::integer
  FROM unnest(p_id) WITH ORDINALITY AS x(id_pelanggan, ord)
  WHERE p.id_pelanggan = x.id_pelanggan
    AND p.rute = v_rute
    AND p.visit = p_visit
    AND COALESCE(p.aktif, true)
    AND public.toko_minggu_on(p.frekuensi_minggu, p.minggu_awal, v_hari);

  RETURN true;
END;
$$;

REVOKE ALL ON FUNCTION public.sales_set_urutan(text, text[]) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.sales_set_urutan(text, text[]) TO authenticated;

COMMENT ON FUNCTION public.sales_set_urutan(text, text[]) IS
  'Simpan urutan toko hari visit; hanya toko minggu on (frekuensi 1 atau biweekly minggu on).';

NOTIFY pgrst, 'reload schema';
