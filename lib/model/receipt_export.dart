import 'package:fis_app_flutter/model/receipt_status.dart';

class ReceiptExportResult {
  ReceiptExportResult(Map<dynamic, dynamic> data)
      : id = data['id']?.toString() ?? '',
        status = data['status']?.toString() ?? 'failed',
        code = data['code']?.toString(),
        filePath = data['filePath']?.toString();
  final String id;
  final String status;
  final String? code;
  final String? filePath;
  String get userMessage => receiptErrorMessage(code);
}

class ReceiptExportReport {
  ReceiptExportReport(Map<dynamic, dynamic> data)
      : results = (data['results'] is List)
            ? (data['results'] as List)
                .whereType<Map<dynamic, dynamic>>()
                .map(ReceiptExportResult.new)
                .toList()
            : [],
        busy = data['status'] == 'busy';
  final List<ReceiptExportResult> results;
  final bool busy;
  int count(String status) => results.where((r) => r.status == status).length;
  String? get filePath {
    for (final result in results) {
      if (result.status == 'success' && result.filePath != null) {
        return result.filePath;
      }
    }
    return null;
  }
}
