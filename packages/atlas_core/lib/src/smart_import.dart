import 'links.dart';
import 'quick_add.dart';
import 'repositories.dart';
import 'search_text.dart';

/// Turns loose text (notes, a PDF's text, a CSV, a pasted list) into emails -> sites -> projects.
/// It only GUESSES: the app shows the result for approval before anything is saved, and passwords
/// found in the text are counted but never kept.
class ParsedSite {
  ParsedSite(this.name, {this.url, this.username});
  String name;
  String? url;
  String? username;
  final List<QuickProject> projects = [];
}

class ParsedEmail {
  ParsedEmail(this.address);
  final String address;
  final List<ParsedSite> sites = [];
}

class ParseResult {
  final List<ParsedEmail> emails = [];

  /// Sites/links found before any email was seen (the user can pick an email for them).
  final List<ParsedSite> unassigned = [];
  int passwordsSkipped = 0;

  int get siteCount => emails.fold(0, (n, e) => n + e.sites.length) + unassigned.length;
  int get projectCount =>
      emails.fold(0, (n, e) => n + e.sites.fold(0, (m, s) => m + s.projects.length)) +
      unassigned.fold(0, (n, s) => n + s.projects.length);
  bool get isEmpty => emails.isEmpty && unassigned.isEmpty;
}

const maxImportChars = 2000000;

final _emailRe = RegExp(r'[A-Za-z0-9._%+\-]+@[A-Za-z0-9\-]+(?:\.[A-Za-z0-9\-]+)+');
final _urlRe = RegExp(
    r'''(?:https?://|www\.)[^\s<>"')\]]+|\b(?:[a-z0-9][a-z0-9-]*\.)+(?:com|net|org|io|dev|app|ai|co|me|tech|so|cloud|xyz|info|site|online|page|sh)\b(?:/[^\s<>"')\]]*)?''',
    caseSensitive: false);
final _lead = RegExp(r'^[\s\-*•·▪►>#]*(?:\d+[.)]\s*)?');
final _pwRe = RegExp(
    r'^[\s\-*•·▪►>#]*(?:\d+[.)]\s*)?(?:password|passwd|pass|pwd|كلمة\s*(?:ال)?(?:سر|مرور)|الرقم\s*السري|باسورد)\s*[:：=\-–]',
    caseSensitive: false);
final _kvRe = RegExp(r'^[\s\-*•·▪►>#]*(?:\d+[.)]\s*)?([^:：=\n]{1,30}?)\s*[:：=]\s*(.+)$');
final _inlinePwRe = RegExp(r'^\s*[:;|]\S+');
final _hasLetter = RegExp(r'\p{L}', unicode: true);

const _siteByDomain = {
  'github.com': 'GitHub', 'github.io': 'GitHub', 'gitlab.com': 'GitLab', 'bitbucket.org': 'Bitbucket',
  'supabase.com': 'Supabase', 'supabase.co': 'Supabase', 'vercel.com': 'Vercel', 'vercel.app': 'Vercel',
  'netlify.com': 'Netlify', 'netlify.app': 'Netlify', 'firebase.google.com': 'Firebase',
  'firebaseapp.com': 'Firebase', 'web.app': 'Firebase', 'firebase.com': 'Firebase',
  'cloudflare.com': 'Cloudflare', 'pages.dev': 'Cloudflare', 'workers.dev': 'Cloudflare',
  'chatgpt.com': 'ChatGPT', 'openai.com': 'OpenAI', 'claude.ai': 'Claude', 'anthropic.com': 'Anthropic',
  'google.com': 'Google', 'gmail.com': 'Gmail', 'facebook.com': 'Facebook', 'instagram.com': 'Instagram',
  'x.com': 'X', 'twitter.com': 'X', 'tiktok.com': 'TikTok', 'youtube.com': 'YouTube', 'discord.com': 'Discord',
  'steampowered.com': 'Steam', 'epicgames.com': 'Epic Games', 'microsoft.com': 'Microsoft', 'live.com': 'Microsoft',
  'apple.com': 'Apple', 'amazon.com': 'Amazon', 'huggingface.co': 'Hugging Face', 'hf.space': 'Hugging Face',
  'npmjs.com': 'npm', 'replit.com': 'Replit', 'repl.co': 'Replit', 'figma.com': 'Figma', 'notion.so': 'Notion',
  'slack.com': 'Slack', 'telegram.org': 'Telegram', 'linkedin.com': 'LinkedIn', 'reddit.com': 'Reddit',
  'twitch.tv': 'Twitch', 'paypal.com': 'PayPal', 'heroku.com': 'Heroku', 'herokuapp.com': 'Heroku',
  'render.com': 'Render', 'onrender.com': 'Render', 'railway.app': 'Railway', 'expo.dev': 'Expo',
  'stripe.com': 'Stripe', 'streamlit.app': 'Streamlit', 'canva.com': 'Canva', 'trello.com': 'Trello',
  'mongodb.com': 'MongoDB', 'neon.tech': 'Neon', 'planetscale.com': 'PlanetScale', 'godaddy.com': 'GoDaddy',
  'namecheap.com': 'Namecheap',
};

