-- Unggah CSV Barang: harga_beli di CSV sekarang berlaku.
-- Sebab sebelumnya diabaikan: admin_barang_simpan (163) memaksa harga_beli = harga_beli lama
-- jika pemasok utama punya harga di supplier_harga ("modal ikut pemasok utama"), lalu
-- admin_barang_utama_set menimpa lagi dari supplier_harga pemasok utama.
-- Perbaikan: di admin_barang_csv, harga_beli CSV (> 0) ditulis ke supplier_harga pemasok utama
-- (INSERT/UPDATE), lalu harga_beli barang disamakan. Modal tetap = harga pemasok utama,
-- jadi aturan "modal ikut pemasok utama" tidak rusak. Harga pemasok lain tidak diubah.
-- harga_jual dan strata tetap dari CSV (tidak diskalakan ulang). Form Ubah barang tidak berubah.
-- Barang tanpa pemasok utama: harga_beli CSV langsung ke barang (seperti dulu).
-- harga_beli kosong/0 di CSV: harga modal tidak diubah.
-- Jalankan SETELAH 175. SQL Editor -> Run. Boleh diulang.

CREATE OR REPLACE FUNCTION public.admin_barang_csv(p_baris jsonb)
RETURNS TABLE (
  baris integer,
  id_barang text,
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
  v_nama text;
  v_satuan text;
  v_rincian text;
  v_full text;
  v_hapus boolean;
  v_ada boolean;
  v_pakai boolean;
  v_utama integer;
  v_aktif boolean;
  v_teks text;
  v_kanon text;
  v_beli_csv integer;
  v_lama integer;
  v_ubah_pemasok boolean;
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
    id_barang := btrim(COALESCE(v_e->>'id_barang', ''));
    aksi := '';
    ok := false;
    pesan := '';
    BEGIN
      v_id := id_barang;
      IF v_id = '' THEN
        RAISE EXCEPTION 'Id barang wajib diisi.';
      END IF;
      v_hapus := COALESCE((v_e->>'hapus')::boolean, false);
      SELECT EXISTS (
        SELECT 1 FROM public.barang b WHERE lower(b.id_barang) = lower(v_id)
      ) INTO v_ada;

      IF NOT v_ada THEN
        RAISE EXCEPTION 'SKU baru hanya dari Barang masuk.';
      END IF;

      IF v_hapus THEN
        SELECT EXISTS (
          SELECT 1 FROM public.transaksi_items i WHERE lower(i.id_barang) = lower(v_id)
        ) OR EXISTS (
          SELECT 1 FROM public.stok_opname so WHERE lower(so.id_barang) = lower(v_id)
        ) OR EXISTS (
          SELECT 1 FROM public.barang_masuk m WHERE lower(m.id_barang) = lower(v_id)
        ) INTO v_pakai;
        IF v_pakai THEN
          UPDATE public.barang b
          SET aktif = false
          WHERE lower(b.id_barang) = lower(v_id);
          aksi := 'nonaktif';
          ok := true;
          pesan := 'Sudah dipakai nota/buku. Tidak dihapus, dinonaktifkan.';
        ELSE
          DELETE FROM public.supplier_harga h
          WHERE lower(h.id_barang) = lower(v_id);
          DELETE FROM public.barang b WHERE lower(b.id_barang) = lower(v_id);
          aksi := 'hapus';
          ok := true;
          pesan := 'Dihapus.';
        END IF;
      ELSE
        v_nama := btrim(COALESCE(v_e->>'nama', v_e->>'nama_barang', ''));
        v_satuan := btrim(COALESCE(v_e->>'satuan', ''));
        v_rincian := btrim(COALESCE(v_e->>'rincian', ''));
        IF v_nama = '' THEN
          RAISE EXCEPTION 'Nama barang wajib diisi.';
        END IF;
        IF v_satuan = '' THEN
          RAISE EXCEPTION 'Satuan wajib diisi.';
        END IF;
        v_full := v_nama || ' /' || v_satuan;
        IF v_rincian <> '' THEN
          v_full := v_full || '/' || v_rincian;
        END IF;
        SELECT b.aktif INTO v_aktif
        FROM public.barang b
        WHERE lower(b.id_barang) = lower(v_id);
        IF v_e ? 'aktif' AND v_e->>'aktif' IS NOT NULL AND btrim(v_e->>'aktif') <> '' THEN
          v_aktif := (v_e->>'aktif')::boolean;
        END IF;
        v_teks := btrim(COALESCE(v_e->>'id_supplier_utama', ''));
        IF v_teks <> '' THEN
          v_utama := v_teks::integer;
          IF NOT public.admin_barang_utama_set(v_id, v_utama) THEN
            RAISE EXCEPTION 'Pemasok utama tidak valid.';
          END IF;
        END IF;

        v_ubah_pemasok := false;
        v_beli_csv := COALESCE(NULLIF(btrim(v_e->>'harga_beli'), '')::integer, 0);
        SELECT b.id_barang, b.id_supplier_utama, b.harga_beli
        INTO v_kanon, v_utama, v_lama
        FROM public.barang b
        WHERE lower(b.id_barang) = lower(v_id);
        IF v_beli_csv > 0 THEN
          IF v_utama IS NOT NULL THEN
            UPDATE public.supplier_harga h
            SET harga_beli = v_beli_csv
            WHERE h.id_supplier = v_utama
              AND h.id_barang = v_kanon
              AND h.harga_beli IS DISTINCT FROM v_beli_csv;
            IF FOUND THEN
              v_ubah_pemasok := true;
            ELSIF NOT EXISTS (
              SELECT 1 FROM public.supplier_harga h
              WHERE h.id_supplier = v_utama AND h.id_barang = v_kanon
            ) THEN
              INSERT INTO public.supplier_harga (id_supplier, id_barang, harga_beli)
              VALUES (v_utama, v_kanon, v_beli_csv);
              v_ubah_pemasok := true;
            END IF;
          END IF;
          -- admin_barang_simpan memakai harga_beli barang saat ini bila pemasok utama berharga.
          -- Samakan dulu dengan CSV (= harga pemasok utama baru) supaya jual/strata CSV valid.
          IF v_beli_csv IS DISTINCT FROM v_lama THEN
            UPDATE public.barang b
            SET harga_beli = v_beli_csv
            WHERE b.id_barang = v_kanon;
          END IF;
        END IF;

        PERFORM * FROM public.admin_barang_simpan(
          jsonb_build_object(
            'id_barang', v_id,
            'id_grup', COALESCE(v_e->>'id_grup', ''),
            'nama_barang', v_full,
            'kategori', COALESCE(v_e->>'kategori', ''),
            'harga_beli', CASE WHEN v_beli_csv > 0 THEN v_beli_csv ELSE COALESCE(v_lama, 0) END,
            'harga_jual', COALESCE((v_e->>'harga_jual')::integer, 0),
            'pengurang_strata', COALESCE((v_e->>'pengurang_strata')::integer, 0),
            'min_strat_1', COALESCE((v_e->>'min_strat_1')::integer, 0),
            'min_strat_2', COALESCE((v_e->>'min_strat_2')::integer, 0),
            'min_strat_3', COALESCE((v_e->>'min_strat_3')::integer, 0),
            'min_strat_4', COALESCE((v_e->>'min_strat_4')::integer, 0),
            'min_strat_5', COALESCE((v_e->>'min_strat_5')::integer, 0),
            'min_strat_6', COALESCE((v_e->>'min_strat_6')::integer, 0),
            'aktif', COALESCE(v_aktif, true)
          )
        );
        aksi := 'ubah';
        ok := true;
        pesan := CASE WHEN v_ubah_pemasok
          THEN 'Diubah. Harga beli CSV disimpan sebagai harga pemasok utama.'
          ELSE 'Diubah.' END;
      END IF;
    EXCEPTION WHEN OTHERS THEN
      ok := false;
      IF aksi = '' THEN
        aksi := CASE WHEN COALESCE((v_e->>'hapus')::boolean, false) THEN 'hapus' ELSE 'simpan' END;
      END IF;
      pesan := SQLERRM;
    END;
    RETURN NEXT;
  END LOOP;
END;
$$;


NOTIFY pgrst, 'reload schema';
