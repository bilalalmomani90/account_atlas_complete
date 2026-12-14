import 'package:drift/drift.dart';
import 'database.dart';
import 'links.dart';
import 'phase2.dart';
import 'repositories.dart';

/// One site line typed under an email in the quick form.
class QuickEntry {
  QuickEntry({required this.site, this.url, this.purpose, this.username});
  final String site; // platform name, e.g. "Supabase"
  final String? url; // where to open it
  final String? purpose; // what it is, e.g. "personality analysis app"
  final String? username;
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

extension QuickAdd on AtlasRepo {
  /// The simple path: an email plus the sites that use it, in ONE step.
  /// Reuses the email and the platforms when they already exist (case-insensitive), creates
  /// the missing ones, and links everything. All-or-nothing; bad input throws
  /// [FormatException] before anything is written.
  Future<QuickAddResult> quickAdd(String address, List<QuickEntry> entries) async {
    final addr = address.trim();
    final at = addr.indexOf('@');
    if (at < 1 || at != addr.lastIndexOf('@') || at == addr.length - 1 || RegExp(r'\s').hasMatch(addr)) {
      throw const FormatException('email');
    }
    final urls = <String?>[];
    for (final e in entries) {
      if (_clean(e.site) == null) throw const FormatException('site');
      final raw = _clean(e.url);
      if (raw == null) {
        urls.add(null);
      } else {
        final u = safeWebUri(raw);
        if (u == null) throw const FormatException('url');
        urls.add(u.toString());
      }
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
        final row = await db.into(db.accounts).insertReturning(AccountsCompanion.insert(
            platformId: pid,
            displayName: _clean(e.purpose) ?? username ?? site,
            username: Value(username),
            profileUrl: Value(urls[i])));
        await logCreated('account', row.id);
        await linkAccountEmailOnce(row.id, emailId);
        ids.add(row.id);
      }
      return QuickAddResult(emailId, ids, emailWasNew: found.isEmpty);
    });
  }
}
