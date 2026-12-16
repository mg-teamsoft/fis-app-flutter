// Keep filesystem checks asynchronous to avoid blocking capture and rendering.
// ignore_for_file: avoid_slow_async_io

import 'dart:async';
import 'dart:developer' as developer;
import 'dart:io';
import 'dart:math';

import 'package:dio/dio.dart';
import 'package:fis_app_flutter/app/services/api_client.dart';
import 'package:fis_app_flutter/app/services/quick_scan_api.dart';
import 'package:fis_app_flutter/app/services/quick_scan_store.dart';
import 'package:fis_app_flutter/app/services/receipt_image_service.dart';
import 'package:fis_app_flutter/app/services/user_service.dart';
import 'package:fis_app_flutter/model/quick_scan.dart';
import 'package:fis_app_flutter/model/receipt_status.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';

class QuickScanConfig {
  const QuickScanConfig({
    this.automatic = true,
    this.workers = 1,
    this.maxAttempts = 3,
    this.capacity = 100,
    this.pollInterval = const Duration(milliseconds: 2500),
  });
  // One image at a time is a deliberate native-memory bound. Both preparation
  // and upload concurrency are <= workers, and workers is capped at two.
  final bool automatic;
  final int workers;
  final int maxAttempts;
  final int capacity;
  final Duration pollInterval;
}

class QuickScanQueue extends ChangeNotifier with WidgetsBindingObserver {
  QuickScanQueue({
    this.config = const QuickScanConfig(),
    Future<String> Function(String source, String target)? prepare,
  }) : _prepare = prepare ?? _prepareImage;
  final QuickScanConfig config;
  final Future<String> Function(String source, String target) _prepare;
  static Future<String> _prepareImage(String source, String target) async {
    final file = await ReceiptImageService.prepare(
      XFile(source),
      outputPath: target,
      quickScan: true,
    );
    return file.path;
  }

  QuickScanStore? _store;
  QuickScanGateway? _gateway;
  String? _userId;
  String? get userId => _userId;
  final List<LocalScan> _records = [];
  List<LocalScan> get records => List.unmodifiable(_records);
  final Map<String, QuickJob> _remote = {};
  List<QuickJob> get jobs => List.unmodifiable(_remote.values);
  final Set<String> _busy = {};
  Timer? _timer;
  bool _ticking = false;
  bool _foreground = true;
  bool _capturing = false;
  bool _observing = false;
  bool _disposed = false;
  int _epoch = 0;
  int _pollCursor = 0;
  DateTime _nextPoll = DateTime.fromMillisecondsSinceEpoch(0);
  String? message;
  bool get ready => _store != null && _gateway != null;
  bool get canCapture =>
      ready &&
      !_capturing &&
      _records.where((s) => !s.delivered && !s.discarded).length <
          config.capacity;
  Set<String> get automaticReceiptIds => {
    for (final job in [
      ...jobs,
      ..._records.map((s) => s.job).whereType<QuickJob>(),
    ])
      if (job.autoExportActive && job.receiptId != null) job.receiptId!,
  };

  void observe() {
    if (_observing) return;
    _observing = true;
    WidgetsBinding.instance.addObserver(this);
    ApiClient().sessionRevision.addListener(_authChanged);
  }

  void _authChanged() {
    detach();
  }

