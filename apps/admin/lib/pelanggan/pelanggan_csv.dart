import '../csv_unduh.dart';
import 'pelanggan.dart';

class BarisCsvPelanggan {
  const BarisCsvPelanggan({
    required this.baris,
    required this.id,
    required this.aksi,
    required this.ok,
    required this.pesan,
  });

  final int baris;
  final String id;
  final String aksi;
  final bool ok;
  final String pesan;

  factory BarisCsvPelanggan.fromJson(Map<String, dynamic> json) {
    return BarisCsvPelanggan(
      baris: (json['baris'] as num?)?.toInt() ?? 0,
      id: json['id_pelanggan']?.toString() ?? '',
      aksi: json['aksi']?.toString() ?? '',
      ok: json['ok'] == true,
      pesan: json['pesan']?.toString() ?? '',
    );
  }
}

class PelangganCsv {
  static const kepala = [
    'id',
    'nama',
    'rute',
    'visit',
    'urutan',
    'latitude',
    'longitude',
    'aktif',
    'frekuensi_minggu',
    'minggu_awal',
    'hapus',
  ];

  static String template() {
    return _tulis(kepala, [
      [
        'SBGO0001',
        'TOKO CONTOH',
        'SBGS01',
        'Senin',
        '1',
        '-6.9',
        '107.6',
        '1',
        '1',
        '',
        '',
      ],
      [
        'SBGO0002',
        'TOKO DUA MINGGU',
        'SBGS01',
        'Rabu',
        '2',
        '-6.9',
        '107.6',
        '1',
        '2',
        '2026-12-14',
        '',
      ],
    ]);
  }

  static String dariDaftar(List<Pelanggan> daftar) {
    return _tulis(kepala, [
      for (final p in daftar)
        [
          p.id,
          p.nama,
          p.rute,
          p.visit,
          '${p.urutan}',
          p.latitude == null ? '' : '${p.latitude}',
          p.longitude == null ? '' : '${p.longitude}',
          p.aktif ? '1' : '0',
          '${p.frekuensiMinggu}',
          p.mingguAwal == null ? '' : Pelanggan.isoHari(p.mingguAwal!),
          '',
        ],
    ]);
  }

  static List<Map<String, dynamic>> baca(String teks) {
    final tabel = _baca(teks);
    if (tabel.isEmpty) return [];
    final kepala = tabel.first.map(_kunci).toList();
    final keluar = <Map<String, dynamic>>[];
    for (var i = 1; i < tabel.length; i++) {
      final row = _peta(kepala, tabel[i]);
      final id = _isi(row, const [
        'id',
        'id_pelanggan',
        'idpelanggan',
        'kode',
      ]);
      if (id.isEmpty) continue;
      final aktifTeks = row['aktif']?.trim() ?? '';
      final ruteTeks = _isi(row, const ['rute']);
      final visitTeks = _isi(row, const ['visit', 'hari']);
      final urutanTeks = _isi(row, const ['urutan']);
      final latTeks = _isi(row, const ['latitude', 'lat']);
      final lngTeks = _isi(row, const ['longitude', 'lng', 'lon']);
      final nama = _isi(row, const ['nama', 'nama_pelanggan', 'namapelanggan', 'toko']);
      final frekTeks = _isi(row, const [
        'frekuensi_minggu',
        'frekuensi',
        'freq',
      ]);
      final awalTeks = _isi(row, const [
        'minggu_awal',
        'anchor',
        'senin_awal',
      ]);
      keluar.add({
        'id_pelanggan': id,
        if (nama.isNotEmpty) 'nama_pelanggan': nama,
        if (ruteTeks.isNotEmpty) 'rute': ruteTeks,
        if (visitTeks.isNotEmpty) 'visit': visitTeks,
        if (urutanTeks.isNotEmpty) 'urutan': int.tryParse(urutanTeks) ?? 0,
        if (latTeks.isNotEmpty)
          'latitude': double.tryParse(latTeks.replaceAll(',', '.')),
        if (lngTeks.isNotEmpty)
          'longitude': double.tryParse(lngTeks.replaceAll(',', '.')),
        if (aktifTeks.isNotEmpty) 'aktif': _ya(aktifTeks),
        if (frekTeks.isNotEmpty) 'frekuensi_minggu': frekTeks,
        if (row.containsKey('minggu_awal') ||
            row.containsKey('anchor') ||
            row.containsKey('senin_awal') ||
            awalTeks.isNotEmpty)
          'minggu_awal': _tanggalIso(awalTeks),
        'hapus': _ya(row['hapus'] ?? ''),
      });
    }
    return keluar;
  }

