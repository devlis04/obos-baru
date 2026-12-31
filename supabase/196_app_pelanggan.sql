-- App HP toko: akun dibuat admin, toko pesan barang, nota langsung diproses.
-- Sales tetap boleh input. Gudang packing nota berstatus diproses seperti order sales.
-- Jalankan SETELAH 163 dan 193. SQL Editor → Run. Boleh diulang.
-- Merge tidak menjalankan file ini. Jangan jalankan otomatis.

CREATE EXTENSION IF NOT EXISTS pgcrypto;

ALTER TABLE public.users
  ADD COLUMN IF NOT EXISTS id_pelanggan text;

ALTER TABLE public.users
  DROP CONSTRAINT IF EXISTS users_peran_chk;
ALTER TABLE public.users
  ADD CONSTRAINT users_peran_chk
  CHECK (peran IN ('sales', 'gudang', 'admin', 'pengirim', 'pelanggan'));

ALTER TABLE public.users
  DROP CONSTRAINT IF EXISTS users_pelanggan_id_chk;
ALTER TABLE public.users
  ADD CONSTRAINT users_pelanggan_id_chk
  CHECK (
    (peran = 'pelanggan' AND id_pelanggan IS NOT NULL AND btrim(id_pelanggan) <> '')
    OR (peran <> 'pelanggan' AND (id_pelanggan IS NULL OR btrim(id_pelanggan) = ''))
  );

CREATE UNIQUE INDEX IF NOT EXISTS users_id_pelanggan_uidx
  ON public.users (lower(btrim(id_pelanggan)))
  WHERE id_pelanggan IS NOT NULL AND btrim(id_pelanggan) <> '';

COMMENT ON COLUMN public.users.id_pelanggan IS
  'Kode toko SBGO…. Hanya untuk peran pelanggan.';
COMMENT ON COLUMN public.users.peran IS
  'sales | gudang | admin | pengirim | pelanggan';

CREATE OR REPLACE FUNCTION public.users_rapikan()
RETURNS trigger
LANGUAGE plpgsql
AS $$
BEGIN
  NEW.email := lower(btrim(NEW.email));
  NEW.nama := btrim(NEW.nama);
  NEW.peran := lower(btrim(NEW.peran));
  NEW.rute := btrim(COALESCE(NEW.rute, ''));
  IF NEW.id_pelanggan IS NOT NULL THEN
    NEW.id_pelanggan := nullif(upper(btrim(NEW.id_pelanggan)), '');
  END IF;
  IF NEW.peran <> 'pelanggan' THEN
    NEW.id_pelanggan := NULL;
  END IF;
  IF NEW.kunci_hp IS NOT NULL THEN
    NEW.kunci_hp := nullif(btrim(NEW.kunci_hp), '');
  END IF;
  IF NEW.sesi_login IS NOT NULL THEN
    NEW.sesi_login := nullif(btrim(NEW.sesi_login), '');
  END IF;
  RETURN NEW;
END;
$$;

CREATE OR REPLACE FUNCTION public.email_akun_toko(p_id text)
RETURNS text
LANGUAGE sql
IMMUTABLE
AS $$
  SELECT lower(btrim(COALESCE(p_id, ''))) || '@toko.obos';
$$;

CREATE OR REPLACE FUNCTION public.pelanggan_sedang_login()
RETURNS boolean
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public
AS $$
  SELECT public.hp_sedang_login('pelanggan');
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
BEGIN
  v_email := public.email_jwt();
  v_sesi := public.sesi_jwt();
  v_kunci := btrim(COALESCE(p_kunci, ''));
  IF v_email = '' OR v_sesi = '' THEN
    RETURN false;
  END IF;

  PERFORM pg_advisory_xact_lock(hashtext('public.hp_login:' || v_email));

  SELECT peran, is_login, kunci_hp
  INTO v_peran, v_login, v_hp
  FROM public.users
  WHERE lower(trim(email)) = v_email
  FOR UPDATE;

  IF v_peran IS NULL OR v_peran NOT IN ('sales', 'gudang', 'pengirim', 'admin', 'pelanggan') THEN
    RETURN false;
  END IF;

  IF COALESCE(p_is_login, false) THEN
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

