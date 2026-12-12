import 'package:admin/dashboard/dashboard_repo.dart';
import 'package:admin/margin/gaji_repo.dart';
import 'package:admin/margin/margin_repo.dart';
import 'package:flutter_test/flutter_test.dart';

BarisMarginRute _rute(String rute, String pengirim, int margin) {
  return BarisMarginRute(
    rute: rute,
    nama: rute,
    rutePengirim: pengirim,
    nota: 1,
    omset: margin * 4,
    modal: margin * 3,
    margin: margin,
    marginRetur: 0,
    ongkir: 0,
    bop: 0,
    selisihOpname: 0,
  );
}

IsiGaji _hitung({Map<String, double> pengali = const {}}) {
  final senin = DateTime(2026, 12, 7);
  final rute = [
    _rute('SBGS04A', 'SBGP04', 3000000),
    _rute('SBGS04B', 'SBGP04', 2500000),
    _rute('SBGS05A', 'SBGP05', 2800000),
  ];
  final dash = IsiDashboard(
    senin: senin,
    sabtu: DateTime(2026, 12, 12),
    hari: DateTime(2026, 12, 12),
    total: KartuDash.totalKosong,
    rute: [
      for (final r in rute)
        KartuDash(
          rute: r.rute,
          nama: r.nama,
          targetOmset: r.omset,
          targetPersen: 33,
          minggu: CapaianDash.kosong,
          hari: CapaianDash.kosong,
        ),
    ],
  );
  return hitungGaji(
    setelan: GajiSetelan.awal,
    ruteMargin: rute,
    dash: dash,
    absen: const [
      GajiAbsen(
        email: 'elzan@x.id',
        nama: 'Elzan',
        peran: 'pengirim',
        rute: 'SBGP04D',
        hari: 6,
      ),
      GajiAbsen(
        email: 'nabil@x.id',
        nama: 'Nabil',
        peran: 'pengirim',
        rute: 'SBGP04H',
        hari: 0,
      ),
      GajiAbsen(
        email: 'budi@x.id',
        nama: 'Budi',
        peran: 'pengirim',
        rute: 'SBGP05D',
        hari: 6,
      ),
      GajiAbsen(
        email: 'andi@x.id',
        nama: 'Andi',
        peran: 'pengirim',
        rute: 'SBGP05H',
        hari: 3,
      ),
    ],
    pengaliBenefit: pengali,
    rumusExcel: true,
  );
}

BarisGajiOrang _cari(IsiGaji isi, String email) =>
    isi.pengirim.firstWhere((o) => o.email == email);

void main() {
  test('tanpa pengali hasil sama dengan sebelumnya (default 1)', () {
    final isi = _hitung();
    for (final o in isi.pengirim) {
      expect(o.pengali, 1);
    }
    final elzan = _cari(isi, 'elzan@x.id');
    expect(elzan.gaji, greaterThan(0));
    expect(_cari(isi, 'nabil@x.id').gaji, 0);
  });

  test('pengali 0,5 hanya mengubah Elzan, sisa tidak dialihkan', () {
    final dasar = _hitung();
    final isi = _hitung(pengali: const {'elzan@x.id': 0.5});

    final penuh = _cari(dasar, 'elzan@x.id').gaji;
    final elzan = _cari(isi, 'elzan@x.id');
    expect(elzan.pengali, 0.5);
    expect(elzan.gaji, gajiMround(penuh * 0.5, 500));

    for (final email in ['nabil@x.id', 'budi@x.id', 'andi@x.id']) {
      expect(_cari(isi, email).gaji, _cari(dasar, email).gaji);
      expect(_cari(isi, email).pengali, 1);
    }
    expect(
      isi.sales.map((s) => s.total).toList(),
      dasar.sales.map((s) => s.total).toList(),
    );
    expect(isi.gajiSemua, dasar.gajiSemua - (penuh - elzan.gaji));
  });

  test('1.348.500 dengan pengali 0,5 menjadi 674.500 (mround 500)', () {
    expect(gajiMround(1348500 * 0.5, 500), 674500);
  });
}
