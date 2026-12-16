import 'package:dio/dio.dart';
import 'package:fis_app_flutter/app/services/api_client.dart';
import 'package:fis_app_flutter/model/document_disposition.dart';
import 'package:image_picker/image_picker.dart';

class UploadResult {
  UploadResult({
    required this.success,
    required this.message,
    this.data,
    this.disposition = const DocumentDisposition(),
    this.responses = const [],
  });

  factory UploadResult.fromResponse(dynamic raw) {
    if (raw is! Map) {
      return UploadResult(success: false, message: 'Geçersiz yükleme yanıtı.');
    }
    final json = Map<String, dynamic>.from(raw);
    final data = scanResponseData(json);
    final disposition = DocumentDisposition.fromJson(data);
    final items = json['responses'];
    final responses = items is List
        ? items.map(UploadResult.fromResponse).toList()
        : <UploadResult>[];
    if (disposition.discarded) {
      return UploadResult(
        success: false,
        message: disposition.userMessage,
        data: raw,
        disposition: disposition,
        responses: responses,
      );
    }
    return UploadResult(
      success: responses.isNotEmpty
          ? responses.any((result) => result.success)
          : data['status'] == 'success' || data['ok'] == true,
      message: responses.isNotEmpty
          ? responses.map((result) => result.message).join('\n')
          : (data['message'] ?? 'Yüklendi').toString(),
      data: raw,
      disposition: disposition,
      responses: responses,
    );
  }

  final bool success;
  final String message;
  final dynamic data;
  final DocumentDisposition disposition;
  final List<UploadResult> responses;
  bool get discarded =>
      disposition.discarded ||
      (responses.isNotEmpty && responses.every((result) => result.discarded));
}

class UploadService {
  final _api = ApiClient();

  Future<UploadResult> uploadReceiptImage(XFile file) =>
      uploadReceiptImages([file]);

  /// Each synchronous batch response carries its own document classification.
  Future<UploadResult> uploadReceiptImages(List<XFile> files) async {
    try {
      final parts = <MultipartFile>[];
      for (final file in files) {
        parts.add(
          MultipartFile.fromBytes(
            await file.readAsBytes(),
            filename: file.name,
            contentType: DioMediaType.parse('image/${_ext(file.name)}'),
          ),
        );
      }
      final form = FormData.fromMap({'files': parts});
      final res = await _api.dio.post<Map<String, dynamic>>(
        '/api/image/upload',
        data: form,
      );
      return UploadResult.fromResponse(res.data);
    } on DioException catch (e) {
      final body = e.response?.data;
      if (body is Map &&
          DocumentDisposition.fromJson(Map<String, dynamic>.from(body))
              .discarded) {
        return UploadResult.fromResponse(body);
      }
      final msg = body is Map<String, dynamic>
          ? (body['message']?.toString() ?? e.message)
          : e.message;
      return UploadResult(success: false, message: msg ?? 'Yükleme hatası');
    } on Exception catch (e) {
      return UploadResult(success: false, message: e.toString());
    }
  }

  String _ext(String path) {
    final p = path.toLowerCase();
    if (p.endsWith('.png')) return 'png';
    if (p.endsWith('.webp')) return 'webp';
    if (p.endsWith('.heic') || p.endsWith('.heif')) return 'heic';
    return 'jpeg';
  }
}
