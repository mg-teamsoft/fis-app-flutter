import 'dart:math';

import 'package:fis_app_flutter/model/document_disposition.dart';
import 'package:fis_app_flutter/model/receipt_status.dart';

/// Local delivery state, deliberately separate from backend processing enums.
enum LocalScanStatus {
  captured,
  preparingImage,
  readyToUpload,
  uploading,
  uploaded,
  submittingJob,
  submitted,
  retryWaiting,
  reviewRequired,
  failed,
  discarded,
}

String newScanId() {
  final random = Random.secure();
  final bytes = List<int>.generate(16, (_) => random.nextInt(256));
  bytes[6] = (bytes[6] & 15) | 64;
  bytes[8] = (bytes[8] & 63) | 128;
  final hex = bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
  return '${hex.substring(0, 8)}-${hex.substring(8, 12)}-${hex.substring(12, 16)}-${hex.substring(16, 20)}-${hex.substring(20)}';
}

class QuickJob {
  factory QuickJob(Map<String, dynamic> json) =>
      QuickJob._(scanResponseData(json));
  QuickJob._(Map<String, dynamic> json)
    : data = Map.unmodifiable({
        for (final key in const [
          'jobId',
          'clientScanId',
          'status',
          'scanMode',
          'autoExport',
          'queueState',
          'currentStage',
          'processingStatus',
          'processingError',
          'queueErrorCode',
          'receiptId',
          'receiptStatus',
          'canRetry',
          'documentType',
          'discarded',
          'discardReason',
          'discardMessage',
        ])
          if (json[key] != null) key: json[key],
      });
  final Map<String, dynamic> data;
  String get id => data['jobId']?.toString() ?? '';
  DocumentDisposition get disposition => DocumentDisposition.fromJson(data);
  bool get discarded => disposition.discarded;
  String get discardMessage => disposition.userMessage;
  String? get receiptId => discarded ? null : data['receiptId']?.toString();
  String? get clientScanId => data['clientScanId']?.toString();
  bool get terminal =>
      discarded ||
      const ['DONE', 'DEAD'].contains(data['queueState']) ||
      (data['queueState'] == null &&
          const ['done', 'error', 'failed'].contains(data['status']));
  bool get canRetry => !discarded && data['canRetry'] == true && terminal;
  bool get autoExportActive =>
      data['scanMode'] == 'QUICK' && data['autoExport'] == true && !terminal;
  ReceiptStatus get receiptStatus => ReceiptStatus.fromJson(
    data['receiptStatus'] is Map
        ? {
            ...Map<String, dynamic>.from(data['receiptStatus'] as Map),
            if (discarded) 'discarded': true,
            if (discarded) 'discardMessage': discardMessage,
          }
        : data,
  );
  bool get review =>
      !discarded && receiptStatus.processingStatus == 'REVIEW_REQUIRED';
  bool get failed =>
      !discarded &&
      (data['queueState'] == 'DEAD' ||
          receiptStatus.processingStatus == 'FAILED' ||
          const [
            'FAILED',
            'OUTCOME_UNKNOWN',
          ].contains(receiptStatus.exportStatus));
  String get label {
    if (discarded) return 'Elendi';
    final state = receiptStatus;
    if (state.exportStatus == 'EXPORTED') return "Excel'e aktarıldı";
    if (state.exportStatus == 'EXPORTING') return "Excel'e aktarılıyor";
    if (state.exportStatus == 'OUTCOME_UNKNOWN') {
      return 'Aktarım sonucu belirsiz; doğrulama gerekli';
    }
    if (state.exportStatus == 'FAILED') return 'Excel aktarım hatası';
    if (review) return 'Kontrol gerekli';
    if (data['queueState'] == 'DEAD' || state.processingStatus == 'FAILED') {
      return 'İşleme hatası';
    }
    if (data['queueState'] == 'RETRY') {
      return 'Backend yeniden denemeyi bekliyor';
    }
    return const {
          'QUEUED': 'Kuyrukta bekliyor',
          'S3': 'Görsel işleniyor',
          'TEXTRACT': 'Textract analizi',
          'OPENAI': 'OpenAI analizi',
          'PARSING_MAPPING': 'Veriler hazırlanıyor',
          'MAPPING_VALIDATION': 'Veri doğrulaması',
          'RECEIPT': 'Fiş kaydediliyor',
          'EXPORT_ELIGIBILITY': 'Excel aktarımı bekliyor',
          'EXPORT': "Excel'e aktarılıyor",
          'COMPLETED': 'İşlem tamamlandı',
        }[data['currentStage']] ??
        (terminal ? 'İşlem tamamlandı' : 'Backend işliyor');
  }

  String? get errorMessage {
    if (discarded) return null;
    final error = receiptStatus.exportError ?? receiptStatus.processingError;
    if (error != null) return error.userMessage;
    final code = data['queueErrorCode']?.toString();
    return code == null ? null : receiptErrorMessage(code);
  }
}

class LocalScan {
  LocalScan({
    required this.clientScanId,
    required this.scanSessionId,
    required this.userId,
    required this.originalImagePath,
    DateTime? createdAt,
  }) : createdAt = createdAt ?? DateTime.now(),
       updatedAt = createdAt ?? DateTime.now();

