import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:dio/dio.dart';
import 'package:fis_app_flutter/app/config/api_config.dart';
import 'package:fis_app_flutter/app/services/api_client.dart';
import 'package:fis_app_flutter/app/services/s3_upload_service.dart';
import 'package:fis_app_flutter/app/utils/checksum_utils.dart';
import 'package:fis_app_flutter/model/document_disposition.dart';
import 'package:fis_app_flutter/model/quick_scan.dart';
import 'package:flutter/foundation.dart';

class ExpiredScanUpload implements Exception {}

abstract class QuickScanGateway {
  Future<bool> online();
  Future<String> upload(
    LocalScan scan,
    String path,
    Future<void> Function(String key) checkpointKey,
  );
  Future<QuickJob> submit(LocalScan scan);
  Future<QuickJob> getJob(String id);
  Future<List<QuickJob>> listJobs(int page);
  Future<QuickJob> retryJob(String id);
  Future<bool> receiptConfirmed(String id);
  void cancel();
}

/// A gateway is bound to exactly one authenticated session. The interceptor
/// rejects a request if the token changed, including between async awaits.
class QuickScanApi implements QuickScanGateway {
  QuickScanApi(this.token, {Dio? dio, this._uploadDio})
    : _dio = dio ?? ApiClient().dio;
  final String token;
  final _cancel = CancelToken();
  Options get options => Options(extra: {'requiredSessionToken': token});
  final Dio _dio;
  final Dio? _uploadDio;
  @override
  void cancel() => _cancel.cancel('session ended');
  @override
  Future<bool> online() async {
    final uri = Uri.parse(ApiConfig.baseUrl);
    try {
      final socket = await Socket.connect(
        uri.host,
        uri.hasPort ? uri.port : (uri.scheme == 'https' ? 443 : 80),
        timeout: const Duration(seconds: 3),
      );
      socket.destroy();
      return true;
    } on SocketException {
      return false;
    }
  }

  @override
  Future<String> upload(
    LocalScan scan,
    String path,
    Future<void> Function(String key) checkpointKey,
  ) async {
    final file = File(path);
    final bytes = await file.readAsBytes();
    if (bytes.length > S3UploadService.maxImageBytes) {
      throw const FormatException('IMAGE_TOO_LARGE');
    }
    final checksums = await compute(_imageChecksums, bytes);
    final data = await S3UploadService(dio: _dio).initUploadRaw(
      contentType: 'image/jpeg',
      filename: '${scan.clientScanId}.jpg',
      checksumCRC32: checksums['crc32']!,
      sha256: checksums['sha256']!,
      options: options,
      cancelToken: _cancel,
    );
    debugPrint(
      'quick_scan.init_received scan=${scan.clientScanId} duplicate=${data['status'] == 'duplicate'} hasKey=${data['key'] is String && (data['key'] as String).isNotEmpty} hasUploadUrl=${data['presignedUrl'] is String && (data['presignedUrl'] as String).isNotEmpty}',
    );
    final key = data['key']?.toString();
    if (key == null || key.isEmpty) {
      throw const FormatException('INVALID_UPLOAD_RESPONSE');
    }
    if (scan.imageKey != null && scan.imageKey != key) {
      throw const FormatException('UPLOAD_KEY_CHANGED');
    }
    if (data['status'] == 'duplicate') {
      scan.existingJobId = data['existingJobId']?.toString();
    }
    await checkpointKey(key);
    // The existing job is queried below, never silently converted to QUICK.
    if (data['status'] == 'duplicate') return key;
    final url = data['presignedUrl']?.toString();
    if (url == null || url.isEmpty) {
      throw const FormatException('INVALID_UPLOAD_RESPONSE');
    }
    if (_cancel.isCancelled) throw _cancel.cancelError!;
    final headers = data['headers'] is Map
        ? (data['headers'] as Map).map(
            (k, v) => MapEntry(k.toString(), v.toString()),
          )
        : <String, String>{};
    // Init may omit headers; the known prepared format must still be sent.
    if (!headers.keys.any(
      (key) => key.toLowerCase() == HttpHeaders.contentTypeHeader,
    )) {
      headers[HttpHeaders.contentTypeHeader] = 'image/jpeg';
    }
    try {
      debugPrint('quick_scan.s3_put_started scan=${scan.clientScanId}');
      await S3UploadService(uploadDio: _uploadDio).putToS3(
        presignedUrl: url,
        file: file,
        headers: headers,
        cancelToken: _cancel,
      );
      debugPrint('quick_scan.s3_put_completed scan=${scan.clientScanId}');
    } on DioException catch (error) {
      error.requestOptions.extra['quickScanStage'] = 'S3_PUT';
      final body = error.response?.data?.toString() ?? '';
      final s3Code = RegExp('<Code>([A-Za-z0-9_]+)</Code>')
          .firstMatch(body)
          ?.group(1);
      final reason = body.contains('<HeadersNotSigned>')
          ? 'UNSIGNED_HEADERS'
          : body.contains('not authorized to perform: s3:PutObject')
          ? 'PUTOBJECT_PERMISSION'
          : body.contains('explicit deny')
          ? 'EXPLICIT_DENY'
          : 'UNSPECIFIED';
      debugPrint(
        'quick_scan.s3_put_failed scan=${scan.clientScanId} http=${error.response?.statusCode ?? 0} type=${error.type.name} code=${s3Code ?? "UNAVAILABLE"} reason=$reason',
      );
      if (error.response?.statusCode == 403 &&
          (body.contains('<Code>RequestExpired</Code>') ||
              body.contains('<Code>ExpiredToken</Code>') ||
              body.contains('Request has expired'))) {
        throw ExpiredScanUpload();
      }
      rethrow;
    }
    return key;
  }

