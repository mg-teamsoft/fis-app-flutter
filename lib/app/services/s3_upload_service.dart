import 'dart:io';

import 'package:dio/dio.dart';
import 'package:fis_app_flutter/app/config/api_config.dart';
import 'package:fis_app_flutter/app/services/api_client.dart';

class S3InitResponse {
  S3InitResponse({
    required this.key,
    required this.presignedUrl,
    required this.headers,
  });
  final String key;
  final String presignedUrl;
  final Map<String, String> headers;

  @override
  String toString() => 'S3InitResponse(redacted)';
}

class S3UploadService {
  S3UploadService({Dio? dio, Dio? uploadDio})
      : _dio = dio ?? ApiClient().dio,
        _uploadDio = uploadDio;
  static const int maxImageBytes = 7 * 1024 * 1024;

  final Dio _dio;
  final Dio? _uploadDio;

  Map<String, dynamic> _normalizeMap(dynamic raw) {
    if (raw is Map<String, dynamic>) return raw;
    if (raw is Map) {
      return raw.map((k, v) => MapEntry(k.toString(), v));
    }
    return <String, dynamic>{};
  }

  Future<S3InitResponse> initUpload({
    required String contentType,
    required String checksumCRC32,
    required String sha256,
    String? filename,
  }) async {
    final res = await _dio.post<Map<String, dynamic>>(
      '/api/file/init',
      data: {
        'contentType': contentType,
        'filename': filename,
        'checksumCRC32': checksumCRC32,
        'sha256': sha256,
      },
    );
    final data = _normalizeMap(res.data);
    final key = data['key']?.toString();
    final presignedUrl = data['presignedUrl']?.toString();
    if (key == null ||
        key.isEmpty ||
        presignedUrl == null ||
        presignedUrl.isEmpty) {
      throw DioException(
        requestOptions: res.requestOptions,
        response: res,
        message: 'Invalid /file/init response: key or presignedUrl is missing',
        type: DioExceptionType.badResponse,
      );
    }
    final headersRaw = data['headers'];
    final headers = headersRaw is Map
        ? headersRaw.map((k, v) => MapEntry(k.toString(), v.toString()))
        : <String, String>{};
    return S3InitResponse(
      key: key,
      presignedUrl: presignedUrl,
      headers: headers,
    );
  }

  /// Like [initUpload] but returns the raw response map so callers can inspect
  /// fields like `status` (e.g. `"duplicate"`) before parsing.
  Future<Map<String, dynamic>> initUploadRaw({
    required String contentType,
    required String checksumCRC32,
    required String sha256,
    String? filename,
    Options? options,
    CancelToken? cancelToken,
  }) async {
    final res = await _dio.post<Map<String, dynamic>>(
      '/api/file/init',
      options: options,
      cancelToken: cancelToken,
      data: {
        'contentType': contentType,
        'filename': filename,
        'checksumCRC32': checksumCRC32,
        'sha256': sha256,
      },
    );
    return _normalizeMap(res.data);
  }

  /// AWS hoists some x-amz headers into the signed query. Sending those
  /// again as unsigned headers can cause AccessDenied / HeadersNotSigned.
  static Map<String, String> headersForPresignedPut(
    String presignedUrl,
    Map<String, String> headers,
  ) {
    final query = Uri.parse(presignedUrl).queryParameters.map(
          (key, value) => MapEntry(key.toLowerCase(), value),
        );
    final signed =
        (query['x-amz-signedheaders'] ?? '').toLowerCase().split(';').toSet();
    final result = Map<String, String>.of(headers);
    for (final header in headers.entries) {
      final name = header.key.toLowerCase();
      if (!name.startsWith('x-amz-') ||
          signed.contains(name) ||
          !query.containsKey(name)) {
        continue;
      }
      if (query[name] != header.value) {
        throw const FormatException('UPLOAD_HEADER_MISMATCH');
      }
      result.remove(header.key);
    }
    return result;
  }

  /// PUT file to S3 using presigned URL (no auth header!)
  Future<void> putToS3({
    required String presignedUrl,
    required File file,
    required Map<String, String> headers,
    CancelToken? cancelToken,
  }) async {
    final dio = _uploadDio ??
        Dio(
          BaseOptions(
            connectTimeout: Duration(milliseconds: ApiConfig.connectTimeoutMs),
            receiveTimeout: Duration(milliseconds: ApiConfig.receiveTimeoutMs),
            sendTimeout: Duration(milliseconds: ApiConfig.receiveTimeoutMs),
          ),
        );

    // Read whole file into memory -> set explicit Content-Length
    final bytes = await file.readAsBytes();
    if (bytes.length > maxImageBytes) {
      throw Exception('Resim en fazla 7 MB olabilir.');
    }

    // Build headers EXACTLY as presigned requires
    final reqHeaders = headersForPresignedPut(presignedUrl, headers);

    final resp = await dio.put<dynamic>(
      presignedUrl,
      data: bytes,
      cancelToken: cancelToken,
      options: Options(headers: reqHeaders),
    );
    if (resp.statusCode != 200 && resp.statusCode != 204) {
      throw DioException(
        requestOptions: resp.requestOptions,
        response: resp,
        type: DioExceptionType.badResponse,
        message: 'S3 upload failed',
      );
    }
  }

  Future<void> confirmUpload({
    required String key,
    int? size,
    String? mime,
    String? sha256,
  }) async {
    await _dio.post<Map<String, dynamic>>(
      '/api/file/confirm',
      data: {
        'key': key,
        if (size != null) 'size': size,
        if (mime != null) 'mime': mime,
        if (sha256 != null) 'sha256': sha256,
      },
    );
  }
}
