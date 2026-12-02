-- Tutup buku Sabtu: jangan kena statement_timeout default.
-- Kunci Benefit dan foto kartu setoran gagal tidak menggagalkan tutup.
-- SQL Editor → Run. Boleh diulang. Jangan dijalankan otomatis.

ALTER FUNCTION public.admin_tutup_setoran_buku()
  SET statement_timeout = '120s';

CREATE OR REPLACE FUNCTION public.gaji_setelah_buku_tutup()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
SET row_security = off
AS $$
DECLARE
  v_sabtu date;
BEGIN
  IF NOT (NEW.ditutup AND NOT COALESCE(OLD.ditutup, false)) THEN
    RETURN NEW;
  END IF;
  BEGIN
    v_sabtu := NEW.tanggal;
    IF EXTRACT(ISODOW FROM v_sabtu)::integer IS DISTINCT FROM 6 THEN
      v_sabtu := (COALESCE(NEW.waktu_tutup, clock_timestamp())
        AT TIME ZONE 'Asia/Jakarta')::date;
    END IF;
    IF EXTRACT(ISODOW FROM v_sabtu)::integer = 6 THEN
      PERFORM public.gaji_kunci_minggu_otomatis(v_sabtu - 5);
    END IF;
  EXCEPTION
    WHEN OTHERS THEN
      RAISE LOG 'Kunci benefit saat tutup buku % gagal: %', NEW.id, SQLERRM;
  END;
  RETURN NEW;
END;
$$;

CREATE OR REPLACE FUNCTION public.setoran_kartu_segar_saat_tutup()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
SET row_security = off
AS $$
DECLARE
  v_hidup jsonb;
  v_lama jsonb;
  v_email text;
BEGIN
  IF NOT (NEW.ditutup AND NOT coalesce(OLD.ditutup, false)) THEN
    RETURN NEW;
  END IF;

  BEGIN
    v_hidup := public.admin_setoran_kartu_hidup(NEW.id);
    SELECT s.isi INTO v_lama
    FROM public.setoran_kartu_simpan s
    WHERE s.id_setoran_buku = NEW.id;

    v_email := nullif(btrim(coalesce(auth.jwt() ->> 'email', '')), '');
    INSERT INTO public.setoran_kartu_simpan (
      id_setoran_buku, isi, waktu_simpan, dicatat_oleh
    ) VALUES (
      NEW.id,
      coalesce(v_hidup, '{}'::jsonb) || jsonb_build_object(
        'cek', coalesce(v_lama -> 'cek', '{}'::jsonb),
        'tunai_admin', coalesce(v_lama -> 'tunai_admin', '{}'::jsonb),
        'kasbon', coalesce(v_lama -> 'kasbon', '{}'::jsonb),
        'dari_snapshot', true,
        'ada_buku', true,
        'id_setoran_buku', NEW.id,
        'tanggal', NEW.tanggal,
        'ditutup', true
      ),
      clock_timestamp(),
      v_email
    )
    ON CONFLICT (id_setoran_buku) DO UPDATE
    SET
      isi = EXCLUDED.isi,
      waktu_simpan = EXCLUDED.waktu_simpan,
      dicatat_oleh = coalesce(
        EXCLUDED.dicatat_oleh,
        public.setoran_kartu_simpan.dicatat_oleh
      );
  EXCEPTION
    WHEN OTHERS THEN
      RAISE LOG 'Kartu setoran saat tutup buku % gagal: %', NEW.id, SQLERRM;
  END;

  RETURN NEW;
END;
$$;

REVOKE ALL ON FUNCTION public.gaji_setelah_buku_tutup() FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.gaji_setelah_buku_tutup()
  TO postgres, service_role;
REVOKE ALL ON FUNCTION public.setoran_kartu_segar_saat_tutup() FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.setoran_kartu_segar_saat_tutup()
  TO postgres, service_role;

NOTIFY pgrst, 'reload schema';
