-- Nonaktif / aktifkan lagi satu akun sales app Obos.
-- Kontrak app HP (PR Obos): tabel public."user", kolom aktif.
-- Nonaktif: aktif = false. Aktif lagi: aktif = true.
-- App menolak false, 0, dan teks false/nonaktif. Null masih boleh masuk.
-- Kolom akun yang sudah dibaca app: email, password, rute, salesman.
-- Kunci perangkat lain: public.session (email). Hapus baris itu saat nonaktif.
-- Bukan public.users. Jangan ubah pelanggan, barang, atau histori penjualan.
-- Merge tidak menjalankan file ini. SQL Editor → Run. Boleh diulang.
-- Jalankan hanya di project yang dipakai app Obos di HP, dan project itu
-- harus sama dengan web admin. Jika tabel "user" atau session tidak ada, file ini berhenti.
-- Nama user adalah kata cadangan PostgreSQL, jadi ditulis public."user".

DO $$
BEGIN
  IF to_regclass('public."user"') IS NULL THEN
    RAISE EXCEPTION
      'Tabel public."user" tidak ada. Jangan lanjut. Buka project Supabase yang dipakai app Obos di HP, lalu pastikan tabel user ada.';
  END IF;
  IF to_regclass('public.session') IS NULL THEN
    RAISE EXCEPTION
      'Tabel public.session tidak ada. Jangan lanjut. App Obos memakai tabel session untuk kunci HP.';
  END IF;
  IF to_regprocedure('public.admin_sedang_login()') IS NULL THEN
    RAISE EXCEPTION
      'Fungsi public.admin_sedang_login() tidak ada. Web admin tidak bisa memanggil tombol ini di project tersebut.';
  END IF;
  IF NOT EXISTS (
    SELECT 1
    FROM information_schema.columns
    WHERE table_schema = 'public'
      AND table_name = 'user'
      AND column_name = 'email'
  ) OR NOT EXISTS (
    SELECT 1
    FROM information_schema.columns
    WHERE table_schema = 'public'
      AND table_name = 'user'
      AND column_name = 'password'
  ) OR NOT EXISTS (
    SELECT 1
    FROM information_schema.columns
    WHERE table_schema = 'public'
      AND table_name = 'user'
      AND column_name = 'rute'
  ) OR NOT EXISTS (
    SELECT 1
    FROM information_schema.columns
    WHERE table_schema = 'public'
      AND table_name = 'user'
      AND column_name = 'salesman'
  ) THEN
    RAISE EXCEPTION
      'Tabel public."user" harus punya kolom email, password, rute, dan salesman.';
  END IF;
  IF NOT EXISTS (
    SELECT 1
    FROM information_schema.columns
    WHERE table_schema = 'public'
      AND table_name = 'session'
      AND column_name = 'email'
  ) THEN
    RAISE EXCEPTION
      'Tabel public.session harus punya kolom email.';
  END IF;
END;
$$;

ALTER TABLE public."user"
  ADD COLUMN IF NOT EXISTS aktif boolean NOT NULL DEFAULT true;

COMMENT ON COLUMN public."user".aktif IS
  'false = akun sales nonaktif. App Obos PR menolak login dan mengeluarkan HP jika aktif false/0/nonaktif. Null masih boleh masuk.';

CREATE OR REPLACE FUNCTION public.obos_cabut_sesi_auth(p_email text)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, auth
AS $$
DECLARE
  v_email text;
  v_uid uuid;
BEGIN
  v_email := lower(btrim(COALESCE(p_email, '')));
  IF v_email = '' THEN
    RETURN;
  END IF;

  SELECT u.id
  INTO v_uid
  FROM auth.users u
  WHERE lower(btrim(u.email)) = v_email
  LIMIT 1;

  IF v_uid IS NULL THEN
    RETURN;
  END IF;

  BEGIN
    IF to_regclass('auth.refresh_tokens') IS NOT NULL THEN
      DELETE FROM auth.refresh_tokens
      WHERE user_id::text = v_uid::text
         OR (
           to_regclass('auth.sessions') IS NOT NULL
           AND session_id IN (
             SELECT s.id FROM auth.sessions s WHERE s.user_id = v_uid
           )
         );
    END IF;
  EXCEPTION WHEN OTHERS THEN
    NULL;
  END;

  BEGIN
    IF to_regclass('auth.sessions') IS NOT NULL THEN
      DELETE FROM auth.sessions
      WHERE user_id = v_uid;
    END IF;
  EXCEPTION WHEN OTHERS THEN
    NULL;
  END;
END;
$$;

CREATE OR REPLACE FUNCTION public.obos_set_ban_auth(p_email text, p_nonaktif boolean)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, auth
AS $$
DECLARE
  v_email text;
BEGIN
  v_email := lower(btrim(COALESCE(p_email, '')));
  IF v_email = '' THEN
    RETURN;
  END IF;

  BEGIN
    IF COALESCE(p_nonaktif, false) THEN
      UPDATE auth.users
      SET banned_until = 'infinity'::timestamptz
      WHERE lower(btrim(email)) = v_email;
    ELSE
      UPDATE auth.users
      SET banned_until = NULL
      WHERE lower(btrim(email)) = v_email;
    END IF;
  EXCEPTION WHEN OTHERS THEN
    NULL;
  END;
END;
$$;