/// Addresses of the form <project>.<suffix>: the first label is a project name on that service.
const _hostingSuffix = {
  'vercel.app', 'netlify.app', 'pages.dev', 'workers.dev', 'github.io', 'web.app', 'firebaseapp.com',
  'herokuapp.com', 'onrender.com', 'repl.co', 'streamlit.app', 'railway.app', 'hf.space', 'supabase.co',
};

final _knownNames = {for (final n in _siteByDomain.values.toSet()) if (n.length >= 3) n: RegExp('(^|[^A-Za-z])${RegExp.escape(n)}(\$|[^A-Za-z])', caseSensitive: false)};

String _registrable(String host) {
  String? best;
  for (final k in _siteByDomain.keys) {
    if ((host == k || host.endsWith('.$k')) && (best == null || k.length > best.length)) best = k;
  }
  if (best != null) return best;
  final p = host.split('.');
  if (p.length <= 2) return host;
  const second = {'co', 'com', 'org', 'net', 'gov', 'edu', 'ac'};
  final n = (p.last.length == 2 && second.contains(p[p.length - 2])) ? 3 : 2;
  return p.sublist(p.length - n).join('.');
}

String _capitalise(String s) => s.isEmpty ? s : s[0].toUpperCase() + s.substring(1);

String _siteFromDomain(String dom) => _siteByDomain[dom] ?? _capitalise(dom.split('.').first);

String _cut(String s, int n) => s.length <= n ? s : s.substring(0, n);

class _Ctx {
  ParsedEmail? cur;
  ParsedSite? last;
  String? pendingUser;
}

class _Builder {
  final res = ParseResult();
  final _emails = <String, ParsedEmail>{};

  ParsedEmail email(String addr) {
    final k = addr.toLowerCase();
    return _emails.putIfAbsent(k, () {
      final e = ParsedEmail(addr);
      res.emails.add(e);
      return e;
    });
  }

  ParsedSite site(ParsedEmail? e, String name) {
    final n = _cut(name.trim(), 60);
    final list = e?.sites ?? res.unassigned;
    for (final s in list) {
      if (s.name.toLowerCase() == n.toLowerCase()) return s;
    }
    final s = ParsedSite(n);
    list.add(s);
    return s;
  }

  void project(ParsedSite s, String name, String? url) {
    final n = _cut(name.trim(), 120);
    if (n.isEmpty) return;
    for (final p in s.projects) {
      if (p.name.toLowerCase() == n.toLowerCase()) {
        if (p.url == null && url != null) {
          s.projects[s.projects.indexOf(p)] = QuickProject(name: p.name, url: url);
        }
        return;
      }
    }
    s.projects.add(QuickProject(name: n, url: url));
  }

