import 'package:flutter/material.dart';
import 'package:obos_core/obos_core.dart';

import 'barang.dart';
import 'harga.dart';

class DialogQtyToko extends StatefulWidget {
  const DialogQtyToko({
    super.key,
    required this.barang,
    required this.qtyAwal,
    required this.qtyGrupTanpaIni,
  });

  final Barang barang;
  final int qtyAwal;
  final int qtyGrupTanpaIni;

  static Future<int?> show(
    BuildContext context, {
    required Barang barang,
    required int qtyAwal,
    required int qtyGrupTanpaIni,
  }) {
    return showDialog<int>(
      context: context,
      builder: (_) => DialogQtyToko(
        barang: barang,
        qtyAwal: qtyAwal,
        qtyGrupTanpaIni: qtyGrupTanpaIni,
      ),
    );
  }

  @override
  State<DialogQtyToko> createState() => _DialogQtyTokoState();
}

class _DialogQtyTokoState extends State<DialogQtyToko> {
  late int _qty;
  late final TextEditingController _teks;

  @override
  void initState() {
    super.initState();
    _qty = widget.qtyAwal;
    _teks = TextEditingController(text: _qty > 0 ? '$_qty' : '');
  }

  @override
  void dispose() {
    _teks.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final harga = HargaToko.hargaDariQtyGrup(
      barang: widget.barang,
      totalQtyGrup: widget.qtyGrupTanpaIni + _qty,
    );
    return AlertDialog(
      title: Text(widget.barang.nama),
      content: IsiDialog(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Harga ${HargaToko.rp(harga)}'),
            const SizedBox(height: 8),
            TextField(
              controller: _teks,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(labelText: 'Jumlah'),
              onChanged: (v) => setState(() => _qty = int.tryParse(v) ?? 0),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Batal'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(context, _qty),
          child: const Text('Simpan'),
        ),
      ],
    );
  }
}
