-- Unggah CSV pelanggan (admin) timeout "canceling statement due to statement timeout".
-- Sebab: tiap baris CSV menjalankan sampai 7 UPDATE dengan WHERE lower(id_pelanggan) = lower(...)
-- tanpa index, jadi tiap UPDATE membaca seluruh tabel pelanggan. 700 baris = ribuan scan penuh.
-- Perbaikan: index lower(id_pelanggan), id kanonik dicari sekali per baris, lalu SATU UPDATE
-- per baris (trigger riwayat rute 165 hanya jalan sekali per toko). Hasil dan pesan sama seperti 060.
-- Jalankan SETELAH 174. Boleh diulang. Tidak mengubah data atau rute per tanggal (174).

CREATE INDEX IF NOT EXISTS pelanggan_lower_id_idx
  ON public.pelanggan (lower(id_pelanggan));

-- Sejak 165, hapus toko yang belum dipakai gagal karena FK riwayat rute. Ikut terhapus.
ALTER TABLE public.pelanggan_rute_riwayat
  DROP CONSTRAINT IF EXISTS pelanggan_rute_riwayat_id_pelanggan_fkey;
ALTER TABLE public.pelanggan_rute_riwayat
  ADD CONSTRAINT pelanggan_rute_riwayat_id_pelanggan_fkey
  FOREIGN KEY (id_pelanggan) REFERENCES public.pelanggan (id_pelanggan)
  ON DELETE CASCADE;

DROP FUNCTION IF EXISTS public.admin_pelanggan_csv(jsonb);

CREATE FUNCTION public.admin_pelanggan_csv(p_baris jsonb)
RETURNS TABLE (
  baris integer,
  id_pelanggan text,
  aksi text,
  ok boolean,
  pesan text
)
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
SET row_security = off
AS $$
DECLARE
  v_e jsonb;
  v_i integer := 0;
  v_id text;
  v_real text;
  v_hapus boolean;
  v_pakai boolean;
  v_teks text;
  v_set_nama boolean;
  v_set_rute boolean;
  v_set_visit boolean;
  v_set_urutan boolean;
  v_set_lat boolean;
  v_set_lng boolean;
  v_set_aktif boolean;
  v_nama text;
  v_rute text;
  v_visit text;
  v_urutan integer;
  v_lat double precision;
  v_lng double precision;
  v_aktif boolean;
