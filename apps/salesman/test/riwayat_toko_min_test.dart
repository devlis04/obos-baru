import 'package:flutter_test/flutter_test.dart';
import 'package:salesman/pelanggan/pelanggan.dart';
import 'package:salesman/transaksi/nota.dart';

Nota _nota({
  required String id,
  required DateTime waktu,
}) {
  return Nota(
    id: id,
    idPelanggan: 'SBGO1224',
    namaPelanggan: 'TK RAHMAT BTN',
    rute: 'SBGS01',
    status: 'terkirim',
    pending: false,
    waktuOrder: waktu,
    waktuActual: waktu,
    items: [
      BarisNota(
        idBarang: 'B1',
        nama: 'Barang',
        qtyOrder: 1,
        hargaJualOrder: 10000,
        hargaBeliOrder: 8000,
        qtyActual: 1,
        hargaJualActual: 10000,
        hargaBeliActual: 8000,
        subtotalActual: 10000,
      ),
    ],
  );
}

void main() {
  test('batas unduh riwayat toko tidak kurang dari 5', () {
    expect(RiwayatToko.minNota, 5);
    expect(RiwayatToko.batasRpc(), 2000);
    expect(RiwayatToko.batasRpc(minta: 2), 5);
    expect(RiwayatToko.batasRpc(minta: 5), 5);
    expect(RiwayatToko.batasRpc(minta: 7), 7);
    expect(RiwayatToko.batasRpc(minta: 9000), 2000);
  });

  test('riwayat toko menampilkan semua nota, terbaru dulu, minimal 5 jika ada', () {
    final dua = [
      _nota(id: 'A', waktu: DateTime(2026, 10, 6)),
      _nota(id: 'B', waktu: DateTime(2026, 9, 22)),
    ];
    final tampilDua = RiwayatToko.tampil(dua);
    expect(tampilDua.map((n) => n.id), ['A', 'B']);

    final lima = [
      for (var i = 1; i <= 5; i++)
        _nota(id: 'N$i', waktu: DateTime(2026, 11, i)),
    ];
    expect(RiwayatToko.tampil(lima), hasLength(5));
    expect(RiwayatToko.tampil(lima).first.id, 'N5');

    final tujuh = [
      for (var i = 1; i <= 7; i++)
        _nota(id: 'N$i', waktu: DateTime(2026, 12, i)),
    ];
    final tampilTujuh = RiwayatToko.tampil(tujuh);
    expect(tampilTujuh, hasLength(7));
    expect(tampilTujuh.map((n) => n.id), ['N7', 'N6', 'N5', 'N4', 'N3', 'N2', 'N1']);
  });

  test('6 Okt dan 22 Sep 2026 di luar jendela 10 minggu per 21 Des 2026', () {
    final acuan = DateTime(2026, 12, 21);
    final awal = MingguKunjungan.seninSepuluhMingguDari(acuan);
    expect(awal, DateTime(2026, 10, 19));
    expect(DateTime(2026, 10, 6).isBefore(awal), isTrue);
    expect(DateTime(2026, 9, 22).isBefore(awal), isTrue);
    expect(DateTime(2026, 10, 19).isBefore(awal), isFalse);
  });
}
