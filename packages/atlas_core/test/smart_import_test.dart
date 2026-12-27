import 'package:atlas_core/atlas_core.dart';
import 'package:drift/native.dart';
import 'package:test/test.dart';

void main() {
  test('free text: emails, sites, project links, usernames; passwords are skipped', () {
    final r = parseImportText('''
me@mail.com
GitHub
https://github.com/me/atlas
Supabase: https://supabase.com/dashboard/project/abc
username: bilal
Password: secret123
other@mail.com
ChatGPT
https://chatgpt.com
my project - https://chatgpt.com/g/xyz
''');
    expect(r.emails.map((e) => e.address), ['me@mail.com', 'other@mail.com']);
    final a = r.emails[0];
    expect(a.sites.map((s) => s.name), ['GitHub', 'Supabase']);
    expect(a.sites[0].username, 'me');
    expect(a.sites[0].projects.map((p) => p.name), ['atlas']);
    expect(a.sites[1].username, 'bilal');
    expect(a.sites[1].projects.single.name, 'abc');
    expect(a.sites[1].projects.single.url, 'https://supabase.com/dashboard/project/abc');
    expect(r.passwordsSkipped, 1);
    final b = r.emails[1];
    expect(b.sites.single.url, 'https://chatgpt.com');
    expect(b.sites.single.projects.single.name, 'my project');
    expect(b.sites.single.projects.single.url, 'https://chatgpt.com/g/xyz');
    expect(r.unassigned, isEmpty);
  });

  test('CSV with headers; blank email repeats the previous one; hosting domains become projects', () {
    final r = parseImportText('''email,site,url,project,username,password
a@x.com,Vercel,https://vercel.com,,aa,p1
a@x.com,,https://myapp.vercel.app,,,
,Supabase,https://supabase.com/dashboard/project/zzz,Game DB,,x
b@x.com,Netlify,,,,
''');
    expect(r.emails.map((e) => e.address), ['a@x.com', 'b@x.com']);
    final v = r.emails[0].sites.firstWhere((s) => s.name == 'Vercel');
    expect(v.url, 'https://vercel.com');
    expect(v.username, 'aa');
    expect(v.projects.single.name, 'myapp');
    expect(v.projects.single.url, 'https://myapp.vercel.app');
    final s = r.emails[0].sites.firstWhere((s) => s.name == 'Supabase');
    expect(s.projects.single.name, 'Game DB');
    expect(r.emails[1].sites.single.name, 'Netlify');
    expect(r.passwordsSkipped, 2);
  });

  test('Arabic labels', () {
    final r = parseImportText('البريد: ali@mail.com\nالموقع: GitHub\nاسم المستخدم: ali99\nمشروع: تطبيق الطقس\n');
    final s = r.emails.single.sites.single;
    expect(s.name, 'GitHub');
    expect(s.username, 'ali99');
    expect(s.projects.single.name, 'تطبيق الطقس');
  });

  test('links before any email are kept apart; email:password combos and long sentences make no junk', () {
    final r = parseImportText('https://github.com/me/repo\nme@x.com:secret\nThis is a long sentence that should not become a site name at all.\n');
    expect(r.unassigned.single.name, 'GitHub');
    expect(r.unassigned.single.projects.single.name, 'repo');
    expect(r.emails.single.address, 'me@x.com');
    expect(r.emails.single.sites, isEmpty);
    expect(r.passwordsSkipped, 1);
  });

  test('same email/site written twice is merged; unsafe links are ignored', () {
    final r = parseImportText('a@b.com\nGitHub\ngithub.com/me/one\nA@B.com\ngithub.com/me/two\njavascript:alert(1)\n');
    expect(r.emails.length, 1);
    expect(r.emails.single.sites.single.projects.map((p) => p.name), ['one', 'two']);
  });

  test('applyParsedImport saves what was approved, nothing else', () async {
    final db = AtlasDatabase(openInMemory());
    addTearDown(db.close);
    final repo = AtlasRepo(db);
    final r = parseImportText('a@x.com\nGitHub\ngithub.com/me/atlas\nb@x.com\nNetlify\n');
    final done = await repo.applyParsedImport([r.emails.first]);
    expect(done.emails, 1);
    expect(done.projects, 1);
    final ov = await repo.watchEmailOverview().first;
    expect(ov.map((e) => e.address), ['a@x.com']);
    expect(ov.single.accounts.single.children.single.label, 'atlas');
  });
}
