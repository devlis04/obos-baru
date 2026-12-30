import 'package:supabase_flutter/supabase_flutter.dart';

import '../jaringan.dart';
import 'akun_sales.dart';

class AkunSalesRepo {
  AkunSalesRepo(this._sb);
  final SupabaseClient _sb;

  List<AkunSales> _baca(dynamic hasil) {
    if (hasil is! List) return [];
    return hasil
        .whereType<Map>()
        .map((e) => AkunSales.fromJson(Map<String, dynamic>.from(e)))
        .where((a) => a.email.isNotEmpty)
        .toList();
  }

  Future<List<AkunSales>> daftar() async {
    final hasil = await Jaringan.denganUlang(
      () => _sb.rpc('admin_akun_sales_daftar').timeout(Jaringan.lambat),
    );
    final list = _baca(hasil);
    list.sort((a, b) {
      if (a.aktif != b.aktif) return a.aktif ? -1 : 1;
      final n = a.namaTampil.toLowerCase().compareTo(b.namaTampil.toLowerCase());
      if (n != 0) return n;
      return a.email.toLowerCase().compareTo(b.email.toLowerCase());
    });
    return list;
  }

  Future<AkunSales> setAktif(String email, bool aktif) async {
    final hasil = await _sb
        .rpc(
          'admin_akun_sales_set_aktif',
          params: {'p_email': email, 'p_aktif': aktif},
        )
        .timeout(Jaringan.lambat);
    final list = _baca(hasil);
    if (list.isEmpty) {
      throw Exception('Status akun sales belum tersimpan.');
    }
    return list.first;
  }
}
