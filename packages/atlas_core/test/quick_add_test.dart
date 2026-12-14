import 'package:atlas_core/atlas_core.dart';
import 'package:drift/native.dart';
import 'package:test/test.dart';

void main() {
  late AtlasDatabase db;
  late AtlasRepo r;
  setUp(() {
    db = AtlasDatabase(openInMemory());
    r = AtlasRepo(db);
  });
  tearDown(() => db.close());

  test('one step: email + several sites, reused platform, purpose becomes the name', () async {
    final res = await r.quickAdd('Me@Mail.com', [
      QuickEntry(site: 'Supabase', url: 'supabase.com/dashboard/project/abc', purpose: 'personality analysis app'),
      QuickEntry(site: 'supabase', url: 'https://supabase.com/dashboard/project/xyz', purpose: 'game backend'),
      QuickEntry(site: 'GitHub', username: 'me'),
    ]);
    expect(res.emailWasNew, isTrue);
    expect(res.accountIds.length, 3);
    expect((await r.watchPlatforms().first).length, 2); // Supabase reused case-insensitively
    final ov = await r.watchEmailOverview().first;
    expect(ov.single.accounts.map((a) => a.label).toSet(), {'personality analysis app', 'game backend', 'me'});
    expect(ov.single.accounts.firstWhere((a) => a.label == 'game backend').sub, 'Supabase');

    // same email again (different case): sites are added under the SAME email
    final again = await r.quickAdd('me@mail.com', [QuickEntry(site: 'Vercel')]);
    expect(again.emailWasNew, isFalse);
    expect(again.emailId, res.emailId);
    expect((await r.watchEmailOverview().first).single.accounts.length, 4);
  });

  test('bad input writes nothing', () async {
    for (final bad in [
      () => r.quickAdd('no-at', []),
      () => r.quickAdd('a@b.com', [QuickEntry(site: '  ')]),
      () => r.quickAdd('a@b.com', [QuickEntry(site: 'X', url: 'javascript:alert(1)')]),
    ]) {
      await expectLater(bad(), throwsA(isA<FormatException>()));
    }
    expect(await r.watchEmails().first, isEmpty);
    expect(await r.watchPlatforms().first, isEmpty);
  });
}
