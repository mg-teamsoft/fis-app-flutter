import 'package:fis_app_flutter/model/document_disposition.dart';

/// Server-owned processing and export state. Missing legacy state stays unknown.
class ReceiptStatus {
  const ReceiptStatus({
    this.processingStatus,
    this.disposition = const DocumentDisposition(),
    this.exportStatus = 'UNKNOWN',
    this.canExport = false,
    this.hasEligibility = false,
    this.cannotExportReason,
    this.processingError,
    this.exportError,
    this.processedAt,
    this.exportedAt,
    this.exportAttemptCount = 0,
  });

  factory ReceiptStatus.fromJson(Map<String, dynamic> json) {
    final data = scanResponseData(json);
    final disposition = DocumentDisposition.fromJson(data);
    return ReceiptStatus(
      disposition: disposition,
      processingStatus: disposition.discarded
          ? 'REJECTED'
          : data['processingStatus']?.toString(),
      exportStatus: data['exportStatus']?.toString() ?? 'UNKNOWN',
      canExport: !disposition.discarded && data['canExport'] == true,
      hasEligibility: data['canExport'] is bool,
      cannotExportReason: data['cannotExportReason']?.toString(),
      processingError: ReceiptStatusError.parse(data['processingError']),
      exportError: ReceiptStatusError.parse(data['exportError']),
      processedAt: DateTime.tryParse(data['processedAt']?.toString() ?? ''),
      exportedAt: DateTime.tryParse(data['exportedAt']?.toString() ?? ''),
      exportAttemptCount: (data['exportAttemptCount'] is num)
          ? (data['exportAttemptCount'] as num).toInt()
          : 0,
    );
  }
  final DocumentDisposition disposition;
  bool get discarded => disposition.discarded;
  final String? processingStatus;
  final String exportStatus;
  final bool canExport;
  final bool hasEligibility;
  final String? cannotExportReason;
  final ReceiptStatusError? processingError;
  final ReceiptStatusError? exportError;
  final DateTime? processedAt;
  final DateTime? exportedAt;
  final int exportAttemptCount;

  // The explicit legacy-history reason permits manual selection with consent.
  // Other validation failures and uncertain write outcomes remain blocked.
  bool get selectable =>
      !discarded &&
      processingStatus == 'COMPLETED' &&
      ((canExport &&
              (exportStatus == 'NOT_EXPORTED' ||
                  exportStatus == 'FAILED' ||
                  exportStatus == 'UNKNOWN')) ||
          (hasEligibility &&
              exportStatus == 'UNKNOWN' &&
              cannotExportReason == 'EXPORT_UNKNOWN'));
  String get processingLabel => discarded
      ? 'Elendi'
      : const {
              'PENDING': 'Bekliyor',
              'PROCESSING': 'İşleniyor',
              'COMPLETED': 'Başarıyla işlendi',
              'REVIEW_REQUIRED': 'Kontrol gerekli',
              'FAILED': 'İşleme hatası',
            }[processingStatus] ??
            'İşleme durumu bilinmiyor';
  String get exportLabel => discarded
      ? 'Aktarılmaz'
      : const {
              'NOT_EXPORTED': 'Aktarılmadı',
              'EXPORTING': 'Aktarılıyor',
              'EXPORTED': "Excel'e aktarıldı",
              'FAILED': 'Aktarım hatası',
              'UNKNOWN': 'Eski aktarım geçmişi bilinmiyor',
              'OUTCOME_UNKNOWN': 'Son aktarım sonucu belirsiz',
            }[exportStatus] ??
            'Aktarım durumu belirsiz';
  String get unavailableMessage => discarded
      ? disposition.userMessage
      : !hasEligibility
      ? 'Güncel aktarım uygunluğu doğrulanamadı. Listeyi yenileyin.'
      : receiptErrorMessage(
          cannotExportReason ??
              (exportStatus == 'UNKNOWN'
                  ? 'EXPORT_UNKNOWN'
                  : 'EXPORT_$exportStatus'),
        );
}

