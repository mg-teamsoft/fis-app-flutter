import 'package:fis_app_flutter/model/quick_scan.dart';
import 'package:flutter/material.dart';

/// Session counters use the same local/backend state as queue tracking.
class QuickScanStats extends StatelessWidget {
  const QuickScanStats({required this.counts, super.key});
  final ScanSessionCounts counts;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final stats = [
      (title: 'Çekilen', value: counts.total, color: colors.primary),
      (title: 'Hazırlanıyor', value: counts.preparing, color: colors.onSurface),
      (
        title: 'Yükleme bekliyor',
        value: counts.waiting,
        color: colors.onSurface
      ),
      (title: 'İşleniyor', value: counts.processing, color: colors.primary),
      (
        title: "Excel'e Aktarıldı",
        value: counts.exported,
        color: Colors.green.shade700
      ),
      if (counts.failed > 0)
        (title: 'Hata', value: counts.failed, color: colors.error),
      if (counts.review > 0)
        (
          title: 'Kontrol Gerekli',
          value: counts.review,
          color: colors.tertiary
        ),
    ];
    final scaler = MediaQuery.textScalerOf(context);
    final headerHeight = scaler.scale(12) * 1.3 * 2;
    final height = headerHeight + scaler.scale(24) * 1.3 + 28;
    return LayoutBuilder(
      builder: (context, constraints) {
        const spacing = 8.0;
        final width = (constraints.maxWidth - spacing * 4) / 5;
        return Wrap(
          spacing: spacing,
          runSpacing: spacing,
          children: [
            for (final stat in stats)
              SizedBox(
                width: width,
                height: height,
                child: Semantics(
                  container: true,
                  label: '${stat.title}: ${stat.value}',
                  child: ExcludeSemantics(
                    child: Card(
                      margin: EdgeInsets.zero,
                      elevation: 0,
                      color: colors.surfaceContainerLow,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                        side: BorderSide(color: stat.color, width: 1.2),
                      ),
                      child: Padding(
                        padding: const EdgeInsets.all(6),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            SizedBox(
                              height: headerHeight,
                              child: FittedBox(
                                fit: BoxFit.scaleDown,
                                child: SizedBox(
                                  width: 90,
                                  child: Text(
                                    stat.title,
                                    textAlign: TextAlign.center,
                                    maxLines: 2,
                                    style: TextStyle(
                                      fontSize: 12,
                                      height: 1.3,
                                      fontWeight: FontWeight.w600,
                                      color: colors.onSurfaceVariant,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                            Text(
                              '${stat.value}',
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                fontSize: 24,
                                height: 1.3,
                                fontWeight: FontWeight.w800,
                                color: stat.color,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
          ],
        );
      },
    );
  }
}
