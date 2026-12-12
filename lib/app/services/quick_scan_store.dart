// Keep filesystem checks asynchronous to avoid blocking capture and rendering.
// ignore_for_file: avoid_slow_async_io

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:fis_app_flutter/model/quick_scan.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

/// One atomic journal per scan: metadata is flushed before rename. A crash
/// before rename leaves the previous checkpoint intact, never a partial JSON.
class QuickScanStore {
  QuickScanStore(this.directory);
  final Directory directory;
  static Future<QuickScanStore> open(String userId) async {
    final root = await getApplicationSupportDirectory();
    final scope = sha256.convert(utf8.encode(userId)).toString();
    return QuickScanStore(
      await Directory(p.join(root.path, 'quick_scans', scope))
          .create(recursive: true),
    );
  }

  String recordPath(String id) {
    if (!RegExp(r'^[a-zA-Z0-9_-]{1,128}$').hasMatch(id)) {
      throw const FormatException('Geçersiz tarama kimliği');
    }
    return p.join(directory.path, '$id.json');
  }

  final Map<String, Future<void>> _writes = {};
  Future<void> save(LocalScan scan) {
    final target = recordPath(scan.clientScanId);
    final contents = jsonEncode({
      ...scan.toJson(),
      'originalImagePath':
          _storedPath(scan.originalImagePath, '${scan.clientScanId}.original'),
      'processedImagePath': scan.processedImagePath == null
          ? null
          : _storedPath(scan.processedImagePath!, '${scan.clientScanId}.jpg'),
    });
    final previous = _writes[target] ?? Future<void>.value();
    final write =
        previous.onError((Object error, StackTrace stack) {}).then((_) async {
      final pending = File('$target.pending');
      await pending.writeAsString(contents, flush: true);
      await pending.rename(target);
    });
    _writes[target] = write;
    return write.whenComplete(() {
      if (identical(_writes[target], write)) unawaited(_writes.remove(target));
    });
  }

  Future<List<LocalScan>> load(String userId) async {
    try {
      return await _load(userId);
      // Persisted JSON can contain incorrect field types; preserve the journal.
      // ignore: avoid_catching_errors
    } on TypeError {
      throw const FormatException('Geçersiz kuyruk kayıt alanı');
    }
  }

  Future<List<LocalScan>> _load(String userId) async {
    final records = <LocalScan>[];
    // Recover a fully written first checkpoint interrupted before atomic rename.
    final entries = await directory.list(followLinks: false).toList();
    for (final entry in entries) {
      if (entry is! File || !entry.path.endsWith('.json.pending')) continue;
      final target =
          entry.path.substring(0, entry.path.length - '.pending'.length);
      if (!await File(target).exists()) {
        final raw =
            jsonDecode(await entry.readAsString()) as Map<String, dynamic>;
        final recovered = LocalScan.fromJson(raw);
        if (recovered.userId != userId) {
          throw const FormatException('Kullanıcı kapsamı geçersiz');
        }
        await entry.rename(target);
      }
    }
    await for (final file in directory.list(followLinks: false)) {
      if (file is! File || !file.path.endsWith('.json')) continue;
      // Do not silently discard corrupted journals or overwrite user data.
      final json =
          jsonDecode(await file.readAsString()) as Map<String, dynamic>;
      final id = json['clientScanId'] as String;
      // Resolve only this scan's known filenames inside its current user scope.
      json['originalImagePath'] =
          _resolvedPath(json['originalImagePath'] as String, '$id.original');
      if (json['processedImagePath'] != null) {
        json['processedImagePath'] =
            _resolvedPath(json['processedImagePath'] as String, '$id.jpg');
      }
      final record = LocalScan.fromJson(json);
      if (record.userId != userId ||
          p.basename(file.path) != '${record.clientScanId}.json') {
        throw const FormatException('Kuyruk kullanıcı kapsamı doğrulanamadı');
      }
      final pendingOriginal = File('${record.originalImagePath}.pending');
      if (p.dirname(record.originalImagePath) != directory.path ||
          (record.processedImagePath != null &&
              p.dirname(record.processedImagePath!) != directory.path)) {
        throw const FormatException('Görsel yolu kullanıcı kapsamının dışında');
      }
      if (!await File(record.originalImagePath).exists() &&
          await pendingOriginal.exists()) {
        await pendingOriginal.rename(record.originalImagePath);
      }
      records.add(record);
    }
    return records..sort((a, b) => a.createdAt.compareTo(b.createdAt));
  }

  String _storedPath(String path, String name) {
    if (p.dirname(path) != directory.path || p.basename(path) != name) {
      throw const FormatException('Görsel yolu kullanıcı kapsamının dışında');
    }
    return name;
  }

  String _resolvedPath(String path, String name) {
    if (p.basename(path) != name) {
      throw const FormatException('Geçersiz kuyruk görsel yolu');
    }
    if (p.isRelative(path)) {
      if (path != name) {
        throw const FormatException('Geçersiz göreli görsel yolu');
      }
    } else if (p.dirname(path) != directory.path) {
      final oldScope = p.dirname(path);
      if (p.basename(oldScope) != p.basename(directory.path) ||
          p.basename(p.dirname(oldScope)) != 'quick_scans' ||
          p.basename(p.dirname(directory.path)) != 'quick_scans') {
        throw const FormatException('Görsel yolu kullanıcı kapsamının dışında');
      }
    }
    return p.join(directory.path, name);
  }

  Future<String> capture(String id, String sourcePath) async {
    final target = originalPath(id);
    final source = File(sourcePath);
    final pending = await source.copy('$target.pending');
    final handle = await pending.open(mode: FileMode.append);
    try {
      await handle.flush();
    } finally {
      await handle.close();
    }
    await pending.rename(target);
    return target;
  }

  String originalPath(String id) => p.join(directory.path, '$id.original');
  String processedPath(String id) => p.join(directory.path, '$id.jpg');
  Future<void> deleteImages(LocalScan scan) async {
    for (final path in [scan.originalImagePath, scan.processedImagePath]) {
      if (path == null || p.dirname(path) != directory.path) continue;
      final file = File(path);
      if (await file.exists()) await file.delete();
    }
  }
}
