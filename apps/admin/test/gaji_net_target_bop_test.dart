import 'package:admin/dashboard/dashboard_repo.dart';
import 'package:admin/margin/gaji_repo.dart';
import 'package:admin/margin/margin_repo.dart';
import 'package:flutter_test/flutter_test.dart';

/// Tampilan dialog / Excel AC: net / 2000.
double _tampilan(int net) => net / 2000;

KartuDash _kartu({
  required String rute,
  required String nama,
  required int omset,
  required double rasio,
}) {
  return KartuDash(
    rute: rute,
    nama: nama,
    targetOmset: omset,
    targetPersen: rasio,
    minggu: CapaianDash.kosong,
    hari: CapaianDash.kosong,
  );
}

IsiDashboard _dash(List<KartuDash> rute) {
  return IsiDashboard(
    senin: DateTime(2026, 12, 21),
    sabtu: DateTime(2026, 12, 26),
    hari: DateTime(2026, 12, 26),
    total: KartuDash.totalKosong,
    rute: rute,
  );
}

const _setelanTigaSales = GajiSetelan(
  bopMobil: 1110000,
  ongkirSemua: 2400000,
  salesNet: 600000,
  salesVisit: 300000,
  salesEc: 300000,
  pengirim: 1800000,
  gudang: 1800000,
  gudangSlot: 4,
  admin: 900000,
  omsetSemua: 4200000,
  rasioSales: 0,
  visitTarget: 95,
  ecTarget: 75,
  insentif: 300000,
  netMin: 80,
);

final _tigaKartu = [
  _kartu(
    rute: 'SBGS01',
    nama: 'Afdan',
    omset: 360872500,
    rasio: 4.13,
  ),
  _kartu(
    rute: 'SBGS02',
    nama: 'Doni',
    omset: 336872500,
    rasio: 4.50,
  ),
  _kartu(
    rute: 'SBGS03',
    nama: 'Tio',
    omset: 251377500,
    rasio: 4.23,
  ),
];

