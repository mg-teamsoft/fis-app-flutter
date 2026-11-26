import 'package:dio/dio.dart';
import 'package:fis_app_flutter/app/services/api_client.dart';
import 'package:fis_app_flutter/model/vat_detail.dart';

class ExcelService {
  final _api = ApiClient();
  String? _lastWriteMessage;

  String? get lastWriteMessage => _lastWriteMessage;

  Future<bool> pushReceipt(String key, Map<String, dynamic> receiptJson) async {
    try {
      _lastWriteMessage = null;
      final normalizedReceipt = _normalizeReceiptForWrite(receiptJson);
      final validationMessage = _validateReceiptForWrite(normalizedReceipt);
      if (validationMessage != null) {
        _lastWriteMessage = validationMessage;
        return false;
      }
      final payload = <String, dynamic>{
        'key': key,
        'receiptJson': normalizedReceipt,
      };
      final res = await _api.dio
          .post<Map<String, dynamic>>('/api/excel/write', data: payload);
      final data = res.data ?? const <String, dynamic>{};
      final message = data['message']?.toString().trim();
      _lastWriteMessage =
          message != null && message.isNotEmpty ? message : null;
      final ok = data['status'] == 'success';
      return ok;
    } on DioException catch (e) {
      final responseData = e.response?.data;
      if (responseData is Map<String, dynamic>) {
        final message = responseData['message']?.toString().trim();
        if (message != null && message.isNotEmpty) {
          _lastWriteMessage = message;
          return false;
        }
      }
      _lastWriteMessage = 'Failed to push receipt to Excel: ${e.message}';
      return false;
    } on Exception catch (e) {
      _lastWriteMessage = 'Unexpected error: $e';
      return false;
    }
  }

  Map<String, dynamic> _normalizeReceiptForWrite(
    Map<String, dynamic> receiptJson,
  ) {
    final normalized = Map<String, dynamic>.from(receiptJson);
    final vatAmount = _parseNumber(
      normalized['kdvAmount'] ?? normalized['vatAmount'],
    );
    if (vatAmount != null) normalized['kdvAmount'] = vatAmount;

    final vatRate =
        _parseNumber(normalized['vatRate'] ?? normalized['kdvRate']);
    final transactionType = normalized['transactionType'];
    if (transactionType is String) {
      normalized['transactionType'] = <String, dynamic>{
        'type': transactionType,
        if (vatRate != null) 'kdvRate': vatRate,
      };
    } else if (transactionType is Map) {
      final normalizedType = Map<String, dynamic>.from(transactionType);
      final nestedRate = _parseNumber(
        normalizedType['kdvRate'] ?? normalizedType['vatRate'] ?? vatRate,
      );
      if (nestedRate != null) normalizedType['kdvRate'] = nestedRate;
      normalized['transactionType'] = normalizedType;
    }

    return normalized;
  }

  String? _validateReceiptForWrite(Map<String, dynamic> receiptJson) {
    final vatAmount = _parseNumber(
      receiptJson['vatAmount'] ?? receiptJson['kdvAmount'],
    );
    final transactionType = receiptJson['transactionType'];
    final nestedVatRate = transactionType is Map
        ? transactionType['kdvRate'] ?? transactionType['vatRate']
        : null;
    final vatRate = _parseNumber(
      receiptJson['vatRate'] ?? receiptJson['kdvRate'] ?? nestedVatRate,
    );

    final breakdown = receiptJson['vatBreakdown'];
    if (breakdown is List && breakdown.isNotEmpty) {
      final errors = VatDetail.errors(breakdown);
      if (vatAmount == null || !vatAmount.isFinite || vatAmount < 0) {
        errors.add('Geçerli bir toplam KDV girin.');
      }
      return errors.isEmpty ? null : errors.join('\n');
    }
    if (vatAmount == null || vatAmount <= 0) {
      return "KDV tutarı 0'dan büyük olmalıdır. Excel'e yazılmadı.";
    }
    if (vatRate == null || vatRate <= 0) {
      return "KDV oranı 0'dan büyük olmalıdır. Excel'e yazılmadı.";
    }
    return null;
  }

  double? _parseNumber(dynamic value) {
    if (value is num) return value.toDouble();
    if (value is String) {
      return double.tryParse(value.trim().replaceAll(',', '.'));
    }
    return null;
  }

  /// GET /excel/files  -> list the single file record (one per user)
  Future<List<Map<String, dynamic>>> listFiles({String? customerUserId}) async {
    try {
      final normalizedCustomerUserId = customerUserId?.trim();
      final res =
          normalizedCustomerUserId == null || normalizedCustomerUserId.isEmpty
              ? await _api.dio.get<Map<String, dynamic>>('/api/excel/files')
              : await _api.dio.post<Map<String, dynamic>>(
                  '/api/supervisor/customers/excel/files',
                  data: {'customerUserId': normalizedCustomerUserId},
                );
      final list =
          (res.data!['files'] as List?)?.cast<Map<String, dynamic>>() ??
              const [];
      return list;
    } on DioException catch (e) {
      throw Exception('Failed to list Excel files: ${e.message}');
    } catch (e) {
      throw Exception('Unexpected error: $e');
    }
  }

  // User: GET /excel/files/:id/presign
  // Supervisor: POST /supervisor/customers/excel/files/:id/presign
  Future<String> presignGet(String idOrKey, {String? customerUserId}) async {
    try {
      final normalizedCustomerUserId = customerUserId?.trim();
      final res =
          normalizedCustomerUserId == null || normalizedCustomerUserId.isEmpty
              ? await _api.dio.get<Map<String, dynamic>>(
                  '/api/excel/files/$idOrKey/presign',
                )
              : await _api.dio.post<Map<String, dynamic>>(
                  '/api/supervisor/customers/excel/files/$idOrKey/presign',
                  data: {'customerUserId': normalizedCustomerUserId},
                );
      return res.data!['url'] as String;
    } on DioException catch (e) {
      throw Exception('Failed to get presigned URL: ${e.message}');
    } catch (e) {
      throw Exception('Unexpected error: $e');
    }
  }

  Future<bool> sendUpdateNotification(String inviteeEmail) async {
    try {
      final res = await _api.dio.post<Map<String, dynamic>>(
        '/api/notifications/excelUpdate',
        data: {'inviteeEmail': inviteeEmail},
      );
      return res.statusCode == 201;
    } on DioException catch (e) {
      throw Exception('Failed to send notification: ${e.message}');
    } catch (e) {
      throw Exception('Unexpected error: $e');
    }
  }
}