  static String _tanggalIso(String s) {
    final t = s.trim();
    if (t.isEmpty || t == '-' || t == '0') return t;
    final iso = RegExp(r'^(\d{4})-(\d{2})-(\d{2})').firstMatch(t);
    if (iso != null) return '${iso[1]}-${iso[2]}-${iso[3]}';
    final dmy = RegExp(r'^(\d{1,2})[./-](\d{1,2})[./-](\d{4})$').firstMatch(t);
    if (dmy != null) {
      final d = dmy[1]!.padLeft(2, '0');
      final m = dmy[2]!.padLeft(2, '0');
      return '${dmy[3]}-$m-$d';
    }
    return t;
  }

  static String _tulis(List<String> kepala, List<List<String>> isi) {
    return csvTulis(kepala, isi);
  }

  static List<List<String>> _baca(String teks) {
    var t = teks.replaceFirst(RegExp(r'^\uFEFF'), '');
    t = t.replaceAll('\r\n', '\n').replaceAll('\r', '\n');
    final baris = t
        .split('\n')
        .where((e) {
          final s = e.trim();
          return s.isNotEmpty && !s.toLowerCase().startsWith('sep=');
        })
        .join('\n');
    if (baris.trim().isEmpty) return [];
    final baris1 = baris.split('\n').first;
    final sep = _hitung(baris1, ';') > _hitung(baris1, ',') ? ';' : ',';
    return _pecah(baris, sep);
  }

  static int _hitung(String s, String c) => c.allMatches(s).length;

  static List<List<String>> _pecah(String t, String sep) {
    final keluar = <List<String>>[];
    var row = <String>[];
    final sel = StringBuffer();
    var kutip = false;
    for (var i = 0; i < t.length; i++) {
      final ch = t[i];
      if (kutip) {
        if (ch == '"') {
          if (i + 1 < t.length && t[i + 1] == '"') {
            sel.write('"');
            i++;
          } else {
            kutip = false;
          }
        } else {
          sel.write(ch);
        }
      } else if (ch == '"') {
        kutip = true;
      } else if (ch == sep) {
        row.add(sel.toString());
        sel.clear();
      } else if (ch == '\n') {
        row.add(sel.toString());
        sel.clear();
        if (row.any((e) => e.trim().isNotEmpty)) keluar.add(row);
        row = [];
      } else {
        sel.write(ch);
      }
    }
    row.add(sel.toString());
    if (row.any((e) => e.trim().isNotEmpty)) keluar.add(row);
    return keluar;
  }

  static Map<String, String> _peta(List<String> kepala, List<String> row) {
    final m = <String, String>{};
    for (var i = 0; i < kepala.length; i++) {
      m[kepala[i]] = i < row.length ? row[i].trim() : '';
    }
    return m;
  }

  static String _kunci(String s) =>
      s.trim().toLowerCase().replaceAll(RegExp(r'[^a-z0-9]+'), '_');

  static String _isi(Map<String, String> row, List<String> nama) {
    for (final n in nama) {
      final v = row[n];
      if (v != null && v.trim().isNotEmpty) return v.trim();
    }
    return '';
  }

  static bool _ya(String s) {
    final t = s.trim().toLowerCase();
    return t == '1' || t == 'ya' || t == 'true' || t == 'y' || t == 'hapus';
  }
}
