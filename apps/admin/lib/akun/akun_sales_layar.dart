import 'dart:async';

import 'package:flutter/material.dart';
import 'package:obos_core/obos_core.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../beranda/admin_drawer.dart';
import '../jaringan.dart';
import '../pesan.dart';
import 'akun_sales.dart';
import 'akun_sales_repo.dart';

class AkunSalesLayar extends StatefulWidget {
  const AkunSalesLayar({super.key});

  @override
  State<AkunSalesLayar> createState() => _AkunSalesLayarState();
}

class _AkunSalesLayarState extends State<AkunSalesLayar> {
  final _repo = AkunSalesRepo(Supabase.instance.client);
  final _cari = TextEditingController();
  List<AkunSales> _semua = [];
  bool _muat = true;
  bool _proses = false;
  AkunSales? _pilih;

  @override
  void initState() {
    super.initState();
    _muatDaftar();
  }

  @override
  void dispose() {
    _cari.dispose();
    super.dispose();
  }

  List<AkunSales> get _tampil {
    final q = _cari.text.trim().toLowerCase();
    if (q.isEmpty) return _semua;
    return _semua
        .where(
          (a) =>
              a.salesman.toLowerCase().contains(q) ||
              a.email.toLowerCase().contains(q) ||
              a.rute.toLowerCase().contains(q),
        )
        .toList();
  }

  Future<void> _muatDaftar({String? tetapEmail}) async {
    setState(() => _muat = true);
    try {
      final list = await _repo.daftar();
      if (!mounted) return;
      AkunSales? pilih = _pilih;
      final email = (tetapEmail ?? _pilih?.email)?.toLowerCase();
      if (email != null) {
        final ketemu = list.where((a) => a.email.toLowerCase() == email);
        pilih = ketemu.isEmpty ? null : ketemu.first;
      }
      setState(() {
        _semua = list;
        _pilih = pilih;
        _muat = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _semua = [];
        _pilih = null;
        _muat = false;
      });
      tampilPesan(
        context,
        Jaringan.mati(e)
            ? 'Tidak ada internet. Daftar akun sales belum bisa dimuat.'
            : pesanGagal(e, 'Daftar akun sales belum bisa dimuat.'),
      );
    }
  }

