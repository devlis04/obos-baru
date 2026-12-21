import 'package:flutter_test/flutter_test.dart';
import 'package:salesman/transaksi/nota.dart';

Nota _nota({
  required String id,
  required String rute,
  required String idPelanggan,
  int qty = 1,
  int jual = 10000,
  int beli = 8000,
  String status = 'terkirim',
  bool actual = true,
}) {
  return Nota(
    id: id,
    idPelanggan: idPelanggan,
    namaPelanggan: 'TK SADULUR',
    rute: rute,
    status: status,
    pending: false,
    waktuActual: actual ? DateTime(2026, 12, 1) : null,
    items: [
      BarisNota(
        idBarang: 'B1',
        nama: 'Barang',
        qtyOrder: qty,
        hargaJualOrder: jual,
        hargaBeliOrder: beli,
        qtyActual: actual ? qty : null,
        hargaJualActual: actual ? jual : null,
        hargaBeliActual: actual ? beli : null,
        subtotalActual: actual ? qty * jual : null,
      ),
    ],
  );
}

void main() {
  test('potensi toko menjumlah nota actual kode toko itu meski rute beda', () {
    final p = PotensiToko.dari([
      _nota(id: 'A', rute: 'SBGS01', idPelanggan: 'SBGO0924'),
      _nota(id: 'B', rute: 'SBGS02', idPelanggan: 'SBGO0924'),
    ]);
    expect(p.ada, isTrue);
    expect(p.rataOrder, 2000);
    expect(p.rasio, 25.0);
    expect(p.margin, 0.2);
  });

  test('nota batal atau belum actual tidak masuk meski rute beda', () {
    final p = PotensiToko.dari([
      _nota(
        id: 'A',
        rute: 'SBGS02',
        idPelanggan: 'SBGO0924',
        status: 'batal',
      ),
      _nota(
        id: 'B',
        rute: 'SBGS02',
        idPelanggan: 'SBGO0924',
        actual: false,
      ),
    ]);
    expect(p.ada, isFalse);
  });
}