  Future<void>? _connecting;
  Future<void> connect() =>
      _connecting ??= _connect().whenComplete(() => _connecting = null);
  Future<void> _connect() async {
    if (ready || _disposed) return;
    final revision = ApiClient().sessionRevision.value;
    final epoch = _epoch;
    var stage = 'SESSION';
    try {
      final token = await ApiClient().getValidToken();
      if (epoch != _epoch) return;
      if (token == null) {
        message = 'Tarama için yeniden giriş yapın. [SESSION_REQUIRED]';
        notifyListeners();
        return;
      }
      stage = 'OWNER_CACHE';
      var owner = await ApiClient().scanOwner(token);
      if (owner == null) {
        stage = 'USER_PROFILE';
        final user = await UserService().fetchCurrentUser();
        owner = user.id;
        if (owner.isEmpty) throw const FormatException('Missing user identity');
        if (epoch != _epoch) return;
        stage = 'OWNER_CACHE_WRITE';
        await ApiClient().rememberScanOwner(token, owner);
      }
      if (epoch != _epoch || token != await ApiClient().getValidToken()) return;
      stage = 'QUEUE_DIRECTORY';
      final store = await QuickScanStore.open(owner);
      stage = 'QUEUE_RECOVERY';
      await attach(
        owner,
        store,
        QuickScanApi(token),
        expectedEpoch: epoch,
      );
    } on Exception catch (error) {
      if (!_disposed && revision == ApiClient().sessionRevision.value) {
        if (ready) detach();
        message = initializationFailureMessage(stage, error);
        final profileStatus = error is UserProfileLoadException
            ? error.statusCode
            : null;
        final details =
            'quick_scan.init_failed stage=$stage type=${error.runtimeType} http=${profileStatus ?? "-"}';
        developer.log(details, name: 'quick_scan');
        debugPrint(details);
        notifyListeners();
      }
    }
  }

  static String initializationFailureMessage(String stage, Object error) {
    if (error is FormatException && stage == 'QUEUE_RECOVERY') {
      return 'Yerel tarama kayıtları okunamadı veya kullanıcı kapsamı doğrulanamadı. Görseller korunuyor. [QUEUE_DATA_INVALID]';
    }
    if (error is FileSystemException || stage == 'QUEUE_DIRECTORY') {
      return 'Tarama dosyaları için uygulama depolama alanına erişilemiyor. Boş alanı kontrol edin. [LOCAL_STORAGE]';
    }
    if (stage == 'USER_PROFILE') {
      final status = error is UserProfileLoadException
          ? error.statusCode
          : null;
      return 'Tarama için kullanıcı kimliği doğrulanamadı. ${status == null ? "Bağlantınızı ve hesap bilgilerinizi kontrol edin." : "Kullanıcı API yanıtı: HTTP $status."} [USER_PROFILE]';
    }
    if (error is PlatformException ||
        stage == 'OWNER_CACHE' ||
        stage == 'OWNER_CACHE_WRITE' ||
        stage == 'SESSION') {
      return 'Saklanan oturum veya kullanıcı kapsamına erişilemiyor. Yeniden giriş yapmayı deneyin. [SESSION_STORAGE]';
    }
    return 'Tarama kuyruğu başlatılamadı. Yerel kayıtlar korunuyor. [$stage]';
  }

  /// Also allows deterministic filesystem/network tests without native plugins.
  Future<void> attach(
    String userId,
    QuickScanStore store,
    QuickScanGateway gateway, {
    int? expectedEpoch,
  }) async {
    if (expectedEpoch != null && expectedEpoch != _epoch) {
      gateway.cancel();
      return;
    }
    detach();
    final epoch = _epoch;
    await _idle?.future;
    final loaded = await store.load(userId);
    if (epoch != _epoch) {
      gateway.cancel();
      return;
    }
    _userId = userId;
    _store = store;
    _gateway = gateway;
    _records.addAll(loaded);
    for (final scan in loaded) {
      // An accepted backend job can be reconciled even if its local image is
      // missing. Undelivered scans require the original checkpoint.
      if (scan.discarded) {
        await _recordJob(scan, scan.job, store);
        continue;
      }
      if (!scan.delivered &&
          !scan.uploadConfirmed &&
          !await File(scan.originalImagePath).exists()) {
        scan
          ..status = LocalScanStatus.failed
          ..errorCode = 'LOCAL_FILE_MISSING'
          ..errorMessage = 'Lokal görsel bulunamadı. Fişi yeniden çekin.';
        await store.save(scan);
      }
    }
    for (final scan in loaded.where(
      (s) => s.runnable && s.attemptCount >= config.maxAttempts,
    )) {
      scan
        ..status = LocalScanStatus.failed
        ..canRetryDelivery = true
        ..errorCode = 'LOCAL_DELIVERY_FAILED'
        ..errorMessage =
            'Teslim deneme sınırına ulaşıldı. Aynı kimlikle durumu doğrulayın.';
      await store.save(scan);
    }
    if (epoch != _epoch) return;
    message = null;
    notifyListeners();
    wake();
  }

