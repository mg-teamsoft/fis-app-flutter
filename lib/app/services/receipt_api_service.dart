import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:fis_app_flutter/app/services/api_client.dart';
import 'package:fis_app_flutter/feature/model/receipt_detail_model.dart';
import 'package:fis_app_flutter/feature/model/receipt_model.dart';
import 'package:fis_app_flutter/model/document_disposition.dart';
import 'package:fis_app_flutter/model/receipt_export.dart';

class ReceiptApiService {
  ReceiptApiService({Dio? dio}) : _dio = dio ?? ApiClient().dio;

  final Dio _dio;

  bool _exporting = false;

  Future<ReceiptExportReport> exportReceipts(
    Iterable<String> receiptIds,
  ) async {
    final ids = receiptIds.toSet().toList();
    if (_exporting) throw StateError('Aktarım devam ediyor.');
    if (ids.isEmpty || ids.length > 100 || ids.any((id) => id.isEmpty)) {
      throw ArgumentError('1–100 benzersiz fiş seçin.');
    }
    _exporting = true;
    try {
      final response = await _dio.post<dynamic>(
        '/api/receipts/export',
        data: {'receiptIds': ids},
      );
      final dynamic body = response.data is String
          ? jsonDecode(response.data as String)
          : response.data;
      if (body is! Map || body['results'] is! List) {
        throw const FormatException('Aktarım sonucu doğrulanamadı.');
      }
      return ReceiptExportReport(body);
    } on DioException catch (e) {
      if (e.response?.statusCode == 409 && e.response?.data is Map) {
        return ReceiptExportReport(e.response!.data as Map);
      }
      rethrow;
    } finally {
      _exporting = false;
    }
  }

  Future<ModelReceiptDetail> updateReceipt(
    String id,
    Map<String, dynamic> payload,
  ) async {
    final disposition = DocumentDisposition.fromJson(payload);
    if (disposition.discarded) throw FormatException(disposition.userMessage);
    final response = await _dio.patch<Map<String, dynamic>>(
      '/api/receipts/$id',
      data: payload,
    );
    return ModelReceiptDetail.fromJson(response.data!);
  }

  Future<List<double>> getVatRates() async {
    final response = await _dio.get<dynamic>('/api/receipts/vat-rates');
    final dynamic body = response.data is String
        ? jsonDecode(response.data as String)
        : response.data;
    if (body is! Map<String, dynamic> || body['vatRates'] is! List) {
      throw const FormatException('Geçersiz KDV oranı yanıtı');
    }
    return (body['vatRates'] as List<dynamic>)
        .map((dynamic rate) => (rate as num).toDouble())
        .toSet()
        .toList()
      ..sort();
  }

  Future<void> updateVat(
    String id,
    List<Map<String, dynamic>> rows,
    double total,
  ) async {
    await _dio.patch<dynamic>(
      '/api/receipts/$id',
      data: {
        'vatBreakdown': rows,
        'vatAmount': total,
      },
    );
  }

  Future<List<ModelReceipt>> listReceipts({
    String? customerId,
    DateTime? month,
    bool refreshMissingEligibility = false,
  }) async {
    final normalizedCustomerId = customerId?.trim();
    final response =
        normalizedCustomerId == null || normalizedCustomerId.isEmpty
        ? await _dio.get<dynamic>(
            '/api/receipts/listReceiptListItems',
            queryParameters: month == null
                ? null
                : {'year': month.year, 'month': month.month},
          )
        : await _dio.post<dynamic>(
            '/api/supervisor/customers/receipts',
            data: {'customerUserId': normalizedCustomerId},
          );

    final receipts = _mapReceiptListResponse(response);
    // Legacy list responses cannot authorize export. Ask the detail API once.
    if (!refreshMissingEligibility ||
        (normalizedCustomerId != null && normalizedCustomerId.isNotEmpty)) {
      return receipts;
    }
    final hydrated = <ModelReceipt>[];
    for (final receipt in receipts) {
      if (!receipt.receiptStatus.hasEligibility && receipt.id.isNotEmpty) {
        try {
          final detail = await getReceiptDetail(receipt.id);
          hydrated.add(receipt.withReceiptStatus(detail.receiptStatus));
        } on Exception {
          hydrated.add(receipt);
        }
      } else {
        hydrated.add(receipt);
      }
    }
    return hydrated;
  }

  List<ModelReceipt> _mapReceiptListResponse(Response<dynamic> response) {
    if (response.statusCode == 200) {
      final dynamic body = response.data is String
          ? jsonDecode(response.data as String)
          : response.data;

      final List<dynamic> items;
      if (body is List) {
        items = body;
      } else if (body is Map) {
        final dynamic nested =
            body['items'] ?? body['receipts'] ?? body['data'];
        items = (nested is List) ? nested : const [];
      } else {
        items = const [];
      }

      return items
          .whereType<Map<String, dynamic>>()
          .where((item) => !DocumentDisposition.fromJson(item).discarded)
          .map((item) => ModelReceipt.fromJson(Map<String, dynamic>.from(item)))
          .toList();
    }

    throw Exception('Fiş listesi yüklenemedi (${response.statusCode})');
  }

  Future<ModelReceiptDetail> getReceiptDetail(
    String id, {
    String? customerUserId,
  }) async {
    final normalizedCustomerUserId = customerUserId?.trim();
    final response =
        normalizedCustomerUserId == null || normalizedCustomerUserId.isEmpty
        ? await _dio.get<dynamic>('/api/receipts/$id')
        : await _dio.post<dynamic>(
            '/api/supervisor/customers/receipts/$id',
            data: {'customerUserId': normalizedCustomerUserId},
          );

    if (response.statusCode == 200) {
      final dynamic body = response.data is String
          ? jsonDecode(response.data as String)
          : response.data;

      final Map<String, dynamic> jsonMap;
      if (body is List && body.isNotEmpty) {
        jsonMap = Map<String, dynamic>.from(body.first as Map);
      } else if (body is Map) {
        jsonMap = Map<String, dynamic>.from(body);
      } else {
        throw Exception('Geçersiz fiş detay verisi');
      }

      return ModelReceiptDetail.fromJson(jsonMap);
    } else {
      throw Exception('Fiş detayı yüklenemedi (${response.statusCode})');
    }
  }

  Future<Map<String, dynamic>> createReceipt(
    Map<String, dynamic> payload,
  ) async {
    final disposition = DocumentDisposition.fromJson(payload);
    if (disposition.discarded) throw FormatException(disposition.userMessage);
    final res = await _dio.post<dynamic>('/api/receipts', data: payload);

    if (res.data is Map) {
      return Map<String, dynamic>.from(res.data as Map);
    }
    return <String, dynamic>{};
  }
}