class ReceiptStatusError {
  const ReceiptStatusError(this.errorStage, this.errorCode, this.errorMessage);
  static ReceiptStatusError? parse(dynamic value) => value is Map
      ? ReceiptStatusError(
          value['errorStage']?.toString(),
          value['errorCode']?.toString(),
          value['errorMessage']?.toString(),
        )
      : null;
  final String? errorStage;
  final String? errorCode;
  // Retained for diagnostics; UI only displays translated codes.
  final String? errorMessage;
  String get userMessage => receiptErrorMessage(errorCode);
}

String receiptErrorMessage(String? code) =>
    const {
      'QUOTA_PENDING': 'Kota onayı bekleniyor. Hesap durumunu kontrol edin.',
      'QUOTA_EXHAUSTED': 'Fiş kotanız doldu. Aboneliğinizi kontrol edin.',
      'QUEUE_CAPACITY': 'İşlem kuyruğu dolu. Daha sonra tekrar deneyin.',
      'JOB_NOT_RETRYABLE': 'Bu işlem güvenle tekrar denenemiyor.',
      'REQUIRED_FIELD': 'Zorunlu fiş bilgilerini tamamlayın.',
      'INVALID_DATE': 'Geçerli fiş tarihini girin.',
      'INVALID_SOURCE_DATE': 'Gerçek fiş tarihini düzeltin.',
      'INVALID_AMOUNT': 'Toplam ve KDV tutarlarını kontrol edin.',
      'VAT_INCONSISTENT': 'KDV oran ve tutarlarını kontrol edin.',
      'EXTRACTION_WARNING': 'OCR uyarılarını inceleyip onaylayın.',
      'PROCESSING_NOT_COMPLETED': 'Fiş işlemesi ve doğrulaması tamamlanmadı.',
      'EXPORT_EXPORTED': 'Bu fiş daha önce Excel’e aktarıldı.',
      'EXPORT_EXPORTING': 'Aktarım devam ediyor. Durum doğrulanmalıdır.',
      'EXPORT_UNKNOWN': 'Eski aktarım geçmişi bilinmiyor. Güncel aktarım uygunluğunu kontrol edin.',
      'RULE_VIOLATION': 'Kullanıcı aktarım kuralları bu fişe izin vermiyor.',
      'NOT_FOUND': 'Fiş bulunamadı veya erişim izniniz yok.',
      'STATE_CHANGED': 'Fiş değişti. Güncel durumunu kontrol edin.',
      'WORKBOOK_BUSY': 'Başka bir aktarım devam ediyor veya çalışma kitabı kilitli. Listeyi yenileyin.',
      'EXPORT_FAILED': 'Excel yazımı başarısız. Güncel uygunluğu doğrulandıktan sonra tekrar seçebilirsiniz.',
      'EXPORT_OUTCOME_UNKNOWN': 'Aktarım sonucu doğrulanamadı. Tekrar göndermeden önce durum doğrulanmalıdır.',
      'BATCH_STOPPED': 'Çalışma kitabı hatası nedeniyle bu fiş işlenmedi.',
      'PROCESSING_FAILED': 'Fiş işlenemedi. Bilgileri inceleyip düzeltin.',
    }[code] ??
    'İşlem tamamlanamadı. Fişin güncel bilgilerini kontrol edin.';

enum ReceiptFilter {
  all('Tümü'),
  eligible('Aktarılabilir'),
  review('Kontrol gerekli'),
  errors('Hatalı'),
  exported('Aktarılan');

  const ReceiptFilter(this.label);
  final String label;
  bool matches(ReceiptStatus state) =>
      !state.discarded &&
      switch (this) {
        all => true,
        eligible => state.selectable,
        review => state.processingStatus == 'REVIEW_REQUIRED',
        errors =>
          state.processingStatus == 'FAILED' ||
              const [
                'FAILED',
                'UNKNOWN',
                'OUTCOME_UNKNOWN',
              ].contains(state.exportStatus),
        exported => state.exportStatus == 'EXPORTED',
      };
}
