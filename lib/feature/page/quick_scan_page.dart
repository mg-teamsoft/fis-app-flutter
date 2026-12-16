import 'dart:async';
import 'dart:io';

import 'package:camera/camera.dart';
import 'package:fis_app_flutter/app/services/quick_scan_queue.dart';
import 'package:fis_app_flutter/core/permission_service.dart';
import 'package:fis_app_flutter/feature/widget/quick_scan_stats.dart';
import 'package:fis_app_flutter/model/quick_scan.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

/// The camera owns capture only; delivery outlives this route.
class QuickScanPage extends StatefulWidget {
  const QuickScanPage({super.key});
  @override
  State<QuickScanPage> createState() => _QuickScanPageState();
}

class _QuickScanPageState extends State<QuickScanPage>
    with WidgetsBindingObserver {
  final String _sessionId = newScanId();
  CameraController? _camera;
  bool _capturing = false;
  bool _opening = false;
  bool _finishing = false;
  String? _error;
  bool _reconnecting = false;
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    WidgetsBinding.instance.addPostFrameCallback((_) => _open());
  }

  Future<void> _open() async {
    if (_opening || !mounted || _camera != null) return;
    _opening = true;
    CameraController? camera;
    try {
      if (!Platform.isAndroid && !Platform.isIOS) {
        throw Exception(
          'Hızlı tarama Android ve iOS üzerinde kullanılabilir.',
        );
      }
      final allowed = await PermissionService.ensureFor(
        ReceiptAction.capture,
        context: context,
      );
      if (!mounted) return;
      if (!allowed) {
        throw Exception(
          'Kamera izni gerekli. İzin verdikten sonra tekrar deneyin.',
        );
      }
      await context.read<QuickScanQueue>().connect();
      if (!mounted) return;
      final cameras = await availableCameras();
      if (cameras.isEmpty) throw Exception('Kamera bulunamadı.');
      final back = cameras.firstWhere(
        (c) => c.lensDirection == CameraLensDirection.back,
        orElse: () => cameras.first,
      );
      camera = CameraController(
        back,
        ResolutionPreset.high,
        enableAudio: false,
        imageFormatGroup: ImageFormatGroup.jpeg,
      );
      await camera.initialize();
      if (!mounted ||
          WidgetsBinding.instance.lifecycleState ==
              AppLifecycleState.inactive ||
          WidgetsBinding.instance.lifecycleState == AppLifecycleState.paused) {
        await camera.dispose();
        return;
      }
      setState(() {
        _camera = camera;
        _error = null;
      });
    } on Exception {
      await camera?.dispose();
      if (mounted) {
        setState(
          () => _error = 'Kamera açılamadı. Kamera iznini ve oturumunuzu kontrol edip tekrar deneyin.',
        );
      }
    } finally {
      _opening = false;
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      unawaited(_open());
    } else {
      final camera = _camera;
      _camera = null;
      unawaited(camera?.dispose());
      if (mounted) setState(() {});
    }
  }

  Future<void> _retryQueue() async {
    if (_reconnecting) return;
    setState(() => _reconnecting = true);
    try {
      await context.read<QuickScanQueue>().connect();
    } finally {
      if (mounted) setState(() => _reconnecting = false);
    }
  }

  Future<void> _capture() async {
    final camera = _camera;
    if (_capturing ||
        _finishing ||
        camera == null ||
        !camera.value.isInitialized) {
      return;
    }
    final queue = context.read<QuickScanQueue>();
    if (!queue.canCapture) {
      setState(
        () => _error = 'Kuyruk hazır değil veya dolu. İşlemler bölümünü ve hesap kotanızı kontrol edin.',
      );
      return;
    }
    setState(() {
      _capturing = true;
      _error = null;
    });
    final owner = queue.userId;
    try {
      final photo = await camera.takePicture();
      await queue.capture(photo.path, _sessionId, expectedOwner: owner);
      // Delete only the camera's temporary source after durable queue success.
      try {
        await File(photo.path).delete();
      } on FileSystemException {
        /* Cache only. */
      }
      if (mounted) {
        unawaited(HapticFeedback.lightImpact());
      }
    } on FileSystemException {
      if (mounted) {
        setState(
          () => _error = 'Fotoğraf kaydedilemedi. Cihazın boş depolama alanını kontrol edin.',
        );
      }
    } on Exception {
      if (mounted) {
        setState(
          () => _error =
              'Çekim kaydedilemedi. Oturumu kontrol edip tekrar deneyin.',
        );
      }
    } finally {
      if (mounted) setState(() => _capturing = false);
    }
  }

  Future<void> _finish() async {
    if (_capturing || _finishing) return;
    _finishing = true;
    Navigator.pop(context, true);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    unawaited(_camera?.dispose());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final queue = context.watch<QuickScanQueue>();
    final session = queue.records
        .where((s) => s.scanSessionId == _sessionId)
        .toList();
    final counts = ScanSessionCounts(session);
    final latest = session.isEmpty ? null : session.last;
    final camera = _camera;
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) unawaited(_finish());
      },
      child: Scaffold(
        appBar: AppBar(
          title: const Text('Hızlı tarama'),
          leading: IconButton(
            onPressed: _capturing ? null : _finish,
            icon: const Icon(Icons.close),
          ),
          actions: [
            TextButton(
              onPressed: _capturing ? null : _finish,
              child: const Text('Taramayı Bitir'),
            ),
          ],
        ),
        body: LayoutBuilder(
          builder: (context, constraints) => Column(
            children: [
              Expanded(
                child: camera != null && camera.value.isInitialized
                    ? ClipRect(child: Center(child: CameraPreview(camera)))
                    : Center(
                        child: SingleChildScrollView(
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const Icon(Icons.camera_alt_outlined, size: 48),
                              TextButton(
                                onPressed: _open,
                                child: const Text('Kamerayı aç'),
                              ),
                            ],
                          ),
                        ),
                      ),
              ),
              ConstrainedBox(
                constraints: BoxConstraints(
                  maxHeight: constraints.maxHeight * .5,
                ),
                child: SingleChildScrollView(
                  child: Column(
                    children: [
                      if (_error ?? queue.message case final String error)
                        Padding(
                          padding: const EdgeInsets.all(12),
                          child: Text(
                            error,
                            style: TextStyle(
                              color: Theme.of(context).colorScheme.error,
                            ),
                          ),
                        ),
                      if (latest != null)
                        Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 16),
                          child: Text(
                            'Son fotoğraf: ${latest.label}${latest.errorMessage == null ? "" : "\n${latest.errorMessage}"}',
                          ),
                        ),
                      for (final message
                          in session
                              .where((scan) => scan.discarded)
                              .map((scan) => scan.discardMessage)
                              .toSet())
                        Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 16,
                            vertical: 4,
                          ),
                          child: Text(message),
                        ),
                      if (!queue.ready)
                        TextButton(
                          onPressed: _reconnecting ? null : _retryQueue,
                          child: Text(
                            _reconnecting
                                ? 'Kuyruk açılıyor…'
                                : 'Kuyruğu tekrar aç',
                          ),
                        ),
                      Padding(
                        padding: const EdgeInsets.all(12),
                        child: QuickScanStats(counts: counts),
                      ),
                      const Padding(
                        padding: EdgeInsets.symmetric(horizontal: 16),
                        child: Text(
                          'Her fotoğrafta tek fiş çekin. Fişin tamamını ve alt KDV tablosunu kadraja alın.',
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              SafeArea(
                top: false,
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: FilledButton.icon(
                    onPressed: _capturing || !queue.canCapture || camera == null
                        ? null
                        : _capture,
                    icon: Icon(
                      _capturing ? Icons.save_outlined : Icons.camera_alt,
                    ),
                    label: Text(_capturing ? 'Kaydediliyor…' : 'Fişi çek'),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
