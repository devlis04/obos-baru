import 'package:admin/dashboard/dashboard_repo.dart';
import 'package:admin/margin/gaji_repo.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('GajiSetelan.dari menyimpan EC %, Insentif, Net % 0', () {
    final s = GajiSetelan.dari({
      'bop_mobil': 1110000,
      'ongkir_semua': 2400000,
      'sales_net': 1800000,
      'sales_visit': 600000,
      'sales_ec': 0,
      'pengirim': 1800000,
      'gudang': 1800000,
      'gudang_slot': 4,
      'admin': 900000,
      'omset_semua': 0,
      'rasio_sales': 0,
      'visit_target': 100,
      'ec_target': 0,
      'insentif': 0,
      'net_min': 0,
    });
    expect(s.ecTarget, 0);
    expect(s.insentif, 0);
    expect(s.netMin, 0);
    expect(s.salesEc, 0);
    expect(s.visitTarget, 100);
  });

  test('insentif 0 dan Net % 0 tidak membayar insentif', () {
    expect(
      gajiInsentifOmset(
        rumusExcel: true,
        netActual: 10000000,
        netTarget: 10000000,
        insentif: 0,
        netMin: 0,
      ),
      0,
    );
  });

  test('EC % 0 mematikan Ben. EC', () {
    const setelan = GajiSetelan(
      bopMobil: 1110000,
      ongkirSemua: 2400000,
      salesNet: 1800000,
      salesVisit: 600000,
      salesEc: 300000,
      pengirim: 1800000,
      gudang: 1800000,
      gudangSlot: 4,
      admin: 900000,
      omsetSemua: 0,
      rasioSales: 0,
      visitTarget: 100,
      ecTarget: 0,
      insentif: 0,
      netMin: 0,
    );
    final isi = hitungGaji(
      setelan: setelan,
      ruteMargin: const [],
      dash: IsiDashboard(
        senin: DateTime(2026, 12, 28),
        sabtu: DateTime(2027, 1, 2),
        hari: DateTime(2027, 1, 2),
        total: KartuDash.totalKosong,
        rute: [
          KartuDash(
            rute: 'SBGS01',
            nama: 'Afdan',
            targetOmset: 360872500,
            targetPersen: 4.13,
            minggu: CapaianDash.gaji(visit: 50, toko: 80, ec: 40),
            hari: CapaianDash.kosong,
          ),
        ],
      ),
      absen: const [],
      rumusExcel: true,
    );
    expect(isi.sales.single.benEc, 0);
    expect(isi.sales.single.benInsentif, 0);
  });
}
