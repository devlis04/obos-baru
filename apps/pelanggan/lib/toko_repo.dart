import 'package:supabase_flutter/supabase_flutter.dart';

import 'barang.dart';

class TokoRepo {
  TokoRepo(this._sb);
  final SupabaseClient _sb;

  Future<({String id, String nama, String rute})> tokoSaya() async {
    final hasil = await _sb.rpc('pelanggan_toko_saya').timeout(
          const Duration(seconds: 12),
        );
    if (hasil is List && hasil.isNotEmpty && hasil.first is Map) {
      final m = Map<String, dynamic>.from(hasil.first as Map);
      return (
        id: m['id_pelanggan']?.toString() ?? '',
        nama: m['nama_pelanggan']?.toString() ?? '',
        rute: m['rute']?.toString() ?? '',
      );
    }
    throw Exception('Data toko belum bisa dimuat.');
  }

  Future<List<Barang>> katalog() async {
    final hasil = await _sb.rpc('pelanggan_barang_katalog').timeout(
          const Duration(seconds: 20),
        );
    if (hasil is! List) return const [];
    return [
      for (final e in hasil)
        if (e is Map) Barang.fromJson(Map<String, dynamic>.from(e)),
    ].where((b) => b.id.isNotEmpty).toList();
  }

  Future<String> kirim(Map<String, int> keranjang) async {
    final items = <Map<String, dynamic>>[];
    keranjang.forEach((id, qty) {
      if (qty > 0) items.add({'id_barang': id, 'qty': qty});
    });
    if (items.isEmpty) {
      throw Exception('Keranjang masih kosong.');
    }
    final hasil = await _sb.rpc(
      'pelanggan_simpan_transaksi',
      params: {'p_items': items},
    ).timeout(const Duration(seconds: 20));
    final id = hasil?.toString().trim() ?? '';
    if (id.isEmpty) {
      throw Exception('Order belum terkirim.');
    }
    return id;
  }
}
