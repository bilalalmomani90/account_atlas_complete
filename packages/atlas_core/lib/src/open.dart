import 'dart:io';
import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:sqlite3/sqlite3.dart';

/// Opens the encrypted database. [hexKey] = 64 hex chars (256-bit random key
/// kept in the OS secure store, never in the DB or backups).
QueryExecutor openEncrypted(File file, String hexKey) {
  // Real checks, not asserts: asserts vanish in release builds, and without them a build lacking
  // the cipher library would silently write an UNENCRYPTED database.
  if (!RegExp(r'^[0-9a-fA-F]{64}$').hasMatch(hexKey)) throw ArgumentError('key must be 256-bit hex');
  return NativeDatabase(file, setup: (raw) {
    if (!_hasCipher(raw)) throw StateError('SQLite3MultipleCiphers is not bundled; refusing to open an unencrypted database');
    raw.execute("PRAGMA key = \"x'$hexKey'\";");
  });
}

bool _hasCipher(Database db) => db.select('PRAGMA cipher;').isNotEmpty;

/// Plain in-memory DB, tests only.
QueryExecutor openInMemory() => NativeDatabase.memory();
