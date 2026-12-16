// Keep filesystem checks asynchronous to avoid blocking capture and rendering.
// ignore_for_file: avoid_slow_async_io

import 'dart:async';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:fis_app_flutter/app/services/quick_scan_api.dart';
import 'package:fis_app_flutter/app/services/quick_scan_queue.dart';
import 'package:fis_app_flutter/app/services/quick_scan_store.dart';
import 'package:fis_app_flutter/model/quick_scan.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

QuickJob job(
  String id, {
  String? client,
  String state = 'READY',
  String? receipt,
  String processing = 'PENDING',
  String export = 'NOT_EXPORTED',
  bool retry = false,
}) => QuickJob({
  'jobId': id,
  'clientScanId': client,
  'scanMode': 'QUICK',
  'autoExport': true,
  'queueState': state,
  'currentStage': 'QUEUED',
  'receiptId': receipt,
  'canRetry': retry,
  'processingStatus': processing,
  if (receipt != null)
    'receiptStatus': {
      'processingStatus': processing,
      'exportStatus': export,
      'canExport': true,
    },
});

class FakeGateway implements QuickScanGateway {
  bool connected = true;
  bool cancelled = false;
  bool confirmed = false;
  int uploads = 0;
  int submits = 0;
  int polls = 0;
  int receiptReads = 0;
  int retries = 0;
  int activeUploads = 0;
  int maxUploads = 0;
  int submitFailures = 0;
  bool expireUpload = false;
  final Map<String, QuickJob> accepted = {};
  final Map<String, QuickJob> results = {};
  Completer<void>? uploadGate;
  void Function()? onUploadStarted;
  int? failureStatus;
  @override
  Future<bool> online() async => connected;
  @override
  void cancel() {
    cancelled = true;
  }

  @override
  Future<String> upload(
    LocalScan scan,
    String path,
    Future<void> Function(String) checkpointKey,
  ) async {
    uploads++;
    activeUploads++;
    if (activeUploads > maxUploads) maxUploads = activeUploads;
    onUploadStarted?.call();
    try {
      await checkpointKey('receipts/${scan.userId}/${scan.clientScanId}.jpg');
      await uploadGate?.future;
      if (expireUpload) {
        expireUpload = false;
        throw ExpiredScanUpload();
      }
      if (failureStatus != null) {
        throw DioException(
          requestOptions: RequestOptions(),
          response: Response<dynamic>(
            requestOptions: RequestOptions(),
            statusCode: failureStatus,
          ),
        );
      }
      return scan.imageKey!;
    } finally {
      activeUploads--;
    }
  }

  @override
  Future<QuickJob> submit(LocalScan scan) async {
    submits++;
    final acceptedJob = accepted.putIfAbsent(
      scan.clientScanId,
      () => job('job-${scan.clientScanId}', client: scan.clientScanId),
    );
    if (submitFailures-- > 0) {
      throw DioException(
        requestOptions: RequestOptions(),
        type: DioExceptionType.receiveTimeout,
      );
    }
    return acceptedJob;
  }

  @override
  Future<QuickJob> getJob(String id) async {
    polls++;
    return results[id] ?? accepted.values.firstWhere((j) => j.id == id);
  }

  @override
  Future<List<QuickJob>> listJobs(int page) async =>
      page == 1 ? [...accepted.values] : [];
  @override
  Future<QuickJob> retryJob(String id) async {
    retries++;
    return job(id);
  }

  @override
  Future<bool> receiptConfirmed(String id) async {
    receiptReads++;
    return confirmed;
  }
}

