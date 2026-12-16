// File checks stay asynchronous so image inspection does not block rendering.
// ignore_for_file: avoid_slow_async_io

import 'dart:async';
import 'dart:io';

import 'package:fis_app_flutter/app/services/quick_scan_queue.dart';
import 'package:fis_app_flutter/feature/page/quick_scan_page.dart';
import 'package:fis_app_flutter/model/quick_scan.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

/// Delivery records, backend jobs and financial receipts stay distinct.
class ReceiptJobsDialog extends StatefulWidget {
  const ReceiptJobsDialog({super.key});
  @override
  State<ReceiptJobsDialog> createState() => _ReceiptJobsDialogState();
}

class _ReceiptJobsDialogState extends State<ReceiptJobsDialog> {
  bool _loading = false;
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _refresh());
  }

  Future<void> _refresh() async {
    if (_loading) return;
    setState(() => _loading = true);
    final queue = context.read<QuickScanQueue>();
    await queue.connect();
    await queue.refreshJobs();
    if (mounted) setState(() => _loading = false);
  }

  Future<void> _action(Future<void> Function() action) async {
    try {
      await action();
    } on Exception {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('İşlem uygulanamadı. Güncel durumu yenileyin.'),
          ),
        );
      }
    }
  }

  Future<void> _inspect(LocalScan scan) async {
    final exists = await File(scan.originalImagePath).exists();
    if (!mounted) return;
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Orijinal fiş görseli'),
        content: SizedBox(
          width: 480,
          height: 400,
          child: exists
              ? InteractiveViewer(
                  maxScale: 8,
                  child: Image.file(File(scan.originalImagePath)),
                )
              : const Text(
                  'Lokal görsel bulunamadı. Fişi yeniden çekin.',
                ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Kapat'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final queue = context.watch<QuickScanQueue>();
    // A job belongs to its one local record; once a real Receipt exists its
    // financial status is shown in Fişler, rather than another placeholder row.
    final linkedIds = queue.records
        .map((s) => s.backendJobId)
        .whereType<String>()
        .toSet();
    final linkedClients = queue.records.map((s) => s.clientScanId).toSet();
    final visibleJobIds = <String>{};
    final local = queue.records
        .where(
          (s) =>
              s.receiptId == null &&
              (s.backendJobId == null || visibleJobIds.add(s.backendJobId!)),
        )
        .toList()
        .reversed;
    final remote = queue.jobs.where(
      (j) =>
          j.receiptId == null &&
          !linkedIds.contains(j.id) &&
          !linkedClients.contains(j.clientScanId),
    );
    return AlertDialog(
      title: const Text('İşlemler'),
      content: SizedBox(
        width: 520,
        height: 420,
        child: ListView(
          children: [
            const Text(
              'Teslim bekleyen fotoğraflar ve henüz fişe dönüşmeyen işler. Kaydedilen fişler ana listededir.',
            ),
            if (_loading) const LinearProgressIndicator(),
            if (queue.message != null) Text(queue.message!),
            if (local.isEmpty && remote.isEmpty && !_loading)
              const Padding(
                padding: EdgeInsets.all(16),
                child: Text('Bekleyen işlem bulunamadı.'),
              ),
            for (final scan in local)
              Card(
                child: Column(
                  children: [
                    ListTile(
                      leading: Icon(
                        scan.delivered
                            ? Icons.cloud_outlined
                            : Icons.phone_android,
                      ),
                      title: Text(scan.label),
                      subtitle: Text(
                        [
                          '${scan.createdAt.day}.${scan.createdAt.month} ${scan.createdAt.hour.toString().padLeft(2, '0')}:${scan.createdAt.minute.toString().padLeft(2, '0')}',
                          if (scan.discarded) scan.discardMessage,
                          if (!scan.discarded && scan.errorMessage != null)
                            scan.errorMessage!,
                          if (scan.job?.errorMessage != null)
                            scan.job!.errorMessage!,
                          if (scan.currentStage == 'SUBMITTING_JOB' &&
                              !scan.delivered)
                            'Teslim sonucu belirsizse aynı tarama kimliğiyle doğrulanır.',
                        ].join('\n'),
                      ),
                    ),
                    Wrap(
                      spacing: 4,
                      children: [
                        if (!scan.discarded && !scan.cleaned)
                          TextButton(
                            onPressed: () => _inspect(scan),
                            child: const Text('Görseli incele'),
                          ),
                        if (!scan.discarded &&
                            !scan.delivered &&
                            scan.status == LocalScanStatus.failed &&
                            scan.canRetryDelivery)
                          TextButton(
                            onPressed: () =>
                                _action(() => queue.retryLocal(scan)),
                            child: const Text('Teslimi tekrar dene'),
                          ),
                        if (!scan.discarded &&
                            (scan.status == LocalScanStatus.reviewRequired ||
                                scan.errorCode == 'LOCAL_FILE_MISSING' ||
                                (scan.job?.review ?? false)))
                          TextButton(
                            onPressed: () async {
                              final gallery = await Navigator.of(context)
                                  .push<bool>(
                                    MaterialPageRoute(
                                      builder: (_) => const QuickScanPage(),
                                    ),
                                  );
                              if (context.mounted && (gallery ?? false)) {
                                Navigator.pop(context);
                              }
                            },
                            child: const Text('Yeniden çek'),
                          ),
                        if (!scan.discarded && scan.needsAccountCorrection)
                          TextButton(
                            onPressed: () => _action(
                              () => queue.retryLocal(
                                scan,
                                accountCorrected: true,
                              ),
                            ),
                            child: const Text(
                              'Hesap engelini giderdim, tekrar dene',
                            ),
                          ),
                        if (scan.job?.canRetry ?? false)
                          TextButton(
                            onPressed: () =>
                                _action(() => queue.retryBackend(scan.job!)),
                            child: const Text('İşlemeyi tekrar dene'),
                          ),
                      ],
                    ),
                  ],
                ),
              ),
            for (final job in remote)
              ListTile(
                leading: const Icon(Icons.cloud_outlined),
                title: Text(job.label),
                subtitle: job.discarded
                    ? Text(job.discardMessage)
                    : job.errorMessage == null
                    ? null
                    : Text(job.errorMessage!),
                trailing: job.canRetry
                    ? IconButton(
                        tooltip: 'Backend işlemini tekrar dene',
                        onPressed: () => _action(() => queue.retryBackend(job)),
                        icon: const Icon(Icons.refresh),
                      )
                    : null,
              ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: _loading ? null : _refresh,
          child: const Text('Yenile'),
        ),
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Kapat'),
        ),
      ],
    );
  }
}
