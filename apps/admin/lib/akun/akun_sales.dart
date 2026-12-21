class AkunSales {
  const AkunSales({
    required this.email,
    required this.nama,
    required this.rute,
    required this.aktif,
  });

  final String email;
  final String nama;
  final String rute;
  final bool aktif;

  String get namaTampil {
    final n = nama.trim();
    if (n.isNotEmpty) return n;
    return email;
  }

  factory AkunSales.fromJson(Map<String, dynamic> json) {
    return AkunSales(
      email: (json['email']?.toString() ?? '').trim(),
      nama: (json['nama']?.toString() ?? json['salesman']?.toString() ?? '')
          .trim(),
      rute: (json['rute']?.toString() ?? '').trim(),
      aktif: json['aktif'] != false,
    );
  }
}
