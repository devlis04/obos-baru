-- Nonaktif / aktifkan lagi satu akun sales.
-- Project: sama dengan web admin, https://obos1.alhan.web.id
-- Tabel akun HP: public.users. Kolom baru: aktif.
-- Nonaktif: aktif = false. Aktif lagi: aktif = true.
-- is_login hanya slot HP, bukan penonaktifan.
-- Tidak memakai tabel user atau session. Tidak mengubah pelanggan, barang, atau histori.
-- Merge tidak menjalankan file ini. SQL Editor → Run. Boleh diulang.
-- Hanya akun peran sales yang boleh diubah dari tombol admin.

DO $$
BEGIN
  IF to_regclass('public.users') IS NULL THEN
    RAISE EXCEPTION
      'Tabel public.users tidak ada. Jangan lanjut.';
  END IF;
  IF to_regprocedure('public.admin_sedang_login()') IS NULL THEN
    RAISE EXCEPTION
      'Fungsi public.admin_sedang_login() tidak ada. Web admin tidak bisa memanggil tombol ini.';
  END IF;
  IF NOT EXISTS (
    SELECT 1 FROM information_schema.columns
    WHERE table_schema = 'public' AND table_name = 'users' AND column_name = 'email'
  ) OR NOT EXISTS (
    SELECT 1 FROM information_schema.columns
    WHERE table_schema = 'public' AND table_name = 'users' AND column_name = 'nama'
  ) OR NOT EXISTS (
    SELECT 1 FROM information_schema.columns
    WHERE table_schema = 'public' AND table_name = 'users' AND column_name = 'peran'
  ) OR NOT EXISTS (
    SELECT 1 FROM information_schema.columns
    WHERE table_schema = 'public' AND table_name = 'users' AND column_name = 'rute'
  ) THEN
    RAISE EXCEPTION
      'Tabel public.users harus punya kolom email, nama, peran, dan rute.';
  END IF;
END;
$$;

ALTER TABLE public.users
  ADD COLUMN IF NOT EXISTS aktif boolean NOT NULL DEFAULT true;

COMMENT ON COLUMN public.users.aktif IS
  'false = akun sales nonaktif. Bukan is_login. App salesman menolak login dan mengeluarkan HP jika aktif false.';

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

  IF to_regclass('auth.sessions') IS NOT NULL THEN
    DELETE FROM auth.sessions
    WHERE user_id = v_uid;
  END IF;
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

  IF COALESCE(p_nonaktif, false) THEN
    UPDATE auth.users
    SET banned_until = 'infinity'::timestamptz
    WHERE lower(btrim(email)) = v_email;
  ELSE
    UPDATE auth.users
    SET banned_until = NULL
    WHERE lower(btrim(email)) = v_email;
  END IF;

  IF NOT FOUND THEN
    RAISE EXCEPTION
      'Akun Auth untuk email itu tidak ada. Sandi tidak bisa dikunci.';
  END IF;
END;
$$;

CREATE OR REPLACE FUNCTION public.hp_sedang_login(VARIADIC p_peran text[])
RETURNS boolean
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public
AS $$
  SELECT COALESCE(
    (
      SELECT u.is_login
        AND COALESCE(u.aktif, true)
        AND u.peran = ANY (p_peran)
        AND u.sesi_login IS NOT NULL
        AND btrim(u.sesi_login) <> ''
        AND u.sesi_login = public.sesi_jwt()
      FROM public.users u
      WHERE lower(trim(u.email)) = public.email_jwt()
        AND public.email_jwt() <> ''
      LIMIT 1
    ),
    false
  );
$$;

CREATE OR REPLACE FUNCTION public.hp_apply_is_login(
  p_is_login boolean,
  p_kunci text
)
RETURNS boolean
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_email text;
  v_peran text;
  v_kunci text;
  v_sesi text;
  v_login boolean;
  v_hp text;
  v_aktif boolean;
BEGIN
  v_email := public.email_jwt();
  v_sesi := public.sesi_jwt();
  v_kunci := btrim(COALESCE(p_kunci, ''));
  IF v_email = '' OR v_sesi = '' THEN
    RETURN false;
  END IF;

  PERFORM pg_advisory_xact_lock(hashtext('public.hp_login:' || v_email));

  SELECT peran, is_login, kunci_hp, COALESCE(aktif, true)
  INTO v_peran, v_login, v_hp, v_aktif
  FROM public.users
  WHERE lower(trim(email)) = v_email
  FOR UPDATE;

  IF v_peran IS NULL OR v_peran NOT IN ('sales', 'gudang', 'pengirim', 'admin') THEN
    RETURN false;
  END IF;

  IF COALESCE(p_is_login, false) THEN
    IF NOT COALESCE(v_aktif, true) THEN
      RETURN false;
    END IF;
    IF v_kunci = '' THEN
      RETURN false;
    END IF;
    IF COALESCE(v_login, false)
       AND v_hp IS NOT NULL
       AND btrim(v_hp) <> ''
       AND btrim(v_hp) IS DISTINCT FROM v_kunci THEN
      RETURN false;
    END IF;
    UPDATE public.users
    SET
      is_login = true,
      kunci_hp = v_kunci,
      sesi_login = v_sesi
    WHERE lower(trim(email)) = v_email;
    RETURN FOUND;
  END IF;

  IF v_hp IS NOT NULL
     AND btrim(v_hp) <> ''
     AND v_kunci <> ''
     AND btrim(v_hp) IS DISTINCT FROM v_kunci THEN
    RETURN false;
  END IF;

  UPDATE public.users
  SET
    is_login = false,
    kunci_hp = NULL,
    sesi_login = NULL
  WHERE lower(trim(email)) = v_email;
  RETURN FOUND;