CREATE OR REPLACE FUNCTION public.obos_user_setelah_aktif()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, auth
AS $$
BEGIN
  IF TG_OP = 'UPDATE'
     AND COALESCE(OLD.aktif, true) IS DISTINCT FROM COALESCE(NEW.aktif, true) THEN
    IF COALESCE(NEW.aktif, true) = false THEN
      DELETE FROM public.session
      WHERE lower(btrim(email)) = lower(btrim(NEW.email));
      PERFORM public.obos_cabut_sesi_auth(NEW.email);
      PERFORM public.obos_set_ban_auth(NEW.email, true);
    ELSE
      PERFORM public.obos_set_ban_auth(NEW.email, false);
    END IF;
  END IF;
  RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS obos_user_setelah_aktif_trg ON public."user";
CREATE TRIGGER obos_user_setelah_aktif_trg
  AFTER UPDATE OF aktif ON public."user"
  FOR EACH ROW
  EXECUTE PROCEDURE public.obos_user_setelah_aktif();

CREATE OR REPLACE FUNCTION public.obos_session_tolak_nonaktif()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
BEGIN
  IF EXISTS (
    SELECT 1
    FROM public."user" u
    WHERE lower(btrim(u.email)) = lower(btrim(NEW.email))
      AND COALESCE(u.aktif, true) = false
  ) THEN
    RAISE EXCEPTION 'Akun sales sudah dinonaktifkan.';
  END IF;
  RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS obos_session_tolak_nonaktif_trg ON public.session;
CREATE TRIGGER obos_session_tolak_nonaktif_trg
  BEFORE INSERT OR UPDATE ON public.session
  FOR EACH ROW
  EXECUTE PROCEDURE public.obos_session_tolak_nonaktif();

DROP FUNCTION IF EXISTS public.admin_akun_sales_daftar();
CREATE FUNCTION public.admin_akun_sales_daftar()
RETURNS TABLE (
  email text,
  salesman text,
  rute text,
  aktif boolean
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
    btrim(u.email),
    btrim(COALESCE(u.salesman, '')),
    btrim(COALESCE(u.rute, '')),
    COALESCE(u.aktif, true)
  FROM public."user" u
  WHERE btrim(COALESCE(u.email, '')) <> ''
  ORDER BY COALESCE(u.aktif, true) DESC, lower(btrim(COALESCE(u.salesman, ''))), lower(btrim(u.email));
END;
$$;

DROP FUNCTION IF EXISTS public.admin_akun_sales_set_aktif(text, boolean);
CREATE FUNCTION public.admin_akun_sales_set_aktif(p_email text, p_aktif boolean)
RETURNS TABLE (
  email text,
  salesman text,
  rute text,
  aktif boolean
)
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
SET row_security = off
AS $$
DECLARE
  v_email text;
  v_jumlah integer;
BEGIN
  IF NOT public.admin_sedang_login() THEN
    RAISE EXCEPTION 'Hanya akun admin yang boleh masuk web ini.';
  END IF;

  v_email := lower(btrim(COALESCE(p_email, '')));
  IF v_email = '' THEN
    RAISE EXCEPTION 'Email akun sales wajib diisi.';
  END IF;
  IF p_aktif IS NULL THEN
    RAISE EXCEPTION 'Status aktif wajib diisi.';
  END IF;

  SELECT count(*)
  INTO v_jumlah
  FROM public."user" u
  WHERE lower(btrim(u.email)) = v_email;

  IF v_jumlah = 0 THEN
    RAISE EXCEPTION 'Akun sales tidak ada di tabel user.';
  END IF;
  IF v_jumlah > 1 THEN
    RAISE EXCEPTION 'Email akun sales tidak unik di tabel user.';
  END IF;

  UPDATE public."user" u
  SET aktif = p_aktif
  WHERE lower(btrim(u.email)) = v_email;

  -- Trigger sudah menghapus session, mencabut sesi Auth, dan ban/unban.
  -- Ulangi di sini supaya hasil tetap sama jika trigger belum terpasang.
  IF p_aktif = false THEN
    DELETE FROM public.session s
    WHERE lower(btrim(s.email)) = v_email;
    PERFORM public.obos_cabut_sesi_auth(v_email);
    PERFORM public.obos_set_ban_auth(v_email, true);
  ELSE
    PERFORM public.obos_set_ban_auth(v_email, false);
  END IF;

  RETURN QUERY
  SELECT
    btrim(u.email),
    btrim(COALESCE(u.salesman, '')),
    btrim(COALESCE(u.rute, '')),
    COALESCE(u.aktif, true)
  FROM public."user" u
  WHERE lower(btrim(u.email)) = v_email;
END;
$$;

REVOKE ALL ON FUNCTION public.obos_cabut_sesi_auth(text) FROM PUBLIC;
REVOKE ALL ON FUNCTION public.obos_set_ban_auth(text, boolean) FROM PUBLIC;
REVOKE ALL ON FUNCTION public.obos_user_setelah_aktif() FROM PUBLIC;
REVOKE ALL ON FUNCTION public.obos_session_tolak_nonaktif() FROM PUBLIC;
REVOKE ALL ON FUNCTION public.admin_akun_sales_daftar() FROM PUBLIC;
REVOKE ALL ON FUNCTION public.admin_akun_sales_set_aktif(text, boolean) FROM PUBLIC;

GRANT EXECUTE ON FUNCTION public.admin_akun_sales_daftar()
  TO authenticated, postgres, service_role;
GRANT EXECUTE ON FUNCTION public.admin_akun_sales_set_aktif(text, boolean)
  TO authenticated, postgres, service_role;
GRANT EXECUTE ON FUNCTION public.obos_cabut_sesi_auth(text)
  TO postgres, service_role;
GRANT EXECUTE ON FUNCTION public.obos_set_ban_auth(text, boolean)
  TO postgres, service_role;

NOTIFY pgrst, 'reload schema';
