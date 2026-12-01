import 'package:fis_app_flutter/app/services/receipt_api_service.dart';
import 'package:fis_app_flutter/feature/model/receipt_detail_model.dart';
import 'package:fis_app_flutter/feature/widget/vat/vat_editor.dart';
import 'package:fis_app_flutter/model/receipt_status.dart';
import 'package:fis_app_flutter/model/vat_detail.dart';
import 'package:flutter/material.dart';

class ReceiptEditDialog extends StatefulWidget {
  const ReceiptEditDialog({required this.id, required this.detail, super.key});
  final String id;
  final ModelReceiptDetail detail;
  @override
  State<ReceiptEditDialog> createState() => _ReceiptEditDialogState();
}

class _ReceiptEditDialogState extends State<ReceiptEditDialog> {
  final _form = GlobalKey<FormState>();
  late final Map<String, TextEditingController> _fields;
  late List<Map<String, dynamic>> _rows;
  bool _acknowledge = false;
  bool _saving = false;
  String? _error;
  bool get _review =>
      widget.detail.extractionWarnings.isNotEmpty ||
      widget.detail.receiptStatus.processingStatus == 'REVIEW_REQUIRED' ||
      widget.detail.receiptStatus.processingError?.errorCode ==
          'EXTRACTION_WARNING';
  @override
  void initState() {
    super.initState();
    final d = widget.detail;
    _fields = {
      'businessName': TextEditingController(text: d.businessName),
      'businessTaxNo': TextEditingController(text: d.businessTaxNo),
      'receiptNumber': TextEditingController(text: d.receiptNumber),
      'transactionDate': TextEditingController(
        text: d.transactionDate?.toIso8601String().split('T').first,
      ),
      'totalAmount': TextEditingController(text: d.totalAmount.toString()),
      'vatAmount': TextEditingController(text: d.vatAmount.toString()),
      'vatRate': TextEditingController(text: d.vatRate.toString()),
      'transactionType': TextEditingController(text: d.transactionType),
      'paymentType': TextEditingController(text: d.paymentType),
    };
    _rows = d.vatBreakdown.map((r) => r.toJson()).toList();
  }

  @override
  void dispose() {
    for (final field in _fields.values) {
      field.dispose();
    }
    super.dispose();
  }

  Future<void> _save() async {
    if (_saving || !_form.currentState!.validate()) return;
    setState(() {
      _saving = true;
      _error = null;
    });
    final payload = <String, dynamic>{};
    for (final field in _fields.entries) {
      final value = field.value.text.trim();
      payload[field.key] =
          const ['totalAmount', 'vatAmount', 'vatRate'].contains(field.key)
              ? double.parse(value.replaceAll(',', '.'))
              : value;
    }
    payload['transactionDate'] =
        DateTime.parse(_fields['transactionDate']!.text.trim())
            .toIso8601String();
    payload['vatBreakdown'] = _rows;
    if (_acknowledge) payload['acknowledgeReview'] = true;
    try {
      final updated =
          await ReceiptApiService().updateReceipt(widget.id, payload);
      if (mounted) Navigator.pop(context, updated);
    } on Exception {
      if (mounted) {
        setState(() {
          _error =
              'Fiş kaydedilemedi. Bilgileri ve güncel fiş durumunu kontrol edin.';
          _saving = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) => PopScope(
        canPop: !_saving,
        child: AlertDialog(
          title: const Text('Fiş bilgilerini düzenle'),
          content: SizedBox(
            width: 520,
            child: SingleChildScrollView(
              child: Form(
                key: _form,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (widget.detail.receiptStatus.exportStatus == 'EXPORTED')
                      const Text(
                        'Bu fiş daha önce aktarıldı. Düzenleme mevcut Excel kaydını güncellemez ve yeniden aktarım sağlamaz.',
                      ),
                    if (_review)
                      Text(receiptErrorMessage('EXTRACTION_WARNING')),
                    if (widget.detail.extractionWarnings
                        .contains('INVALID_SOURCE_DATE'))
                      Text(receiptErrorMessage('INVALID_SOURCE_DATE')),
                    for (final field in _fields.entries)
                      TextFormField(
                        controller: field.value,
                        enabled: !_saving,
                        decoration: InputDecoration(
                          labelText: const {
                            'businessName': 'Şirket adı',
                            'businessTaxNo': 'Vergi no',
                            'receiptNumber': 'Fiş no',
                            'transactionDate': 'Gerçek fiş tarihi (YYYY-AA-GG)',
                            'totalAmount': 'Toplam tutar',
                            'vatAmount': 'Toplam KDV',
                            'vatRate': 'KDV oranı',
                            'transactionType': 'İşlem türü',
                            'paymentType': 'Ödeme türü',
                          }[field.key],
                        ),
                        validator: (value) {
                          final text = value?.trim() ?? '';
                          if (field.key == 'businessTaxNo') return null;
                          if (text.isEmpty) {
                            return 'Bu alan zorunludur.';
                          }
                          if (field.key == 'transactionDate') {
                            final date = DateTime.tryParse(text);
                            if (!RegExp(r'^\d{4}-\d{2}-\d{2}$')
                                    .hasMatch(text) ||
                                date == null ||
                                date.toIso8601String().split('T').first !=
                                    text) {
                              return 'Geçerli ISO fiş tarihi girin.';
                            }
                          }
                          if (const [
                            'totalAmount',
                            'vatAmount',
                            'vatRate',
                          ].contains(field.key)) {
                            final number = double.tryParse(
                              text.replaceAll(',', '.'),
                            );
                            if (number == null || !number.isFinite) {
                              return 'Geçerli bir sayı girin.';
                            }
                          }
                          return null;
                        },
                      ),
                    AbsorbPointer(
                      absorbing: _saving,
                      child: VatEditor(
                        rows: _rows,
                        total: double.tryParse(
                              _fields['vatAmount']!.text.replaceAll(',', '.'),
                            ) ??
                            0,
                        onChanged: (rows) => setState(() {
                          _rows = rows;
                          if (rows.isNotEmpty) {
                            _fields['vatAmount']!.text = rows
                                .fold<double>(
                                  0,
                                  (sum, row) =>
                                      sum +
                                      (VatDetail.number(row['vatAmount']) ?? 0),
                                )
                                .toString();
                            if (rows.length == 1) {
                              _fields['vatRate']!.text =
                                  rows.first['vatRate'].toString();
                            }
                          }
                        }),
                      ),
                    ),
                    if (_review)
                      CheckboxListTile(
                        value: _acknowledge,
                        onChanged: _saving
                            ? null
                            : (value) => setState(
                                  () => _acknowledge = value ?? false,
                                ),
                        title: const Text(
                          'Fiş görselini ve OCR uyarılarını inceledim; bilgileri onaylıyorum.',
                        ),
                      ),
                    if (_error != null)
                      Text(
                        _error!,
                        style: TextStyle(
                          color: Theme.of(context).colorScheme.error,
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: _saving ? null : () => Navigator.pop(context),
              child: const Text('İptal'),
            ),
            FilledButton(
              onPressed: _saving ? null : _save,
              child: Text(_saving ? 'Kaydediliyor…' : 'Kaydet'),
            ),
          ],
        ),
      );
}
