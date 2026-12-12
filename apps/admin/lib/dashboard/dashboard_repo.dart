import 'package:supabase_flutter/supabase_flutter.dart';

import '../jaringan.dart';
import '../uang.dart';

class CapaianDash {
  const CapaianDash({
    required this.omsetOrder,
    required this.labaOrder,
    required this.omsetKiriman,
    required this.labaKiriman,
    required this.omsetActual,
    required this.labaActual,
    required this.ecOrder,
    required this.ecKiriman,
    required this.ecActual,
    required this.xcOrder,
    required this.xcKiriman,
    required this.xcActual,
    required this.xcBatal,
    required this.notaOrder,
    required this.notaKiriman,
    required this.notaActual,
    required this.visit,
    required this.targetEc,
    required this.targetVisit,
  });

  final int omsetOrder;
  final int labaOrder;
  final int omsetKiriman;
  final int labaKiriman;
  final int omsetActual;
  final int labaActual;
  final int ecOrder;
  final int ecKiriman;
  final int ecActual;
  final int xcOrder;
  final int xcKiriman;
  final int xcActual;
  final int xcBatal;
  final int notaOrder;
  final int notaKiriman;
  final int notaActual;
  final int visit;
  final int targetEc;
  final int targetVisit;

  static const kosong = CapaianDash(
    omsetOrder: 0,
    labaOrder: 0,
    omsetKiriman: 0,
    labaKiriman: 0,
    omsetActual: 0,
    labaActual: 0,
    ecOrder: 0,
    ecKiriman: 0,
    ecActual: 0,
    xcOrder: 0,
    xcKiriman: 0,
    xcActual: 0,
    xcBatal: 0,
    notaOrder: 0,
    notaKiriman: 0,
    notaActual: 0,
    visit: 0,
    targetEc: 1,
    targetVisit: 1,
  );

  factory CapaianDash.gaji({
    required int visit,
    required int toko,
    required int ec,
    int omsetActual = 0,
  }) {
    final t = toko < 1 ? 1 : toko;
    return CapaianDash(
      omsetOrder: 0,
      labaOrder: 0,
      omsetKiriman: 0,
      labaKiriman: 0,
      omsetActual: omsetActual,
      labaActual: 0,
      ecOrder: 0,
      ecKiriman: 0,
      ecActual: ec,
      xcOrder: 0,
      xcKiriman: 0,
      xcActual: 0,
      xcBatal: 0,
      notaOrder: 0,
      notaKiriman: 0,
      notaActual: 0,
      visit: visit,
      targetEc: t,
      targetVisit: t,
    );
  }

  CapaianDash salin({int? ecActual}) {
    return CapaianDash(
      omsetOrder: omsetOrder,
      labaOrder: labaOrder,
      omsetKiriman: omsetKiriman,
      labaKiriman: labaKiriman,
      omsetActual: omsetActual,
      labaActual: labaActual,
      ecOrder: ecOrder,
      ecKiriman: ecKiriman,
      ecActual: ecActual ?? this.ecActual,
      xcOrder: xcOrder,
      xcKiriman: xcKiriman,
      xcActual: xcActual,
      xcBatal: xcBatal,
      notaOrder: notaOrder,
      notaKiriman: notaKiriman,
      notaActual: notaActual,
      visit: visit,
      targetEc: targetEc,
      targetVisit: targetVisit,
    );
  }

  factory CapaianDash.dari(Map<String, dynamic>? j) {
    if (j == null) return kosong;
    return CapaianDash(
      omsetOrder: Uang.dari(j['omset_order']),
      labaOrder: Uang.dari(j['laba_order']),
      omsetKiriman: Uang.dari(j['omset_kiriman']),
      labaKiriman: Uang.dari(j['laba_kiriman']),
      omsetActual: Uang.dari(j['omset_actual']),
      labaActual: Uang.dari(j['laba_actual']),
      ecOrder: Uang.dari(j['ec_order']),
      ecKiriman: Uang.dari(j['ec_kiriman']),
      ecActual: Uang.dari(j['ec_actual']),
      xcOrder: Uang.dari(j['xc_order']),
      xcKiriman: Uang.dari(j['xc_kiriman']),
      xcActual: Uang.dari(j['xc_actual']),
      xcBatal: Uang.dari(j['xc_batal']),
      notaOrder: Uang.dari(j['nota_order']),
      notaKiriman: Uang.dari(j['nota_kiriman']),
      notaActual: Uang.dari(j['nota_actual']),
      visit: Uang.dari(j['visit']),
      targetEc: Uang.dari(j['target_ec']).clamp(1, 1 << 30),
      targetVisit: Uang.dari(j['target_visit']).clamp(1, 1 << 30),
    );
  }
}

