import 'dart:io';

import 'package:fis_app_flutter/app/services/receipt_image_service.dart';
import 'package:flutter/services.dart';
import 'package:flutter_image_compress/flutter_image_compress.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;

class _Compressor extends FlutterImageCompressPlatform {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);

  int? width;
  int? height;
  int? requestedQuality;
  CompressFormat? requestedFormat;
  Uint8List? inputBytes;
  Uint8List output =
      Uint8List.fromList(img.encodeJpg(img.Image(width: 1, height: 1)));

  @override
  Future<Uint8List> compressWithList(
    Uint8List image, {
    int minWidth = 1920,
    int minHeight = 1080,
    int quality = 95,
    int rotate = 0,
    int inSampleSize = 1,
    bool autoCorrectionAngle = true,
    CompressFormat format = CompressFormat.jpeg,
    bool keepExif = false,
  }) async {
    inputBytes = image;
    width = minWidth;
    height = minHeight;
    requestedQuality = quality;
    requestedFormat = format;
    return output;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late _Compressor compressor;
  late Directory directory;
  Uint8List? cropOutput;
  var noDocument = false;
  var cropFailure = false;
  final original = FlutterImageCompressPlatform.instance;

  setUp(() async {
    cropOutput = null;
    noDocument = false;
    cropFailure = false;
    compressor = _Compressor();
    FlutterImageCompressPlatform.instance = compressor;
    directory = await Directory.systemTemp.createTemp('receipt_resize_test');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
      const MethodChannel('fis_app/receipt_crop'),
      (call) async {
        expect(call.method, 'cropDocument');
        if (cropFailure) throw PlatformException(code: 'crop_failed');
        if (noDocument) return null;
        return cropOutput ??
            await File((call.arguments as Map)['path'] as String).readAsBytes();
      },
    );
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      (_) async => directory.path,
    );
  });

  tearDown(() async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
      const MethodChannel('fis_app/receipt_crop'),
      null,
    );
    FlutterImageCompressPlatform.instance = original;
    await directory.delete(recursive: true);
  });

  for (final dimensions in [
    [4000, 3000, 2560, 1920],
    [3000, 4000, 1920, 2560],
    [4000, 1000, 2560, 640],
    [640, 480, 640, 480],
    [2560, 2560, 2560, 2560],
  ]) {
    test('fits ${dimensions[0]}x${dimensions[1]} without enlarging', () async {
      final source = XFile.fromData(
        Uint8List.fromList(
          img.encodePng(
            img.Image(width: dimensions[0], height: dimensions[1]),
          ),
        ),
        name: 'receipt.png',
      );
      final input = File('${directory.path}/receipt.png');
      await input.writeAsBytes(await source.readAsBytes());
      final result = await ReceiptImageService.prepare(XFile(input.path));
      expect(compressor.width, dimensions[2]);
      expect(compressor.height, dimensions[3]);
      expect(compressor.requestedQuality, 88);
      expect(compressor.requestedFormat, CompressFormat.jpeg);
      expect(result.name, endsWith('_receipt.jpg'));
      expect(result.mimeType, 'image/jpeg');
      expect(await result.readAsBytes(), compressor.output);
    });
  }

  test('rejects a non-JPEG encoder fallback', () async {
    compressor.output = Uint8List(20);
    final source = XFile.fromData(
      Uint8List.fromList(img.encodePng(img.Image(width: 10, height: 10))),
      name: 'receipt.png',
    );
    cropOutput = await source.readAsBytes();
    await expectLater(ReceiptImageService.prepare(source), throwsException);
  });

  test('compresses the cropped pixels, not the original photo', () async {
    final originalImage = File('${directory.path}/original.png');
    await originalImage
        .writeAsBytes(img.encodePng(img.Image(width: 3000, height: 4000)));
    cropOutput =
        Uint8List.fromList(img.encodePng(img.Image(width: 600, height: 1200)));
    await ReceiptImageService.prepare(XFile(originalImage.path));
    expect(compressor.inputBytes, cropOutput);
    expect(compressor.width, 600);
    expect(compressor.height, 1200);
  });

  test('resizes the full photo when no document is detected', () async {
    noDocument = true;
    final bytes = Uint8List.fromList(
      img.encodePng(img.Image(width: 3000, height: 1000)),
    );
    final source = File('${directory.path}/original.png');
    await source.writeAsBytes(bytes);
    final result = await ReceiptImageService.prepare(XFile(source.path));
    expect(compressor.inputBytes, bytes);
    expect(compressor.width, 2560);
    expect(compressor.height, 853);
    expect(compressor.requestedQuality, 88);
    expect(await result.readAsBytes(), compressor.output);
  });

  test('does not fall back to original pixels on native failure', () async {
    cropFailure = true;
    await expectLater(
      ReceiptImageService.prepare(XFile('/original.jpg')),
      throwsException,
    );
    expect(compressor.inputBytes, isNull);
  });

  test('quick scan rejects uniform or blurred-to-uniform photos before upload',
      () async {
    final originalImage = File('${directory.path}/blank.png');
    await originalImage
        .writeAsBytes(img.encodePng(img.Image(width: 800, height: 1600)));
    await expectLater(
      ReceiptImageService.prepare(XFile(originalImage.path), quickScan: true),
      throwsFormatException,
    );
    expect(compressor.inputBytes, isNull);
    expect(originalImage.existsSync(), isTrue);
  });
  test(
      'quick scan fallback keeps full long image and writes into persistent target',
      () async {
    noDocument = true;
    final pixels = img.Image(width: 800, height: 4000);
    img.fill(pixels, color: img.ColorRgb8(255, 255, 255));
    for (var y = 20; y < 3980; y += 24) {
      img.drawLine(
        pixels,
        x1: 30,
        y1: y,
        x2: 770,
        y2: y,
        color: img.ColorRgb8(0, 0, 0),
        thickness: 3,
      );
    }
    final originalImage = File('${directory.path}/long.png');
    final bytes = img.encodePng(pixels);
    await originalImage.writeAsBytes(bytes);
    final target = '${directory.path}/persistent.jpg';
    final result = await ReceiptImageService.prepare(
      XFile(originalImage.path),
      quickScan: true,
      outputPath: target,
    );
    expect(result.path, target);
    expect(compressor.inputBytes, bytes);
    expect(compressor.width, 800);
    expect(compressor.height, 4000);
    expect(originalImage.existsSync(), isTrue);
    expect(File(target).existsSync(), isTrue);
    expect(File('$target.pending').existsSync(), isFalse);
  });
  test('cleanup deletes only generated outputs and preserves gallery sources',
      () async {
    final outputDirectory =
        await Directory('${directory.path}/receipt_images').create();
    final generated =
        await File('${outputDirectory.path}/receipt.jpg').writeAsBytes([1]);
    final source =
        await File('${directory.path}/gallery.jpg').writeAsBytes([1]);
    await ReceiptImageService.deletePrepared(XFile(source.path));
    await ReceiptImageService.deletePrepared(XFile(generated.path));
    expect(source.statSync().type, FileSystemEntityType.file);
    expect(generated.statSync().type, FileSystemEntityType.notFound);
  });

  test('stale cleanup preserves recent outputs and files outside its directory',
      () async {
    final outputDirectory =
        await Directory('${directory.path}/receipt_images').create();
    final old = await File('${outputDirectory.path}/old.jpg').writeAsBytes([1]);
    final recent =
        await File('${outputDirectory.path}/recent.jpg').writeAsBytes([1]);
    final source =
        await File('${directory.path}/gallery.jpg').writeAsBytes([1]);
    await old.setLastModified(DateTime.now().subtract(const Duration(days: 2)));
    await ReceiptImageService.cleanExpired();
    expect(old.statSync().type, FileSystemEntityType.notFound);
    expect(recent.statSync().type, FileSystemEntityType.file);
    expect(source.statSync().type, FileSystemEntityType.file);
  });
}