  void addUrl(String raw, String? label, _Ctx c, {String? siteName}) {
    final uri = safeWebUri(raw.replaceAll(RegExp(r'[.,;،]+$'), ''));
    if (uri == null) return;
    final host = uri.host.toLowerCase().replaceFirst(RegExp(r'^www\.'), '');
    final dom = _registrable(host);
    final name = siteName ?? _siteFromDomain(dom);
    final segs = [for (final s in uri.pathSegments) if (s.isNotEmpty) s];
    final lab = (label ?? '').trim();
    final labIsName = lab.isEmpty || lab.toLowerCase() == name.toLowerCase();
    String? proj;
    String? user;
    if (_hostingSuffix.contains(dom) && host != dom) {
      proj = host.substring(0, host.length - dom.length - 1);
    } else if (dom == 'github.com' && segs.length >= 2) {
      proj = segs[1];
      user = segs[0];
    } else if (segs.length >= 2) {
      proj = labIsName ? segs.last : lab;
    } else if (segs.length == 1 && !labIsName) {
      proj = lab;
    }
    final s = site(c.cur, name);
    c.last = s;
    if (user != null) s.username ??= user;
    if (c.pendingUser != null) {
      s.username ??= c.pendingUser;
      c.pendingUser = null;
    }
    if (proj != null) {
      project(s, proj, uri.toString());
    } else {
      s.url ??= uri.toString();
    }
  }
}

String? _known(String text) {
  for (final e in _knownNames.entries) {
    if (e.value.hasMatch(text)) return e.key;
  }
  return null;
}

bool _shortName(String s) {
  if (s.length < 2 || s.length > 40) return false;
  if (!_hasLetter.hasMatch(s)) return false;
  if (s.split(RegExp(r'\s+')).length > 4) return false;
  if (RegExp(r'[.!?؟]$').hasMatch(s)) return false;
  if (RegExp(r'[:/\\(){}<>=@]').hasMatch(s)) return false;
  return true;
}

// ---------------- field names (normalised: lower case, Arabic letter variants merged) ----------------
const _roleWords = {
  'email': {'email', 'e-mail', 'mail', 'gmail', 'بريد', 'البريد', 'ايميل', 'الايميل', 'بريد الكتروني', 'البريد الالكتروني'},
  'user': {'username', 'user', 'user name', 'login', 'id', 'اسم المستخدم', 'المستخدم', 'يوزر', 'اليوزر', 'معرف'},
  'site': {'site', 'website', 'platform', 'service', 'موقع', 'الموقع', 'منصه', 'المنصه', 'خدمه', 'الخدمه'},
  'url': {'url', 'link', 'رابط', 'الرابط', 'لينك', 'اللينك'},
  'project': {'project', 'app', 'application', 'game', 'مشروع', 'المشروع', 'تطبيق', 'التطبيق', 'لعبه', 'اللعبه', 'برنامج', 'البرنامج'},
  'password': {'password', 'pass', 'pwd', 'كلمه السر', 'كلمه المرور', 'الرقم السري', 'باسورد'},
};

String? _role(String key) {
  final k = normalizeForSearch(key).trim();
  for (final e in _roleWords.entries) {
    if (e.value.contains(k)) return e.key;
  }
  return null;
}

// ---------------- table (CSV / TSV) ----------------
List<List<String>> _csv(String text, String d) {
  final rows = <List<String>>[];
  var row = <String>[];
  final cell = StringBuffer();
  var inQ = false;
  for (var i = 0; i < text.length; i++) {
    final ch = text[i];
    if (inQ) {
      if (ch == '"') {
        if (i + 1 < text.length && text[i + 1] == '"') {
          cell.write('"');
          i++;
        } else {
          inQ = false;
        }
      } else {
        cell.write(ch);
      }
    } else if (ch == '"' && cell.isEmpty) {
      inQ = true;
    } else if (ch == d) {
      row.add(cell.toString());
      cell.clear();
    } else if (ch == '\n') {
      row.add(cell.toString());
      cell.clear();
      rows.add(row);
      row = <String>[];
    } else {
      cell.write(ch);
    }
  }
  if (cell.isNotEmpty || row.isNotEmpty) {
    row.add(cell.toString());
    rows.add(row);
  }
  return rows;
}