CREATE OR REPLACE FUNCTION public.pelanggan_toko_saya()
RETURNS TABLE (
  id_pelanggan text,
  nama_pelanggan text,
  rute text
)
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = public
SET row_security = off
AS $$
BEGIN
  IF NOT public.pelanggan_sedang_login() THEN
    RAISE EXCEPTION 'Sesi login tidak aktif.';
  END IF;
  RETURN QUERY
  SELECT p.id_pelanggan, p.nama_pelanggan, COALESCE(p.rute, '')
  FROM public.users u
  JOIN public.pelanggan p ON p.id_pelanggan = u.id_pelanggan
  WHERE lower(trim(u.email)) = public.email_jwt()
    AND u.peran = 'pelanggan'
    AND COALESCE(p.aktif, true)
  LIMIT 1;
END;
$$;

CREATE OR REPLACE FUNCTION public.admin_pelanggan_akun_lihat(p_id text)
RETURNS TABLE (
  id_pelanggan text,
  email text,
  ada boolean
)
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = public
SET row_security = off
AS $$
DECLARE
  v_id text;
BEGIN
  IF NOT public.admin_sedang_login() THEN
    RAISE EXCEPTION 'Hanya akun admin yang boleh melihat akun toko.';
  END IF;
  v_id := upper(btrim(COALESCE(p_id, '')));
  IF v_id = '' THEN
    RAISE EXCEPTION 'Kode toko kosong.';
  END IF;
  RETURN QUERY
  SELECT
    v_id,
    COALESCE(u.email, public.email_akun_toko(v_id)),
    u.email IS NOT NULL
  FROM (SELECT 1) AS x
  LEFT JOIN public.users u
    ON u.peran = 'pelanggan'
   AND upper(btrim(u.id_pelanggan)) = v_id;
END;
$$;

CREATE OR REPLACE FUNCTION public.admin_pelanggan_akun_simpan(
  p_id text,
  p_sandi text
)
RETURNS text
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, auth, extensions
SET row_security = off
AS $$
DECLARE
  v_id text;
  v_sandi text;
  v_email text;
  v_nama text;
  v_uid uuid;
  v_ada uuid;
