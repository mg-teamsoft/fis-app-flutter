import 'package:fis_app_flutter/app/services/s3_upload_service.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('hoisted checksum stays in URL and is not sent as an unsigned header',
      () {
    const url =
        'https://s3.invalid/object?X-Amz-SignedHeaders=host&x-amz-checksum-crc32=AAAAAA%3D%3D';
    final headers = S3UploadService.headersForPresignedPut(url, {
      'Content-Type': 'image/jpeg',
      'x-amz-checksum-crc32': 'AAAAAA==',
    });
    expect(headers, {'Content-Type': 'image/jpeg'});
    expect(Uri.parse(url).queryParameters['x-amz-checksum-crc32'], 'AAAAAA==');
  });
  test('a checksum explicitly included in SignedHeaders is preserved', () {
    final headers = S3UploadService.headersForPresignedPut(
      'https://s3.invalid/object?X-Amz-SignedHeaders=host%3Bx-amz-checksum-crc32',
      {'x-amz-checksum-crc32': 'AAAAAA=='},
    );
    expect(headers['x-amz-checksum-crc32'], 'AAAAAA==');
  });
  test('header names are matched case-insensitively and input is unchanged',
      () {
    final original = {
      'Content-Type': 'image/jpeg',
      'X-Amz-Checksum-Crc32': 'AAAAAA==',
    };
    final headers = S3UploadService.headersForPresignedPut(
      'https://s3.invalid/object?X-Amz-SignedHeaders=host&x-amz-checksum-crc32=AAAAAA%3D%3D',
      original,
    );
    expect(headers, {'Content-Type': 'image/jpeg'});
    expect(original.length, 2);
  });
  test(
      'mismatched query/header checksums fail safely instead of discarding integrity',
      () {
    expect(
      () => S3UploadService.headersForPresignedPut(
        'https://s3.invalid/object?X-Amz-SignedHeaders=host&x-amz-checksum-crc32=AAAAAA%3D%3D',
        {'x-amz-checksum-crc32': 'different'},
      ),
      throwsFormatException,
    );
  });
}