ParseResult? _parseTable(String text) {
  final first = text.split('\n').firstWhere((l) => l.trim().isNotEmpty, orElse: () => '');
  String? d;
  var most = 0;
  for (final c in [',', ';', '\t']) {
    final n = c.allMatches(first).length;
    if (n > most) {
      most = n;
      d = c;
    }
  }
  if (d == null) return null;
  final rows = _csv(text, d).where((r) => r.any((c) => c.trim().isNotEmpty)).toList();
  if (rows.length < 2) return null;
  final cols = <String, int>{};
  for (var i = 0; i < rows.first.length; i++) {
    final r = _role(rows.first[i]);
    if (r != null) cols.putIfAbsent(r, () => i);
  }
  if (cols.length < 2 || !(cols.containsKey('email') || cols.containsKey('url') || cols.containsKey('site'))) return null;
  String cellOf(List<String> r, String role) {
    final i = cols[role];
    return i == null || i >= r.length ? '' : r[i].trim();
  }

  final b = _Builder();
  final c = _Ctx();
  for (final r in rows.skip(1)) {
    if (cellOf(r, 'password').isNotEmpty) b.res.passwordsSkipped++;
    final em = _emailRe.firstMatch(cellOf(r, 'email'))?.group(0);
    if (em != null) {
      c.cur = b.email(em);
      c.last = null;
    }
    final site = cellOf(r, 'site');
    final url = cellOf(r, 'url');
    final proj = cellOf(r, 'project');
    final user = cellOf(r, 'user');
    ParsedSite? s;
    final uri = url.isEmpty ? null : safeWebUri(url);
    if (uri != null) {
      if (proj.isNotEmpty) {
        final host = uri.host.toLowerCase().replaceFirst(RegExp(r'^www\.'), '');
        s = b.site(c.cur, site.isEmpty ? _siteFromDomain(_registrable(host)) : site);
        c.last = s;
        b.project(s, proj, uri.toString());
      } else {
        b.addUrl(url, null, c, siteName: site.isEmpty ? null : site);
        s = c.last;
      }
    } else if (site.isNotEmpty) {
      s = b.site(c.cur, site);
      c.last = s;
      if (proj.isNotEmpty) b.project(s, proj, null);
    } else if (proj.isNotEmpty && c.last != null) {
      s = c.last;
      b.project(c.last!, proj, null);
    }
    if (user.isNotEmpty && s != null) s.username ??= _cut(user, 80);
  }
  return b.res;
}

