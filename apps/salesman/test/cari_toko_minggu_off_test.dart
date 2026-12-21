import 'package:flutter_test/flutter_test.dart';
import 'package:salesman/pelanggan/pelanggan.dart';
import 'package:salesman/pelanggan/pelanggan_cache.dart';

Pelanggan _toko({
  required String id,
  required String nama,
  String rute = 'SBGS01',
  String visit = 'Senin',
  int urutan = 1,
  int frekuensiMinggu = 1,
  DateTime? mingguAwal,
}) {
  return Pelanggan(
    id: id,
    nama: nama,
    rute: rute,
    visit: visit,
    urutan: urutan,
    frekuensiMinggu: frekuensiMinggu,
    mingguAwal: mingguAwal,
  );
}

void main() {
  final seninOff = DateTime(2026, 12, 21);
  final on = _toko(id: 'SBGO0655', nama: 'TK ON', urutan: 1);
  final off = _toko(
    id: 'SBGO0924',
    nama: 'TK SADULUR',
    urutan: 2,
    frekuensiMinggu: 2,
    mingguAwal: DateTime(2026, 12, 28),
  );
  final onLainHari = _toko(
    id: 'SBGO1000',
    nama: 'TK SELASA',
    visit: 'Selasa',
    urutan: 3,
  );
  final ruteLain = _toko(
    id: 'SBGO2000',
    nama: 'TK RUTE LAIN',
    rute: 'SBGS02',
    frekuensiMinggu: 2,
    mingguAwal: DateTime(2026, 12, 28),
  );

  final semua = [on, off, onLainHari, ruteLain];
  final daftarSenin = PelangganCache.saring(semua, 'Senin', 'SBGS01', acuan: seninOff);
  final rute = PelangganCache.rute(semua, 'SBGS01');

  test('daftar Senin hanya toko minggu on', () {
    expect(daftarSenin.map((t) => t.id), ['SBGO0655']);
    expect(off.mingguOn(acuan: seninOff), isFalse);
    expect(on.mingguOn(acuan: seninOff), isTrue);
  });

  test('cari kosong tetap daftar hari', () {
    final hasil = PelangganCache.cari(
      semuaRute: rute,
      daftarHari: daftarSenin,
      query: '',
      acuan: seninOff,
    );
    expect(hasil.map((t) => t.id), ['SBGO0655']);
  });

  test('cari nama atau kode menemukan toko minggu off di rute', () {
    final byNama = PelangganCache.cari(
      semuaRute: rute,
      daftarHari: daftarSenin,
      query: 'sadulur',
      acuan: seninOff,
    );
    expect(byNama.map((t) => t.id), ['SBGO0924']);

    final byKode = PelangganCache.cari(
      semuaRute: rute,
      daftarHari: daftarSenin,
      query: 'sbgo0924',
      acuan: seninOff,
    );
    expect(byKode.map((t) => t.id), ['SBGO0924']);
  });

  test('cari tidak menampilkan toko rute lain atau toko on hari lain', () {
    final hasil = PelangganCache.cari(
      semuaRute: rute,
      daftarHari: daftarSenin,
      query: 'tk',
      acuan: seninOff,
    );
    expect(hasil.map((t) => t.id), ['SBGO0655', 'SBGO0924']);
  });
}