  factory LocalScan.fromJson(Map<String, dynamic> json) {
    final scan =
        LocalScan(
            clientScanId: json['clientScanId'] as String,
            scanSessionId: json['scanSessionId'] as String,
            userId: json['userId'] as String,
            originalImagePath: json['originalImagePath'] as String,
            createdAt: DateTime.parse(json['createdAt'] as String),
          )
          ..processedImagePath = json['processedImagePath'] as String?
          ..status = LocalScanStatus.values.byName(
            json['localStatus'] as String,
          )
          ..uploadConfirmed = json['uploadConfirmed'] == true
          ..canRetryDelivery = json['canRetryDelivery'] == true
          ..imageKey = json['imageKey'] as String?
          ..existingJobId = json['existingJobId'] as String?
          ..backendJobId = json['backendJobId'] as String?
          ..attemptCount = json['attemptCount'] as int? ?? 0
          ..nextRetryAt = DateTime.tryParse(
            json['nextRetryAt']?.toString() ?? '',
          )
          ..errorCode = json['errorCode'] as String?
          ..errorMessage = json['errorMessage'] as String?
          ..currentStage = json['currentStage'] as String? ?? 'CAPTURED'
          ..updatedAt = DateTime.parse(json['updatedAt'] as String)
          ..cleaned = json['cleaned'] == true;
    if (json['job'] is Map) {
      scan.job = QuickJob(Map<String, dynamic>.from(json['job'] as Map));
    }
    return scan;
  }
  final String clientScanId;
  String get localQueueId => clientScanId;
  final String scanSessionId;
  final String userId;
  final String originalImagePath;
  String? processedImagePath;
  LocalScanStatus status = LocalScanStatus.captured;
  String? imageKey;
  String? existingJobId;
  bool uploadConfirmed = false;
  bool canRetryDelivery = false;
  String? backendJobId;
  QuickJob? job;
  String? get receiptId => job?.receiptId;
  String currentStage = 'CAPTURED';
  int attemptCount = 0;
  DateTime? nextRetryAt;
  String? errorCode;
  String? errorMessage;
  final DateTime createdAt;
  DateTime updatedAt;
  bool cleaned = false;
  bool get needsAccountCorrection =>
      status == LocalScanStatus.failed &&
      const [
        'ACCOUNT_BLOCKED',
        'QUOTA_EXHAUSTED',
        'QUOTA_PENDING',
      ].contains(errorCode);
  bool get discarded =>
      status == LocalScanStatus.discarded || (job?.discarded ?? false);
  String get discardMessage =>
      job?.discardMessage ?? DocumentDisposition.fallbackMessage;
  bool get delivered => backendJobId != null;
  bool get runnable =>
      !discarded &&
      !delivered &&
      !const [
        LocalScanStatus.failed,
        LocalScanStatus.reviewRequired,
      ].contains(status);
  String get label => discarded
      ? 'Elendi'
      : job?.label ??
            switch (status) {
              LocalScanStatus.captured => 'Görsel hazırlama bekliyor',
              LocalScanStatus.preparingImage => 'Görsel hazırlanıyor',
              LocalScanStatus.readyToUpload => 'Yükleme bekliyor',
              LocalScanStatus.uploading => 'Yükleniyor',
              LocalScanStatus.uploaded ||
              LocalScanStatus.submittingJob => 'Backend teslimi bekliyor',
              LocalScanStatus.submitted => "Backend'e teslim edildi",
              LocalScanStatus.retryWaiting =>
                'Bağlantı / yeniden deneme bekliyor',
              LocalScanStatus.reviewRequired => 'Görsel kontrolü gerekli',
              LocalScanStatus.failed => 'Teslim hatası',
              LocalScanStatus.discarded => 'Elendi',
            };
  Map<String, dynamic> toJson() => {
    'clientScanId': clientScanId,
    'localQueueId': localQueueId,
    'scanSessionId': scanSessionId,
    'userId': userId,
    'originalImagePath': originalImagePath,
    'processedImagePath': processedImagePath,
    'localStatus': status.name,
    'uploadConfirmed': uploadConfirmed,
    'canRetryDelivery': canRetryDelivery,
    'imageKey': imageKey,
    'existingJobId': existingJobId,
    'backendJobId': backendJobId,
    'receiptId': receiptId,
    'currentStage': currentStage,
    'attemptCount': attemptCount,
    'nextRetryAt': nextRetryAt?.toIso8601String(),
    'errorCode': errorCode,
    'errorMessage': errorMessage,
    'createdAt': createdAt.toIso8601String(),
    'updatedAt': updatedAt.toIso8601String(),
    'job': job?.data,
    'cleaned': cleaned,
  };
}

class ScanSessionCounts {
  ScanSessionCounts(Iterable<LocalScan> records) {
    for (final scan in records) {
      total++;
      if (scan.discarded) {
        discarded++;
      } else if (scan.job?.receiptStatus.exportStatus == 'EXPORTED') {
        exported++;
      } else if (scan.status == LocalScanStatus.reviewRequired ||
          (scan.job?.review ?? false)) {
        review++;
      } else if (scan.status == LocalScanStatus.failed ||
          (scan.job?.failed ?? false)) {
        failed++;
      } else if (scan.delivered) {
        if (scan.job?.terminal != true) processing++;
      } else if (const [
        LocalScanStatus.captured,
        LocalScanStatus.preparingImage,
      ].contains(scan.status)) {
        preparing++;
      } else {
        waiting++;
      }
    }
  }
  int total = 0;
  int preparing = 0;
  int waiting = 0;
  int processing = 0;
  int exported = 0;
  int review = 0;
  int failed = 0;
  int discarded = 0;
}
