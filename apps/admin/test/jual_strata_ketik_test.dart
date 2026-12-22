import 'package:admin/barang/barang.dart';
import 'package:admin/barang/barang_csv.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('rumus slot 6 Bodrex tetap 95000 dari pengurang', () {
    expect(
      Barang.rumusJualStrata(hargaJual: 101000, pengurang: 1000, slot: 6),
      95000,
    );
    expect(
      Barang.rumusJualStrata(hargaJual: 101000, pengurang: 1000, slot: 5),
      96000,
    );
  });

  test('ketik 96500 dipakai, kosong ikut rumus, min kosong = 0', () {
    expect(
      Barang.jualStrataSimpan(min: 75, jualKetik: 96500, rumus: 95000),
      96500,
    );
    expect(
      Barang.jualStrataSimpan(min: 75, jualKetik: 0, rumus: 95000),
      95000,
    );
    expect(
      Barang.jualStrataSimpan(min: 0, jualKetik: 96500, rumus: 95000),
      0,
    );
  });

  test('CSV jual_6 96500 ikut terbaca, jual kosong tidak mengisi', () {
    final isi = BarangCsv.bacaBarang(
      'id,nama,satuan,harga_beli,harga_jual,pengurang,min_6,jual_6\n'
      'BRX,Bodrex,pak,95950,101000,1000,75,96500\n',
    );
    expect(isi, hasLength(1));
    expect(isi.first['min_strat_6'], 75);
    expect(isi.first['jual_strat_6'], 96500);

    final kosong = BarangCsv.bacaBarang(
      'id,nama,satuan,harga_beli,harga_jual,pengurang,min_6\n'
      'BRX,Bodrex,pak,95950,101000,1000,75\n',
    );
    expect(kosong.first['min_strat_6'], 75);
    expect(kosong.first['jual_strat_6'], 0);
  });
}
