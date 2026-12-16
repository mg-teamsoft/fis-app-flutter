import 'package:fis_app_flutter/model/quick_scan.dart';
import 'package:material_ui/material_ui.dart';

/// Session counters use the same local/backend state as queue tracking.
class QuickScanStats extends StatelessWidget {
  const QuickScanStats({required this.counts, super.key});
  final ScanSessionCounts counts;

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final stats = [
      (title: 'Çekilen', value: counts.total, palette: Colors.blueGrey),
      (
        title: 'İşleniyor',
        value: counts.preparing + counts.waiting + counts.processing,
        palette: Colors.blue,
      ),
      (
        title: "Excel'e Aktarıldı",
        value: counts.exported,
        palette: Colors.green,
      ),
      (title: 'Hata', value: counts.failed, palette: Colors.red),
      (title: 'Kontrol Gerekli', value: counts.review, palette: Colors.amber),
    ];
    final scaler = MediaQuery.textScalerOf(context);
    final headerHeight = scaler.scale(12) * 1.3 * 2;
    final height = headerHeight + scaler.scale(24) * 1.3 + 28;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (var i = 0; i < stats.length; i++) ...[
          if (i > 0) const SizedBox(width: 8),
          Expanded(
            child: SizedBox(
              height: height,
              child: Semantics(
                container: true,
                label: '${stats[i].title}: ${stats[i].value}',
                child: ExcludeSemantics(
                  child: Card(
                    margin: EdgeInsets.zero,
                    elevation: 0,
                    color: dark
                        ? stats[i].palette.shade800
                        : stats[i].palette.shade700,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                      side: BorderSide(
                        color: dark
                            ? stats[i].palette.shade200
                            : stats[i].palette.shade700,
                        width: 1.2,
                      ),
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
                                  stats[i].title,
                                  textAlign: TextAlign.center,
                                  maxLines: 2,
                                  style: TextStyle(
                                    fontSize: 12,
                                    height: 1.3,
                                    fontWeight: FontWeight.w600,
                                    color: stats[i].palette == Colors.amber
                                        ? Colors.black87
                                        : Colors.white,
                                  ),
                                ),
                              ),
                            ),
                          ),
                          Text(
                            '${stats[i].value}',
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              fontSize: 24,
                              height: 1.3,
                              fontWeight: FontWeight.w800,
                              color: stats[i].palette == Colors.amber
                                  ? Colors.black87
                                  : Colors.white,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ],
    );
  }
}
