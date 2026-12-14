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

  test('email -> several sites -> several projects, each project with its own link', () async {
    final res = await r.quickAdd('Me@Mail.com', [
      QuickEntry(site: 'ChatGPT', url: 'chatgpt.com', projects: [
        QuickProject(name: 'resume helper', url: 'chatgpt.com/g/aaa'),
        QuickProject(name: 'game ideas', url: 'https://chatgpt.com/g/bbb'),
        QuickProject(name: 'no link yet'),
      ]),
      QuickEntry(site: 'GitHub', username: 'me', projects: [QuickProject(name: 'atlas', url: 'github.com/me/atlas')]),
    ]);
    expect(res.emailWasNew, isTrue);
    expect(res.accountIds.length, 2);
    expect((await r.watchPlatforms().first).length, 2);

    final ov = (await r.watchEmailOverview().first).single;
    final chat = ov.accounts.firstWhere((a) => a.sub == 'ChatGPT');
    expect(chat.children.map((c) => c.label).toSet(), {'resume helper', 'game ideas', 'no link yet'});
    expect(chat.children.firstWhere((c) => c.label == 'game ideas').url, 'https://chatgpt.com/g/bbb');
    expect(chat.children.firstWhere((c) => c.label == 'resume helper').url, 'https://chatgpt.com/g/aaa');
    expect(chat.children.firstWhere((c) => c.label == 'no link yet').url, isNull);
    expect(ov.accounts.firstWhere((a) => a.sub == 'GitHub').children.single.label, 'atlas');
  });

  test('same email + same site again reuses the account and adds projects, no duplicates', () async {
    final a = await r.quickAdd('me@mail.com', [QuickEntry(site: 'ChatGPT', projects: [QuickProject(name: 'p1')])]);
    final b = await r.quickAdd('ME@mail.com', [
      QuickEntry(site: 'chatgpt', projects: [QuickProject(name: 'P1', url: 'chatgpt.com/x'), QuickProject(name: 'p2')]),
    ]);
    expect(b.emailWasNew, isFalse);
    expect(b.accountIds.single, a.accountIds.single);
    expect((await r.watchAccounts().first).length, 1);
    final chat = (await r.watchEmailOverview().first).single.accounts.single;
    expect(chat.children.length, 2); // p1 reused (and got its link), p2 added
    expect(chat.children.firstWhere((c) => c.label == 'p1').url, 'https://chatgpt.com/x');
  });

  test('two accounts on one site under one email stay separate when usernames differ', () async {
    await r.quickAdd('me@mail.com', [QuickEntry(site: 'Supabase', username: 'one')]);
    await r.quickAdd('me@mail.com', [QuickEntry(site: 'Supabase', username: 'two')]);
    await r.quickAdd('me@mail.com', [QuickEntry(site: 'Supabase', username: 'ONE', projects: [QuickProject(name: 'x')])]);
    expect((await r.watchAccounts().first).length, 2);
  });

  test('addProjectsToAccount adds to an existing site', () async {
    final a = await r.quickAdd('me@mail.com', [QuickEntry(site: 'Vercel')]);
    await r.addProjectsToAccount(a.accountIds.single, [QuickProject(name: 'site1', url: 'site1.vercel.app')]);
    final v = (await r.watchEmailOverview().first).single.accounts.single;
    expect(v.children.single.url, 'https://site1.vercel.app');
  });

  test('bad input writes nothing', () async {
    for (final bad in [
      () => r.quickAdd('no-at', []),
      () => r.quickAdd('a@b.com', [QuickEntry(site: '  ')]),
      () => r.quickAdd('a@b.com', [QuickEntry(site: 'X', url: 'javascript:alert(1)')]),
      () => r.quickAdd('a@b.com', [QuickEntry(site: 'X', projects: [QuickProject(name: ' ')])]),
      () => r.quickAdd('a@b.com', [QuickEntry(site: 'X', projects: [QuickProject(name: 'p', url: 'file:///etc/passwd')])]),
    ]) {
      await expectLater(bad(), throwsA(isA<FormatException>()));
    }
    expect(await r.watchEmails().first, isEmpty);
    expect(await r.watchPlatforms().first, isEmpty);
    expect(await r.watchProjects().first, isEmpty);
  });
}
