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
}