  void detach() {
    _epoch++;
    _timer?.cancel();
    _gateway?.cancel();
    _gateway = null;
    _store = null;
    _userId = null;
    _records.clear();
    _remote.clear();
    message = null;
    _busy.clear();
    _nextPoll = DateTime.fromMillisecondsSinceEpoch(0);
    notifyListeners();
  }

  Future<LocalScan> capture(
    String sourcePath,
    String sessionId, {
    String? expectedOwner,
  }) async {
    if (expectedOwner != null && expectedOwner != _userId) {
      throw StateError('Oturum değişti');
    }
    if (!canCapture) {
      throw StateError(
        'Tarama kuyruğu hazır değil veya dolu. İşlemler bölümünü kontrol edin.',
      );
    }
    _capturing = true;
    final store = _store!;
    final owner = _userId!;
    final epoch = _epoch;
    try {
      final id = newScanId();
      final scan = LocalScan(
        clientScanId: id,
        scanSessionId: sessionId,
        userId: owner,
        originalImagePath: store.originalPath(id),
      );
      await store.save(scan);
      await store.capture(id, sourcePath);
      // Persist under captured owner even if logout happens during disk I/O.
      await store.save(scan);
      if (epoch != _epoch) {
        throw StateError(
          'Oturum değişti. Fotoğraf önceki hesabın kuyruğunda saklandı.',
        );
      }
      _records.add(scan);
      notifyListeners();
      wake();
      return scan;
    } on FileSystemException {
      throw const FileSystemException(
        'Fotoğraf kaydedilemedi. Cihazın boş depolama alanını kontrol edin.',
      );
    } finally {
      _capturing = false;
    }
  }

  void wake() {
    _timer?.cancel();
    if (!config.automatic || !ready || !_foreground) return;
    if (!_ticking) unawaited(tick());
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _foreground = state == AppLifecycleState.resumed;
    if (_foreground) {
      _nextPoll = DateTime.fromMillisecondsSinceEpoch(0);
      wake();
    } else {
      _timer?.cancel();
    }
  }

  Completer<void>? _idle;
  Future<void> tick({bool schedule = true}) async {
    if (_ticking || _refreshing || !ready || !_foreground) return;
    _ticking = true;
    _idle = Completer<void>();
    final epoch = _epoch;
    final gateway = _gateway!;
    final store = _store!;
    var reachable = false;
    try {
      // Probe reachability without consuming an upload attempt while offline.
      reachable = await gateway.online();
      if (!reachable || epoch != _epoch) return;
      final eligible = _records
          .where(
            (s) =>
                s.runnable &&
                !_busy.contains(s.clientScanId) &&
                (s.nextRetryAt == null ||
                    !s.nextRetryAt!.isAfter(DateTime.now())),
          )
          .take(config.workers.clamp(1, 2))
          .toList();
      await Future.wait(
        eligible.map((scan) => _deliver(scan, store, gateway, epoch)),
      );
      if (epoch == _epoch && !DateTime.now().isBefore(_nextPoll)) {
        await _poll(store, gateway, epoch);
      }
    } on Exception {
      if (epoch == _epoch) {
        message = 'İşlemler şu anda güncellenemedi. Yerel kayıtlar korunuyor.';
        notifyListeners();
      }
    } finally {
      _ticking = false;
      _idle?.complete();
      _idle = null;
      if (schedule && config.automatic && ready && _foreground) {
        final deliveries = _records.where((s) => s.runnable).toList();
        final tracking =
            _records.any(
              (s) =>
                  (s.discarded && !s.cleaned) ||
                  s.delivered &&
                      (s.job?.terminal != true ||
                          (!s.cleaned &&
                              s.receiptId != null &&
                              s.job?.receiptStatus.processingStatus ==
                                  'COMPLETED')),
            ) ||
            _remote.values.any((j) => !j.terminal);
        if (deliveries.isNotEmpty || tracking) {
          var delay = reachable
              ? const Duration(seconds: 2)
              : const Duration(seconds: 10);
          if (reachable && tracking) {
            final untilPoll = _nextPoll.difference(DateTime.now());
            delay = untilPoll < const Duration(milliseconds: 250)
                ? const Duration(milliseconds: 250)
                : untilPoll;
            if (deliveries.isNotEmpty && delay > const Duration(seconds: 2)) {
              delay = const Duration(seconds: 2);
            }
          }
          _timer = Timer(delay, wake);
        }
      }
    }
  }

