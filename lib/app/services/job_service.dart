import 'package:fis_app_flutter/app/services/api_client.dart';
import 'package:fis_app_flutter/model/document_disposition.dart';

class JobService {
  final _api = ApiClient();

  Future<String> startByKey(String key, {String? mime}) async =>
      (await startByKeyResult(key, mime: mime))['jobId']?.toString() ?? '';

  Future<Map<String, dynamic>> startByKeyResult(
    String key, {
    String? mime,
  }) async {
    final res = await _api.dio.post<Map<String, dynamic>>(
      '/api/upload/by-key',
      data: {'key': key, 'mime': ?mime},
    );
    return scanResponseData(res.data!);
  }

  Future<Map<String, dynamic>> getReceipt(String jobId) async {
    final response = await _api.dio.get<Map<String, dynamic>>(
      '/api/job/$jobId/receipt',
    );
    return scanResponseData(response.data!);
  }

  /// Expected backend response shape:
  /// { status: "queued|processing|done|error", needsReview: bool|null,
  ///   receipt?: {...}, message?: string }
  Future<Map<String, dynamic>> getJob(String jobId) async {
    final res = await _api.dio.get<Map<String, dynamic>>('/api/job/$jobId');
    return (res.data! as Map).map((k, v) => MapEntry(k.toString(), v));
  }
}