void main() {
  test('tanpa rutePengirim tetap potong BOP/mobil 1:1 seperti Excel AC', () {
    final isi = hitungGaji(
      setelan: _setelanTigaSales,
      ruteMargin: const [],
      dash: _dash(_tigaKartu),
      absen: const [],
      rumusExcel: true,
    );

    expect(isi.sales, hasLength(3));
    for (final s in isi.sales) {
      expect(s.bopTarget, 1110000);
    }

    // Excel AC (M/2000) 6161,25 / 6252,25 / 4232. Dialog round, bukan MROUND 500.
    expect(_tampilan(isi.sales[0].netTarget), closeTo(6161.25, 0.2));
    expect(_tampilan(isi.sales[1].netTarget), closeTo(6252.25, 0.2));
    expect(_tampilan(isi.sales[2].netTarget), closeTo(4232, 0.2));

    for (final s in isi.sales) {
      expect(
        s.netTarget,
        s.marginTarget - s.bopTarget - s.ongkirTarget,
      );
    }
  });

  test('peta 1:1: tiap rute pengirim sendiri dapat BOP penuh', () {
    final isi = hitungGaji(
      setelan: _setelanTigaSales,
      ruteMargin: [
        for (final k in _tigaKartu)
          BarisMarginRute(
            rute: k.rute,
            nama: k.nama,
            rutePengirim: 'SBGP${k.rute.substring(4)}',
            nota: 0,
            omset: 0,
            modal: 0,
            margin: 0,
            marginRetur: 0,
            ongkir: 0,
            bop: 0,
            selisihOpname: 0,
          ),
      ],
      dash: _dash(_tigaKartu),
      absen: const [],
      rumusExcel: true,
    );

    expect(isi.sales.map((s) => s.pengirim).toList(), [
      'SBGP01',
      'SBGP02',
      'SBGP03',
    ]);
    for (final s in isi.sales) {
      expect(s.bopTarget, 1110000);
    }
    expect(_tampilan(isi.sales[0].netTarget), closeTo(6161.25, 0.2));
  });

  test('rute kosong omset dan rasio 0 tidak dipotong BOP', () {
    final isi = hitungGaji(
      setelan: _setelanTigaSales,
      ruteMargin: const [],
      dash: _dash([
        ..._tigaKartu,
        _kartu(rute: 'SBGS04', nama: '', omset: 0, rasio: 0),
        _kartu(rute: 'SBGS05', nama: '', omset: 0, rasio: 0),
        _kartu(rute: 'SBGS06', nama: '', omset: 0, rasio: 0),
        _kartu(rute: 'SBGS07', nama: '', omset: 0, rasio: 0),
        _kartu(rute: 'SBGS08', nama: '', omset: 0, rasio: 0),
      ]),
      absen: const [],
      rumusExcel: true,
    );

    expect(isi.sales, hasLength(8));
    for (final s in isi.sales.take(3)) {
      expect(s.bopTarget, 1110000);
    }
    expect(_tampilan(isi.sales[0].netTarget), closeTo(6161.25, 0.2));
    expect(_tampilan(isi.sales[1].netTarget), closeTo(6252.25, 0.2));
    expect(_tampilan(isi.sales[2].netTarget), closeTo(4232, 0.2));

    for (final s in isi.sales.skip(3)) {
      expect(s.bopTarget, 0);
      expect(s.omsetTarget, 0);
      expect(s.rasioTarget, 0);
      expect(_tampilan(s.netTarget), closeTo(0, 0.2));
    }
  });

  test('rute kosong dengan peta pengirim juga tidak dipotong BOP', () {
    final isi = hitungGaji(
      setelan: _setelanTigaSales,
      ruteMargin: [
        for (final k in _tigaKartu)
          BarisMarginRute(
            rute: k.rute,
            nama: k.nama,
            rutePengirim: 'SBGP${k.rute.substring(4)}',
            nota: 0,
            omset: 0,
            modal: 0,
            margin: 0,
            marginRetur: 0,
            ongkir: 0,
            bop: 0,
            selisihOpname: 0,
          ),
        BarisMarginRute(
          rute: 'SBGS04',
          nama: '',
          rutePengirim: 'SBGP02',
          nota: 0,
          omset: 0,
          modal: 0,
          margin: 0,
          marginRetur: 0,
          ongkir: 0,
          bop: 0,
          selisihOpname: 0,
        ),
      ],
      dash: _dash([
        ..._tigaKartu,
        _kartu(rute: 'SBGS04', nama: '', omset: 0, rasio: 0),
      ]),
      absen: const [],
      rumusExcel: true,
    );

    expect(isi.sales[1].bopTarget, 1110000);
    expect(isi.sales[3].bopTarget, 0);
    expect(_tampilan(isi.sales[1].netTarget), closeTo(6252.25, 0.2));
  });

  test('dua sales satu pengirim tetap bagi BOP satu mobil', () {
    final isi = hitungGaji(
      setelan: GajiSetelan.awal,
      ruteMargin: [
        BarisMarginRute(
          rute: 'SBGS01',
          nama: 'A',
          rutePengirim: 'SBGP01',
          nota: 0,
          omset: 0,
          modal: 0,
          margin: 0,
          marginRetur: 0,
          ongkir: 0,
          bop: 0,
          selisihOpname: 0,
        ),
        BarisMarginRute(
          rute: 'SBGS02',
          nama: 'B',
          rutePengirim: 'SBGP01',
          nota: 0,
          omset: 0,
          modal: 0,
          margin: 0,
          marginRetur: 0,
          ongkir: 0,
          bop: 0,
          selisihOpname: 0,
        ),
      ],
      dash: _dash([
        _kartu(rute: 'SBGS01', nama: 'A', omset: 100000000, rasio: 4),
        _kartu(rute: 'SBGS02', nama: 'B', omset: 100000000, rasio: 4),
      ]),
      absen: const [],
      rumusExcel: true,
    );

    expect(isi.sales[0].bopTarget + isi.sales[1].bopTarget, 1000000);
    expect(isi.sales[0].bopTarget, lessThan(1000000));
    expect(isi.sales[1].bopTarget, lessThan(1000000));
  });
}
