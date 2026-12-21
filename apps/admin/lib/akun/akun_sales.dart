class AkunSales {
  const AkunSales({
    required this.email,
    required this.salesman,
    required this.rute,
    required this.aktif,
  });

  final String email;
  final String salesman;
  final String rute;
  final bool aktif;

  String get namaTampil {
    final nama = salesman.trim();
    if (nama.isNotEmpty) return nama;
    return email;
  }

  factory AkunSales.fromJson(Map<String, dynamic> json) {
    return AkunSales(
      email: (json['email']?.toString() ?? '').trim(),
      salesman: (json['salesman']?.toString() ?? '').trim(),
      rute: (json['rute']?.toString() ?? '').trim(),
      aktif: json['aktif'] != false,
    );
  }
}
