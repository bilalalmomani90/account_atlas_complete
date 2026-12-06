import 'package:atlas_core/atlas_core.dart';
import 'package:drift/native.dart';
import 'package:test/test.dart';


void main() {
  test('overview groups accounts, emails, projects, resources', () async {
    final db = AtlasDatabase(openInMemory());
    addTearDown(db.close);
    final r = AtlasRepo(db);
    final gh = await r.addPlatform('GitHub');
    final a1 = await r.addAccount(platformId: gh, displayName: 'one', username: 'u1');
    final a2 = await r.addAccount(platformId: gh, displayName: 'two');
    final e = await r.addEmail('x@y.com');
    await r.addEmail('plain@y.com');
    await r.linkAccountEmailOnce(a1, e);
    await r.linkAccountEmailOnce(a2, e);
    final p = await r.addProject('site');
    await r.linkProjectAccount(p, a1);
    final res = await r.addResource('hosting', 'vercel');
    await r.linkProjectResource(p, res);

    final accs = await r.watchAccountOverview().first;
    expect(accs.length, 2);
    expect(accs.first.platform, 'GitHub');
    final one = accs.firstWhere((x) => x.id == a1);
    expect(one.emails.single.label, 'x@y.com');
    expect(one.projects.single.label, 'site');
    expect(accs.firstWhere((x) => x.id == a2).projects, isEmpty);

    final ems = await r.watchEmailOverview().first;
    expect(ems.firstWhere((x) => x.address == 'x@y.com').accounts.length, 2);
    expect(ems.firstWhere((x) => x.address == 'plain@y.com').accounts, isEmpty);

    final prs = await r.watchProjectOverview().first;
    expect(prs.single.accounts.single.sub, 'GitHub');
    expect(prs.single.resources.single.label, 'vercel');
  });
}