class BrokenStore extends QuickScanStore {
  BrokenStore(super.directory);
  @override
  Future<String> capture(String id, String sourcePath) async =>
      throw const FileSystemException('No space left');
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory directory;
  late QuickScanStore store;
  late File source;
  late FakeGateway gateway;
  late QuickScanQueue queue;
  var prepared = 0;
  QuickScanQueue createQueue({int workers = 1}) => QuickScanQueue(
    config: QuickScanConfig(automatic: false, workers: workers),
    prepare: (original, target) async {
      prepared++;
      await File(original).copy(target);
      return target;
    },
  );
  setUp(() async {
    directory = await Directory.systemTemp.createTemp('quick_scan_test');
    store = QuickScanStore(await Directory('${directory.path}/owner').create());
    source = await File('${directory.path}/camera.jpg')
        .writeAsBytes([255, 216, 255, 1]);
    gateway = FakeGateway();
    prepared = 0;
    queue = createQueue();
    await queue.attach('owner', store, gateway);
  });
  tearDown(() async {
    queue.dispose();
    await directory.delete(recursive: true);
  });

  QuickJob discardedJob(String id, String client) => QuickJob({
    'jobId': id,
    'clientScanId': client,
    'status': 'done',
    'queueState': 'DONE',
    'discarded': true,
    'documentType': 'information_slip',
    'discardReason': 'INFORMATION_SLIP',
    'discardMessage': 'Bilgi fişi elendi.',
    'processingStatus': 'REJECTED',
    // A discard must win even over contradictory legacy fields.
    'canRetry': true,
    'needsReview': true,
    'receiptId': 'must-not-read',
  });

  test('discard persists across restart without retry or deleting gallery original', () async {
    final scan = await queue.capture(source.path, 'session');
    gateway.accepted[scan.clientScanId] = discardedJob(
      'discard',
      scan.clientScanId,
    );
    await queue.tick(schedule: false);
    expect(scan.status, LocalScanStatus.discarded);
    expect(scan.runnable, isFalse);
    expect(scan.canRetryDelivery, isFalse);
    expect(scan.nextRetryAt, isNull);
    expect(scan.receiptId, isNull);
    expect(scan.cleaned, isTrue);
    expect(await File(scan.originalImagePath).exists(), isFalse);
    expect(await source.exists(), isTrue);
    expect(gateway.receiptReads, 0);
    expect(gateway.polls, 0);
    queue.dispose();
    queue = createQueue();
    await queue.attach('owner', store, gateway);
    final restored = queue.records.single;
    expect(restored.discarded, isTrue);
    expect(restored.status, LocalScanStatus.discarded);
    expect(restored.discardMessage, 'Bilgi fişi elendi.');
    await queue.retryLocal(restored);
    await queue.retryBackend(job('discard', state: 'DEAD', retry: true));
    await queue.tick(schedule: false);
    expect(gateway.uploads, 1);
    expect(gateway.submits, 1);
    expect(gateway.polls, 0);
    expect(gateway.retries, 0);
    expect(await source.exists(), isTrue);
  });

  test(
    'polling discard stops only that photo while another photo completes',
    () async {
      queue.dispose();
      queue = createQueue(workers: 2);
      await queue.attach('owner', store, gateway);
      final first = await queue.capture(source.path, 'session');
      final second = await queue.capture(source.path, 'session');
      final firstId = 'job-${first.clientScanId}';
      gateway.results[firstId] = discardedJob(firstId, first.clientScanId);
      final secondId = 'job-${second.clientScanId}';
      gateway.results[secondId] = job(
        secondId,
        state: 'DONE',
        receipt: 'valid',
        processing: 'COMPLETED',
      );
      await queue.tick(schedule: false);
      expect(first.discarded, isTrue);
      expect(second.discarded, isFalse);
      expect(second.receiptId, 'valid');
      expect(gateway.submits, 2);
      expect(gateway.polls, 2);
      queue.dispose();
      queue = createQueue();
      await queue.attach('owner', store, gateway);
      await queue.tick(schedule: false);
      expect(gateway.uploads, 2);
      expect(gateway.submits, 2);
      expect(gateway.polls, 2);
    },
  );

