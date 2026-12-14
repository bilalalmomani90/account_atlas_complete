import 'dart:convert';
import 'package:drift/drift.dart';
import 'database.dart';
import 'links.dart';
import 'phase2.dart';
import 'repositories.dart';

/// A project under a site, with its own link (e.g. one of 10 projects on the same service).
class QuickProject {
  QuickProject({required this.name, this.url});
  final String name;
  final String? url;
}

/// One site line typed under an email in the quick form.
class QuickEntry {
  QuickEntry({required this.site, this.url, this.purpose, this.username, this.projects = const []});
  final String site; // platform name, e.g. "ChatGPT"
  final String? url; // the site/account link
  final String? purpose; // optional account name; default: username, else the site name
  final String? username;
  final List<QuickProject> projects;
}

class QuickAddResult {
  QuickAddResult(this.emailId, this.accountIds, {required this.emailWasNew});
  final String emailId;
  final List<String> accountIds; // same order as the entries
  final bool emailWasNew;
}

String? _clean(String? s) {
  final t = s?.trim();
  return t == null || t.isEmpty ? null : t;
}

String? _checkedUrl(String? raw) {
  final r = _clean(raw);
  if (r == null) return null;
  final u = safeWebUri(r);
  if (u == null) throw const FormatException('url');
  return u.toString();
}

String _linksJson(String? url) => jsonEncode([if (url != null) {'label': '', 'url': url}]);

extension QuickAdd on AtlasRepo {
  /// The simple path: an email, the sites that use it, and the projects on each site, in ONE step.
  /// Reuses the email, the platforms (case-insensitive), an account already linked to that email on
  /// that platform (same username, or no username given) and projects with the same name, and
  /// creates only what is missing. All-or-nothing; bad input throws [FormatException] ('email',
  /// 'site', 'project' or 'url') before anything is written.
  Future<QuickAddResult> quickAdd(String address, List<QuickEntry> entries) async {
    final addr = address.trim();
    final at = addr.indexOf('@');
    if (at < 1 || at != addr.lastIndexOf('@') || at == addr.length - 1 || RegExp(r'\s').hasMatch(addr)) {
      throw const FormatException('email');
    }
    final urls = <String?>[];
    final projUrls = <List<String?>>[];
    for (final e in entries) {
      if (_clean(e.site) == null) throw const FormatException('site');
      urls.add(_checkedUrl(e.url));
      projUrls.add([
        for (final p in e.projects)
          if (_clean(p.name) == null) throw const FormatException('project') else _checkedUrl(p.url)
      ]);
    }
    return db.transaction(() async {
      final found = await (db.select(db.emails)
            ..where((t) => t.addressNormalized.equals(normalizeEmail(addr)) & t.deletedAt.isNull()))
          .get();
      final emailId = found.isNotEmpty ? found.first.id : await addEmail(addr);
      final ids = <String>[];
      for (var i = 0; i < entries.length; i++) {
        final e = entries[i];
        final site = e.site.trim();
        final plats = await (db.select(db.platforms)
              ..where((t) => t.name.lower().equals(site.toLowerCase()) & t.deletedAt.isNull()))
            .get();
        final pid = plats.isNotEmpty ? plats.first.id : await addPlatform(site);
        final username = _clean(e.username);
        final existingId = await _accountOnEmail(emailId, pid, username);
        final String accountId;
        if (existingId == null) {
          final row = await db.into(db.accounts).insertReturning(AccountsCompanion.insert(
              platformId: pid,
              displayName: _clean(e.purpose) ?? username ?? site,
              username: Value(username),
              profileUrl: Value(urls[i])));
          await logCreated('account', row.id);
          await linkAccountEmailOnce(row.id, emailId);
          accountId = row.id;
        } else {
          accountId = existingId;
          if (urls[i] != null) {
            final cur = await (db.select(db.accounts)..where((t) => t.id.equals(existingId))).getSingle();
            if (cur.profileUrl == null) await updateFields('account', existingId, {'profile_url': urls[i]});
          }
        }
        await _attachProjects(accountId, e.projects, projUrls[i]);
        ids.add(accountId);
      }
      return QuickAddResult(emailId, ids, emailWasNew: found.isEmpty);
    });
  }

  /// Adds projects (name + own link) under an existing account/site.
  Future<void> addProjectsToAccount(String accountId, List<QuickProject> projects) async {
    final urls = [
      for (final p in projects)
        if (_clean(p.name) == null) throw const FormatException('project') else _checkedUrl(p.url)
    ];
    await db.transaction(() => _attachProjects(accountId, projects, urls));
  }

  Future<String?> _accountOnEmail(String emailId, String platformId, String? username) async {
    final q = db.select(db.accounts).join([
      innerJoin(db.accountEmails, db.accountEmails.accountId.equalsExp(db.accounts.id)),
    ])
      ..where(db.accountEmails.emailId.equals(emailId) &
          db.accountEmails.deletedAt.isNull() &
          db.accounts.platformId.equals(platformId) &
          db.accounts.deletedAt.isNull());
    for (final r in await q.get()) {
      final a = r.readTable(db.accounts);
      if (username == null || (a.username ?? '').toLowerCase() == username.toLowerCase()) return a.id;
    }
    return null;
  }

  Future<void> _attachProjects(String accountId, List<QuickProject> projects, List<String?> urls) async {
    for (var k = 0; k < projects.length; k++) {
      final name = projects[k].name.trim();
      final url = urls[k];
      final q = db.select(db.projects).join([
        innerJoin(db.projectAccounts, db.projectAccounts.projectId.equalsExp(db.projects.id)),
      ])
        ..where(db.projectAccounts.accountId.equals(accountId) &
            db.projectAccounts.deletedAt.isNull() &
            db.projects.deletedAt.isNull() &
            db.projects.name.lower().equals(name.toLowerCase()));
      final existing = await q.get();
      if (existing.isNotEmpty) {
        if (url != null) await updateFields('project', existing.first.readTable(db.projects).id, {'links': _linksJson(url)});
        continue;
      }
      final row = await db.into(db.projects).insertReturning(
          ProjectsCompanion.insert(name: name, links: Value(_linksJson(url))));
      await logCreated('project', row.id);
      await db.into(db.projectAccounts).insert(
          ProjectAccountsCompanion.insert(projectId: row.id, accountId: accountId));
    }
  }
}
