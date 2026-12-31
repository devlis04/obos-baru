import 'package:flutter_test/flutter_test.dart';
import 'package:obos_auth/obos_auth.dart';
import 'package:pelanggan/barang.dart';
import 'package:pelanggan/harga.dart';

void main() {
  test('kode toko menjadi email akun', () {
    expect(
      AuthKonfig.pelanggan.emailDariIsian('SBGO0363'),
      'sbgo0363@toko.obos',
    );
    expect(
      AuthKonfig.salesman.emailDariIsian('Sales@Mail.com'),
      'sales@mail.com',
    );
  });

  test('harga strata ikut qty grup', () {
    const a = Barang(
      id: 'A',
      idGrup: 'g',
      nama: 'A',
      kategori: '',
      stok: 10,
      hargaJual: 10000,
      minStrat1: 6,
      jualStrat1: 9000,
      minStrat2: 0,
      jualStrat2: 0,
      minStrat3: 0,
      jualStrat3: 0,
      minStrat4: 0,
      jualStrat4: 0,
      minStrat5: 0,
      jualStrat5: 0,
    );
    const b = Barang(
      id: 'B',
      idGrup: 'g',
      nama: 'B',
      kategori: '',
      stok: 10,
      hargaJual: 10000,
      minStrat1: 6,
      jualStrat1: 9000,
      minStrat2: 0,
      jualStrat2: 0,
      minStrat3: 0,
      jualStrat3: 0,
      minStrat4: 0,
      jualStrat4: 0,
      minStrat5: 0,
      jualStrat5: 0,
    );
    final daftar = [a, b];
    expect(
      HargaToko.hargaJual(
        barang: a,
        keranjang: {'A': 2, 'B': 4},
        daftar: daftar,
      ),
      9000,
    );
    expect(
      HargaToko.totalNota(keranjang: {'A': 2, 'B': 4}, daftar: daftar),
      54000,
    );
  });
}
