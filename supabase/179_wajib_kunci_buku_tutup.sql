-- Label admin "Masih N nota dikirim" (wajib_kunci) hilang di buku yang sudah
-- ditutup. Setelah tutup, nota pending difoto lalu dipindah ke buku baru
-- (pending=false, status masih dikirim). Kartu hidup (145) tetap menarik nota
-- itu lewat setoran_buku_pending_foto, sehingga count wajib_kunci ikut naik
-- padahal tutup sudah sah dan peringatan tidak relevan lagi.
--
-- Pending (angka) tetap dari foto — itu catatan historis saat tutup (094),
-- bukan bug. Hanya wajib_kunci yang di-nol-kan saat ditutup.
--
-- Jalankan SETELAH 178 (atau setelah 082 jika 178 belum di-run).
-- SQL Editor → Run. Boleh diulang.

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
        'sudah_setor', s.id IS NOT NULL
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
        CASE
          WHEN coalesce(v_tutup, false) THEN 0
          ELSE count(DISTINCT t.id_transaksi) FILTER (
            WHERE t.status = 'dikirim'
              AND NOT t.pending
              AND public.admin_transaksi_ikut_buku(
                v_id, v_tgl, v_tutup,
                t.id_setoran_buku, t.status, t.waktu_actual
              )
          )::integer
        END AS wajib_kunci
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

NOTIFY pgrst, 'reload schema';