BEGIN
  IF NOT public.admin_sedang_login() THEN
    RAISE EXCEPTION 'Hanya akun admin yang boleh membuat akun toko.';
  END IF;

  v_id := upper(btrim(COALESCE(p_id, '')));
  v_sandi := COALESCE(p_sandi, '');
  IF v_id = '' THEN
    RAISE EXCEPTION 'Kode toko kosong.';
  END IF;
  IF length(v_sandi) < 6 THEN
    RAISE EXCEPTION 'Kata sandi minimal 6 karakter.';
  END IF;

  SELECT p.nama_pelanggan INTO v_nama
  FROM public.pelanggan p
  WHERE p.id_pelanggan = v_id;
  IF v_nama IS NULL THEN
    RAISE EXCEPTION 'Toko tidak ditemukan.';
  END IF;

  v_email := public.email_akun_toko(v_id);

  IF EXISTS (
    SELECT 1 FROM public.users u
    WHERE lower(trim(u.email)) = v_email
      AND u.peran <> 'pelanggan'
  ) THEN
    RAISE EXCEPTION 'Email akun toko sudah dipakai peran lain.';
  END IF;

  SELECT u.id INTO v_ada
  FROM auth.users u
  WHERE lower(u.email) = v_email
  LIMIT 1;

  IF v_ada IS NULL THEN
    v_uid := gen_random_uuid();
    INSERT INTO auth.users (
      instance_id,
      id,
      aud,
      role,
      email,
      encrypted_password,
      email_confirmed_at,
      raw_app_meta_data,
      raw_user_meta_data,
      created_at,
      updated_at,
      confirmation_token,
      recovery_token,
      email_change_token_new,
      email_change
    ) VALUES (
      '00000000-0000-0000-0000-000000000000',
      v_uid,
      'authenticated',
      'authenticated',
      v_email,
      crypt(v_sandi, gen_salt('bf')),
      now(),
      '{"provider":"email","providers":["email"]}'::jsonb,
      jsonb_build_object('id_pelanggan', v_id),
      now(),
      now(),
      '',
      '',
      '',
      ''
    );

    INSERT INTO auth.identities (
      id,
      user_id,
      identity_data,
      provider,
      provider_id,
      last_sign_in_at,
      created_at,
      updated_at
    ) VALUES (
      gen_random_uuid(),
      v_uid,
      jsonb_build_object(
        'sub', v_uid::text,
        'email', v_email,
        'email_verified', true
      ),
      'email',
      v_uid::text,
      now(),
      now(),
      now()
    );
  ELSE
    v_uid := v_ada;
    UPDATE auth.users
    SET
      encrypted_password = crypt(v_sandi, gen_salt('bf')),
      email_confirmed_at = COALESCE(email_confirmed_at, now()),
      updated_at = now()
    WHERE id = v_uid;
  END IF;

  INSERT INTO public.users (email, nama, peran, rute, id_pelanggan, is_login)
  VALUES (v_email, v_nama, 'pelanggan', '', v_id, false)
  ON CONFLICT (email) DO UPDATE
  SET
    nama = EXCLUDED.nama,
    peran = 'pelanggan',
    rute = '',
    id_pelanggan = EXCLUDED.id_pelanggan;

  RETURN v_id;
END;
$$;

CREATE OR REPLACE FUNCTION public.pelanggan_barang_katalog()
RETURNS TABLE (
  id_barang text,
  id_grup text,
  nama_barang text,
  kategori text,
  stok numeric,
  harga_jual integer,
  min_strat_1 integer,
  jual_strat_1 integer,
  min_strat_2 integer,
  jual_strat_2 integer,
  min_strat_3 integer,
  jual_strat_3 integer,
  min_strat_4 integer,
  jual_strat_4 integer,
  min_strat_5 integer,
  jual_strat_5 integer,
  min_strat_6 integer,
  jual_strat_6 integer
)
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = public
SET row_security = off
AS $$
DECLARE
  v_buku bigint;
BEGIN
  IF NOT public.pelanggan_sedang_login() THEN
    RAISE EXCEPTION 'Sesi login tidak aktif.';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM public.pelanggan_toko_saya()) THEN
    RAISE EXCEPTION 'Toko tidak aktif.';
  END IF;
  v_buku := public.setoran_buku_terbuka();
  RETURN QUERY
  SELECT
    b.id_barang,
    b.id_grup,
    b.nama_barang,
    b.kategori,
    COALESCE(so.stok_hitung, b.stok),
    b.harga_jual,
    b.min_strat_1, b.jual_strat_1,
    b.min_strat_2, b.jual_strat_2,
    b.min_strat_3, b.jual_strat_3,
    b.min_strat_4, b.jual_strat_4,
    b.min_strat_5, b.jual_strat_5,
    b.min_strat_6, b.jual_strat_6
  FROM public.barang b
  LEFT JOIN public.stok_opname so
    ON so.id_setoran_buku = v_buku
   AND so.id_barang = b.id_barang
  WHERE btrim(b.id_barang) <> ''
    AND b.aktif
  ORDER BY lower(b.nama_barang), b.id_barang
  LIMIT 8000;
END;
$$;

CREATE OR REPLACE FUNCTION public.pelanggan_simpan_transaksi(p_items jsonb)
RETURNS text
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
SET row_security = off
AS $$
DECLARE
  v_id text;
  v_nama text;
  v_rute text;
  v_nota text;
  v_jumlah integer;
