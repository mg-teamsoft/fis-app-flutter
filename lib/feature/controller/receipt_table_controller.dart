part of '../page/receipt_table_page.dart';

mixin _ConnectionReceiptTable on State<PageReceiptTable> {
  late Map<String, dynamic> _current;
  late List<Map<String, dynamic>> _vatRows;

  late final TextEditingController _businessName;
  late final TextEditingController _date;
  late final TextEditingController _receiptNo;
  late final TextEditingController _transType;
  late final TextEditingController _paymentType;
  late final TextEditingController _vatRate;
  late final TextEditingController _businessTaxNo;
  late final TextEditingController _vat;
  late final TextEditingController _total;

  final Set<String> _editedFields = {};

  String? _warningOf(String key) {
    if (key == 'vatBreakdown') {
      final errors = VatDetail.errors(_vatRows);
      if (errors.isNotEmpty) return errors.first;
    }
    final extras = _current['Diğer Alanlar'];
    final raw =
        _current['extractionWarnings'] ??
        (extras is Map ? extras['extractionWarnings'] : null);
    final warnings = raw is List ? raw.whereType<String>().toSet() : <String>{};
    if (_editedFields.contains(key)) {
      if (key == 'businessTaxNo') {
        if (RegExp(r'^\d{10,11}$').hasMatch(_businessTaxNo.text.trim())) {
          return null;
        }
      } else if (key == 'businessName') {
        if (_businessName.text.trim().isNotEmpty) return null;
      } else if (key == 'vatAmount') {
        final value = VatDetail.number(_vat.text);
        if (value != null && value.isFinite && value >= 0) return null;
      } else if (key == 'vatBreakdown') {
        if (_vatRows.isNotEmpty && VatDetail.errors(_vatRows).isEmpty) {
          return null;
        }
      }
    }
    switch (key) {
      case 'businessName':
        if (warnings.contains('incomplete_business_name')) {
          return 'İşletme adını kontrol edin.';
        }
      case 'businessTaxNo':
        if (warnings.contains('invalid_business_tax_number')) {
          return 'Vergi numarası eksik veya hatalı; kontrol edin.';
        }
      case 'vatAmount':
        if (warnings.contains('model_vat_disagrees_with_ocr') ||
            warnings.contains('vat_total_label_unreadable')) {
          return 'Toplam KDV tutarını fişten kontrol edin.';
        }
      case 'vatBreakdown':
        if (warnings.any(
          const {
            'vat_table_not_verified',
            'vat_evidence_incomplete',
            'vat_evidence_inconsistent',
            'vat_total_inconsistent',
            'vat_gross_inconsistent',
            'duplicate_vat_rate',
          }.contains,
        )) {
          return 'KDV oran ve tutarlarını fişten kontrol edin.';
        }
    }
    return null;
  }

  List<
    ({
      TextEditingController ctrl,
      String key,
      String? err,
      bool highlight,
      String label,
      bool readOnly,
    })
  >
  get _scalarRows =>
      <
        ({
          String label,
          String key,
          TextEditingController ctrl,
          bool highlight,
          bool readOnly,
          String? err,
        })
      >[
        (
          label: 'Şirket Adı',
          key: 'businessName',
          ctrl: _businessName,
          highlight: false,
          readOnly: false,
          err: _errorOf('businessName', _businessName, required: true),
        ),
        (
          label: 'Tarih',
          key: 'transactionDate',
          ctrl: _date,
          highlight: false,
          readOnly: false,
          err: _errorOf('transactionDate', _date, required: true),
        ),
        (
          label: 'Fiş No',
          key: 'receiptNumber',
          ctrl: _receiptNo,
          highlight: false,
          readOnly: false,
          err: _errorOf('receiptNumber', _receiptNo),
        ),
        // KDV Tutarı — editable, value comes from backend
        (
          label: 'KDV Tutarı',
          key: 'vatAmount',
          ctrl: _vat,
          highlight: false,
          readOnly: false,
          err: _errorOf('vatAmount', _vat, numeric: true),
        ),
        (
          label: 'Toplam Tutar',
          key: 'totalAmount',
          ctrl: _total,
          highlight: true,
          readOnly: false,
          err: _errorOf('totalAmount', _total, required: true, numeric: true),
        ),
        (
          label: 'İşlem Türü',
          key: 'transactionType',
          ctrl: _transType,
          highlight: false,
          readOnly: false,
          err: _errorOf('transactionType', _transType),
        ),
        (
          label: 'Ödeme Türü',
          key: 'paymentType',
          ctrl: _paymentType,
          highlight: false,
          readOnly: false,
          err: _errorOf('paymentType', _paymentType),
        ),
        (
          label: 'Firma VKN',
          key: 'businessTaxNo',
          ctrl: _businessTaxNo,
          highlight: false,
          readOnly: false,
          err: _errorOf('businessTaxNo', _businessTaxNo),
        ),
      ];

  @override
  void initState() {
    super.initState();
    _current = Map<String, dynamic>.from(widget.data);
    _initControllers();
    final rawRows = _current['vatBreakdown'];
    _vatRows = rawRows is List
        ? rawRows
              .whereType<Map<dynamic, dynamic>>()
              .map(Map<String, dynamic>.from)
              .toList()
        : [];

    final oldRate = VatDetail.number(_vatRate.text);
    if (_vatRows.isEmpty && oldRate != null && oldRate >= 0 && oldRate <= 100) {
      _vatRows.add(
        {'vatRate': oldRate, 'vatAmount': VatDetail.number(_vat.text) ?? 0},
      );
    }
  }

  void _initControllers() {
    _businessName = TextEditingController(
      text: _pick<String>(['Şirket Adı', 'businessName', 'companyName']) ?? '',
    );
    _date = TextEditingController(
      text: _pick<String>(['İşlem Tarihi', 'transactionDate']) ?? '',
    );
    _receiptNo = TextEditingController(
      text: _pick<String>(['Fiş No', 'receiptNumber']) ?? '',
    );

    _transType = TextEditingController(
      text: _fmt(
        _pick<dynamic>(['İşlem Türü', 'İşlem Tipi', 'transactionType']),
      ),
    );
    _paymentType = TextEditingController(
      text: _pick<String>(['Ödeme Türü', 'Ödeme Tipi', 'paymentType']) ?? '',
    );
    final transactionType = _current['transactionType'];
    _vatRate = TextEditingController(
      text: _fmtVatRate(
        _pick<dynamic>(['KDV (%)', 'KDV Oranı (%)', 'vatRate']) ??
            (transactionType is Map ? transactionType['kdvRate'] : null),
      ),
    );
    _businessTaxNo = TextEditingController(
      text: _fmt(
        _pick<dynamic>(['Vergi No', 'Vergi Numarası', 'businessTaxNo']),
      ),
    );

    _vat = TextEditingController(
      text: _fmt(_pick<dynamic>(['KDV Tutarı', 'kdvAmount', 'vatAmount'])),
    );
    _total = TextEditingController(
      text: _fmt(_pick<dynamic>(['Toplam Tutar', 'totalAmount'])),
    );

    // Attach listeners for all editable scalar controllers
    for (final ctrl in [
      _businessName,
      _date,
      _receiptNo,
      _transType,
      _paymentType,
      _vatRate,
      _businessTaxNo,
      _vat,
      _total,
    ]) {
      ctrl.addListener(() {
        final keys = {
          _businessName: 'businessName',
          _date: 'transactionDate',
          _receiptNo: 'receiptNumber',
          _transType: 'transactionType',
          _paymentType: 'paymentType',
          _vatRate: 'vatRate',
          _businessTaxNo: 'businessTaxNo',
          _vat: 'vatAmount',
          _total: 'totalAmount',
        };
        _editedFields.add(keys[ctrl]!);
        _onScalarChanged();
      });
    }
  }

  @override
  void dispose() {
    for (final ctrl in [
      _businessName,
      _date,
      _receiptNo,
      _transType,
      _paymentType,
      _vatRate,
      _businessTaxNo,
      _vat,
      _total,
    ]) {
      ctrl.dispose();
    }
    super.dispose();
  }

  T? _pick<T>(List<String> keys) {
    for (final k in keys) {
      final v = _current[k];
      if (v != null) return v as T?;
    }
    return null;
  }

  String _fmt(dynamic v) {
    if (v == null) return '';
    if (v is Map) return v.values.join(' / ');
    return v.toString();
  }

  String _fmtVatRate(dynamic v) {
    if (v == null) return '';
    if (v is num) return v.toString().replaceFirst(RegExp(r'\.0$'), '');
    final text = v.toString().trim();
    final parsed = double.tryParse(text.replaceAll(',', '.'));
    return parsed == null
        ? text
        : parsed.toString().replaceFirst(RegExp(r'\.0$'), '');
  }

  void _onScalarChanged() {
    _current['Şirket Adı'] = _businessName.text;
    _current['İşlem Tarihi'] = _date.text;
    _current['Fiş No'] = _receiptNo.text;
    _current['İşlem Tipi'] = _transType.text;
    _current['Ödeme Tipi'] = _paymentType.text;
    _current['KDV (%)'] = _vatRate.text;
    _current['Vergi No'] = _businessTaxNo.text;
    _current['KDV Tutarı'] = _vat.text;
    _current['Toplam Tutar'] = _total.text;
    // Remove old English keys that may have come from the backend
    [
      'businessName',
      'companyName',
      'transactionDate',
      'receiptNumber',
      'transactionType',
      'paymentType',
      'kdvAmount',
      'vatAmount',
      'vatRate',
      'KDV Oranı (%)',
      'Vergi Numarası',
      'businessTaxNo',
      'totalAmount',
    ].forEach(_current.remove);
    widget.onChanged?.call(Map<String, dynamic>.from(_current));
    setState(() {});
  }

  String? _errorOf(
    String key,
    TextEditingController ctrl, {
    bool required = false,
    bool numeric = false,
  }) {
    final val = ctrl.text.trim();
    final numValue = double.tryParse(val.replaceAll(',', '.'));

    final warning = _warningOf(key);
    if (warning != null) return warning;
    if (!widget.showErrors) return null;

    if (required && val.isEmpty) {
      return 'Bu alan zorunludur';
    }

    if (numeric && val.isNotEmpty && numValue == null) {
      return 'Geçerli bir sayı girin';
    }

    return null;
  }
}
