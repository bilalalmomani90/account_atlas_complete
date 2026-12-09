import 'dart:convert';
import 'dart:io';

import 'package:cryptography/cryptography.dart';
import 'package:drift/drift.dart';

import 'database.dart';
import 'phase2.dart';
import 'repositories.dart';
import 'tables.dart' show newId;

class AttachmentTooLarge implements Exception {
  @override
  String toString() => 'attachment exceeds the size limit';
}

class AttachmentCorrupt implements Exception {
  @override
  String toString() => 'attachment is damaged or the key is wrong';
}

String _hex(List<int> b) => [for (final x in b) x.toRadixString(16).padLeft(2, '0')].join();

/// Keeps only the file name: no folders, no control characters, bounded length.
String safeFileName(String raw) {
  var n = raw.split(RegExp(r'[\\/]')).last.replaceAll(RegExp(r'[\x00-\x1f\x7f]'), '').trim();
  if (n.isEmpty || n == '.' || n == '..') n = 'file';
  return n.length > 120 ? n.substring(n.length - 120) : n;
}

/// Attachment files are encrypted at rest (AES-256-GCM, id bound as AAD) with a key that
/// lives in the OS secure store, separate from the database key. Only metadata is in the
/// database, so backups/exports/sync carry metadata but NOT file contents (documented limit).
class AttachmentStore {
  AttachmentStore(this.repo, this.dir, List<int> key)
      : _key = SecretKey(List.of(key)) {
    if (key.length != 32) throw ArgumentError('attachment key must be 32 bytes');
  }
  final AtlasRepo repo;
  final Directory dir;
  final SecretKey _key;
  static const maxBytes = 20 * 1024 * 1024;
  AtlasDatabase get db => repo.db;

  Future<String> add(String ownerType, String ownerId, String fileName, List<int> bytes, {String? mime}) async {
    if (!entityTables.containsKey(ownerType)) throw ArgumentError('unknown owner type $ownerType');
    if (bytes.length > maxBytes) throw AttachmentTooLarge();
    final id = newId();
    final path = await _writeEnc(id, bytes);
    try {
      await db.into(db.attachments).insert(AttachmentsCompanion.insert(
          id: Value(id),
          ownerType: ownerType,
          ownerId: ownerId,
          fileName: safeFileName(fileName),
          mime: Value(mime),
          size: Value(bytes.length),
          sha256: Value(_hex((await Sha256().hash(bytes)).bytes)),
          storagePath: Value(path)));
    } catch (_) {
      File('${dir.path}/$path').deleteSync(); // no orphan file without a row
      rethrow;
    }
    await repo.logEvent('attachment', id, 'create', after: await repo.rowOf('attachment', id));
    return id;
  }

  Future<String> _writeEnc(String id, List<int> bytes) async {
    final box = await AesGcm.with256bits().encrypt(bytes, secretKey: _key, aad: id.codeUnits);
    dir.createSync(recursive: true);
    final path = '$id.enc';
    final tmp = File('${dir.path}/$path.tmp');
    await tmp.writeAsBytes(box.concatenation(), flush: true);
    await tmp.rename('${dir.path}/$path');
    return path;
  }

  /// Total raw bytes of files put into one backup/sync snapshot; the rest are skipped.
  static const maxBundleBytes = 80 * 1024 * 1024;

  /// Plain contents of every live attachment this device holds, id -> base64.
  /// Only ever placed inside an ENCRYPTED backup or sync snapshot.
  Future<Map<String, String>> exportFiles() async {
    final out = <String, String>{};
    var total = 0;
    final rows = await (db.select(db.attachments)..where((t) => t.deletedAt.isNull())).get();
    for (final r in rows) {
      if (total + r.size > maxBundleBytes) continue;
      try {
        final b = await read(r.id);
        total += b.length;
        out[r.id] = base64Encode(b);
      } on AttachmentCorrupt {
        // file missing here (not received yet): nothing to send for it
      }
    }
    return out;
  }

  static final _idRe = RegExp(r'^[0-9a-fA-F-]{36}$');

  /// Stores received file contents for attachments whose metadata is already in the database
  /// and whose file is missing here. Every file is checked against the stored size and SHA-256.
  /// Returns how many files were restored.
  Future<int> importFiles(Map files) async {
    var n = 0;
    for (final e in files.entries) {
      final id = e.key, b64 = e.value;
      if (id is! String || b64 is! String || !_idRe.hasMatch(id)) continue;
      final row = await (db.select(db.attachments)..where((t) => t.id.equals(id))).getSingleOrNull();
      if (row == null || row.storagePath != '$id.enc') continue;
      if (File('${dir.path}/${row.storagePath}').existsSync()) continue;
      List<int> bytes;
      try {
        bytes = base64Decode(b64);
      } on FormatException {
        continue;
      }
      if (bytes.length > maxBytes || bytes.length != row.size) continue;
      if (row.sha256 == null || _hex((await Sha256().hash(bytes)).bytes) != row.sha256) continue;
      await _writeEnc(id, bytes);
      n++;
    }
    return n;
  }

  Future<List<int>> read(String id) async {
    final row = await (db.select(db.attachments)..where((t) => t.id.equals(id) & t.deletedAt.isNull())).getSingleOrNull();
    if (row == null || row.storagePath == null) throw AttachmentCorrupt();
    final f = File('${dir.path}/${row.storagePath}');
    if (!f.existsSync()) throw AttachmentCorrupt();
    try {
      final box = SecretBox.fromConcatenation(await f.readAsBytes(), nonceLength: 12, macLength: 16);
      final plain = await AesGcm.with256bits().decrypt(box, secretKey: _key, aad: id.codeUnits);
      if (row.sha256 != null && _hex((await Sha256().hash(plain)).bytes) != row.sha256) throw AttachmentCorrupt();
      return plain;
    } on SecretBoxAuthenticationError {
      throw AttachmentCorrupt();
    } on ArgumentError {
      throw AttachmentCorrupt();
    }
  }

  Stream<List<Attachment>> watch(String ownerType, String ownerId) => (db.select(db.attachments)
        ..where((t) => t.ownerType.equals(ownerType) & t.ownerId.equals(ownerId) & t.deletedAt.isNull())
        ..orderBy([(t) => OrderingTerm.asc(CustomExpression<int>('rowid'))]))
      .watch();

  /// Soft delete: the encrypted file stays so the activity-log undo can bring it back.
  Future<void> remove(String id) => repo.softDelete('attachment', id);
}