  Future<void> _checkpoint(
    LocalScan scan,
    QuickScanStore store,
    LocalScanStatus state,
    String stage,
  ) async {
    scan
      ..status = state
      ..currentStage = stage
      ..updatedAt = DateTime.now();
    await store.save(scan);
    final event =
        'quick_scan.checkpoint scan=${scan.clientScanId} job=${scan.backendJobId ?? "-"} stage=$stage state=${state.name} attempt=${scan.attemptCount} code=${scan.errorCode ?? "-"}';
    developer.log(event, name: 'quick_scan');
    debugPrint(event);
    if (_userId == scan.userId) notifyListeners();
  }

  Future<void> _deliver(
    LocalScan scan,
    QuickScanStore store,
    QuickScanGateway gateway,
    int epoch,
  ) async {
    _busy.add(scan.clientScanId);
    final started = DateTime.now();
    try {
      if (!scan.uploadConfirmed &&
          !await File(scan.originalImagePath).exists()) {
        throw const FormatException('LOCAL_FILE_MISSING');
      }
      if (!scan.uploadConfirmed &&
          scan.imageKey != null &&
          (scan.processedImagePath == null ||
              !await File(scan.processedImagePath!).exists())) {
        throw const FormatException('PREPARED_IMAGE_MISSING');
      }
      if (!scan.uploadConfirmed &&
          (scan.processedImagePath == null ||
              !await File(scan.processedImagePath!).exists())) {
        await _checkpoint(
          scan,
          store,
          LocalScanStatus.preparingImage,
          'PREPARING_IMAGE',
        );
        scan.processedImagePath = await _prepare(
          scan.originalImagePath,
          store.processedPath(scan.clientScanId),
        );
        await _checkpoint(
          scan,
          store,
          LocalScanStatus.readyToUpload,
          'READY_TO_UPLOAD',
        );
      }
      if (epoch != _epoch || !_foreground) return;
      scan.attemptCount++;
      scan
        ..errorCode = null
        ..errorMessage = null
        ..nextRetryAt = null;
      if (!scan.uploadConfirmed) {
        await _checkpoint(scan, store, LocalScanStatus.uploading, 'UPLOADING');
        final key = await gateway.upload(scan, scan.processedImagePath!, (
          key,
        ) async {
          scan.imageKey = key;
          await store.save(scan);
        });
        scan
          ..imageKey = key
          ..uploadConfirmed = true;
        await _checkpoint(scan, store, LocalScanStatus.uploaded, 'UPLOADED');
      }
      if (epoch != _epoch || !_foreground) return;
      await _checkpoint(
        scan,
        store,
        LocalScanStatus.submittingJob,
        'SUBMITTING_JOB',
      );
      final job = await gateway.submit(scan);
      await _recordJob(scan, job, store);
    } on Exception catch (error) {
      // Cancelled work resumes from its last durable phase, under the same user.
      if (epoch != _epoch) return;
      if (error is DioException && error.type == DioExceptionType.cancel) {
        return;
      }
      final networkLost =
          error is DioException &&
          (error.type == DioExceptionType.connectionError ||
              error.error is SocketException);
      if (networkLost && !await gateway.online()) {
        scan
          ..attemptCount = max(0, scan.attemptCount - 1)
          ..nextRetryAt = DateTime.now().add(const Duration(seconds: 10));
        await _checkpoint(
          scan,
          store,
          LocalScanStatus.retryWaiting,
          scan.currentStage,
        );
        return;
      }
      final code = error is DioException && error.response?.data is Map
          ? (error.response!.data as Map)['code']?.toString()
          : null;
      final status = error is DioException ? error.response?.statusCode : null;
      final s3Upload =
          error is DioException &&
          error.requestOptions.extra['quickScanStage'] == 'S3_PUT';
      scan.errorCode =
          code ??
          (error is FormatException
              ? error.message
              : (s3Upload && status == 403
                    ? 'S3_UPLOAD_REJECTED'
                    : status == 401 || status == 403
                    ? 'ACCOUNT_BLOCKED'
                    : 'LOCAL_DELIVERY_FAILED'));
      const permanentCodes = [
        'QUOTA_EXHAUSTED',
        'QUOTA_PENDING',
        'VAT_INCONSISTENT',
        'EXTRACTION_WARNING',
        'EXPORT_OUTCOME_UNKNOWN',
      ];
      final transient =
          error is ExpiredScanUpload ||
          (!permanentCodes.contains(code) &&
              error is DioException &&
              (status == null ||
                  status == 408 ||
                  status == 429 ||
                  status >= 500));
      scan.canRetryDelivery = transient;
      if (transient && scan.attemptCount < config.maxAttempts) {
        final retryAfter = error is DioException
            ? error.response?.headers.value('retry-after')
            : null;
        scan
          ..nextRetryAt = DateTime.now().add(
            retryDelay(scan.attemptCount, retryAfter),
          )
          ..errorMessage = 'Geçici bağlantı hatası. Aynı tarama kimliğiyle tekrar denenecek.';
        await _checkpoint(
          scan,
          store,
          LocalScanStatus.retryWaiting,
          scan.currentStage,
        );
      } else {
        final imageError =
            scan.currentStage == 'PREPARING_IMAGE' ||
            scan.errorCode == 'LOCAL_FILE_MISSING' ||
            scan.errorCode == 'PREPARED_IMAGE_MISSING';
        scan.errorMessage = imageError
            ? 'Görsel hazırlanamadı veya okunamıyor. Orijinali inceleyin ya da yeniden çekin.'
            : (s3Upload && status == 403
                  ? 'Fotoğraf bulut depolama tarafından reddedildi. İşlemler bölümünden yükleme durumunu kontrol edin.'
                  : status == 401 || status == 403
                  ? 'Oturum, e-posta doğrulaması veya kota engeli. Hesabınızı kontrol edin.'
                  : status == 409
                  ? 'Tarama kimliği çakışması. Durum doğrulanmadan yeniden göndermeyin.'
                  : transient
                  ? 'Teslim sonucu doğrulanamadı. Aynı kimlikle tekrar deneyebilirsiniz.'
                  : receiptErrorMessage(code));
        await _checkpoint(
          scan,
          store,
          imageError ? LocalScanStatus.reviewRequired : LocalScanStatus.failed,
          scan.currentStage,
        );
      }
    } finally {
      if (epoch == _epoch) _busy.remove(scan.clientScanId);
      developer.log(
        'scan=${scan.clientScanId} durationMs=${DateTime.now().difference(started).inMilliseconds}',
        name: 'quick_scan',
      );
    }
  }

