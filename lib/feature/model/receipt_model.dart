import 'package:fis_app_flutter/model/receipt_status.dart';

final class ModelReceipt {
  ModelReceipt({
    required this.id,
    required this.businessName,
    required this.receiptNumber,
    required this.totalAmount,
    required this.transactionDate,
    this.receiptStatus = const ReceiptStatus(),
    this.customerUserId,
    this.status,
    this.vatAmount,
    this.vatRate,
    this.vatBreakdown = const [],
  });

  factory ModelReceipt.fromJson(Map<String, dynamic> json) {
    final rawDate = json['transactionDate'];
    DateTime? parsedDate;
    if (rawDate is String && rawDate.isNotEmpty) {
      parsedDate = DateTime.tryParse(rawDate);
    } else if (rawDate is int) {
      parsedDate = DateTime.fromMillisecondsSinceEpoch(rawDate);
    }

    final dynamic totalAmountValue = json['totalAmount'];
    final amount = totalAmountValue is num
        ? totalAmountValue.toDouble()
        : double.tryParse(totalAmountValue?.toString() ?? '') ?? 0.0;

    final dynamic idValue = json['_id'] ?? json['id'];
    return ModelReceipt(
      receiptStatus: ReceiptStatus.fromJson(json),
      id: idValue?.toString() ?? '',
      businessName: json['businessName']?.toString() ?? '',
      receiptNumber: json['receiptNumber']?.toString() ?? '',
      totalAmount: amount,
      transactionDate: parsedDate,
      customerUserId: _pickFirstNonEmpty([
        json['customerUserId']?.toString(),
        json['userId']?.toString(),
      ]),
      status: json['status']?.toString(),
      vatRate: double.tryParse(json['vatRate']?.toString() ?? ''),
      vatAmount: json['vatAmount'] == null
          ? null
          : double.tryParse(json['vatAmount'].toString()),
      vatBreakdown: (json['vatBreakdown'] is List)
          ? (json['vatBreakdown'] as List)
              .whereType<Map<String, dynamic>>()
              .map(ReceiptVatBreakdown.fromJson)
              .toList()
          : const [],
    );
  }

  ModelReceipt withReceiptStatus(ReceiptStatus value) => ModelReceipt(
        id: id,
        businessName: businessName,
        receiptNumber: receiptNumber,
        totalAmount: totalAmount,
        transactionDate: transactionDate,
        customerUserId: customerUserId,
        status: status,
        vatAmount: vatAmount,
        vatRate: vatRate,
        vatBreakdown: vatBreakdown,
        receiptStatus: value,
      );

  static String? _pickFirstNonEmpty(List<String?> values) {
    for (final value in values) {
      final normalized = value?.trim();
      if (normalized != null && normalized.isNotEmpty) {
        return normalized;
      }
    }
    return null;
  }

  final String id;
  final ReceiptStatus receiptStatus;
  final String businessName;
  final String receiptNumber;
  final double totalAmount;
  final DateTime? transactionDate;
  final String? customerUserId;
  final String? status;

  /// Null means VAT was not provided; zero is a known zero VAT amount.
  final double? vatAmount;
  final double? vatRate;
  final List<ReceiptVatBreakdown> vatBreakdown;
}

final class ReceiptVatBreakdown {
  const ReceiptVatBreakdown({required this.vatRate, required this.vatAmount});

  factory ReceiptVatBreakdown.fromJson(Map<String, dynamic> json) =>
      ReceiptVatBreakdown(
        vatRate: double.tryParse(json['vatRate']?.toString() ?? ''),
        vatAmount: double.tryParse(json['vatAmount']?.toString() ?? ''),
      );

  final double? vatRate;
  final double? vatAmount;
}
