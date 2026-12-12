// Filesystem checks remain asynchronous in production.
// ignore_for_file: avoid_slow_async_io

import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:fis_app_flutter/app/services/quick_scan_queue.dart';
import 'package:fis_app_flutter/app/services/quick_scan_store.dart';
import 'package:fis_app_flutter/app/services/user_service.dart';
import 'package:fis_app_flutter/model/quick_scan.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('legacy absolute paths recover after the app container moves', () async {
    final root = await Directory.systemTemp.createTemp('scan_container_move');
    try {
      final oldDirectory =
          await Directory('${root.path}/old/quick_scans/owner-scope')
              .create(recursive: true);
      final oldStore = QuickScanStore(oldDirectory);
      final scan = LocalScan(
        clientScanId: 'stable-scan',
        scanSessionId: 'session',
        userId: 'owner',
        originalImagePath: oldStore.originalPath('stable-scan'),
      )..processedImagePath = oldStore.processedPath('stable-scan');
      await File(scan.originalImagePath).writeAsBytes([1, 2, 3]);
      await File(scan.processedImagePath!).writeAsBytes([4, 5, 6]);
      await File(oldStore.recordPath(scan.clientScanId))
          .writeAsString(jsonEncode(scan.toJson()));
      final parent = await Directory('${root.path}/new/quick_scans')
          .create(recursive: true);
      final current = await oldDirectory.rename('${parent.path}/owner-scope');
      final store = QuickScanStore(current);
      final loaded = (await store.load('owner')).single;
      expect(loaded.clientScanId, 'stable-scan');
      expect(loaded.originalImagePath, '${current.path}/stable-scan.original');
      expect(await File(loaded.originalImagePath).readAsBytes(), [1, 2, 3]);
      expect(await File(loaded.processedImagePath!).readAsBytes(), [4, 5, 6]);
      await store.save(loaded);
      final raw = jsonDecode(
        await File(store.recordPath(loaded.clientScanId)).readAsString(),
      ) as Map<String, dynamic>;
      expect(raw['originalImagePath'], 'stable-scan.original');
      expect(raw['processedImagePath'], 'stable-scan.jpg');
    } finally {
      await root.delete(recursive: true);
    }
  });
  test('relative paths round-trip and foreign scope paths stay rejected',
      () async {
    final directory = await Directory.systemTemp.createTemp('scan_relative');
    try {
      final store = QuickScanStore(directory);
      final scan = LocalScan(
        clientScanId: 'scan',
        scanSessionId: 'session',
        userId: 'owner',
        originalImagePath: store.originalPath('scan'),
      );
      await store.save(scan);
      expect(
        (await store.load('owner')).single.originalImagePath,
        scan.originalImagePath,
      );
      final raw = scan.toJson()
        ..['originalImagePath'] =
            '/foreign/quick_scans/another-owner/scan.original';
      await File(store.recordPath('scan')).writeAsString(jsonEncode(raw));
      await expectLater(store.load('owner'), throwsFormatException);
      expect(await File(store.recordPath('scan')).exists(), isTrue);
    } finally {
      await directory.delete(recursive: true);
    }
  });
  test('startup diagnostics identify stages without leaking exception contents',
      () {
    expect(
      QuickScanQueue.initializationFailureMessage(
        'USER_PROFILE',
        UserProfileLoadException(503),
      ),
      contains('HTTP 503'),
    );
    expect(
      QuickScanQueue.initializationFailureMessage(
        'QUEUE_RECOVERY',
        const FormatException('sensitive path'),
      ),
      contains('QUEUE_DATA_INVALID'),
    );
    expect(
      QuickScanQueue.initializationFailureMessage(
        'QUEUE_DIRECTORY',
        const FileSystemException('sensitive path'),
      ),
      contains('LOCAL_STORAGE'),
    );
    final message = QuickScanQueue.initializationFailureMessage(
      'OWNER_CACHE',
      PlatformException(code: 'secret-token'),
    );
    expect(message, contains('SESSION_STORAGE'));
    expect(message, isNot(contains('secret-token')));
  });
  test('profile containing userId alone supplies the queue owner', () async {
    final dio = Dio();
    dio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (request, handler) {
          handler.resolve(
            Response<dynamic>(
              requestOptions: request,
              statusCode: 200,
              data: {'userId': 'verified-owner', 'userName': 'name'},
            ),
          );
        },
      ),
    );
    try {
      expect(
        (await UserService(dio: dio).fetchCurrentUser()).id,
        'verified-owner',
      );
    } finally {
      dio.close();
    }
  });
}
