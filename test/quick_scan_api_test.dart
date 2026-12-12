import 'dart:io';

import 'package:dio/dio.dart';
import 'package:fis_app_flutter/app/services/quick_scan_api.dart';
import 'package:fis_app_flutter/model/quick_scan.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Dio dio;
  late QuickScanApi api;
  late LocalScan scan;
  setUp(() {
    dio = Dio(BaseOptions(baseUrl: 'https://example.invalid'));
    api = QuickScanApi('session-token', dio: dio);
    scan = LocalScan(
      clientScanId: 'stable-id',
      scanSessionId: 'session',
      userId: 'owner',
      originalImagePath: 'original',
    )..imageKey = 'receipts/owner/photo.jpg';
  });
  tearDown(() {
    api.cancel();
    dio.close(force: true);
  });
  test('QUICK request uses exactly the contracted fields and a pinned session',
      () async {
    dio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (request, handler) {
          expect(request.path, '/api/upload/by-key');
          expect(request.data, {
            'key': 'receipts/owner/photo.jpg',
            'mime': 'image/jpeg',
            'scanMode': 'QUICK',
            'clientScanId': 'stable-id',
            'autoExport': true,
          });
          expect(request.extra['requiredSessionToken'], 'session-token');
          handler.resolve(
            Response<dynamic>(
              requestOptions: request,
              data: {
                'status': 'success',
                'jobId': 'job',
                'job': {
                  'jobId': 'job',
                  'scanMode': 'QUICK',
                  'clientScanId': 'stable-id',
                  'queueState': 'READY',
                },
              },
            ),
          );
        },
      ),
    );
    expect((await api.submit(scan)).id, 'job');
  });
  for (final status in [200, 204]) {
    test(
        'normal upload sends JPEG without API auth and only then submits Job ($status)',
        () async {
      final directory = await Directory.systemTemp.createTemp('scan_put');
      final uploadDio = Dio();
      try {
        final image = await File('${directory.path}/photo.jpg')
            .writeAsBytes([255, 216, 255, 1]);
        final paths = <String>[];
        var uploaded = false;
        dio.options.headers['Authorization'] = 'Bearer private-api-token';
        dio.interceptors.add(
          InterceptorsWrapper(
            onRequest: (request, handler) {
              paths.add(request.path);
              if (request.path == '/api/upload/by-key') {
                expect(uploaded, isTrue);
              }
              handler.resolve(
                Response<dynamic>(
                  requestOptions: request,
                  data: request.path == '/api/file/init'
                      ? {
                          'key': scan.imageKey,
                          'presignedUrl':
                              'https://s3.invalid/photo?signature=private-url',
                        }
                      : {
                          'job': {
                            'jobId': 'job',
                            'clientScanId': scan.clientScanId,
                            'scanMode': 'QUICK',
                          },
                        },
                ),
              );
            },
          ),
        );
        uploadDio.interceptors.add(
          InterceptorsWrapper(
            onRequest: (request, handler) {
              expect(request.method, 'PUT');
              expect(request.contentType, 'image/jpeg');
              expect(
                request.headers.keys
                    .any((key) => key.toLowerCase() == 'authorization'),
                isFalse,
              );
              expect(request.data, [255, 216, 255, 1]);
              uploaded = true;
              handler.resolve(
                Response<dynamic>(
                  requestOptions: request,
                  statusCode: status,
                ),
              );
            },
          ),
        );
        api = QuickScanApi('session-token', dio: dio, uploadDio: uploadDio);
        await api.upload(scan, image.path, (key) async {
          scan.imageKey = key;
        });
        expect((await api.submit(scan)).id, 'job');
        expect(paths, ['/api/file/init', '/api/upload/by-key']);
      } finally {
        uploadDio.close();
        await directory.delete(recursive: true);
      }
    });
  }
  test('signed headers are preserved without duplicate Content-Type casing',
      () async {
    final directory =
        await Directory.systemTemp.createTemp('scan_signed_headers');
    final uploadDio = Dio();
    try {
      final image = await File('${directory.path}/photo.jpg')
          .writeAsBytes([255, 216, 255]);
      dio.interceptors.add(
        InterceptorsWrapper(
          onRequest: (request, handler) {
            handler.resolve(
              Response<dynamic>(
                requestOptions: request,
                data: {
                  'key': scan.imageKey,
                  'presignedUrl': 'https://s3.invalid/photo',
                  'headers': {
                    'Content-Type': 'image/jpeg',
                    'x-amz-checksum-crc32': 'required-checksum',
                  },
                },
              ),
            );
          },
        ),
      );
      uploadDio.interceptors.add(
        InterceptorsWrapper(
          onRequest: (request, handler) {
            expect(
              request.headers.keys
                  .where((k) => k.toLowerCase() == 'content-type')
                  .length,
              1,
            );
            expect(
              request.headers['x-amz-checksum-crc32'],
              'required-checksum',
            );
            handler.resolve(
              Response<dynamic>(requestOptions: request, statusCode: 200),
            );
          },
        ),
      );
      api = QuickScanApi('session-token', dio: dio, uploadDio: uploadDio);
      await api.upload(scan, image.path, (_) async {});
    } finally {
      uploadDio.close();
      await directory.delete(recursive: true);
    }
  });
  test(
      'S3 rejection is identified as upload failure rather than API account failure',
      () async {
    final directory =
        await Directory.systemTemp.createTemp('scan_put_rejected');
    final uploadDio = Dio();
    try {
      final image = await File('${directory.path}/photo.jpg')
          .writeAsBytes([255, 216, 255]);
      dio.interceptors.add(
        InterceptorsWrapper(
          onRequest: (request, handler) {
            handler.resolve(
              Response<dynamic>(
                requestOptions: request,
                data: {
                  'key': scan.imageKey,
                  'presignedUrl': 'https://s3.invalid/photo',
                },
              ),
            );
          },
        ),
      );
      uploadDio.interceptors.add(
        InterceptorsWrapper(
          onRequest: (request, handler) {
            handler.reject(
              DioException(
                requestOptions: request,
                type: DioExceptionType.badResponse,
                response: Response<dynamic>(
                  requestOptions: request,
                  statusCode: 403,
                  data: '<Error><Code>SignatureDoesNotMatch</Code></Error>',
                ),
              ),
            );
          },
        ),
      );
      api = QuickScanApi('session-token', dio: dio, uploadDio: uploadDio);
      await expectLater(
        api.upload(scan, image.path, (_) async {}),
        throwsA(
          isA<DioException>().having(
            (error) => error.requestOptions.extra['quickScanStage'],
            'upload stage',
            'S3_PUT',
          ),
        ),
      );
    } finally {
      uploadDio.close();
      await directory.delete(recursive: true);
    }
  });
  test('AWS hoisted checksum query is not duplicated as an unsigned PUT header',
      () async {
    final directory =
        await Directory.systemTemp.createTemp('scan_hoisted_checksum');
    final uploadDio = Dio();
    try {
      final image = await File('${directory.path}/photo.jpg')
          .writeAsBytes([255, 216, 255]);
      dio.interceptors.add(
        InterceptorsWrapper(
          onRequest: (request, handler) {
            handler.resolve(
              Response<dynamic>(
                requestOptions: request,
                data: {
                  'key': scan.imageKey,
                  'presignedUrl':
                      'https://s3.invalid/photo?X-Amz-SignedHeaders=host&x-amz-checksum-crc32=AAAAAA%3D%3D',
                  'headers': {
                    'Content-Type': 'image/jpeg',
                    'x-amz-checksum-crc32': 'AAAAAA==',
                  },
                },
              ),
            );
          },
        ),
      );
      var putCompleted = false;
      uploadDio.interceptors.add(
        InterceptorsWrapper(
          onRequest: (request, handler) {
            expect(
              request.uri.queryParameters['x-amz-checksum-crc32'],
              'AAAAAA==',
            );
            expect(
              request.headers.containsKey('x-amz-checksum-crc32'),
              isFalse,
            );
            expect(request.contentType, 'image/jpeg');
            putCompleted = true;
            handler.resolve(
              Response<dynamic>(requestOptions: request, statusCode: 200),
            );
          },
        ),
      );
      api = QuickScanApi('session-token', dio: dio, uploadDio: uploadDio);
      await api.upload(scan, image.path, (_) async {});
      expect(putCompleted, isTrue);
    } finally {
      uploadDio.close();
      await directory.delete(recursive: true);
    }
  });
  for (final field in ['items', 'jobs']) {
    for (final empty in [true, false]) {
      test('Job list parses $field envelope, empty=$empty', () async {
        dio.interceptors.add(InterceptorsWrapper(onRequest: (request, handler) {
          expect(request.path, '/api/job');
          expect(request.queryParameters, {'page': 2, 'limit': 100});
          handler.resolve(Response<dynamic>(requestOptions: request, data: {
            'status': 'success',
            'page': 2,
            'limit': 100,
            'total': empty ? 0 : 101,
            field: empty
                ? <dynamic>[]
                : [
                    {
                      'jobId': 'backend-job',
                      'scanMode': 'QUICK',
                      'clientScanId': 'scan',
                      'queueState': 'RUNNING',
                      'receiptId': 'receipt',
                      'receiptStatus': {
                        'processingStatus': 'COMPLETED',
                        'exportStatus': 'EXPORTING',
                      },
                    }
                  ],
          },),);
        },),);
        final jobs = await api.listJobs(2);
        expect(jobs.length, empty ? 0 : 1);
        if (!empty) {
          expect(jobs.single.id, 'backend-job');
          expect(jobs.single.receiptId, 'receipt');
          expect(jobs.single.receiptStatus.exportStatus, 'EXPORTING');
        }
      });
    }
  }
  for (final body in <Map<String, dynamic>>[
    {'status': 'success'},
    {'items': 'bad'},
    {
      'items': [null],
    },
    {
      'items': [
        {'status': 'done'},
      ],
    },
  ]) {
    test('malformed Job list is not silently treated as empty: $body',
        () async {
      dio.interceptors.add(InterceptorsWrapper(onRequest: (request, handler) {
        handler.resolve(Response<dynamic>(requestOptions: request, data: body));
      },),);
      await expectLater(api.listJobs(1), throwsFormatException);
    });
  }
  test('rejects wrong client identity in acceptance response', () async {
    dio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (request, handler) {
          handler.resolve(
            Response<dynamic>(
              requestOptions: request,
              data: {
                'job': {
                  'jobId': 'wrong',
                  'scanMode': 'QUICK',
                  'clientScanId': 'different',
                },
              },
            ),
          );
        },
      ),
    );
    await expectLater(api.submit(scan), throwsFormatException);
  });
  test(
      'upload duplicate persists key and existing job without issuing another PUT or POST',
      () async {
    final directory = await Directory.systemTemp.createTemp('quick_api_test');
    try {
      final image = await File('${directory.path}/photo.jpg')
          .writeAsBytes([255, 216, 255, 1]);
      final paths = <String>[];
      dio.interceptors.add(
        InterceptorsWrapper(
          onRequest: (request, handler) {
            paths.add(request.path);
            handler.resolve(
              Response<dynamic>(
                requestOptions: request,
                data: request.path == '/api/file/init'
                    ? {
                        'status': 'duplicate',
                        'key': scan.imageKey,
                        'existingJobId': 'existing',
                      }
                    : {
                        'job': {
                          'jobId': 'existing',
                          'scanMode': 'STANDARD',
                          'status': 'done',
                        },
                      },
              ),
            );
          },
        ),
      );
      var checkpointed = false;
      expect(
        await api.upload(scan, image.path, (key) async {
          checkpointed = true;
          expect(key, scan.imageKey);
          expect(scan.existingJobId, 'existing');
        }),
        scan.imageKey,
      );
      expect(checkpointed, isTrue);
      expect((await api.submit(scan)).id, 'existing');
      expect(paths, ['/api/file/init', '/api/job/existing']);
    } finally {
      await directory.delete(recursive: true);
    }
  });
  test('a renewed init cannot silently change a previously reserved S3 key',
      () async {
    final directory = await Directory.systemTemp.createTemp('quick_api_key');
    try {
      final image = await File('${directory.path}/photo.jpg')
          .writeAsBytes([255, 216, 255]);
      dio.interceptors.add(
        InterceptorsWrapper(
          onRequest: (request, handler) {
            handler.resolve(
              Response<dynamic>(
                requestOptions: request,
                data: {'status': 'duplicate', 'key': 'different/key'},
              ),
            );
          },
        ),
      );
      await expectLater(
        api.upload(scan, image.path, (_) async {}),
        throwsFormatException,
      );
    } finally {
      await directory.delete(recursive: true);
    }
  });
  test('Job persistence excludes OCR contents and signed URLs', () {
    final parsed = QuickJob({
      'jobId': 'job',
      'receipt': {'personal': 'data'},
      'openAiOutput': 'secret',
      'sourceKey': 'key',
      'filePath': 'https://signed.invalid',
      'queueState': 'DONE',
      'processingStatus': 'REVIEW_REQUIRED',
    });
    expect(parsed.data.containsKey('receipt'), isFalse);
    expect(parsed.data.containsKey('openAiOutput'), isFalse);
    expect(parsed.data.containsKey('filePath'), isFalse);
    expect(parsed.terminal, isTrue);
    expect(parsed.review, isTrue);
  });
  for (final export in [
    'EXPORTING',
    'EXPORTED',
    'FAILED',
    'OUTCOME_UNKNOWN',
    'UNKNOWN',
  ]) {
    test('backend export $export keeps processing status independent', () {
      final parsed = QuickJob({
        'jobId': 'j',
        'scanMode': 'QUICK',
        'autoExport': true,
        'queueState': export == 'EXPORTING' ? 'RUNNING' : 'DONE',
        'receiptStatus': {
          'processingStatus': 'COMPLETED',
          'exportStatus': export,
        },
      });
      expect(parsed.receiptStatus.processingStatus, 'COMPLETED');
      expect(parsed.receiptStatus.exportStatus, export);
      expect(parsed.autoExportActive, export == 'EXPORTING');
      if (export == 'OUTCOME_UNKNOWN') {
        expect(parsed.label, contains('belirsiz'));
      }
    });
  }
}
