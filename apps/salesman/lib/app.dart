import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:obos_auth/obos_auth.dart';
import 'package:obos_core/obos_core.dart';

import 'cangkang/cangkang_layar.dart';
import 'barang/barang_bloc.dart';
import 'barang/barang_event.dart';
import 'pelanggan/pelanggan_bloc.dart';

class AppSales extends StatelessWidget {
  const AppSales({super.key});

  @override
  Widget build(BuildContext context) {
    return BlocProvider(
      create: (_) => AuthBloc(AuthKonfig.salesman)..add(CekSesi()),
      child: BlocBuilder<AuthBloc, AuthState>(
        buildWhen: (p, c) =>
            p.runtimeType != c.runtimeType ||
            (p is AuthMasuk && c is AuthMasuk && p.rute != c.rute),
        builder: (context, state) {
          return MaterialApp(
            title: 'Obos Sales',
            debugShowCheckedModeBanner: false,
            theme: Tema.terang(),
            builder: (context, child) {
              final halaman = child ?? const SizedBox.shrink();
              if (state is AuthMasuk) {
                return MultiBlocProvider(
                  key: ValueKey(state.rute),
                  providers: [
                    BlocProvider(
                      create: (_) => PelangganBloc(rute: state.rute),
                    ),
                    BlocProvider(
                      create: (_) => BarangBloc()..add(MuatBarang()),
                    ),
                  ],
                  child: halaman,
                );
              }
              return halaman;
            },
            home: const _JagaAkunSales(child: _Gerbang()),
          );
        },
      ),
    );
  }
}

class _JagaAkunSales extends StatefulWidget {
  const _JagaAkunSales({required this.child});

  final Widget child;

  @override
  State<_JagaAkunSales> createState() => _JagaAkunSalesState();
}

class _JagaAkunSalesState extends State<_JagaAkunSales>
    with WidgetsBindingObserver {
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _timer = Timer.periodic(const Duration(seconds: 20), (_) => _cek());
  }

  @override
  void dispose() {
    _timer?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _cek();
  }

  void _cek() {
    if (!mounted) return;
    final auth = context.read<AuthBloc>().state;
    if (auth is AuthMasuk) {
      context.read<AuthBloc>().add(CekAkunAktif());
    }
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

class _Gerbang extends StatelessWidget {
  const _Gerbang();

  @override
  Widget build(BuildContext context) {
    return BlocBuilder<AuthBloc, AuthState>(
      builder: (context, state) {
        if (state is AuthMasuk) {
          return CangkangLayar(
            nama: state.nama,
            rute: state.rute,
            info: state.info,
          );
        }
        if (state is AuthKeluar) {
          return LoginLayar(konfig: AuthKonfig.salesman, pesan: state.pesan);
        }
        return const Scaffold(
          body: Center(child: CircularProgressIndicator()),
        );
      },
    );
  }
}