// ---------------- free text ----------------
ParseResult _parseFree(String text) {
  final b = _Builder();
  final c = _Ctx();
  for (var line in text.split('\n')) {
    line = line.trim();
    if (line.isEmpty) continue;
    if (_pwRe.hasMatch(line)) {
      b.res.passwordsSkipped++;
      continue;
    }
    // "Role: value" lines
    final kv = _kvRe.firstMatch(line);
    final role = kv == null ? null : _role(kv.group(1)!);
    if (kv != null && role != null && role != 'password') {
      final v = kv.group(2)!.trim();
      final urlIn = _urlRe.firstMatch(v)?.group(0);
      final plain = v.replaceAll(_urlRe, '').trim();
      switch (role) {
        case 'email':
          for (final m in _emailRe.allMatches(v)) {
            c.cur = b.email(m.group(0)!);
            c.last = null;
          }
        case 'user':
          if (c.last != null) {
            c.last!.username ??= _cut(v, 80);
          } else {
            c.pendingUser = _cut(v, 80);
          }
        case 'site':
          if (urlIn != null) {
            b.addUrl(urlIn, null, c, siteName: plain.isEmpty ? null : plain);
          } else if (plain.isNotEmpty) {
            c.last = b.site(c.cur, plain);
            if (c.pendingUser != null) {
              c.last!.username ??= c.pendingUser;
              c.pendingUser = null;
            }
          }
        case 'url':
          if (urlIn != null) b.addUrl(urlIn, null, c, siteName: c.last != null && c.last!.url == null ? c.last!.name : null);
        case 'project':
          {
            if (plain.isEmpty && urlIn == null) break;
            final pu = urlIn == null ? null : safeWebUri(urlIn)?.toString();
            if (c.last == null && urlIn != null) {
              b.addUrl(urlIn, plain.isEmpty ? null : plain, c);
            } else {
              final s = c.last ?? b.site(c.cur, 'Other');
              c.last = s;
              b.project(s, plain.isEmpty ? (urlIn ?? '') : plain, pu);
            }
          }
      }
      continue;
    }
    // generic line: emails, urls, loose site names
    var rest = line;
    var sawEmail = false;
    for (final m in _emailRe.allMatches(line)) {
      c.cur = b.email(m.group(0)!);
      c.last = null;
      c.pendingUser = null;
      sawEmail = true;
      if (_inlinePwRe.hasMatch(line.substring(m.end))) b.res.passwordsSkipped++;
    }
    if (sawEmail) {
      rest = rest.replaceAllMapped(RegExp('${_emailRe.pattern}(?:\\s*[:;|]\\S+)?'), (_) => ' ');
    }
    final urls = [for (final m in _urlRe.allMatches(rest)) m.group(0)!];
    rest = rest.replaceAll(_urlRe, ' ').replaceFirst(_lead, '').replaceAll(RegExp(r'[\s,;|:–—-]+$'), '').replaceAll(RegExp(r'^[\s,;|:–—-]+'), '').trim();
    if (urls.isNotEmpty) {
      for (final u in urls) {
        b.addUrl(u, rest.isEmpty ? null : rest, c);
      }
      continue;
    }
    if (rest.isEmpty) continue;
    final known = _known(rest);
    if (known != null) {
      c.last = b.site(c.cur, known);
      if (c.pendingUser != null) {
        c.last!.username ??= c.pendingUser;
        c.pendingUser = null;
      }
    } else if (c.cur != null && !sawEmail && _shortName(rest)) {
      c.last = b.site(c.cur, rest);
    }
  }
  return b.res;
}

/// Entry point: tries a table first (CSV/TSV with recognisable headers), otherwise free text.
ParseResult parseImportText(String text) {
  var t = text.length > maxImportChars ? text.substring(0, maxImportChars) : text;
  t = t.replaceAll('\r\n', '\n').replaceAll('\r', '\n').replaceFirst('\uFEFF', '');
  return _parseTable(t) ?? _parseFree(t);
}

class ImportApplied {
  ImportApplied(this.emails, this.sites, this.projects, this.failed);
  final int emails, sites, projects, failed;
}

extension SmartImportApply on AtlasRepo {
  /// Saves what the user approved. [unassigned] sites are attached to [unassignedEmail] (skipped if null).
  Future<ImportApplied> applyParsedImport(List<ParsedEmail> emails,
      {List<ParsedSite> unassigned = const [], String? unassignedEmail}) async {
    var e = 0, s = 0, p = 0, failed = 0;
    final all = [
      ...emails,
      if (unassignedEmail != null && unassigned.isNotEmpty) ParsedEmail(unassignedEmail)..sites.addAll(unassigned),
    ];
    for (final em in all) {
      try {
        await quickAdd(em.address, [
          for (final x in em.sites)
            QuickEntry(site: x.name, url: x.url, username: x.username, projects: x.projects),
        ]);
        e++;
        s += em.sites.length;
        p += em.sites.fold(0, (n, x) => n + x.projects.length);
      } on FormatException {
        failed++;
      }
    }
    return ImportApplied(e, s, p, failed);
  }
}
