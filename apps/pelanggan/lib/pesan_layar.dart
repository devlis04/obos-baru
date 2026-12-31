import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:obos_auth/obos_auth.dart';
import 'package:obos_core/obos_core.dart';
import 'package:obos_core/pesan.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'barang.dart';
import 'dialog_qty.dart';
import 'harga.dart';
import 'toko_repo.dart';

class PesanLayar extends StatefulWidget {
  const PesanLayar({
    super.key,
    required this.nama,
    required this.kodeToko,
    this.info,
  });

  final String nama;
  final String kodeToko;
  final String? info;

  @override
  State<PesanLayar> createState() => _PesanLayarState();
}

class _PesanLayarState extends State<PesanLayar> {
  final _repo = TokoRepo(Supabase.instance.client);
  final _cari = TextEditingController();
  final Map<String, int> _keranjang = {};
  List<Barang> _daftar = [];
  String _namaToko = '';
  bool _muat = true;
  bool _kirim = false;
  String? _galat;

  @override
  void initState() {
    super.initState();
    _namaToko = widget.nama;
    _muatUlang();
    final info = widget.info;
    if (info != null && info.isNotEmpty) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) tampilPesan(context, info);
      });
    }
  }

  @override
  void dispose() {
    _cari.dispose();
    super.dispose();
  }

  Future<void> _muatUlang() async {
    setState(() {
      _muat = true;
      _galat = null;
    });
    try {
      final toko = await _repo.tokoSaya();
      final daftar = await _repo.katalog();
      if (!mounted) return;
      setState(() {
        _namaToko = toko.nama.isEmpty ? widget.nama : toko.nama;
        _daftar = daftar;
        _muat = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _muat = false;
        _galat = e.toString().replaceFirst('Exception: ', '');
      });
    }
  }

  List<Barang> get _tampil {
    final q = _cari.text.trim().toLowerCase();
    if (q.isEmpty) return _daftar;
    return _daftar
        .where(
          (b) =>
              b.nama.toLowerCase().contains(q) ||
              b.id.toLowerCase().contains(q),
        )
        .toList();
  }

  int get _jumlahItem =>
      _keranjang.values.where((q) => q > 0).fold(0, (a, b) => a + b);

  Future<void> _isiQty(Barang barang) async {
    final qtyGrupTanpa = HargaToko.qtyGrup(
          barang: barang,
          keranjang: _keranjang,
          daftar: _daftar,
        ) -
        (_keranjang[barang.id] ?? 0);
    final hasil = await DialogQtyToko.show(
      context,
      barang: barang,
      qtyAwal: _keranjang[barang.id] ?? 0,
      qtyGrupTanpaIni: qtyGrupTanpa,
    );
    if (hasil == null || !mounted) return;
    setState(() {
      if (hasil <= 0) {
        _keranjang.remove(barang.id);
      } else {
        _keranjang[barang.id] = hasil;
      }
    });
  }

  Future<void> _kirimOrder() async {
    if (_jumlahItem <= 0) {
      tampilPesan(context, 'Keranjang masih kosong.');
      return;
    }
    final total = HargaToko.totalNota(keranjang: _keranjang, daftar: _daftar);
    final ya = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Kirim order?'),
        content: Text(
          'Total ${HargaToko.rp(total)}. Order masuk ke gudang seperti order sales.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Batal'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Kirim'),
          ),
        ],
      ),
    );
    if (ya != true || !mounted) return;
    setState(() => _kirim = true);
    try {
      final id = await _repo.kirim(_keranjang);
      if (!mounted) return;
      setState(() {
        _keranjang.clear();
        _kirim = false;
      });
      tampilPesan(context, 'Order terkirim. Nomor $id');
    } catch (e) {
      if (!mounted) return;
      setState(() => _kirim = false);
      tampilPesan(
        context,
        e.toString().replaceFirst('Exception: ', ''),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final total = HargaToko.totalNota(keranjang: _keranjang, daftar: _daftar);
    return Scaffold(
      appBar: AppBar(
        title: Text(_namaToko.isEmpty ? 'Obos Toko' : _namaToko),
        actions: [
          IconButton(
            tooltip: 'Muat ulang',
            onPressed: _muat ? null : _muatUlang,
            icon: const Icon(Icons.refresh),
          ),
          IconButton(
            tooltip: 'Keluar',
            onPressed: () => context.read<AuthBloc>().add(MintaKeluar()),
            icon: const Icon(Icons.logout),
          ),
        ],
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 4),
            child: TextField(
              controller: _cari,
              onChanged: (_) => setState(() {}),
              decoration: const InputDecoration(
                labelText: 'Cari barang',
                prefixIcon: Icon(Icons.search),
              ),
            ),
          ),
          if (_muat) const LinearProgressIndicator(minHeight: 2),
          if (_galat != null)
            Padding(
              padding: const EdgeInsets.all(16),
              child: Text(_galat!, style: const TextStyle(color: Colors.red)),
            ),
          Expanded(
            child: _tampil.isEmpty && !_muat
                ? const Center(child: Text('Tidak ada barang.'))
                : ListView.builder(
                    itemCount: _tampil.length,
                    itemBuilder: (context, i) {
                      final b = _tampil[i];
                      final qty = _keranjang[b.id] ?? 0;
                      final harga = HargaToko.hargaJual(
                        barang: b,
                        keranjang: _keranjang,
                        daftar: _daftar,
                      );
                      return Card(
                        child: ListTile(
                          title: Text(
                            b.nama,
                            style: const TextStyle(fontWeight: FontWeight.bold),
                          ),
                          subtitle: Text(
                            'Harga ${HargaToko.rp(harga)} · Sisa ${b.stok}',
                          ),
                          trailing: qty > 0
                              ? Text(
                                  '$qty',
                                  style: const TextStyle(
                                    fontWeight: FontWeight.bold,
                                    fontSize: 18,
                                    color: Tema.seed,
                                  ),
                                )
                              : const Icon(Icons.add),
                          onTap: () => _isiQty(b),
                        ),
                      );
                    },
                  ),
          ),
        ],
      ),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 8, 12, 12),
          child: FilledButton(
            onPressed: _kirim ? null : _kirimOrder,
            child: Text(
              _kirim
                  ? 'Mengirim…'
                  : 'Kirim order · ${HargaToko.rp(total)}',
            ),
          ),
        ),
      ),
    );
  }
}
