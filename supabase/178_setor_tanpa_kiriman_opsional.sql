-- Rute tanpa kiriman/omzet (dan tanpa retur) tidak wajib simpan setoran:
--   - label admin "Belum setor" hilang
--   - tidak memblokir tutup buku / kunci malam (lewat pengirim_rute_belum_setor)
--   - scan pulang pengirim diizinkan tanpa setoran
-- Rute yang punya nota packing ikut buku ATAU retur tetap wajib setor.
--
-- Pengecualian Elzan (177) dipertahankan di trigger + pengirim_setoran_lihat
-- supaya menjalankan 178 SETELAH 177 tidak membatalkan override 15 Des 2026.
--
-- Jalankan SETELAH 177 (atau setelah 176 jika 177 belum pernah di-run).
-- SQL Editor → Run. Boleh diulang.

-- true = rute ini punya aktivitas yang harus disetor (packing ikut buku / pending foto / retur).
CREATE OR REPLACE FUNCTION public.pengirim_rute_perlu_setor(
  p_id_buku bigint,
  p_rute_grup text
)
RETURNS boolean
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = public
SET row_security = off
AS $$
DECLARE
  v_tgl date;
  v_tutup boolean;
  v_grup text := btrim(COALESCE(p_rute_grup, ''));
BEGIN
  IF p_id_buku IS NULL OR v_grup = '' THEN
    RETURN false;
  END IF;

  SELECT b.tanggal, b.ditutup
  INTO v_tgl, v_tutup
  FROM public.setoran_buku b
  WHERE b.id = p_id_buku;
  IF NOT FOUND THEN
    RETURN false;
  END IF;

  IF EXISTS (
    SELECT 1
    FROM public.transaksi t
    JOIN public.rute_peta rp ON rp.rute_sales = t.rute
    WHERE rp.rute_pengirim = v_grup
      AND t.waktu_packed IS NOT NULL
      AND (
        public.admin_transaksi_ikut_buku(
          p_id_buku, v_tgl, v_tutup, t.id_setoran_buku, t.status, t.waktu_actual
        )
        OR EXISTS (
          SELECT 1
          FROM public.setoran_buku_pending_foto f
          WHERE f.id_setoran_buku = p_id_buku
            AND f.id_transaksi = t.id_transaksi
        )
      )
  ) THEN
    RETURN true;
  END IF;

  IF EXISTS (
    SELECT 1
    FROM public.retur_toko i
    WHERE i.id_setoran_buku = p_id_buku
      AND i.rute_pengirim = v_grup
  ) THEN
    RETURN true;
  END IF;

  RETURN false;
END;
$$;