  test('job list discard reconciles captured scan and remains sticky on stale refresh', () async {
    final scan = await queue.capture(source.path, 'session');
    gateway.accepted[scan.clientScanId] = discardedJob(
      'listed',
      scan.clientScanId,
    );
    await queue.refreshJobs();
    expect(scan.status, LocalScanStatus.discarded);
    gateway.accepted[scan.clientScanId] = job(
      'listed',
      client: scan.clientScanId,
      state: 'DEAD',
      retry: true,
    );
    await queue.refreshJobs();
    expect(scan.discarded, isTrue);
    await queue.retryBackend(gateway.accepted[scan.clientScanId]!);
    await queue.tick(schedule: false);
    expect(gateway.uploads, 0);
    expect(gateway.submits, 0);
    expect(gateway.retries, 0);
  });

  for (final count in [1, 10, 30]) {
    test(
      '$count captures persist independently and camera exit does not remove them',
      () async {
        for (var i = 0; i < count; i++) {
          await queue.capture(source.path, 'session');
        }
        expect(queue.records.length, count);
        expect((await store.load('owner')).length, count);
        expect(queue.records.map((s) => s.clientScanId).toSet().length, count);
        for (var i = 0; i < count; i++) {
          await queue.tick(schedule: false);
        }
        expect(queue.records.every((s) => s.delivered), isTrue);
        expect(gateway.accepted.length, count);
      },
    );
  }
  test('capture during pending upload and concurrent tick cannot start duplicate workers', () async {
    gateway.uploadGate = Completer<void>();
    await queue.capture(source.path, 'session');
    final running = queue.tick(schedule: false);
    await Future<void>.delayed(const Duration(milliseconds: 20));
    await queue.capture(source.path, 'session');
    await queue.tick(schedule: false);
    expect(queue.records.length, 2);
    expect(gateway.uploads, 1);
    gateway.uploadGate!.complete();
    await running;
    expect(gateway.maxUploads, 1);
  });
  test('concurrent capture is guarded before disk I/O', () async {
    final first = queue.capture(source.path, 'session');
    await expectLater(queue.capture(source.path, 'session'), throwsStateError);
    await first;
    expect(queue.records.length, 1);
  });
  test(
    'offline capture and restart resume without spending retry attempts',
    () async {
      gateway.connected = false;
      final scan = await queue.capture(source.path, 'session');
      await queue.tick(schedule: false);
      expect(scan.attemptCount, 0);
      queue.dispose();
      queue = createQueue();
      gateway.connected = true;
      await queue.attach('owner', store, gateway);
      await queue.tick(schedule: false);
      expect(queue.records.single.clientScanId, scan.clientScanId);
      expect(queue.records.single.delivered, isTrue);
    },
  );
  test('lost job response uses same ID and key without another upload or analysis job', () async {
    gateway.submitFailures = 1;
    final scan = await queue.capture(source.path, 'session');
    await queue.tick(schedule: false);
    expect(scan.status, LocalScanStatus.retryWaiting);
    final key = scan.imageKey;
    queue.dispose();
    queue = createQueue();
    await queue.attach('owner', store, gateway);
    queue.records.single.nextRetryAt = DateTime.now().subtract(
      const Duration(seconds: 1),
    );
    await queue.tick(schedule: false);
    expect(queue.records.single.imageKey, key);
    expect(gateway.uploads, 1);
    expect(gateway.accepted.length, 1);
    expect(gateway.submits, 2);
    expect(prepared, 1);
  });
  for (final state in [
    LocalScanStatus.preparingImage,
    LocalScanStatus.uploading,
    LocalScanStatus.submittingJob,
  ]) {
    test('restart resumes checkpoint ${state.name}', () async {
      final scan = await queue.capture(source.path, 'session');
      scan.status = state;
      if (state == LocalScanStatus.submittingJob) {
        scan
          ..imageKey = 'receipts/owner/existing.jpg'
          ..uploadConfirmed = true;
      }
      await store.save(scan);
      queue.dispose();
      queue = createQueue();
      await queue.attach('owner', store, gateway);
      await queue.tick(schedule: false);
      expect(queue.records.single.delivered, isTrue);
      expect(gateway.uploads, state == LocalScanStatus.submittingJob ? 0 : 1);
    });
  }
  test(
    'missing original is a visible failure, not successful delivery',
    () async {
      final scan = await queue.capture(source.path, 'session');
      await File(scan.originalImagePath).delete();
      queue.dispose();
      queue = createQueue();
      await queue.attach('owner', store, gateway);
      expect(queue.records.single.errorCode, 'LOCAL_FILE_MISSING');
      await queue.tick(schedule: false);
      expect(gateway.uploads, 0);
    },
  );
  test('storage failure never reports capture success', () async {
    queue.dispose();
    queue = createQueue();
    await queue.attach('owner', BrokenStore(store.directory), gateway);
    await expectLater(
      queue.capture(source.path, 'session'),
      throwsA(isA<FileSystemException>()),
    );
    expect(queue.records, isEmpty);
  });
  test('worker concurrency capped at two', () async {
    queue.dispose();
    queue = createQueue(workers: 10);
    await queue.attach('owner', store, gateway);
    for (var i = 0; i < 10; i++) {
      await queue.capture(source.path, 'session');
    }
    gateway.uploadGate = Completer<void>();
    final twoUploadsStarted = Completer<void>();
    gateway.onUploadStarted = () {
      if (gateway.activeUploads == 2 && !twoUploadsStarted.isCompleted) {
        twoUploadsStarted.complete();
      }
    };
    final running = queue.tick(schedule: false);
    try {
      await twoUploadsStarted.future.timeout(const Duration(seconds: 10));
      expect(gateway.maxUploads, 2);
    } finally {
      gateway.uploadGate!.complete();
      await running;
    }
    expect(gateway.submits, 2);
  });
  test('terminal receipt is verified before local cleanup and terminal jobs stop polling', () async {
    final scan = await queue.capture(source.path, 'session');
    await queue.tick(schedule: false);
    scan.job = job(
      scan.backendJobId!,
      state: 'DONE',
      receipt: 'receipt',
      processing: 'COMPLETED',
      export: 'EXPORTED',
    );
    await store.save(scan);
    queue.dispose();
    queue = createQueue();
    await queue.attach('owner', store, gateway);
    await queue.tick(schedule: false);
    expect(await File(scan.originalImagePath).exists(), isTrue);
    gateway.confirmed = true;
    queue
      ..didChangeAppLifecycleState(AppLifecycleState.paused)
      ..didChangeAppLifecycleState(AppLifecycleState.resumed);
    await queue.tick(schedule: false);
    expect(await File(scan.originalImagePath).exists(), isFalse);
    expect(gateway.polls, 1); // first delivery only; terminal is not repolled
  });
  test('review without Receipt retains original', () async {
    final scan = await queue.capture(source.path, 'session');
    await queue.tick(schedule: false);
    scan.job = job(
      scan.backendJobId!,
      state: 'DONE',
      processing: 'REVIEW_REQUIRED',
    );
    await store.save(scan);
    queue.dispose();
    queue = createQueue();
    await queue.attach('owner', store, gateway);
    gateway.confirmed = true;
    await queue.tick(schedule: false);
    expect(await File(scan.originalImagePath).exists(), isTrue);
  });
  test('logout cancels gateway and hides owner data; other user cannot capture old photo', () async {
    await queue.capture(source.path, 'session');
    queue.detach();
    expect(gateway.cancelled, isTrue);
    expect(queue.records, isEmpty);
    final otherStore = QuickScanStore(
      await Directory('${directory.path}/other').create(),
    );
    await queue.attach('other', otherStore, FakeGateway());
    await expectLater(
      queue.capture(source.path, 'session', expectedOwner: 'owner'),
      throwsStateError,
    );
    expect(queue.records, isEmpty);
    expect((await store.load('owner')).length, 1);
  });
  test('lifecycle pauses worker and resumes pending delivery', () async {
    await queue.capture(source.path, 'session');
    queue.didChangeAppLifecycleState(AppLifecycleState.paused);
    await queue.tick(schedule: false);
    expect(gateway.uploads, 0);
    queue.didChangeAppLifecycleState(AppLifecycleState.resumed);
    await queue.tick(schedule: false);
    expect(gateway.uploads, 1);
  });
  for (final status in [400, 401, 403, 409]) {
    test('HTTP $status is not automatically retried', () async {
      gateway.failureStatus = status;
      await queue.capture(source.path, 'session');
      await queue.tick(schedule: false);
      await queue.tick(schedule: false);
      expect(gateway.uploads, 1);
      expect(queue.records.single.status, LocalScanStatus.failed);
    });
  }
  test('transient delivery stops after three active attempts and allows explicit retry', () async {
    gateway.submitFailures = 10;
    final scan = await queue.capture(source.path, 'session');
    for (var i = 0; i < 3; i++) {
      scan.nextRetryAt = null;
      await queue.tick(schedule: false);
    }
    expect(scan.attemptCount, 3);
    expect(scan.status, LocalScanStatus.failed);
    expect(scan.canRetryDelivery, isTrue);
    await queue.tick(schedule: false);
    expect(gateway.submits, 3);
    gateway.submitFailures = 0;
    await queue.retryLocal(scan);
    await queue.tick(schedule: false);
    expect(scan.delivered, isTrue);
    expect(gateway.uploads, 1);
    expect(gateway.accepted.length, 1);
  });
  test(
    'expired signed upload renews safely and retains reserved key',
    () async {
      gateway.expireUpload = true;
      final scan = await queue.capture(source.path, 'session');
      await queue.tick(schedule: false);
      final reserved = scan.imageKey;
      expect(scan.status, LocalScanStatus.retryWaiting);
      scan.nextRetryAt = null;
      await queue.tick(schedule: false);
      expect(scan.imageKey, reserved);
      expect(scan.delivered, isTrue);
      expect(prepared, 1);
    },
  );
  test('quota or account rejection needs explicit correction, never automatic retry', () async {
    gateway.failureStatus = 403;
    final scan = await queue.capture(source.path, 'session');
    await queue.tick(schedule: false);
    expect(scan.needsAccountCorrection, isTrue);
    gateway.failureStatus = null;
    await queue.retryLocal(scan);
    await queue.tick(schedule: false);
    expect(gateway.uploads, 1);
    await queue.retryLocal(scan, accountCorrected: true);
    await queue.tick(schedule: false);
    expect(scan.delivered, isTrue);
  });
  test('first atomic journal pending rename is recovered without creating a new ID', () async {
    final scan = await queue.capture(source.path, 'session');
    final path = store.recordPath(scan.clientScanId);
    await File(path).rename('$path.pending');
    queue.dispose();
    queue = createQueue();
    await queue.attach('owner', store, gateway);
    expect(queue.records.single.clientScanId, scan.clientScanId);
    await queue.tick(schedule: false);
    expect(queue.records.single.delivered, isTrue);
  });
  test('refresh reconciles a job by clientScanId before a lost acceptance response is replayed', () async {
    final scan = await queue.capture(source.path, 'session');
    gateway.accepted[scan.clientScanId] = job(
      'existing-job',
      client: scan.clientScanId,
    );
    await queue.refreshJobs();
    expect(scan.backendJobId, 'existing-job');
    await queue.tick(schedule: false);
    expect(gateway.submits, 0);
    expect(gateway.uploads, 0);
  });
  test('active backend auto-export blocks manual selection even if receipt canExport is true', () async {
    gateway.accepted['client'] = job(
      'job',
      client: 'client',
      state: 'RETRY',
      receipt: 'receipt',
      processing: 'COMPLETED',
    );
    await queue.refreshJobs();
    expect(queue.automaticReceiptIds, contains('receipt'));
    gateway.accepted['client'] = job(
      'job',
      client: 'client',
      state: 'DONE',
      receipt: 'receipt',
      processing: 'COMPLETED',
      export: 'EXPORTED',
    );
    await queue.refreshJobs();
    expect(queue.automaticReceiptIds, isEmpty);
  });
  test(
    'concurrent checkpoints serialize and keep the newest complete journal',
    () async {
      final scan = await queue.capture(source.path, 'session');
      scan.currentStage = 'FIRST';
      final first = store.save(scan);
      scan.currentStage = 'SECOND';
      final second = store.save(scan);
      await Future.wait([first, second]);
      expect((await store.load('owner')).single.currentStage, 'SECOND');
    },
  );
  test('disposing during upload does not leave a live worker or notify a disposed provider', () async {
    gateway.uploadGate = Completer<void>();
    await queue.capture(source.path, 'session');
    final running = queue.tick(schedule: false);
    await Future<void>.delayed(const Duration(milliseconds: 20));
    queue.dispose();
    gateway.uploadGate!.complete();
    await running;
    expect(queue.ready, isFalse);
    queue = createQueue();
  });
  test('actual backend items envelope clears refresh warning and keeps local photos', () async {
    final scan = await queue.capture(source.path, 'session');
    final dio = Dio();
    dio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (request, handler) {
          handler.resolve(
            Response<dynamic>(
              requestOptions: request,
              data: {
                'status': 'success',
                'page': 1,
                'limit': 100,
                'total': 0,
                'items': <dynamic>[],
              },
            ),
          );
        },
      ),
    );
    try {
      await queue.attach('owner', store, QuickScanApi('token', dio: dio));
      queue.message =
          'Backend işlemleri yenilenemedi. Yerel kayıtlar korunuyor.';
      await queue.refreshJobs();
      expect(queue.message, isNull);
      expect(queue.ready, isTrue);
      expect(queue.canCapture, isTrue);
      expect(queue.records.single.clientScanId, scan.clientScanId);
      expect(File(scan.originalImagePath).existsSync(), isTrue);
    } finally {
      dio.close();
    }
  });
  test(
    'retry delay honors Retry-After seconds/date and exponential bounds',
    () {
      final now = DateTime.utc(2026, 12);
      expect(
        QuickScanQueue.retryDelay(1, '120', now: now, jitterMs: 0),
        const Duration(seconds: 120),
      );
      expect(
        QuickScanQueue.retryDelay(
          1,
          HttpDate.format(now.add(const Duration(minutes: 3))),
          now: now,
          jitterMs: 0,
        ),
        const Duration(minutes: 3),
      );
      expect(
        QuickScanQueue.retryDelay(1, null, jitterMs: 0),
        const Duration(seconds: 4),
      );
      expect(
        QuickScanQueue.retryDelay(2, null, jitterMs: 500),
        const Duration(milliseconds: 8500),
      );
    },
  );
  test('session counters reflect backend export, review and local state', () {
    LocalScan scan() => LocalScan(
      clientScanId: newScanId(),
      scanSessionId: 's',
      userId: 'u',
      originalImagePath: 'p',
    );
    final exported = scan()
      ..backendJobId = 'j'
      ..job = job(
        'j',
        state: 'DONE',
        receipt: 'r',
        processing: 'COMPLETED',
        export: 'EXPORTED',
      );
    final review = scan()
      ..job = job('j', state: 'DONE', processing: 'REVIEW_REQUIRED');
    final counts = ScanSessionCounts([scan(), exported, review]);
    expect(
      [counts.total, counts.preparing, counts.exported, counts.review],
      [3, 1, 1, 1],
    );
  });
}