BEGIN
  IF NOT public.pelanggan_sedang_login() THEN
    RAISE EXCEPTION 'Sesi login tidak aktif.';
  END IF;

  SELECT t.id_pelanggan, t.nama_pelanggan, t.rute
  INTO v_id, v_nama, v_rute
  FROM public.pelanggan_toko_saya() t
  LIMIT 1;

  IF v_id IS NULL THEN
    RAISE EXCEPTION 'Toko tidak aktif.';
  END IF;
  IF btrim(COALESCE(v_rute, '')) = '' THEN
    RAISE EXCEPTION 'Toko belum punya rute. Hubungi admin.';
  END IF;
  IF p_items IS NULL OR jsonb_typeof(p_items) <> 'array' THEN
    RAISE EXCEPTION 'Keranjang kosong.';
  END IF;

  SELECT COUNT(*) INTO v_jumlah
  FROM jsonb_array_elements(p_items) AS e
  WHERE btrim(COALESCE(e->>'id_barang', '')) <> ''
    AND COALESCE((e->>'qty')::integer, 0) > 0;
  IF COALESCE(v_jumlah, 0) <= 0 THEN
    RAISE EXCEPTION 'Keranjang kosong.';
  END IF;

  v_nota := 'ORD-' || v_id || '-' || (EXTRACT(EPOCH FROM clock_timestamp()) * 1000)::bigint::text;

  INSERT INTO public.transaksi (
    id_transaksi, id_pelanggan, nama_pelanggan, rute, status, waktu_order, pending
  ) VALUES (
    v_nota, v_id, upper(btrim(v_nama)), v_rute, 'diproses', timezone('utc', now()), false
  );

  v_jumlah := public.sales_isi_item_order(v_nota, p_items);
  IF v_jumlah <= 0 THEN
    DELETE FROM public.transaksi WHERE id_transaksi = v_nota;
    RAISE EXCEPTION 'Barang order tidak valid.';
  END IF;

  RETURN v_nota;
END;
$$;

REVOKE ALL ON FUNCTION public.email_akun_toko(text) FROM PUBLIC;
REVOKE ALL ON FUNCTION public.pelanggan_sedang_login() FROM PUBLIC;
REVOKE ALL ON FUNCTION public.pelanggan_toko_saya() FROM PUBLIC;
REVOKE ALL ON FUNCTION public.admin_pelanggan_akun_lihat(text) FROM PUBLIC;
REVOKE ALL ON FUNCTION public.admin_pelanggan_akun_simpan(text, text) FROM PUBLIC;
REVOKE ALL ON FUNCTION public.pelanggan_barang_katalog() FROM PUBLIC;
REVOKE ALL ON FUNCTION public.pelanggan_simpan_transaksi(jsonb) FROM PUBLIC;
REVOKE ALL ON FUNCTION public.hp_apply_is_login(boolean, text) FROM PUBLIC;

GRANT EXECUTE ON FUNCTION public.email_akun_toko(text) TO authenticated, postgres, service_role;
GRANT EXECUTE ON FUNCTION public.pelanggan_sedang_login() TO authenticated, postgres, service_role;
GRANT EXECUTE ON FUNCTION public.pelanggan_toko_saya() TO authenticated, postgres, service_role;
GRANT EXECUTE ON FUNCTION public.admin_pelanggan_akun_lihat(text) TO authenticated, postgres, service_role;
GRANT EXECUTE ON FUNCTION public.admin_pelanggan_akun_simpan(text, text) TO authenticated, postgres, service_role;
GRANT EXECUTE ON FUNCTION public.pelanggan_barang_katalog() TO authenticated, postgres, service_role;
GRANT EXECUTE ON FUNCTION public.pelanggan_simpan_transaksi(jsonb) TO authenticated, postgres, service_role;
GRANT EXECUTE ON FUNCTION public.hp_apply_is_login(boolean, text) TO authenticated, postgres, service_role;

NOTIFY pgrst, 'reload schema';