END;
$$;

CREATE OR REPLACE FUNCTION public.rute_sales_saya()
RETURNS text
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public
AS $$
  SELECT nullif(btrim(u.rute), '')
  FROM public.users u
  WHERE lower(trim(u.email)) = public.email_jwt()
    AND u.peran = 'sales'
    AND COALESCE(u.aktif, true)
  LIMIT 1;
$$;

DROP FUNCTION IF EXISTS public.admin_akun_sales_daftar();
CREATE FUNCTION public.admin_akun_sales_daftar()
RETURNS TABLE (
  email text,
  nama text,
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
    btrim(COALESCE(u.nama, '')),
    btrim(COALESCE(u.rute, '')),
    COALESCE(u.aktif, true)
  FROM public.users u
  WHERE u.peran = 'sales'
    AND btrim(COALESCE(u.email, '')) <> ''
  ORDER BY COALESCE(u.aktif, true) DESC, lower(btrim(COALESCE(u.nama, ''))), lower(btrim(u.email));
END;
$$;

DROP FUNCTION IF EXISTS public.admin_akun_sales_set_aktif(text, boolean);
CREATE FUNCTION public.admin_akun_sales_set_aktif(p_email text, p_aktif boolean)
RETURNS TABLE (
  email text,
  nama text,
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
  v_peran text;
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

  SELECT u.peran
  INTO v_peran
  FROM public.users u
  WHERE lower(btrim(u.email)) = v_email;

  IF v_peran IS NULL THEN
    RAISE EXCEPTION 'Akun sales tidak ada di public.users.';
  END IF;
  IF v_peran <> 'sales' THEN
    RAISE EXCEPTION 'Hanya akun sales yang boleh dinonaktifkan dari sini.';
  END IF;

  IF p_aktif = false THEN
    -- Ban Auth dulu supaya sandi saja tidak bisa masuk di HP lain.
    PERFORM public.obos_set_ban_auth(v_email, true);
    PERFORM public.obos_cabut_sesi_auth(v_email);
    UPDATE public.users u
    SET
      aktif = false,
      is_login = false,
      kunci_hp = NULL,
      sesi_login = NULL
    WHERE lower(btrim(u.email)) = v_email
      AND u.peran = 'sales';
  ELSE
    UPDATE public.users u
    SET aktif = true
    WHERE lower(btrim(u.email)) = v_email
      AND u.peran = 'sales';
    PERFORM public.obos_set_ban_auth(v_email, false);
  END IF;

  RETURN QUERY
  SELECT
    btrim(u.email),
    btrim(COALESCE(u.nama, '')),
    btrim(COALESCE(u.rute, '')),
    COALESCE(u.aktif, true)
  FROM public.users u
  WHERE lower(btrim(u.email)) = v_email;
END;
$$;

REVOKE ALL ON FUNCTION public.obos_cabut_sesi_auth(text) FROM PUBLIC;
REVOKE ALL ON FUNCTION public.obos_set_ban_auth(text, boolean) FROM PUBLIC;
REVOKE ALL ON FUNCTION public.admin_akun_sales_daftar() FROM PUBLIC;
REVOKE ALL ON FUNCTION public.admin_akun_sales_set_aktif(text, boolean) FROM PUBLIC;

GRANT EXECUTE ON FUNCTION public.admin_akun_sales_daftar()
  TO authenticated, postgres, service_role;
GRANT EXECUTE ON FUNCTION public.admin_akun_sales_set_aktif(text, boolean)
  TO authenticated, postgres, service_role;
GRANT EXECUTE ON FUNCTION public.hp_sedang_login(text[])
  TO authenticated, postgres, service_role;
GRANT EXECUTE ON FUNCTION public.hp_apply_is_login(boolean, text)
  TO authenticated, postgres, service_role;
GRANT EXECUTE ON FUNCTION public.rute_sales_saya()
  TO authenticated, postgres, service_role;
GRANT EXECUTE ON FUNCTION public.obos_cabut_sesi_auth(text)
  TO postgres, service_role;
GRANT EXECUTE ON FUNCTION public.obos_set_ban_auth(text, boolean)
  TO postgres, service_role;

NOTIFY pgrst, 'reload schema';
