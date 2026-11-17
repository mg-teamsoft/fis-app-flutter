import 'package:fis_app_flutter/feature/model/receipt_model.dart';

/// Calendar dates follow transactionDate, as on the receipt gallery screen.
final class MonthlyExpenses {
  MonthlyExpenses(DateTime date, List<ModelReceipt> receipts)
      : month = DateTime(date.year, date.month),
        days = List.generate(
          DateTime(date.year, date.month + 1, 0).day,
          (_) => <ModelReceipt>[],
        ) {
    for (final receipt in receipts) {
      final date = receipt.transactionDate;
      if (date != null &&
          date.year == month.year &&
          date.month == month.month) {
        days[date.day - 1].add(receipt);
      }
    }
    for (final day in days) {
      day.sort((a, b) => b.transactionDate!.compareTo(a.transactionDate!));
    }
  }

  final DateTime month;
  final List<List<ModelReceipt>> days;

  double totalForDay(int day) =>
      days[day - 1].fold(0, (total, receipt) => total + receipt.totalAmount);

  double get total =>
      days.expand((day) => day).fold(0, (sum, r) => sum + r.totalAmount);

  /// Never present an incomplete VAT sum as the month's total VAT.
  double? get totalVat {
    final receipts = days.expand((day) => day).toList();
    if (receipts.isEmpty || receipts.any((r) => r.vatAmount == null)) {
      return null;
    }
    return receipts.fold<double>(0, (sum, r) => sum + r.vatAmount!);
  }
}
