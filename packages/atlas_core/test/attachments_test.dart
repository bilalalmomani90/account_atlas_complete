import 'dart:io';
import 'package:atlas_core/atlas_core.dart';
import 'package:test/test.dart';

void main() {
  late Directory dir;
  setUp(() => dir = Directory.systemTemp.createTempSync('atlas_att'));
  tearDown(() => dir.deleteSync(recursive: true));
  final key = List<int>.generate(32, (i) => i);

  test('safeFileName strips paths and control characters', () {
    expect(safeFileName('../../etc/passwd'), 'passwd');
    expect(safeFileName(r'C:\Users\me\cv.pdf'), 'cv.pdf');
    expect(safeFileName('a\u0000b.txt'), 'ab.txt');
    expect(safeFileName('..'), 'file');
    expect(safeFileName(''), 'file');
  });

  test('attachment: encrypted on disk, roundtrip, tamper and wrong key detected, undoable delete', () async {
    final r = AtlasRepo(AtlasDatabase(openInMemory()));
    final p = await r.addPlatform('P');
    final a = await r.addAccount(platformId: p, displayName: 'acc');
    final store = AttachmentStore(r, dir, key);
    final bytes = 'TOP SECRET CONTRACT TEXT'.codeUnits;

    final id = await store.add('account', a, '../contract.txt', bytes, mime: 'text/plain');
    final rows = await store.watch('account', a).first;
    expect(rows.single.fileName, 'contract.txt');
    expect(rows.single.size, bytes.length);

    final onDisk = File('${dir.path}/$id.enc').readAsBytesSync();
    expect(String.fromCharCodes(onDisk).contains('TOP SECRET'), isFalse);
    expect(await store.read(id), bytes);

    await expectLater(AttachmentStore(r, dir, List.filled(32, 7)).read(id), throwsA(isA<AttachmentCorrupt>()));
    final bad = List<int>.of(onDisk)..[onDisk.length - 1] ^= 1;
    File('${dir.path}/$id.enc').writeAsBytesSync(bad);
    await expectLater(store.read(id), throwsA(isA<AttachmentCorrupt>()));
    File('${dir.path}/$id.enc').writeAsBytesSync(onDisk);
    expect(await store.read(id), bytes);

    await store.remove(id);
    expect(await store.watch('account', a).first, isEmpty);
    final last = (await r.watchActivity(limit: 1).first).first.id;
    await r.undo(last);
    expect((await store.watch('account', a).first).length, 1);
    expect(await store.read(id), bytes);
  });

  test('limits and validation', () async {
    final r = AtlasRepo(AtlasDatabase(openInMemory()));
    final store = AttachmentStore(r, dir, key);
    await expectLater(store.add('account', 'x', 'big.bin', List.filled(AttachmentStore.maxBytes + 1, 0)),
        throwsA(isA<AttachmentTooLarge>()));
    await expectLater(store.add('nope', 'x', 'a.txt', [1]), throwsArgumentError);
    expect(() => AttachmentStore(r, dir, [1, 2, 3]), throwsArgumentError);
    expect(dir.listSync(), isEmpty); // nothing left behind by the failed adds
  });

  test('attachment files travel in sync snapshots and encrypted backups, verified and path-safe', () async {
    final da = AtlasDatabase(openInMemory()), db2 = AtlasDatabase(openInMemory());
    addTearDown(da.close);
    addTearDown(db2.close);
    final ra = AtlasRepo(da), rb = AtlasRepo(db2);
    final dirB = Directory.systemTemp.createTempSync('atlas_att_b');
    addTearDown(() => dirB.deleteSync(recursive: true));
    final sa = AttachmentStore(ra, dir, key);
    final sb = AttachmentStore(rb, dirB, List<int>.generate(32, (i) => 255 - i)); // different key per device
    final p = await ra.addPlatform('P');
    final acc = await ra.addAccount(platformId: p, displayName: 'acc');
    final bytes = 'CONTRACT'.codeUnits;
    final id = await sa.add('account', acc, 'c.txt', bytes);

    final fa = FolderSync(ra, deviceId: 'a', iterations: 1000, attachments: sa);
    final fb = FolderSync(rb, deviceId: 'b', iterations: 1000, attachments: sb);
    final text = await fa.exportEncrypted('pw');
    final rep = await fb.importEncrypted({'a': text}, 'pw');
    expect(rep.attachmentsRestored, 1);
    expect(await sb.read(id), bytes);
    // second exchange does not rewrite what already exists
    expect((await fb.importEncrypted({'a': text}, 'pw')).attachmentsRestored, 0);

    // encrypted backup carries the files, and a tampered file is rejected
    final env = await ra.exportEncrypted('pw', iterations: 1000, attachments: sa);
    final files = await ra.encryptedBackupFiles(env, 'pw');
    expect(files.containsKey(id), isTrue);
    final dirC = Directory.systemTemp.createTempSync('atlas_att_c');
    addTearDown(() => dirC.deleteSync(recursive: true));
    final sc = AttachmentStore(rb, dirC, key);
    expect(await sc.importFiles({id: 'VEFNUEVSRUQ='}), 0); // wrong content: hash mismatch
    expect(await sc.importFiles({'../../evil': 'AAAA'}), 0); // bad id
    expect(await sc.importFiles(files), 1);
  });
}
