class Pelanggan {
  const Pelanggan({
    required this.id,
    required this.nama,
    this.rute = '',
    this.visit = '',
    this.urutan = 0,
    this.latitude,
    this.longitude,
    this.aktif = true,
    this.frekuensiMinggu = 1,
    this.mingguAwal,
  });

  final String id;
  final String nama;
  final String rute;
  final String visit;
  final int urutan;
  final double? latitude;
  final double? longitude;
  final bool aktif;
  final int frekuensiMinggu;
  final DateTime? mingguAwal;

  static const hariVisit = [
    'Senin',
    'Selasa',
    'Rabu',
    'Kamis',
    'Jumat',
    'Sabtu',
    'Minggu',
  ];

  bool get duaMinggu => frekuensiMinggu == 2;

  String get labelFrekuensi => duaMinggu ? '2 minggu' : '1×/minggu';

  Map<String, dynamic> keSimpan() => {
        'id_pelanggan': id,
        'nama_pelanggan': nama.trim().toUpperCase(),
        'rute': rute.trim(),
        'visit': visit.trim(),
        'urutan': urutan,
        'latitude': latitude,
        'longitude': longitude,
        'aktif': aktif,
        'frekuensi_minggu': frekuensiMinggu,
        'minggu_awal': mingguAwal == null ? '' : isoHari(mingguAwal!),
      };

  factory Pelanggan.fromJson(Map<String, dynamic> json) {
    double? d(dynamic v) {
      if (v == null) return null;
      if (v is num) return v.toDouble();
      return double.tryParse(v.toString().trim().replaceAll(',', '.'));
    }

    int frek(dynamic v) {
      if (v is num) return v.toInt();
      return int.tryParse(v?.toString().trim() ?? '') ?? 1;
    }

    DateTime? tgl(dynamic v) {
      final s = v?.toString().trim() ?? '';
      if (s.isEmpty) return null;
      final m = RegExp(r'(\d{4})-(\d{2})-(\d{2})').firstMatch(s);
      if (m == null) return null;
      return DateTime(
        int.parse(m[1]!),
        int.parse(m[2]!),
        int.parse(m[3]!),
      );
    }

    final f = frek(json['frekuensi_minggu']);
    return Pelanggan(
      id: json['id_pelanggan']?.toString() ?? '',
      nama: (json['nama_pelanggan']?.toString() ?? '').toUpperCase(),
      rute: json['rute']?.toString() ?? '',
      visit: json['visit']?.toString() ?? '',
      urutan: (json['urutan'] as num?)?.toInt() ?? 0,
      latitude: d(json['latitude']),
      longitude: d(json['longitude']),
      aktif: json['aktif'] != false,
      frekuensiMinggu: f == 2 ? 2 : 1,
      mingguAwal: tgl(json['minggu_awal']),
    );
  }

  static String isoHari(DateTime d) {
    final y = d.year.toString().padLeft(4, '0');
    final b = d.month.toString().padLeft(2, '0');
    final h = d.day.toString().padLeft(2, '0');
    return '$y-$b-$h';
  }

  static DateTime seninDari(DateTime w) {
    final h = DateTime(w.year, w.month, w.day);
    return h.subtract(Duration(days: h.weekday - 1));
  }
}
