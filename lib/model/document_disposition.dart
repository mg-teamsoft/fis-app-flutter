/// Flatten the documented job/response envelopes without inferring document type.
Map<String, dynamic> scanResponseData(Map<String, dynamic> json) {
  final nested = json['job'] ?? json['response'];
  if (nested is! Map) return Map<String, dynamic>.from(json);
  final inner = scanResponseData(Map<String, dynamic>.from(nested));
  return {
    ...json,
    ...inner,
    if (json['discarded'] == true) ...{
      'discarded': true,
      if (inner['discarded'] != true)
        for (final key in ['documentType', 'discardReason', 'discardMessage'])
          if (json[key] != null) key: json[key],
    },
  };
}

/// Only an explicit backend discard flag can exclude a scanned document.
class DocumentDisposition {
  const DocumentDisposition({
    this.discarded = false,
    this.documentType,
    this.reason,
    this.message,
  });

  factory DocumentDisposition.fromJson(Map<String, dynamic> json) {
    final data = scanResponseData(json);
    return DocumentDisposition(
      discarded: data['discarded'] == true,
      documentType: data['documentType']?.toString(),
      reason: data['discardReason']?.toString(),
      message: data['discardMessage']?.toString(),
    );
  }

  static const fallbackMessage =
      'Bilgi fişi elendi. Dijital e-Fatura/e-Arşiv belgesini kullanın.';
  final bool discarded;
  final String? documentType;
  final String? reason;
  final String? message;
  String get userMessage =>
      message?.trim().isNotEmpty ?? false ? message!.trim() : fallbackMessage;
}
