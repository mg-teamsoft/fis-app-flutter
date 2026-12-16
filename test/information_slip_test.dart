import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:fis_app_flutter/app/services/api_client.dart';
import 'package:fis_app_flutter/app/services/excel_service.dart';
import 'package:fis_app_flutter/app/services/job_polling_service.dart';
import 'package:fis_app_flutter/app/services/job_service.dart';
import 'package:fis_app_flutter/app/services/quick_scan_api.dart';
import 'package:fis_app_flutter/app/services/receipt_api_service.dart';
import 'package:fis_app_flutter/app/services/upload_service.dart';
import 'package:fis_app_flutter/model/document_disposition.dart';
import 'package:fis_app_flutter/model/quick_scan.dart';
import 'package:fis_app_flutter/model/receipt_status.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image_picker/image_picker.dart';

const discarded = <String, dynamic>{
  'jobId': 'info',
  'status': 'done',
  'queueState': 'DONE',
  'documentType': 'information_slip',
  'discarded': true,
  'discardReason': 'INFORMATION_SLIP',
  'discardMessage': 'Bilgi fişi. Dijital e-Fatura/e-Arşiv belgesini kullanın.',
  'processingStatus': 'REJECTED',
  'needsReview': false,
  'canRetry': false,
};

void main() {
  for (final envelope in ['root', 'job', 'response']) {
    test('explicit discard overrides success and review in $envelope', () {
      final data = {
        ...discarded,
        'canRetry': true,
        'needsReview': true,
        'processingStatus': 'REVIEW_REQUIRED',
        'canExport': true,
        'receiptId': 'invalid',
        'exportStatus': 'EXPORTED',
      };
      final wrapped = envelope == 'root'
          ? data
          : <String, dynamic>{envelope: data};
      final job = QuickJob(wrapped);
      expect(job.discarded, isTrue);
      expect(job.terminal, isTrue);
      expect(job.canRetry, isFalse);
      expect(job.review, isFalse);
      expect(job.failed, isFalse);
      expect(job.receiptId, isNull);
      expect(job.label, 'Elendi');
      expect(ReceiptStatus.fromJson(wrapped).selectable, isFalse);
      expect(job.discardMessage, discarded['discardMessage']);
    });
  }
  test('fallback message and legacy responses remain distinct', () {
    for (final message in [null, '', '  ']) {
      expect(
        DocumentDisposition.fromJson({
          'discarded': true,
          'discardMessage': message,
        }).userMessage,
        DocumentDisposition.fallbackMessage,
      );
    }
    expect(QuickJob({'status': 'done'}).discarded, isFalse);
    expect(QuickJob({'status': 'done'}).terminal, isTrue);
    expect(QuickJob({'documentType': 'information_slip'}).discarded, isFalse);
    expect(UploadResult.fromResponse({'status': 'success'}).success, isTrue);
    expect(
      DocumentDisposition.fromJson({
        'discarded': true,
        'job': {'discarded': false},
      }).discarded,
      isTrue,
    );
  });
  test('synchronous mixed responses are classified independently', () {
    final result = UploadResult.fromResponse({
      'responses': [
        {'response': discarded},
        {'status': 'success', 'message': 'Kaydedildi'},
        {'status': 'error', 'message': 'Bağlantı hatası'},
      ],
    });
    expect(result.responses.map((r) => r.discarded), [true, false, false]);
    expect(result.responses.map((r) => r.success), [false, true, false]);
    expect(result.responses.first.message, discarded['discardMessage']);
    expect(result.discarded, isFalse);
    expect(result.success, isTrue);
  });
  test('API supports job envelope, receipt root, list items and synchronous upload', () async {
    final calls = <String>[];
    final interceptor = InterceptorsWrapper(
      onRequest: (options, handler) {
        calls.add(options.path);
        handler.resolve(
          Response<dynamic>(
            requestOptions: options,
            statusCode: 200,
            data: options.path == '/api/job'
                ? {
                    'items': [discarded],
                  }
                : options.path.endsWith('/receipt')
                ? discarded
                : options.path == '/api/image/upload'
                ? {'response': discarded}
                : {'job': discarded},
          ),
        );
      },
    );
    final dio = Dio()..interceptors.add(interceptor);
    ApiClient().dio.interceptors.insert(0, interceptor);
    addTearDown(() => ApiClient().dio.interceptors.remove(interceptor));
    final api = QuickScanApi('token', dio: dio);
    expect((await api.getJob('info')).discarded, isTrue);
    expect((await api.listJobs(1)).single.discarded, isTrue);
    expect(
      DocumentDisposition.fromJson(await JobService().getReceipt('info'))
          .discarded,
      isTrue,
    );
    final upload = await UploadService().uploadReceiptImage(
      XFile.fromData(Uint8List.fromList([1, 2]), name: 'scan.jpg'),
    );
    expect(upload.discarded, isTrue);
    expect(upload.success, isFalse);
    expect(calls, [
      '/api/job/info',
      '/api/job',
      '/api/job/info/receipt',
      '/api/image/upload',
    ]);
  });
  test('discarded payload never sends receipt or Excel writes', () async {
    var requests = 0;
    final interceptor = InterceptorsWrapper(
      onRequest: (options, handler) {
        requests++;
        handler.resolve(
          Response<dynamic>(
            requestOptions: options,
            statusCode: 200,
            data: {'status': 'success'},
          ),
        );
      },
    );
    ApiClient().dio.interceptors.insert(0, interceptor);
    addTearDown(() => ApiClient().dio.interceptors.remove(interceptor));
    final excel = ExcelService();
    expect(await excel.pushReceipt('key', discarded), isFalse);
    expect(excel.lastWriteMessage, discarded['discardMessage']);
    await expectLater(
      ReceiptApiService().createReceipt(discarded),
      throwsFormatException,
    );
    await expectLater(
      ReceiptApiService().updateReceipt('info', discarded),
      throwsFormatException,
    );
    expect(requests, 0);
  });
  testWidgets('polling stops on discard even without terminal legacy status', (
    tester,
  ) async {
    var polls = 0;
    final interceptor = InterceptorsWrapper(
      onRequest: (options, handler) {
        polls++;
        handler.resolve(
          Response<dynamic>(
            requestOptions: options,
            statusCode: 200,
            data: {
              'job': {
                ...discarded,
                'status': 'processing',
                'queueState': 'RUNNING',
              },
            },
          ),
        );
      },
    );
    ApiClient().dio.interceptors.insert(0, interceptor);
    addTearDown(() => ApiClient().dio.interceptors.remove(interceptor));
    final service = JobPollingService();
    addTearDown(service.stop);
    await tester.runAsync(
      () => service.start(
        jobId: 'info',
        intervalSec: 1,
        onUpdate: (job) => expect(job['discarded'], isTrue),
        onError: (error) => fail('$error'),
      ),
    );
    await tester.pump(const Duration(seconds: 30));
    expect(polls, 1);
  });
}
