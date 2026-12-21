-- Visit minggu dan EC Actual minggu: hanya toko aktif, bukan TMP, dan minggu on.
-- Sama seperti syarat penyebut gaji_n_toko_rute, tanpa menghitung ulang rute di fungsi ini.
-- Scan hari di luar jadwal tetap menambah visit jika toko itu lolos syarat di atas.
-- Hitungan harian tidak diubah. EC Order dan EC Kiriman minggu tidak diubah.
-- Tidak menulis snapshot gaji_minggu_rute. Jangan jalankan 183 bersama file ini.
-- Jalankan SETELAH 182. Boleh diulang.

CREATE OR REPLACE FUNCTION public.toko_benefit_minggu_on(
  p_id_pelanggan text,
  p_hari date
)
RETURNS boolean
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public
SET row_security = off
AS $$
  SELECT COALESCE(
    (
      SELECT
        COALESCE(p.aktif, true)
        AND p.id_pelanggan NOT LIKE 'TMP%'
        AND public.toko_minggu_on(
          p.frekuensi_minggu,
          p.minggu_awal,
          public.gaji_minggu_senin(p_hari)
        )
      FROM public.pelanggan p
      WHERE p.id_pelanggan = btrim(COALESCE(p_id_pelanggan, ''))
    ),
    false
  );
$$;

COMMENT ON FUNCTION public.toko_benefit_minggu_on(text, date) IS
  'Toko masuk pembilang Visit/EC Benefit minggu jika aktif, bukan TMP, dan toko_minggu_on pada Senin minggu itu. Toko yang tidak ada di pelanggan = false.';

REVOKE ALL ON FUNCTION public.toko_benefit_minggu_on(text, date) FROM PUBLIC;
REVOKE ALL ON FUNCTION public.toko_benefit_minggu_on(text, date) FROM anon;
GRANT EXECUTE ON FUNCTION public.toko_benefit_minggu_on(text, date)
  TO authenticated, postgres, service_role;

NOTIFY pgrst, 'reload schema';