class KartuDash {
  const KartuDash({
    required this.rute,
    required this.nama,
    required this.targetOmset,
    required this.targetPersen,
    required this.minggu,
    required this.hari,
  });

  final String rute;
  final String nama;
  final int targetOmset;
  final double targetPersen;
  final CapaianDash minggu;
  final CapaianDash hari;

  static const totalKosong = KartuDash(
    rute: '',
    nama: 'Total',
    targetOmset: 0,
    targetPersen: 0,
    minggu: CapaianDash.kosong,
    hari: CapaianDash.kosong,
  );

  factory KartuDash.dari(Map<String, dynamic>? j) {
    if (j == null) return totalKosong;
    return KartuDash(
      rute: (j['rute']?.toString() ?? '').trim(),
      nama: (j['nama']?.toString() ?? '').trim(),
      targetOmset: Uang.dari(j['target_omset']),
      targetPersen: _desimal(j['target_persen']),
      minggu: CapaianDash.dari(
        j['minggu'] is Map
            ? Map<String, dynamic>.from(j['minggu'] as Map)
            : null,
      ),
      hari: CapaianDash.dari(
        j['hari'] is Map ? Map<String, dynamic>.from(j['hari'] as Map) : null,
      ),
    );
  }

  static double _desimal(Object? v) {
    if (v is num) return v.toDouble();
    return double.tryParse(v?.toString() ?? '') ?? 0;
  }

  String get judul {
    if (rute.isEmpty) return nama.isEmpty ? 'Total' : nama;
    if (nama.isEmpty) return rute;
    return '$rute · $nama';
  }
}

class IsiDashboard {
  const IsiDashboard({
    required this.senin,
    required this.sabtu,
    required this.hari,
    required this.total,
    required this.rute,
  });

  final DateTime senin;
  final DateTime sabtu;
  final DateTime hari;
  final KartuDash total;
  final List<KartuDash> rute;

  static IsiDashboard kosong(DateTime senin, DateTime hari) {
    return IsiDashboard(
      senin: senin,
      sabtu: senin.add(const Duration(days: 5)),
      hari: hari,
      total: KartuDash.totalKosong,
      rute: const [],
    );
  }
}

class DashboardRepo {
  DashboardRepo(this._sb);
  final SupabaseClient _sb;

  Future<IsiDashboard> isi({
    required DateTime senin,
    required DateTime hari,
  }) async {
    final hasil = await Jaringan.denganUlang(
      () => _sb
          .rpc(
            'admin_dashboard',
            params: {
              'p_senin': Uang.isoHari(senin),
              'p_hari': Uang.isoHari(hari),
            },
          )
          .timeout(const Duration(seconds: 70)),
    );
    if (hasil is! Map) {
      throw Exception('Ringkasan penjualan belum bisa dimuat.');
    }
    final isi = _baca(Map<String, dynamic>.from(hasil));
    return _timpaEcActualDariGaji(isi);
  }

  IsiDashboard _baca(Map<String, dynamic> j) {
    final senin = _tgl(j['senin']) ?? DateTime.now();
    final sabtu = _tgl(j['sabtu']) ?? senin.add(const Duration(days: 5));
    final hari = _tgl(j['hari']) ?? DateTime.now();
    final rute = <KartuDash>[];
    final raw = j['rute'];
    if (raw is List) {
      for (final e in raw) {
        if (e is! Map) continue;
        rute.add(KartuDash.dari(Map<String, dynamic>.from(e)));
      }
    }
    return IsiDashboard(
      senin: senin,
      sabtu: sabtu,
      hari: hari,
      total: KartuDash.dari(
        j['total'] is Map ? Map<String, dynamic>.from(j['total'] as Map) : null,
      ),
      rute: rute,
    );
  }

