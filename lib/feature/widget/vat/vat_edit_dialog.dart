import 'package:fis_app_flutter/app/services/receipt_api_service.dart';
import 'package:fis_app_flutter/feature/widget/vat/vat_editor.dart';
import 'package:fis_app_flutter/model/vat_detail.dart';
import 'package:flutter/material.dart';

class VatEditDialog extends StatefulWidget {
  const VatEditDialog({
    required this.id,
    required this.rows,
    required this.total,
    super.key,
  });
  final String id;
  final List<Map<String, dynamic>> rows;
  final double total;

  @override
  State<VatEditDialog> createState() => _VatEditDialogState();
}

class _VatEditDialogState extends State<VatEditDialog> {
  late final TextEditingController _total;
  bool _saving = false;
  late List<Map<String, dynamic>> _rows;
  String? _error;

  @override
  void initState() {
    super.initState();
    _rows = widget.rows.map(Map<String, dynamic>.from).toList();
    _total = TextEditingController(text: widget.total.toString());
  }

  @override
  void dispose() {
    _total.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final errors = VatDetail.errors(_rows);
    final total = VatDetail.number(_total.text);
    if (total == null || !total.isFinite || total < 0) {
      errors.add('Geçerli bir toplam KDV girin.');
    }
    if (errors.isNotEmpty) {
      setState(() {
        _error = errors.join('\n');
      });
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await ReceiptApiService().updateVat(widget.id, _rows, total!);
      if (mounted) Navigator.pop(context, true);
    } on Exception catch (_) {
      if (mounted) {
        setState(() {
          _saving = false;
          _error = 'Değişiklikler kaydedilemedi. Tekrar deneyin.';
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: const Text('KDV bilgilerini düzenle'),
        content: SizedBox(
          width: 480,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: _total,
                  keyboardType:
                      const TextInputType.numberWithOptions(decimal: true),
                  decoration:
                      const InputDecoration(labelText: 'Toplam KDV (TL)'),
                  onChanged: (_) => setState(() {}),
                ),
                VatEditor(
                  rows: _rows,
                  total: VatDetail.number(_total.text) ?? 0,
                  onChanged: (rows) => setState(() {
                    _rows = rows;
                  }),
                ),
                if (_error != null)
                  Text(
                    _error!,
                    style:
                        TextStyle(color: Theme.of(context).colorScheme.error),
                  ),
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: _saving ? null : () => Navigator.pop(context),
            child: const Text('Vazgeç'),
          ),
          FilledButton(
            onPressed: _saving ? null : _save,
            child: Text(_saving ? 'Kaydediliyor…' : 'Kaydet'),
          ),
        ],
      );
}
