import 'dart:io';
import 'package:atlas_core/atlas_core.dart';
import 'package:sqlite3/sqlite3.dart' as raw;
import 'package:test/test.dart';

void main() {
  test('database file is really encrypted: unreadable without the key, readable with it', () async {
    final dir = Directory.systemTemp.createTempSync('atlas_enc');
    addTearDown(() => dir.deleteSync(recursive: true));
    final file = File('${dir.path}/atlas.db');
    final key = List.filled(64, 'a').join();

    final db = AtlasDatabase(openEncrypted(file, key));
    await AtlasRepo(db).addPlatform('Secret platform name');
    await db.close();

    // plain SQLite must fail, and the plaintext must not appear in the file bytes
    final plain = raw.sqlite3.open(file.path);
    expect(() => plain.select('SELECT count(*) FROM sqlite_master'), throwsA(isA<raw.SqliteException>()));
    plain.dispose();
    expect(String.fromCharCodes(file.readAsBytesSync()).contains('Secret platform name'), isFalse);

    // wrong key fails, right key works
    final wrong = AtlasDatabase(openEncrypted(file, List.filled(64, 'b').join()));
    await expectLater(AtlasRepo(wrong).watchPlatforms().first, throwsA(anything));
    await wrong.close();
    final again = AtlasDatabase(openEncrypted(file, key));
    expect((await AtlasRepo(again).watchPlatforms().first).single.name, 'Secret platform name');
    await again.close();
  });
}
