import 'package:fis_app_flutter/model/receipt_status.dart';
import 'package:flutter/material.dart';

class ReceiptStatusBadges extends StatelessWidget {
  const ReceiptStatusBadges({required this.state, super.key});
  final ReceiptStatus state;
  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    Widget badge(String text, IconData icon, {bool error = false}) => Chip(
          avatar: Icon(
            icon,
            size: 16,
            color: error ? colors.error : colors.primary,
          ),
          label: Text(text, style: const TextStyle(fontSize: 11)),
          visualDensity: VisualDensity.compact,
        );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          spacing: 4,
          children: [
            badge(
              state.processingLabel,
              switch (state.processingStatus) {
                'COMPLETED' => Icons.check_circle_outline,
                'FAILED' => Icons.error_outline,
                'REVIEW_REQUIRED' => Icons.fact_check_outlined,
                _ => Icons.hourglass_top,
              },
              error: state.processingStatus == 'FAILED',
            ),
            badge(
              state.selectable && state.exportStatus == 'NOT_EXPORTED'
                  ? 'Aktarıma hazır'
                  : state.exportLabel,
              switch (state.exportStatus) {
                'EXPORTED' => Icons.task_alt,
                'FAILED' => Icons.error_outline,
                'UNKNOWN' => Icons.history,
                'OUTCOME_UNKNOWN' => Icons.help_outline,
                'EXPORTING' => Icons.hourglass_top,
                _ => Icons.table_view_outlined,
              },
              error: state.exportStatus == 'FAILED',
            ),
          ],
        ),
        if (state.processingError != null || state.exportError != null)
          TextButton.icon(
            icon: const Icon(Icons.info_outline, size: 16),
            label: const Text('Hata ayrıntıları'),
            onPressed: () => showDialog<void>(
              context: context,
              builder: (ctx) => AlertDialog(
                title: const Text('Fiş hata ayrıntıları'),
                content: Text(
                  [
                    if (state.processingError != null)
                      'İşleme: ${state.processingError!.userMessage}',
                    if (state.exportError != null)
                      'Excel aktarımı: ${state.exportError!.userMessage}',
                  ].join('\n\n'),
                ),
                actions: [
                  TextButton(
                    onPressed: () => Navigator.pop(ctx),
                    child: const Text('Kapat'),
                  ),
                ],
              ),
            ),
          ),
      ],
    );
  }
}
