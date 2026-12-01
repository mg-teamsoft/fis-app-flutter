import 'package:fis_app_flutter/model/receipt_status.dart';
import 'package:fis_app_flutter/model/vat_detail.dart';

enum ReceiptCategory {
  food('YİYECEK'),
  meal('YEMEK'),
  fuel('AKARYAKIT'),
  parking('OTOPARK'),
  electronic('ELEKTRONİK'),
  medication('İLAÇ'),
  stationery('KIRTASİYE'),
  personalCare('KİŞİSEL BAKIM');

  const ReceiptCategory(this.label);
  final String label;
}

class ReceiptDetail {
  ReceiptDetail({
    required this.businessName,
    required this.receiptNumber,
    required this.totalAmount,
    required this.vatAmount,
    required this.vatRate,
    required this.transactionDate,
    required this.transactionType,
    required this.paymentType,
    required this.imageUrl,
    this.receiptStatus = const ReceiptStatus(),
    this.id = '',
    this.businessTaxNo,
    this.extractionWarnings = const [],
    this.vatBreakdown = const [],
  });
  factory ReceiptDetail.fromJson(Map<String, dynamic> json) {
    DateTime? parseDate(dynamic value) {
      if (value == null) return null;
      if (value is DateTime) return value;
      if (value is int) {
        return DateTime.fromMillisecondsSinceEpoch(value);
      }
      if (value is String && value.isNotEmpty) {
        return DateTime.tryParse(value);
      }
      return null;
    }

    double parseDouble(dynamic value) {
      if (value is num) return value.toDouble();
      if (value is String) {
        return double.tryParse(value.replaceAll(',', '.')) ?? 0.0;
      }
      return 0;
    }

    return ReceiptDetail(
      receiptStatus: ReceiptStatus.fromJson(json),
      id: (json['_id'] ?? json['id'] ?? '').toString(),
      businessTaxNo: json['businessTaxNo']?.toString(),
      extractionWarnings: json['extractionWarnings'] is List
          ? (json['extractionWarnings'] as List).whereType<String>().toList()
          : const [],
      businessName:
          (json['businessName'] ?? json['companyName'] ?? '').toString(),
      receiptNumber: (json['receiptNumber'] ?? '').toString(),
      totalAmount: parseDouble(json['totalAmount']),
      vatAmount: parseDouble(json['vatAmount']),
      vatRate: parseDouble(json['vatRate']),
      vatBreakdown: VatDetail.parse(json['vatBreakdown']),
      transactionDate: parseDate(json['transactionDate']),
      transactionType: json['transactionType']?.toString(),
      paymentType: json['paymentType']?.toString(),
      imageUrl: (json['imageUrl'] ?? '').toString(),
    );
  }
  final String id;
  final String? businessTaxNo;
  final List<String> extractionWarnings;
  final ReceiptStatus receiptStatus;
  final String businessName;
  final String receiptNumber;
  final double totalAmount;
  final double vatAmount;
  final double vatRate;
  final List<VatDetail> vatBreakdown;
  final DateTime? transactionDate;
  final String? transactionType;
  final String? paymentType;
  final String imageUrl;
}