  Future<void> _ubahAktif(AkunSales akun, bool aktif) async {
    if (_proses) return;
    final yakin = await showDialog<bool>(
      context: context,
      builder: (ctx) {
        return AlertDialog(
          title: Text(aktif ? 'Aktifkan lagi akun?' : 'Nonaktifkan akun?'),
          content: Text(
            aktif
                ? 'Akun ${akun.namaTampil} bisa masuk lagi di HP dengan email dan sandi yang sama.'
                : 'Akun ${akun.namaTampil} tidak bisa masuk di HP mana pun. HP yang sedang memakai akun ini akan dikeluarkan.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Batal'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: Text(aktif ? 'Aktifkan lagi' : 'Nonaktifkan'),
            ),
          ],
        );
      },
    );
    if (yakin != true || !mounted) return;
    setState(() => _proses = true);
    try {
      final hasil = await _repo.setAktif(akun.email, aktif);
      if (!mounted) return;
      setState(() => _proses = false);
      tampilPesan(
        context,
        hasil.aktif
            ? 'Akun sales diaktifkan lagi.'
            : 'Akun sales dinonaktifkan. Akun ini tidak bisa dipakai di HP lain.',
      );
      await _muatDaftar(tetapEmail: hasil.email);
    } catch (e) {
      if (!mounted) return;
      setState(() => _proses = false);
      tampilPesan(
        context,
        Jaringan.mati(e)
            ? 'Tidak ada internet. Status akun sales belum tersimpan.'
            : pesanGagal(e, 'Status akun sales belum tersimpan.'),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final daftar = _tampil;
    return Scaffold(
      appBar: AppBar(title: const Text('Akun sales')),
      drawer: const AdminDrawer(halaman: HalamanAdmin.akun),
      body: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Padding(
                  padding: EdgeInsets.fromLTRB(12, 10, 12, 0),
                  child: Text(
                    'Nonaktifkan akun yang sudah tidak dipakai. Akun nonaktif tidak bisa masuk di HP lain.',
                    style: TextStyle(fontSize: 14),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(12, 8, 12, 4),
                  child: TextField(
                    controller: _cari,
                    onChanged: (_) => setState(() {}),
                    style: const TextStyle(fontSize: 14),
                    decoration: const InputDecoration(
                      isDense: true,
                      labelText: 'Cari nama, email, rute',
                      prefixIcon: Icon(Icons.search, size: 20),
                      contentPadding: EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 8,
                      ),
                    ),
                  ),
                ),
                if (_muat) const LinearProgressIndicator(minHeight: 2),
                Expanded(
                  child: daftar.isEmpty && !_muat
                      ? const Padding(
                          padding: EdgeInsets.fromLTRB(16, 16, 8, 0),
                          child: Text('Tidak ada akun sales.'),
                        )
                      : ListView.builder(
                          padding: const EdgeInsets.fromLTRB(8, 4, 4, 8),
                          itemCount: daftar.length,
                          itemBuilder: (context, i) {
                            final a = daftar[i];
                            final pilih = _pilih?.email == a.email;
                            return Card(
                              color: pilih ? const Color(0xFFD6E8F7) : null,
                              margin: const EdgeInsets.fromLTRB(4, 3, 4, 3),
                              child: InkWell(
                                onTap: () => setState(() => _pilih = a),
                                borderRadius: Tema.sudut,
                                child: Padding(
                                  padding: const EdgeInsets.fromLTRB(
                                    10,
                                    8,
                                    10,
                                    8,
                                  ),
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        a.namaTampil,
                                        style: TextStyle(
                                          fontWeight: FontWeight.w800,
                                          fontSize: 14,
                                          color: a.aktif
                                              ? Colors.black
                                              : Colors.grey,
                                        ),
                                      ),
                                      const SizedBox(height: 2),
                                      Text(
                                        [
                                          a.email,
                                          if (a.rute.isNotEmpty) a.rute,
                                          a.aktif ? 'Aktif' : 'Nonaktif',
                                        ].join(' · '),
                                        style: TextStyle(
                                          fontSize: 14,
                                          color: Colors.grey.shade700,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            );
                          },
                        ),
                ),
              ],
            ),
          ),
          const VerticalDivider(width: 1, thickness: 1),
          Expanded(
            child: _pilih == null
                ? const Align(
                    alignment: Alignment.topLeft,
                    child: Padding(
                      padding: EdgeInsets.fromLTRB(16, 16, 12, 12),
                      child: Text(
                        'Pilih satu akun sales. Lalu tekan Nonaktifkan atau Aktifkan lagi.',
                        style: TextStyle(color: Colors.black54, fontSize: 14),
                      ),
                    ),
                  )
                : _PanelAkun(
                    akun: _pilih!,
                    proses: _proses,
                    onNonaktif: () => _ubahAktif(_pilih!, false),
                    onAktif: () => _ubahAktif(_pilih!, true),
                  ),
          ),
        ],
      ),
    );
  }
}

class _PanelAkun extends StatelessWidget {
  const _PanelAkun({
    required this.akun,
    required this.proses,
    required this.onNonaktif,
    required this.onAktif,
  });

  final AkunSales akun;
  final bool proses;
  final VoidCallback onNonaktif;
  final VoidCallback onAktif;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            akun.namaTampil,
            style: const TextStyle(
              fontWeight: FontWeight.bold,
              fontSize: 18,
              color: Tema.biru,
            ),
          ),
          const SizedBox(height: 8),
          Text('Email: ${akun.email}', style: const TextStyle(fontSize: 14)),
          const SizedBox(height: 4),
          Text(
            'Rute: ${akun.rute.isEmpty ? '-' : akun.rute}',
            style: const TextStyle(fontSize: 14),
          ),
          const SizedBox(height: 4),
          Text(
            akun.aktif ? 'Status: Aktif' : 'Status: Nonaktif',
            style: TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w700,
              color: akun.aktif ? Colors.black : Colors.grey.shade700,
            ),
          ),
          const SizedBox(height: 12),
          Text(
            akun.aktif
                ? 'Akun ini masih bisa dipakai sales di HP. Nonaktifkan jika akun sudah tidak dipakai.'
                : 'Akun ini tidak bisa masuk di HP mana pun. Aktifkan lagi jika sales masih bertugas.',
            style: TextStyle(fontSize: 14, color: Colors.grey.shade700),
          ),
          const SizedBox(height: 16),
          if (akun.aktif)
            FilledButton(
              onPressed: proses ? null : onNonaktif,
              style: FilledButton.styleFrom(backgroundColor: Colors.red.shade700),
              child: Text(proses ? 'Menyimpan…' : 'Nonaktifkan'),
            )
          else
            FilledButton(
              onPressed: proses ? null : onAktif,
              child: Text(proses ? 'Menyimpan…' : 'Aktifkan lagi'),
            ),
        ],
      ),
    );
  }
}
