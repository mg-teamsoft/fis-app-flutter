import 'package:fis_app_flutter/app/services/api_client.dart';
import 'package:fis_app_flutter/model/receipt_status.dart';
import 'package:flutter/material.dart';

/// Jobs remain separate from saved receipts and never carry export selection.
class ReceiptJobsDialog extends StatefulWidget {
  const ReceiptJobsDialog({super.key});
  @override
  State<ReceiptJobsDialog> createState() => _ReceiptJobsDialogState();
}

class _ReceiptJobsDialogState extends State<ReceiptJobsDialog> {
  late Future<List<Map<String, dynamic>>> _future = _load();
  Future<List<Map<String, dynamic>>> _load() async {
    final response = await ApiClient().dio.get<dynamic>('/api/job');
    final dynamic data = response.data;
    final dynamic jobs = data is List
        ? data
        : data is Map
            ? data['jobs']
            : null;
    if (jobs is! List) throw const FormatException('İş listesi okunamadı.');
    return jobs.whereType<Map<String, dynamic>>().toList();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: const Text('OCR işlemleri'),
        content: SizedBox(
          width: 480,
          height: 360,
          child: FutureBuilder<List<Map<String, dynamic>>>(
            future: _future,
            builder: (context, snapshot) {
              if (snapshot.hasError) {
                return const Text(
                  'İşlem listesi yüklenemedi. Yenilemeyi deneyin.',
                );
              }
              if (!snapshot.hasData) {
                return const Center(child: CircularProgressIndicator());
              }
              final jobs = snapshot.data!;
              if (jobs.isEmpty) return const Text('OCR işlemi bulunamadı.');
              return ListView(
                children: [
                  const Text(
                    'Tarama işlemleri kaydedilmiş fişlerden ayrıdır. Excel aktarımı için Fişler listesini kullanın.',
                  ),
                  for (final job in jobs)
                    Builder(
                      builder: (context) {
                        final state = ReceiptStatus.fromJson(job);
                        final legacy = switch (job['status']) {
                          'queued' => 'Bekliyor',
                          'processing' => 'İşleniyor',
                          'error' || 'failed' => 'İşleme hatası',
                          _ => 'Kontrol gerekli',
                        };
                        return ListTile(
                          leading: const Icon(Icons.document_scanner_outlined),
                          title: Text(
                            state.processingStatus == null
                                ? legacy
                                : state.processingLabel,
                          ),
                          subtitle: state.processingError == null
                              ? null
                              : Text(state.processingError!.userMessage),
                        );
                      },
                    ),
                ],
              );
            },
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => setState(() => _future = _load()),
            child: const Text('Yenile'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Kapat'),
          ),
        ],
      );
}