  static Duration retryDelay(
    int attempt,
    String? retryAfter, {
    DateTime? now,
    int? jitterMs,
  }) {
    final current = now ?? DateTime.now();
    final seconds = int.tryParse(retryAfter ?? '');
    final date = retryAfter == null ? null : _httpDate(retryAfter);
    final provider = seconds != null
        ? Duration(seconds: seconds)
        : date?.difference(current) ?? Duration.zero;
    final backoff = Duration(
      milliseconds:
          min(300000, 2000 * (1 << attempt.clamp(0, 8))) +
          (jitterMs ?? Random().nextInt(1001)),
    );
    return provider > backoff ? provider : backoff;
  }

  static DateTime? _httpDate(String value) {
    try {
      return HttpDate.parse(value);
    } on Exception {
      return null;
    }
  }

  // Persist the terminal decision before cleanup; the journal prevents re-upload.
  Future<void> _recordJob(
    LocalScan scan,
    QuickJob? incoming,
    QuickScanStore store,
  ) async {
    final job = scan.discarded && incoming?.discarded != true
        ? QuickJob({
            ...?incoming?.data,
            ...?scan.job?.data,
            'discarded': true,
          })
        : incoming;
    if (job != null) {
      scan.job = job;
      if (job.id.isNotEmpty) scan.backendJobId = job.id;
    }
    if (scan.discarded) {
      scan
        ..status = LocalScanStatus.discarded
        ..currentStage = 'DISCARDED'
        ..canRetryDelivery = false
        ..nextRetryAt = null
        ..errorCode = null
        ..errorMessage = null;
    } else {
      scan
        ..status = LocalScanStatus.submitted
        ..currentStage = 'SUBMITTED';
    }
    scan.updatedAt = DateTime.now();
    await store.save(scan);
  }

