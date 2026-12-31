class AuthKonfig {
  const AuthKonfig({
    required this.judul,
    required this.subjudul,
    required this.peranDiizinkan,
    required this.pakaiSlotHp,
    this.labelAkun = 'Email',
    this.pakaiKodeToko = false,
  });

  final String judul;
  final String subjudul;
  final Set<String> peranDiizinkan;
  final bool pakaiSlotHp;
  final String labelAkun;
  final bool pakaiKodeToko;

  static const salesman = AuthKonfig(
    judul: 'Obos Salesman',
    subjudul: 'Untuk salesman',
    peranDiizinkan: {'sales'},
    pakaiSlotHp: true,
  );

  static const gudang = AuthKonfig(
    judul: 'Obos Gudang',
    subjudul: 'Untuk gudang',
    peranDiizinkan: {'gudang', 'admin'},
    pakaiSlotHp: true,
  );

  static const pengirim = AuthKonfig(
    judul: 'Obos Pengirim',
    subjudul: 'Untuk pengirim',
    peranDiizinkan: {'pengirim'},
    pakaiSlotHp: true,
  );

  static const admin = AuthKonfig(
    judul: 'Obos Admin',
    subjudul: 'Hanya akun admin',
    peranDiizinkan: {'admin'},
    pakaiSlotHp: false,
  );

  static const pelanggan = AuthKonfig(
    judul: 'Obos Toko',
    subjudul: 'Untuk pelanggan',
    peranDiizinkan: {'pelanggan'},
    pakaiSlotHp: true,
    labelAkun: 'Kode toko',
    pakaiKodeToko: true,
  );

  /// Kode toko SBGO… menjadi email Auth `{kode}@toko.obos`.
  String emailDariIsian(String isian) {
    final teks = isian.trim().toLowerCase();
    if (!pakaiKodeToko) return teks;
    if (teks.contains('@')) return teks;
    return '$teks@toko.obos';
  }

  bool peranCocok(String? peran) =>
      peranDiizinkan.contains((peran ?? '').trim().toLowerCase());

  String pesanSalahPeran(String peran) {
    final p = peran.trim().toLowerCase();
    if (p == 'sales') {
      return 'Akun ini untuk salesman. Buka aplikasi salesman.';
    }
    if (p == 'pengirim') {
      return 'Akun ini untuk pengirim. Buka aplikasi pengirim.';
    }
    if (p == 'gudang') {
      return 'Akun ini untuk gudang. Buka aplikasi gudang.';
    }
    if (p == 'admin') {
      return 'Akun ini untuk admin. Buka web admin, atau aplikasi gudang.';
    }
    if (p == 'pelanggan') {
      return 'Akun ini untuk toko. Buka aplikasi Obos Toko.';
    }
    return 'Peran akun tidak sesuai aplikasi ini.';
  }
}
