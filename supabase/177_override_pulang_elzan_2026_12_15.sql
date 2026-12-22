-- Override SEMENTARA: Elzan (alhanlimabelas@gmail.com) boleh scan pulang
-- tanpa simpan setoran, HANYA pada 2026-12-15 (hari lokal Asia/Jakarta).
-- Akun lain dan tanggal lain tetap wajib setor dulu.
--
-- Kenapa dua fungsi:
--   1) Trigger absensi_pengirim_pulang_wajib_setor (108) menolak UPDATE waktu_keluar.
--   2) App pengirim (scan_absensi_layar) cek pengirim_setoran_lihat().sudah_ada
--      SEBELUM memanggil RPC — jadi lihat juga harus mengizinkan untuk hari ini.
-- Tutup buku / kunci malam TIDAK dilonggarkan: setoran tetap wajib sebelum tutup.
--
-- Setelah lewat 15 Des 2026 (Jakarta) pengecualian mati sendiri (cek tanggal).
-- Jalankan SETELAH 176. SQL Editor → Run. Boleh diulang.

CREATE OR REPLACE FUNCTION public.absensi_pengirim_pulang_wajib_setor()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
SET row_security = off
AS $$
DECLARE
  v_buku bigint;
  v_grup text;
  v_hari date := (timezone('Asia/Jakarta', clock_timestamp()))::date;
BEGIN
  IF TG_OP <> 'UPDATE' THEN
    RETURN NEW;
  END IF;
  IF COALESCE(NEW.peran, '') IS DISTINCT FROM 'pengirim' THEN
    RETURN NEW;
  END IF;
  IF OLD.waktu_keluar IS NOT NULL OR NEW.waktu_keluar IS NULL THEN
    RETURN NEW;
  END IF;

  -- Pengecualian 1 akun, 1 hari (Jakarta).
  IF lower(btrim(COALESCE(NEW.email, ''))) = 'alhanlimabelas@gmail.com'
     AND NEW.tanggal = DATE '2026-12-15'
     AND v_hari = DATE '2026-12-15'
  THEN
    RETURN NEW;
  END IF;

  v_buku := COALESCE(NEW.id_setoran_buku, OLD.id_setoran_buku);
  v_grup := public.pengirim_grup_rute(NEW.rute);
  IF v_buku IS NULL OR v_grup = '' THEN
    RETURN NEW;
  END IF;
  IF NOT EXISTS (
    SELECT 1
    FROM public.setoran_pengirim s
    WHERE s.rute_pengirim = v_grup
      AND s.id_setoran_buku = v_buku
  ) THEN
    RAISE EXCEPTION 'Simpan setoran dulu, baru scan pulang.';
  END IF;
  RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS absensi_pengirim_pulang_wajib_setor_trg ON public.absensi;
CREATE TRIGGER absensi_pengirim_pulang_wajib_setor_trg
  BEFORE UPDATE OF waktu_keluar ON public.absensi
  FOR EACH ROW
  EXECUTE FUNCTION public.absensi_pengirim_pulang_wajib_setor();

-- Salinan 123 + flag sudah_ada sementara agar cek client app lolos hari ini saja.
DROP FUNCTION IF EXISTS public.pengirim_setoran_lihat();
CREATE FUNCTION public.pengirim_setoran_lihat()
RETURNS TABLE (
  jumlah_transfer integer,
  jumlah_tunai integer,
  jumlah_bop integer,
  kasbon_supir integer,
  kasbon_kenek integer,
  sudah_ada boolean,
  bisa_ubah boolean,
  dicatat_oleh text,
  dicatat_rute text,
  bop_maks integer
)
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = public
SET row_security = off
AS $$
DECLARE
  v_rute text;
  v_buku bigint;
  v_maks integer;
  v_override boolean;
BEGIN
  IF NOT public.pengirim_sedang_login() THEN
    RETURN;
  END IF;
  v_maks := public.pengirim_bop_maks_hari();
  v_rute := public.pengirim_grup_rute(public.pengirim_rute_saya());
  v_buku := public.setoran_buku_terbuka();
  v_override :=
    lower(btrim(COALESCE(public.email_jwt(), ''))) = 'alhanlimabelas@gmail.com'
    AND (timezone('Asia/Jakarta', clock_timestamp()))::date = DATE '2026-12-15';
  IF v_rute IS NULL THEN
    RETURN;
  END IF;
  IF v_buku IS NULL THEN
    RETURN QUERY SELECT
      0, 0, 0, 0, 0, false, false, ''::text, ''::text, v_maks;
    RETURN;
  END IF;
  RETURN QUERY
  SELECT
    COALESCE(s.jumlah_transfer, 0),
    COALESCE(s.jumlah_tunai, 0),
    COALESCE(s.jumlah_bop, 0),
    COALESCE(s.kasbon_supir, 0),
    COALESCE(s.kasbon_kenek, 0),
    (s.id IS NOT NULL) OR v_override,
    true,
    COALESCE(s.dicatat_oleh, ''),
    COALESCE(s.dicatat_rute, ''),
    v_maks
  FROM (SELECT 1) z
  LEFT JOIN public.setoran_pengirim s
    ON s.rute_pengirim = v_rute
   AND s.id_setoran_buku = v_buku;
END;
$$;

REVOKE ALL ON FUNCTION public.pengirim_setoran_lihat() FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.pengirim_setoran_lihat()
  TO authenticated, postgres, service_role;

NOTIFY pgrst, 'reload schema';