  Future<void> _poll(
    QuickScanStore store,
    QuickScanGateway gateway,
    int epoch,
  ) async {
    final localByJob = {
      for (final scan in _records)
        if (scan.backendJobId != null) scan.backendJobId!: scan,
    };
    final active = <String>{
      for (final scan in _records)
        if (!scan.discarded && scan.delivered && scan.job?.terminal != true)
          scan.backendJobId!,
      for (final job in _remote.values)
        if (!job.terminal && localByJob[job.id]?.discarded != true) job.id,
    }.toList();
    final count = min(12, active.length);
    _nextPoll = DateTime.now().add(
      Duration(
        milliseconds:
            max(config.pollInterval.inMilliseconds, count * 1200) +
            Random().nextInt(500),
      ),
    );
    for (var i = 0; i < count; i++) {
      if (epoch != _epoch || !_foreground) return;
      final id = active[(_pollCursor + i) % active.length];
      try {
        final job = await gateway.getJob(id);
        if (epoch != _epoch) return;
        _remote[job.id] = job;
        final scan = localByJob[id];
        if (scan != null) {
          await _recordJob(scan, job, store);
          if (scan.discarded) _remote[id] = scan.job!;
        }
      } on DioException catch (error) {
        final retryAfter = error.response?.headers.value('retry-after');
        if (error.response?.statusCode == 429) {
          _nextPoll = DateTime.now().add(retryDelay(3, retryAfter));
          break;
        }
      }
    }
    // Terminal jobs are never polled again. Discards need no Receipt read.
    // Other cleanup verifies the Receipt, bounded to one per tick.
    final cleanup = _records
        .where(
          (s) =>
              !s.cleaned &&
              (s.discarded ||
                  (s.job?.terminal ?? false) &&
                      s.receiptId != null &&
                      s.job?.receiptStatus.processingStatus == 'COMPLETED'),
        )
        .take(1)
        .toList();
    for (final scan in cleanup) {
      if (epoch != _epoch || !_foreground) return;
      if (scan.discarded || await gateway.receiptConfirmed(scan.receiptId!)) {
        await store.deleteImages(scan);
        scan.cleaned = true;
        await store.save(scan);
      }
    }
    _pollCursor += count;
    if (epoch == _epoch) notifyListeners();
  }