  /// EC Actual minggu Ringkasan = EC dialog Benefit (`admin_gaji_rute_minggu`).
  Future<IsiDashboard> _timpaEcActualDariGaji(IsiDashboard isi) async {
    Object? hasil;
    try {
      hasil = await _sb
          .rpc(
            'admin_gaji_rute_minggu',
            params: {'p_senin': Uang.isoHari(isi.senin)},
          )
          .timeout(const Duration(seconds: 45));
    } catch (_) {
      return isi;
    }
    if (hasil is! List || hasil.isEmpty) return isi;

    final ecGaji = <String, int>{};
    for (final e in hasil) {
      if (e is! Map) continue;
      final m = Map<String, dynamic>.from(e);
      final rute = (m['rute']?.toString() ?? '').trim();
      if (rute.isEmpty) continue;
      ecGaji[rute] = Uang.dari(m['ec']);
    }
    if (ecGaji.isEmpty) return isi;

    final rute = <KartuDash>[];
    var totalEc = 0;
    var berubah = false;
    for (final k in isi.rute) {
      final ec = ecGaji[k.rute];
      if (ec == null) {
        rute.add(k);
        totalEc += k.minggu.ecActual;
        continue;
      }
      if (ec != k.minggu.ecActual) berubah = true;
      totalEc += ec;
      rute.add(
        KartuDash(
          rute: k.rute,
          nama: k.nama,
          targetOmset: k.targetOmset,
          targetPersen: k.targetPersen,
          minggu: k.minggu.salin(ecActual: ec),
          hari: k.hari,
        ),
      );
    }
    if (!berubah && isi.total.minggu.ecActual == totalEc) return isi;

    return IsiDashboard(
      senin: isi.senin,
      sabtu: isi.sabtu,
      hari: isi.hari,
      total: KartuDash(
        rute: isi.total.rute,
        nama: isi.total.nama,
        targetOmset: isi.total.targetOmset,
        targetPersen: isi.total.targetPersen,
        minggu: isi.total.minggu.salin(ecActual: totalEc),
        hari: isi.total.hari,
      ),
      rute: rute,
    );
  }

  DateTime? _tgl(Object? v) {
    final s = v?.toString().trim() ?? '';
    if (s.isEmpty) return null;
    return DateTime.tryParse(s.length >= 10 ? s.substring(0, 10) : s);
  }

  Future<IsiTokoDash> tokoHari({
    required DateTime hari,
    required String rute,
  }) async {
    final hasil = await Jaringan.denganUlang(
      () => _sb
          .rpc(
            'admin_dashboard_toko',
            params: {
              'p_hari': Uang.isoHari(hari),
              'p_rute': rute,
            },
          )
          .timeout(const Duration(seconds: 30)),
    );
    if (hasil is! Map) {
      throw Exception('Daftar toko belum bisa dimuat.');
    }
    return IsiTokoDash.dari(Map<String, dynamic>.from(hasil));
  }
}

class IsiTokoDash {
  const IsiTokoDash({
    required this.hari,
    required this.rute,
    required this.toko,
  });

  final DateTime hari;
  final String rute;
  final List<TokoDash> toko;

  factory IsiTokoDash.dari(Map<String, dynamic> j) {
    final list = j['toko'];
    return IsiTokoDash(
      hari: Uang.hariDari(j['hari']) ?? DateTime.now(),
      rute: (j['rute']?.toString() ?? '').trim(),
      toko: [
        if (list is List)
          for (final e in list)
            if (e is Map) TokoDash.dari(Map<String, dynamic>.from(e)),
      ],
    );
  }
}

class TokoDash {
  const TokoDash({
    required this.idPelanggan,
    required this.nama,
    required this.rute,
    required this.nota,
    required this.sku,
    required this.order,
    required this.kiriman,
    required this.batal,
    required this.pending,
    required this.actual,
    required this.modalOrder,
    required this.modalKiriman,
    required this.modalPending,
    required this.modalActual,
    required this.status,
    required this.jadwal,
    required this.isi,
    this.visitMasuk,
    this.visitKeluar,
    this.sisaDari,
    this.tambahDari,
  });

