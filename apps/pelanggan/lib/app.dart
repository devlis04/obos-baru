import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:obos_auth/obos_auth.dart';
import 'package:obos_core/obos_core.dart';

import 'pesan_layar.dart';

class AppPelanggan extends StatelessWidget {
  const AppPelanggan({super.key});

  @override
  Widget build(BuildContext context) {
    return BlocProvider(
      create: (_) => AuthBloc(AuthKonfig.pelanggan)..add(CekSesi()),
      child: MaterialApp(
        title: 'Obos Toko',
        debugShowCheckedModeBanner: false,
        theme: Tema.terang(),
        home: const _Gerbang(),
      ),
    );
  }
}

class _Gerbang extends StatelessWidget {
  const _Gerbang();

  @override
  Widget build(BuildContext context) {
    return BlocBuilder<AuthBloc, AuthState>(
      builder: (context, state) {
        if (state is AuthMasuk) {
          return PesanLayar(
            nama: state.nama,
            kodeToko: state.rute,
            info: state.info,
          );
        }
        if (state is AuthKeluar) {
          return LoginLayar(konfig: AuthKonfig.pelanggan, pesan: state.pesan);
        }
        return const Scaffold(
          body: Center(child: CircularProgressIndicator()),
        );
      },
    );
  }
}