  bool _refreshing = false;
  Future<void> refreshJobs() async {
    await _idle?.future;
    if (!ready || _refreshing) return;
    _refreshing = true;
    final gateway = _gateway!;
    final epoch = _epoch;
    try {
      final found = <String, QuickJob>{};
      for (var page = 1; ; page++) {
        if (!_foreground || epoch != _epoch) return;
        final batch = await gateway.listJobs(page);
        if (epoch != _epoch) return;
        for (final job in batch) {
          found[job.id] = job;
        }
        if (batch.length < 100) break;
      }
      _remote
        ..clear()
        ..addAll(found);
      final byClient = {
        for (final job in found.values)
          if (job.clientScanId != null) job.clientScanId!: job,
      };
      for (final scan in _records) {
        final job = found[scan.backendJobId] ?? byClient[scan.clientScanId];
        if (job != null) {
          await _recordJob(scan, job, _store!);
          if (scan.discarded) _remote[job.id] = scan.job!;
        }
      }
      message = null;
    } on Exception catch (error) {
      if (epoch == _epoch) {
        message = 'Backend işlemleri yenilenemedi. Yerel kayıtlar korunuyor.';
        final status = error is DioException
            ? error.response?.statusCode
            : null;
        final reason = error is FormatException
            ? 'INVALID_JOB_LIST'
            : 'REQUEST_FAILED';
        debugPrint(
          'quick_scan.jobs_refresh_failed http=${status ?? 0} reason=$reason type=${error.runtimeType}',
        );
      }
    } finally {
      _refreshing = false;
      if (epoch == _epoch) {
        notifyListeners();
        wake();
      }
    }
  }

  Future<void> retryLocal(
    LocalScan scan, {
    bool accountCorrected = false,
  }) async {
    if (!ready ||
        scan.userId != _userId ||
        scan.discarded ||
        scan.delivered ||
        _busy.contains(scan.clientScanId)) {
      return;
    }
    // Permanent errors need account/image correction, never automatic retry.
    if (scan.status != LocalScanStatus.failed ||
        (!scan.canRetryDelivery &&
            !(accountCorrected && scan.needsAccountCorrection))) {
      return;
    }
    _busy.add(scan.clientScanId);
    scan
      ..attemptCount = 0
      ..nextRetryAt = null
      ..errorCode = null
      ..errorMessage = null;
    try {
      await _checkpoint(scan, _store!, LocalScanStatus.captured, 'RESUMING');
    } finally {
      _busy.remove(scan.clientScanId);
    }
    wake();
  }

  Future<void> retryBackend(QuickJob job) async {
    await _idle?.future;
    if (!ready ||
        !job.canRetry ||
        _refreshing ||
        (_remote[job.id]?.discarded ?? false) ||
        _records.any((scan) => scan.discarded && scan.backendJobId == job.id)) {
      return;
    }
    _refreshing = true;
    final epoch = _epoch;
    final store = _store!;
    try {
      final updated = await _gateway!.retryJob(job.id);
      if (epoch != _epoch) return;
      _remote[job.id] = updated;
      for (final scan in _records.where((s) => s.backendJobId == job.id)) {
        await _recordJob(scan, updated, store);
      }
      _nextPoll = DateTime.fromMillisecondsSinceEpoch(0);
      notifyListeners();
    } finally {
      _refreshing = false;
      wake();
    }
  }

  @override
  void dispose() {
    _disposed = true;
    _epoch++;
    _userId = null;
    if (_observing) {
      WidgetsBinding.instance.removeObserver(this);
      ApiClient().sessionRevision.removeListener(_authChanged);
    }
    _timer?.cancel();
    _gateway?.cancel();
    _gateway = null;
    _store = null;
    _foreground = false;
    super.dispose();
  }
}
