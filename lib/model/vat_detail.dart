class VatDetail {
  const VatDetail({required this.vatRate, required this.vatAmount});
  factory VatDetail.fromJson(Map<String, dynamic> json) => VatDetail(
    vatRate: number(json['vatRate']) ?? 0,
    vatAmount: number(json['vatAmount']) ?? 0,
  );
  static const missingRateMessage =
      'KDV oranı eksik. Fişten kontrol ederek bir oran seçin.';

  final double vatRate;
  final double vatAmount;

  static double? number(dynamic value) =>
      double.tryParse(value.toString().trim().replaceAll(',', '.'));

  Map<String, dynamic> toJson() => {'vatRate': vatRate, 'vatAmount': vatAmount};

  static List<VatDetail> parse(dynamic value) => value is List
      ? value
            .whereType<Map<dynamic, dynamic>>()
            .map(
              (row) => VatDetail.fromJson(
                Map<String, dynamic>.from(row),
              ),
            )
            .toList()
      : [];

  static List<String> errors(dynamic value) {
    final errors = <String>[];
    final rates = <double>{};
    if (value is! List || value.isEmpty) return [missingRateMessage];
    for (final row in value) {
      final rate = row is Map ? number(row['vatRate']) : null;
      final amount = row is Map ? number(row['vatAmount']) : null;
      if (rate == null || !rate.isFinite || rate < 0 || rate > 100) {
        errors.add(missingRateMessage);
      } else if (!rates.add(rate)) {
        errors.add('Aynı KDV oranı iki kez seçilemez.');
      }
      if (amount == null || !amount.isFinite || amount < 0) {
        errors.add('KDV tutarı sıfır veya pozitif bir sayı olmalıdır.');
      } else if (rate == 0 && amount != 0) {
        errors.add('%0 KDV oranında KDV tutarı 0 olmalıdır.');
      }
    }
    return errors;
  }
}
