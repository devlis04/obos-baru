import 'package:flutter_test/flutter_test.dart';
import 'package:salesman/barang/barang.dart';
import 'package:salesman/transaksi/transaksi_helper.dart';

Barang _bodrex() {
  return const Barang(
    id: 'BRX',
    idGrup: 'bodrex',
    nama: 'Bodrex /pak/12pakkcl',
    kategori: 'obat',
    stok: 10,
    hargaBeli: 95950,
    hargaJual: 101000,
    minStrat1: 1,
    jualStrat1: 100000,
    minStrat2: 6,
    jualStrat2: 99000,
    minStrat3: 12,
    jualStrat3: 98000,
    minStrat4: 25,
    jualStrat4: 97000,
    minStrat5: 50,
    jualStrat5: 96000,
    minStrat6: 75,
    jualStrat6: 96500,
  );
}

void main() {
  test('qty grup 75 pakai tangga 75 @ 96500, 50–74 tetap 96000', () {
    final b = _bodrex();
    expect(
      TransaksiHelper.hargaDariQtyGrup(barang: b, totalQtyGrup: 49),
      97000,
    );
    expect(
      TransaksiHelper.hargaDariQtyGrup(barang: b, totalQtyGrup: 50),
      96000,
    );
    expect(
      TransaksiHelper.hargaDariQtyGrup(barang: b, totalQtyGrup: 74),
      96000,
    );
    expect(
      TransaksiHelper.hargaDariQtyGrup(barang: b, totalQtyGrup: 75),
      96500,
    );
  });
}