  final String idPelanggan;
  final String nama;
  final String rute;
  final int nota;
  final int sku;
  final int order;
  final int kiriman;
  final int batal;
  final int pending;
  final int actual;
  final int modalOrder;
  final int modalKiriman;
  final int modalPending;
  final int modalActual;
  final String status;
  final bool jadwal;
  final DateTime? visitMasuk;
  final DateTime? visitKeluar;
  final DateTime? sisaDari;
  final DateTime? tambahDari;
  final Map<String, dynamic> isi;

  factory TokoDash.dari(Map<String, dynamic> m) {
    final sku = m['sku'];
    int modal(String kunci) {
      final langsung = Uang.dari(m[kunci]);
      if (langsung != 0) return langsung;
      final list = m['nota_list'];
      if (list is! List) return 0;
      var s = 0;
      for (final e in list) {
        if (e is Map) s += Uang.dari(e[kunci]);
      }
      return s;
    }

    return TokoDash(
      idPelanggan: m['id_pelanggan']?.toString() ?? '',
      nama: (m['nama']?.toString() ?? '').trim(),
      rute: (m['rute_pengirim']?.toString() ?? '').trim(),
      nota: Uang.dari(m['nota']),
      sku: sku is List ? sku.length : 0,
      order: Uang.dari(m['order'] ?? m['nilai']),
      kiriman: Uang.dari(m['packed']),
      batal: Uang.dari(m['batal']),
      pending: Uang.dari(m['pending']),
      actual: Uang.dari(m['actual']),
      modalOrder: modal('modal_order'),
      modalKiriman: modal('modal_packed'),
      modalPending: modal('modal_pending'),
      modalActual: modal('modal_actual'),
      status: _statusToko(m),
      jadwal: m['jadwal'] == true,
      visitMasuk: DateTime.tryParse(m['visit_masuk']?.toString() ?? ''),
      visitKeluar: DateTime.tryParse(m['visit_keluar']?.toString() ?? ''),
      sisaDari: Uang.hariDari(m['sisa_dari']),
      tambahDari: Uang.hariDari(m['tambah_dari']),
      isi: m,
    );
  }

  /// Ringkas nota: yang paling belum selesai. Jadwal/visit bukan status nota.
  static String _statusToko(Map<String, dynamic> m) {
    final list = m['nota_list'];
    final nota = <String>[];
    if (list is List) {
      for (final e in list) {
        if (e is! Map) continue;
        final pending = e['pending'] == true;
        final s = (e['status']?.toString() ?? '').trim().toLowerCase();
        if (pending || s == 'pending') {
          nota.add('pending');
        } else if (s.isNotEmpty) {
          nota.add(s);
        }
      }
    }
    if (nota.isNotEmpty) {
      bool ada(String s) => nota.contains(s);
      if (ada('diproses')) return 'diproses';
      if (ada('dikirim')) return 'dikirim';
      if (ada('pending')) return 'pending';
      if (ada('terkirim')) return 'terkirim';
      if (ada('batal')) return 'batal';
      return nota.first;
    }
    return '—';
  }

  String get teksVisit {
    if (sisaDari != null) {
      final h = sisaDari!.day.toString().padLeft(2, '0');
      final b = sisaDari!.month.toString().padLeft(2, '0');
      return 'Sisa $h/$b';
    }
    if (tambahDari != null) {
      final h = tambahDari!.day.toString().padLeft(2, '0');
      final b = tambahDari!.month.toString().padLeft(2, '0');
      return 'Tamb. $h/$b';
    }
    if (!jadwal && nota > 0) {
      if (visitMasuk == null) return status == 'batal' ? 'extra batal' : 'extra';
      return 'extra';
    }
    if (visitMasuk == null) return jadwal ? 'jadwal' : '—';
    final masuk = _jam(visitMasuk!);
    if (visitKeluar == null) return masuk;
    return '$masuk–${_jam(visitKeluar!)}';
  }

  static String _jam(DateTime d) {
    final l = d.toLocal();
    final h = l.hour.toString().padLeft(2, '0');
    final m = l.minute.toString().padLeft(2, '0');
    return '$h:$m';
  }
}