BEGIN
  IF NOT public.admin_sedang_login() THEN
    RAISE EXCEPTION 'Hanya akun admin yang boleh masuk web ini.';
  END IF;
  IF p_baris IS NULL OR jsonb_typeof(p_baris) <> 'array' THEN
    RAISE EXCEPTION 'Data CSV kosong.';
  END IF;
  IF jsonb_array_length(p_baris) > 3000 THEN
    RAISE EXCEPTION 'Maksimal 3000 baris per unggah.';
  END IF;

  FOR v_e IN SELECT value FROM jsonb_array_elements(p_baris)
  LOOP
    v_i := v_i + 1;
    baris := v_i;
    id_pelanggan := btrim(COALESCE(v_e->>'id_pelanggan', ''));
    aksi := '';
    ok := false;
    pesan := '';
    BEGIN
      v_id := id_pelanggan;
      IF v_id = '' THEN
        RAISE EXCEPTION 'Id pelanggan wajib diisi.';
      END IF;
      v_hapus := COALESCE((v_e->>'hapus')::boolean, false);
      SELECT p.id_pelanggan INTO v_real
      FROM public.pelanggan p
      WHERE lower(p.id_pelanggan) = lower(v_id)
      ORDER BY (p.id_pelanggan = v_id) DESC, p.id_pelanggan
      LIMIT 1;
      IF v_real IS NULL THEN
        RAISE EXCEPTION 'Toko baru hanya dari aplikasi salesman.';
      END IF;

      IF v_hapus THEN
        SELECT EXISTS (
          SELECT 1 FROM public.transaksi t WHERE t.id_pelanggan = v_real
        ) OR EXISTS (
          SELECT 1 FROM public.kunjungan_sales k WHERE k.id_pelanggan = v_real
        ) OR EXISTS (
          SELECT 1 FROM public.kunjungan_pengirim k WHERE k.id_pelanggan = v_real
        ) OR EXISTS (
          SELECT 1 FROM public.retur_toko r WHERE r.id_pelanggan = v_real
        ) INTO v_pakai;
        IF v_pakai THEN
          UPDATE public.pelanggan p
          SET aktif = false
          WHERE p.id_pelanggan = v_real;
          aksi := 'nonaktif';
          ok := true;
          pesan := 'Sudah dipakai nota/kunjungan. Tidak dihapus, dinonaktifkan.';
        ELSE
          DELETE FROM public.pelanggan p WHERE p.id_pelanggan = v_real;
          aksi := 'hapus';
          ok := true;
          pesan := 'Dihapus.';
        END IF;
      ELSE
        v_set_nama := false;
        v_set_rute := false;
        v_set_visit := false;
        v_set_urutan := false;
        v_set_lat := false;
        v_set_lng := false;
        v_set_aktif := false;

        v_nama := upper(btrim(COALESCE(v_e->>'nama_pelanggan', v_e->>'nama', '')));
        IF v_nama <> '' THEN
          v_set_nama := true;
        END IF;

        IF v_e ? 'rute' THEN
          v_teks := btrim(COALESCE(v_e->>'rute', ''));
          IF v_teks IN ('-', '0') THEN
            v_set_rute := true;
            v_rute := NULL;
          ELSIF v_teks <> '' THEN
            IF NOT EXISTS (
              SELECT 1 FROM public.users u
              WHERE u.peran = 'sales' AND btrim(u.rute) = v_teks
            ) THEN
              RAISE EXCEPTION 'Rute % bukan rute salesman.', v_teks;
            END IF;
            v_set_rute := true;
            v_rute := v_teks;
          END IF;
        END IF;

        IF v_e ? 'visit' THEN
          v_teks := btrim(COALESCE(v_e->>'visit', ''));
          IF v_teks IN ('-', '0') THEN
            v_set_visit := true;
            v_visit := NULL;
          ELSIF v_teks <> '' THEN
            IF v_teks NOT IN (
              'Senin', 'Selasa', 'Rabu', 'Kamis', 'Jumat', 'Sabtu', 'Minggu'
            ) THEN
              RAISE EXCEPTION 'Hari visit harus Senin–Minggu.';
            END IF;
            v_set_visit := true;
            v_visit := v_teks;
          END IF;
        END IF;

        IF v_e ? 'urutan' AND nullif(btrim(COALESCE(v_e->>'urutan', '')), '') IS NOT NULL THEN
          v_urutan := (v_e->>'urutan')::integer;
          v_set_urutan := true;
        END IF;
        IF v_e ? 'latitude' AND nullif(btrim(COALESCE(v_e->>'latitude', '')), '') IS NOT NULL THEN
          v_lat := replace(btrim(v_e->>'latitude'), ',', '.')::double precision;
          v_set_lat := true;
        END IF;
        IF v_e ? 'longitude' AND nullif(btrim(COALESCE(v_e->>'longitude', '')), '') IS NOT NULL THEN
          v_lng := replace(btrim(v_e->>'longitude'), ',', '.')::double precision;
          v_set_lng := true;
        END IF;
        IF v_e ? 'aktif' AND nullif(btrim(COALESCE(v_e->>'aktif', '')), '') IS NOT NULL THEN
          v_aktif := (v_e->>'aktif')::boolean;
          v_set_aktif := true;
        END IF;

        UPDATE public.pelanggan p
        SET
          nama_pelanggan = CASE WHEN v_set_nama THEN v_nama ELSE p.nama_pelanggan END,
          rute = CASE WHEN v_set_rute THEN v_rute ELSE p.rute END,
          visit = CASE WHEN v_set_visit THEN v_visit ELSE p.visit END,
          urutan = CASE WHEN v_set_urutan THEN v_urutan ELSE p.urutan END,
          latitude = CASE WHEN v_set_lat THEN v_lat ELSE p.latitude END,
          longitude = CASE WHEN v_set_lng THEN v_lng ELSE p.longitude END,
          aktif = CASE WHEN v_set_aktif THEN v_aktif ELSE p.aktif END
        WHERE p.id_pelanggan = v_real
          AND (
            (v_set_nama AND p.nama_pelanggan IS DISTINCT FROM v_nama)
            OR (v_set_rute AND p.rute IS DISTINCT FROM v_rute)
            OR (v_set_visit AND p.visit IS DISTINCT FROM v_visit)
            OR (v_set_urutan AND p.urutan IS DISTINCT FROM v_urutan)
            OR (v_set_lat AND p.latitude IS DISTINCT FROM v_lat)
            OR (v_set_lng AND p.longitude IS DISTINCT FROM v_lng)
            OR (v_set_aktif AND p.aktif IS DISTINCT FROM v_aktif)
          );
        aksi := 'ubah';
        ok := true;
        pesan := 'Diubah.';
      END IF;
    EXCEPTION WHEN OTHERS THEN
      ok := false;
      pesan := SQLERRM;
    END;
    RETURN NEXT;
  END LOOP;
END;
$$;

REVOKE ALL ON FUNCTION public.admin_pelanggan_csv(jsonb) FROM PUBLIC;
REVOKE ALL ON FUNCTION public.admin_pelanggan_csv(jsonb) FROM anon;
GRANT EXECUTE ON FUNCTION public.admin_pelanggan_csv(jsonb)
  TO authenticated, postgres, service_role;

NOTIFY pgrst, 'reload schema';