  QuickJob _job(Map<String, dynamic>? data, {String? fallbackId}) {
    if (data == null) throw const FormatException('INVALID_JOB_RESPONSE');
    final normalized = scanResponseData(data);
    final job = QuickJob({
      'jobId': ?fallbackId,
      ...normalized,
    });
    if (job.id.isEmpty && !job.discarded) {
      throw const FormatException('INVALID_JOB_RESPONSE');
    }
    return job;
  }

  @override
  Future<QuickJob> submit(LocalScan scan) async {
    if (scan.existingJobId != null && scan.existingJobId!.isNotEmpty) {
      return getJob(scan.existingJobId!);
    }
    final response = await _dio.post<Map<String, dynamic>>(
      '/api/upload/by-key',
      data: {
        'key': scan.imageKey,
        'mime': 'image/jpeg',
        'scanMode': 'QUICK',
        'clientScanId': scan.clientScanId,
        'autoExport': true,
      },
      options: options,
      cancelToken: _cancel,
    );
    final job = _job(response.data);
    if ((!job.discarded &&
            (job.clientScanId != scan.clientScanId ||
                job.data['scanMode'] != 'QUICK')) ||
        (job.discarded &&
            job.clientScanId != null &&
            job.clientScanId != scan.clientScanId)) {
      throw const FormatException('JOB_IDENTITY_MISMATCH');
    }
    return job;
  }

  @override
  Future<QuickJob> getJob(String id) async => _job(
    (await _dio.get<Map<String, dynamic>>(
      '/api/job/${Uri.encodeComponent(id)}',
      options: options,
      cancelToken: _cancel,
    )).data,
    fallbackId: id,
  );
  @override
  Future<List<QuickJob>> listJobs(int page) async {
    final response = await _dio.get<Map<String, dynamic>>(
      '/api/job',
      queryParameters: {'page': page, 'limit': 100},
      options: options,
      cancelToken: _cancel,
    );
    // GET /job returns {status, page, limit, total, items}. Keep the older
    // frontend envelope readable without treating malformed replies as empty.
    final jobs = response.data?['items'] ?? response.data?['jobs'];
    if (jobs is! List) throw const FormatException('INVALID_JOB_LIST');
    return jobs.map((dynamic value) {
      if (value is! Map<String, dynamic>) {
        throw const FormatException('INVALID_JOB_LIST_ITEM');
      }
      final job = QuickJob(value);
      if (job.id.isEmpty) throw const FormatException('INVALID_JOB_LIST_ITEM');
      return job;
    }).toList();
  }

  @override
  Future<QuickJob> retryJob(String id) async => _job(
    (await _dio.post<Map<String, dynamic>>(
      '/api/job/${Uri.encodeComponent(id)}/retry',
      options: options,
      cancelToken: _cancel,
    )).data,
  );
  @override
  Future<bool> receiptConfirmed(String id) async {
    final response = await _dio.get<Map<String, dynamic>>(
      '/api/receipts/${Uri.encodeComponent(id)}',
      options: options,
      cancelToken: _cancel,
    );
    final data = response.data;
    return (data?['_id'] ?? data?['id'])?.toString() == id &&
        data?['processingStatus'] == 'COMPLETED';
  }
}

Map<String, String> _imageChecksums(Uint8List bytes) => {
  'sha256': sha256.convert(bytes).toString(),
  'crc32': crc32Base64(bytes),
};
