import 'dart:async';

import 'package:fis_app_flutter/app/services/receipt_api_service.dart';
import 'package:fis_app_flutter/model/vat_detail.dart';
import 'package:material_ui/material_ui.dart';

class VatEditor extends StatefulWidget {
  const VatEditor({
    required this.rows,
    required this.total,
    required this.onChanged,
    super.key,
    this.reviewMessage,
  });
  final List<Map<String, dynamic>> rows;
  final double total;
  final String? reviewMessage;
  final ValueChanged<List<Map<String, dynamic>>> onChanged;

  @override
  State<VatEditor> createState() => _VatEditorState();
}

class _VatEditorState extends State<VatEditor> {
  List<double> _rates = [];
  late final List<Map<String, dynamic>> _rows;
  late final Set<double> _originalRates;
  String? _error;
  bool _loading = true;
  final List<Object> _keys = [];

  @override
  void initState() {
    super.initState();
    _rows = widget.rows.map(Map<String, dynamic>.from).toList();
    _originalRates = _rows
        .map((row) => VatDetail.number(row['vatRate']))
        .whereType<double>()
        .toSet();
    if (_rows.isEmpty) _rows.add(_emptyRow());
    _keys.addAll(_rows.map((_) => Object()));
    unawaited(_load());
  }

  Map<String, dynamic> _emptyRow() => {
    'vatRate': null,
    'vatAmount': widget.total,
  };

  Future<void> _load() async {
    try {
      final rates = await ReceiptApiService().getVatRates();
      if (mounted) {
        setState(() {
          _rates = rates;
          _error = null;
          _loading = false;
        });
      }
    } on Exception catch (_) {
      if (mounted) {
        setState(() {
          _error = 'KDV oranları yüklenemedi.';
          _loading = false;
        });
      }
    }
  }

  String? _rateError(dynamic value) {
    final rate = VatDetail.number(value);
    if (rate == null || !rate.isFinite || rate < 0 || rate > 100) {
      return 'KDV oranı seçin.';
    }
    return null;
  }

  void _emit() => widget.onChanged(
    _rows.map(Map<String, dynamic>.from).toList(),
  );

  @override
  Widget build(BuildContext context) {
    final selected = _rows.map((r) => VatDetail.number(r['vatRate'])).toSet();
    final sum = _rows.fold<double>(
      0,
      (sum, row) => sum + (VatDetail.number(row['vatAmount']) ?? 0),
    );
    final rowErrors = VatDetail.errors(_rows);
    final reviewMessage = rowErrors.isNotEmpty
        ? rowErrors.first
        : widget.reviewMessage;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          reviewMessage == null ? 'KDV detayları' : '⚠️ KDV detayları',
          style: TextStyle(
            fontWeight: FontWeight.bold,
            color: reviewMessage == null
                ? null
                : Theme.of(context).colorScheme.error,
          ),
        ),
        if (reviewMessage != null)
          Text(
            reviewMessage,
            style: TextStyle(color: Theme.of(context).colorScheme.error),
          ),
        if (_loading) const LinearProgressIndicator(),
        if (_error != null)
          TextButton(onPressed: _load, child: Text('$_error Tekrar dene')),
        for (var i = 0; i < _rows.length; i++)
          Row(
            key: ObjectKey(_keys[i]),
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: DropdownButtonFormField<double>(
                  isExpanded: true,
                  initialValue: VatDetail.number(_rows[i]['vatRate']),
                  decoration: InputDecoration(
                    labelText: 'KDV oranı',
                    hintText: 'Oran seçin',
                    errorText: _rateError(_rows[i]['vatRate']),
                    errorMaxLines: 3,
                  ),
                  items:
                      ({
                            ..._rates,
                            ..._originalRates,
                            ...selected.whereType<double>(),
                          }.toList()..sort())
                          .where(
                            (rate) =>
                                !selected.contains(rate) ||
                                rate == VatDetail.number(_rows[i]['vatRate']),
                          )
                          .map(
                            (rate) => DropdownMenuItem(
                              value: rate,
                              child: Text(
                                '%${rate.toString().replaceFirst(RegExp(r"\.0$"), "")}',
                              ),
                            ),
                          )
                          .toList(),
                  onChanged: (rate) {
                    setState(() {
                      _rows[i]['vatRate'] = rate;
                    });
                    _emit();
                  },
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: TextFormField(
                  initialValue: _rows[i]['vatAmount']?.toString(),
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                    signed: true,
                  ),
                  decoration: const InputDecoration(
                    labelText: 'KDV tutarı (TL)',
                  ),
                  autovalidateMode: AutovalidateMode.always,
                  validator: (value) {
                    final amount = VatDetail.number(value);
                    return amount == null || !amount.isFinite || amount < 0
                        ? 'Geçerli, negatif olmayan tutar girin'
                        : null;
                  },
                  onChanged: (value) {
                    setState(() {
                      _rows[i]['vatAmount'] = VatDetail.number(value) ?? value;
                    });
                    _emit();
                  },
                ),
              ),
              IconButton(
                tooltip: 'Satırı sil',
                icon: const Icon(Icons.delete_outline),
                onPressed: () {
                  setState(() {
                    _rows.removeAt(i);
                    _keys.removeAt(i);
                    if (_rows.isEmpty) {
                      _rows.add(_emptyRow());
                      _keys.add(Object());
                    }
                  });
                  _emit();
                },
              ),
            ],
          ),
        if (_rows.isNotEmpty)
          Text('Detay toplamı: ${sum.toStringAsFixed(2)} TL'),
        if (_rows.isNotEmpty && (widget.total - sum).abs() >= 0.005)
          Text(
            'Toplam KDV ile fark: ${(widget.total - sum).toStringAsFixed(2)} TL',
            style: TextStyle(color: Theme.of(context).colorScheme.error),
          ),
      ],
    );
  }
}