REVOKE ALL ON FUNCTION public.pengirim_rute_perlu_setor(bigint, text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.pengirim_rute_perlu_setor(bigint, text)
  TO postgres, service_role;

-- Hanya rute yang absen + perlu setor + belum ada baris setoran_pengirim.
CREATE OR REPLACE FUNCTION public.pengirim_rute_belum_setor(p_id_buku bigint)
RETURNS text
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public
SET row_security = off
AS $$
  SELECT x.grup
  FROM (
    SELECT DISTINCT public.pengirim_grup_rute(a.rute) AS grup
    FROM public.absensi a
    WHERE a.peran = 'pengirim'
      AND a.id_setoran_buku = p_id_buku
      AND public.pengirim_grup_rute(a.rute) <> ''
  ) x
  WHERE public.pengirim_rute_perlu_setor(p_id_buku, x.grup)
    AND NOT EXISTS (
      SELECT 1
      FROM public.setoran_pengirim s
      WHERE s.rute_pengirim = x.grup
        AND s.id_setoran_buku = p_id_buku
    )
  ORDER BY x.grup
  LIMIT 1;
$$;

REVOKE ALL ON FUNCTION public.pengirim_rute_belum_setor(bigint) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.pengirim_rute_belum_setor(bigint)
  TO postgres, service_role;

-- Label kartu: tanpa omzet/retur = anggap sudah (tidak tampil "Belum setor").
CREATE OR REPLACE FUNCTION public.admin_setoran_kartu_hidup(p_id bigint)
RETURNS jsonb
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = public
SET row_security = off
AS $$
DECLARE
  v_id bigint;
  v_tgl date;
  v_tutup boolean;
  v_baris jsonb;
BEGIN
  SELECT b.id, b.tanggal, b.ditutup
  INTO v_id, v_tgl, v_tutup
  FROM public.setoran_buku b
  WHERE b.id = p_id;

  IF v_id IS NULL THEN
    RETURN jsonb_build_object(
      'ada_buku', false,
      'id_setoran_buku', NULL,
      'tanggal', NULL,
      'ditutup', false,
      'dari_snapshot', false,
      'rute', '[]'::jsonb
    );
  END IF;

  SELECT coalesce(jsonb_agg(q.baris ORDER BY q.rute_pengirim), '[]'::jsonb)
  INTO v_baris
  FROM (
    SELECT
      p.rute_pengirim,
      jsonb_build_object(
        'rute_pengirim', p.rute_pengirim,
        'kiriman', coalesce(o.kiriman, 0),
        'batal', coalesce(o.batal, 0),
        'pending', coalesce(o.pending, 0),
        'actual', coalesce(o.actual, 0),
        'wajib_kunci', coalesce(o.wajib_kunci, 0),
        'transfer', coalesce(s.jumlah_transfer, 0),
        'tunai', coalesce(s.jumlah_tunai, 0),
        'bop', coalesce(s.jumlah_bop, 0),
        'kasbon', coalesce(s.kasbon_supir, 0) + coalesce(s.kasbon_kenek, 0),
        'kasbon_supir', coalesce(s.kasbon_supir, 0),
        'kasbon_kenek', coalesce(s.kasbon_kenek, 0),
        'nama_supir', coalesce(nm.nama_supir, ''),
        'nama_kenek', coalesce(nm.nama_kenek, ''),
        'retur', coalesce(r.nilai, 0),
        'sudah_setor',
          (s.id IS NOT NULL)
          OR NOT public.pengirim_rute_perlu_setor(v_id, p.rute_pengirim)
      ) AS baris
    FROM (
      SELECT DISTINCT rute_pengirim
      FROM public.rute_peta
    ) p
    LEFT JOIN (
      SELECT
        rp.rute_pengirim,
        coalesce(sum(i.subtotal_jual_packed), 0)::bigint AS kiriman,
        coalesce(sum(
          public.admin_omset_batal(
            t.status, i.subtotal_jual_packed, i.subtotal_jual_actual
          )
        ), 0)::bigint AS batal,
        coalesce(sum(
          CASE
            WHEN t.pending THEN i.subtotal_jual_packed
            WHEN EXISTS (
              SELECT 1
              FROM public.setoran_buku_pending_foto f
              WHERE f.id_setoran_buku = v_id
                AND f.id_transaksi = t.id_transaksi
            ) THEN i.subtotal_jual_packed
            ELSE 0
          END
        ), 0)::bigint AS pending,
        coalesce(sum(
          CASE
            WHEN t.status = 'batal' THEN 0
            WHEN EXISTS (
              SELECT 1
              FROM public.setoran_buku_pending_foto f
              WHERE f.id_setoran_buku = v_id
                AND f.id_transaksi = t.id_transaksi
            ) THEN 0
            ELSE i.subtotal_jual_actual
          END
        ), 0)::bigint AS actual,
        count(DISTINCT t.id_transaksi) FILTER (
          WHERE t.status = 'dikirim' AND NOT t.pending
        )::integer AS wajib_kunci
      FROM public.transaksi t
      JOIN public.rute_peta rp ON rp.rute_sales = t.rute
      JOIN public.v_transaksi_item i ON i.id_transaksi = t.id_transaksi
      WHERE t.waktu_packed IS NOT NULL
        AND (
          public.admin_transaksi_ikut_buku(
            v_id, v_tgl, v_tutup, t.id_setoran_buku, t.status, t.waktu_actual
          )
          OR EXISTS (
            SELECT 1
            FROM public.setoran_buku_pending_foto f
            WHERE f.id_setoran_buku = v_id
              AND f.id_transaksi = t.id_transaksi
          )
        )
      GROUP BY rp.rute_pengirim
    ) o ON o.rute_pengirim = p.rute_pengirim
    LEFT JOIN public.setoran_pengirim s
      ON s.rute_pengirim = p.rute_pengirim
     AND s.id_setoran_buku = v_id
    LEFT JOIN (
      SELECT
        public.pengirim_grup_rute(u.rute) AS rute_pengirim,
        max(CASE WHEN right(upper(btrim(u.rute)), 1) = 'D' THEN u.nama END) AS nama_supir,
        max(CASE WHEN right(upper(btrim(u.rute)), 1) = 'H' THEN u.nama END) AS nama_kenek
      FROM public.users u
      WHERE u.peran = 'pengirim'
      GROUP BY public.pengirim_grup_rute(u.rute)
    ) nm ON nm.rute_pengirim = p.rute_pengirim
    LEFT JOIN (
      SELECT
        i.rute_pengirim,
        coalesce(sum(i.qty * i.harga_jual), 0)::bigint AS nilai
      FROM public.retur_toko i
      WHERE i.id_setoran_buku = v_id
      GROUP BY i.rute_pengirim
    ) r ON r.rute_pengirim = p.rute_pengirim
  ) q;

  RETURN jsonb_build_object(
    'ada_buku', true,
    'id_setoran_buku', v_id,
    'tanggal', v_tgl,
    'ditutup', coalesce(v_tutup, false),
    'dari_snapshot', false,
    'rute', coalesce(v_baris, '[]'::jsonb)
  );
END;
$$;

REVOKE ALL ON FUNCTION public.admin_setoran_kartu_hidup(bigint) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.admin_setoran_kartu_hidup(bigint)
  TO authenticated, postgres, service_role;

-- Scan pulang: tanpa omzet/retur boleh pulang tanpa setor. Elzan 177 tetap.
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

  -- Dari 177: 1 akun × 1 hari (Jakarta). Tidak diperluas.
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

  IF NOT public.pengirim_rute_perlu_setor(v_buku, v_grup) THEN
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

-- Client precheck scan pulang: sudah_ada true jika tidak perlu setor. Elzan 177 tetap.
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
  v_perlu boolean;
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
  v_perlu := public.pengirim_rute_perlu_setor(v_buku, v_rute);
  RETURN QUERY
  SELECT
    COALESCE(s.jumlah_transfer, 0),
    COALESCE(s.jumlah_tunai, 0),
    COALESCE(s.jumlah_bop, 0),
    COALESCE(s.kasbon_supir, 0),
    COALESCE(s.kasbon_kenek, 0),
    (s.id IS NOT NULL) OR (NOT v_perlu) OR v_override,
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
