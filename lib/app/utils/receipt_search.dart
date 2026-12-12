import 'package:fis_app_flutter/feature/model/receipt_model.dart';
import 'package:intl/intl.dart';

/// Local receipt search; status/ownership filtering remains with the gallery.
abstract final class ReceiptSearch {
  static String normalize(String value) => value
      .replaceAll('İ', 'i')
      .replaceAll('I', 'i')
      .replaceAll('ı', 'i')
      .toLowerCase()
      .replaceAll('\u0307', '')
      .replaceAll('ç', 'c')
      .replaceAll('ğ', 'g')
      .replaceAll('ö', 'o')
      .replaceAll('ş', 's')
      .replaceAll('ü', 'u')
      .replaceAll('â', 'a')
      .replaceAll('î', 'i')
      .replaceAll('û', 'u')
      .replaceAll('\u00a0', ' ')
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();

  static bool matches(
    ModelReceipt receipt,
    String query, {
    DateTime? from,
    DateTime? through,
  }) {
    final date = receipt.transactionDate;
    if (from != null || through != null) {
      if (date == null) return false;
      final day = DateTime(date.year, date.month, date.day);
      if (from != null &&
          day.isBefore(DateTime(from.year, from.month, from.day))) {
        return false;
      }
      if (through != null &&
          day.isAfter(DateTime(through.year, through.month, through.day))) {
        return false;
      }
    }
    final normalized = normalize(query.replaceAll('₺', ''));
    if (normalized.isEmpty) return true;
    final amount = receipt.totalAmount;
    final fields = <String>[
      receipt.businessName,
      receipt.receiptNumber,
      if (amount.isFinite) ...[
        amount.toString(),
        amount.toStringAsFixed(2),
        amount.toStringAsFixed(2).replaceAll('.', ','),
        NumberFormat.decimalPattern('tr_TR').format(amount),
        NumberFormat.currency(locale: 'tr_TR', symbol: '').format(amount),
      ],
      if (date != null)
        for (final pattern in [
          'd MMMM yyyy',
          'dd.MM.yyyy',
          'd.M.yyyy',
          'dd/MM/yyyy',
          'yyyy-MM-dd',
          'dd-MM-yyyy',
        ])
          DateFormat(pattern, 'tr_TR').format(date),
    ].map(normalize).toList();
    return normalized
        .split(' ')
        .every((token) => fields.any((field) => field.contains(token)));
  }
}
