import 'dart:async';
import 'package:atlas_core/atlas_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';
import 'detail.dart';
import 'integrations_page.dart' show SecureSecretStore;
import 'quick_add_page.dart';
import 'strings.dart';

/// Search field with a clear button. Calls [onChanged] on every keystroke (prefix matching narrows as you type).
class SearchBox extends StatefulWidget {
  const SearchBox({super.key, required this.hint, required this.onChanged, this.autofocus = false});
  final String hint;
  final ValueChanged<String> onChanged;
  final bool autofocus;
  @override
  State<SearchBox> createState() => _SearchBoxState();
}

class _SearchBoxState extends State<SearchBox> {
  final _c = TextEditingController();
  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(8, 8, 8, 4),
        child: TextField(
          controller: _c,
          autofocus: widget.autofocus,
          textInputAction: TextInputAction.search,
          decoration: InputDecoration(
            prefixIcon: const Icon(Icons.search),
            hintText: widget.hint,
            border: const OutlineInputBorder(),
            suffixIcon: _c.text.isEmpty
                ? null
                : IconButton(
                    icon: const Icon(Icons.close),
                    onPressed: () {
                      _c.clear();
                      widget.onChanged('');
                      setState(() {});
                    }),
          ),
          onChanged: (v) {
            widget.onChanged(v);
            setState(() {});
          },
        ),
      );
}

class _Hit {
  _Hit(this.type, this.id, this.title, this.sub, this.icon, this.fields);
  final String type, id, title;
  final String? sub;
  final IconData icon;
  final List<String> fields;
}

/// Search over emails, sites (accounts) and projects together. Shows [rest] while the box is empty,
/// and the matches (best first) as soon as you type: first letters, Arabic or English.
class GlobalSearch extends StatefulWidget {
  const GlobalSearch({super.key, required this.repo, required this.rest});
  final AtlasRepo repo;
  final Widget rest;
  @override
  State<GlobalSearch> createState() => _GlobalSearchState();
}

class _GlobalSearchState extends State<GlobalSearch> {
  final _subs = <StreamSubscription<Object?>>[];
  List<EmailOverview> emails = [];
  List<AccountOverview> accounts = [];
  List<ProjectOverview> projects = [];
  String q = '';

  @override
  void initState() {
    super.initState();
    _subs.add(widget.repo.watchEmailOverview().listen((v) => setState(() => emails = v)));
    _subs.add(widget.repo.watchAccountOverview().listen((v) => setState(() => accounts = v)));
    _subs.add(widget.repo.watchProjectOverview().listen((v) => setState(() => projects = v)));
  }

  @override
  void dispose() {
    for (final s in _subs) {
      s.cancel();
    }
    super.dispose();
  }

  List<_Hit> _hits() {
    final all = <_Hit>[
      for (final e in emails)
        _Hit('email', e.id, e.address, '${e.accounts.length} · ${e.accounts.map((a) => a.sub).whereType<String>().toSet().join('، ')}', Icons.email, [
          e.address,
          if (e.label != null) e.label!,
          for (final a in e.accounts) ...[a.sub ?? '', a.label, for (final p in a.children) p.label],
        ]),
      for (final a in accounts)
        _Hit('account', a.id, '${a.platform} · ${a.name}', a.emails.map((x) => x.label).join('، '), Icons.person, [
          a.name,
          a.platform,
          if (a.username != null) a.username!,
          for (final e in a.emails) e.label,
          for (final p in a.projects) p.label,
        ]),
      for (final p in projects)
        _Hit('project', p.id, p.name, p.accounts.map((a) => '${a.sub} · ${a.label}').join('، '), Icons.folder, [
          p.name,
          for (final a in p.accounts) ...[a.sub ?? '', a.label],
        ]),
    ];
    return searchFilter(q, all, (h) => h.fields).take(60).toList();
  }

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    final searching = q.trim().isNotEmpty;
    final hits = searching ? _hits() : const <_Hit>[];
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      SearchBox(hint: s.t('search_all_hint'), onChanged: (v) => setState(() => q = v)),
      if (!searching)
        widget.rest
      else if (hits.isEmpty)
        Padding(padding: const EdgeInsets.all(24), child: Center(child: Text(s.t('noResults'))))
      else
        for (final h in hits)
          ListTile(
            leading: Icon(h.icon),
            title: Text(h.title),
            subtitle: (h.sub ?? '').isEmpty ? null : Text(h.sub!, maxLines: 1, overflow: TextOverflow.ellipsis),
            onTap: () => openEntity(context, widget.repo, h.type, h.id),
          ),
    ]);
  }
}

Future<void> openWeb(BuildContext c, String? raw) async {
  final s = S.of(c);
  final u = raw == null ? null : safeWebUri(raw);
  var ok = false;
  if (u != null) {
    try {
      ok = await launchUrl(u, mode: LaunchMode.externalApplication);
    } catch (_) {}
  }
  if (!ok && c.mounted) ScaffoldMessenger.of(c).showSnackBar(SnackBar(content: Text(s.t('link_failed'))));
}

Widget _chip(String text, IconData icon, VoidCallback onTap) => Padding(
      padding: const EdgeInsetsDirectional.only(end: 6, top: 4),
      child: ActionChip(avatar: Icon(icon, size: 16), label: Text(text), onPressed: onTap, visualDensity: VisualDensity.compact),
    );

Widget _line(BuildContext c, String label, List<Widget> chips) => chips.isEmpty
    ? const SizedBox.shrink()
    : Padding(
        padding: const EdgeInsets.only(top: 6),
        child: Wrap(crossAxisAlignment: WrapCrossAlignment.center, children: [
          Text('$label ', style: Theme.of(c).textTheme.labelMedium),
          ...chips,
        ]),
      );

/// One account card: main line (name, platform), emails, identity, sub items.
class AccountCard extends StatelessWidget {
  const AccountCard({super.key, required this.repo, required this.a, this.showPlatform = false});
  final AtlasRepo repo;
  final AccountOverview a;
  final bool showPlatform;

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    final sub = [
      for (final p in a.projects) _chip(p.label, Icons.folder, () => openEntity(context, repo, 'project', p.id)),
      for (final r in a.resources) _chip(r.label, Icons.storage, () => openEntity(context, repo, 'resource', r.id)),
    ];
    return Card(
      margin: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      child: InkWell(
        onTap: () => openEntity(context, repo, 'account', a.id),
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              const Icon(Icons.person),
              const SizedBox(width: 8),
              Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(a.name, style: Theme.of(context).textTheme.titleMedium),
                if (showPlatform) Text(a.platform, style: Theme.of(context).textTheme.bodySmall),
                if ((a.username ?? '').isNotEmpty) Text('@${a.username}', style: Theme.of(context).textTheme.bodySmall),
              ])),
              if (safeWebUri(a.profileUrl ?? '') != null)
                TextButton.icon(
                    icon: const Icon(Icons.open_in_new, size: 18),
                    label: Text(s.t('open_link')),
                    onPressed: () => openWeb(context, a.profileUrl)),
            ]),
            if (a.emails.isEmpty)
              Padding(padding: const EdgeInsets.only(top: 6), child: Text(s.t('no_email_yet'), style: TextStyle(color: Theme.of(context).colorScheme.error)))
            else
              _line(context, s.t('ov_emails'), [
                for (final e in a.emails) _chip(e.label, Icons.email, () => openEntity(context, repo, 'email', e.id)),
              ]),
            if (a.identityName != null)
              _line(context, s.t('identity'), [
                _chip(a.identityName!, Icons.badge, () => openEntity(context, repo, 'identity', a.identityId!)),
              ]),
            _line(context, s.t('ov_sub'), sub),
          ]),
        ),
      ),
    );
  }
}

/// Accounts grouped by platform, each group collapsible with a count; search by first letters.
class AccountsPage extends StatefulWidget {
  const AccountsPage({super.key, required this.repo});
  final AtlasRepo repo;
  @override
  State<AccountsPage> createState() => _AccountsPageState();
}

class _AccountsPageState extends State<AccountsPage> {
  String q = '';

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    final repo = widget.repo;
    return StreamBuilder<List<AccountOverview>>(
      stream: repo.watchAccountOverview(),
      builder: (c, snap) {
        final all = snap.data ?? <AccountOverview>[];
        if (all.isEmpty) return Center(child: Text(s.t('empty')));
        final shown = searchFilter(q, all, (a) => [
              a.name,
              a.platform,
              if (a.username != null) a.username!,
              if (a.identityName != null) a.identityName!,
              for (final e in a.emails) e.label,
              for (final p in a.projects) p.label,
            ]);
        final groups = <String, List<AccountOverview>>{};
        for (final a in shown) {
          groups.putIfAbsent(a.platform, () => []).add(a);
        }
        final searching = q.trim().isNotEmpty;
        return ListView(children: [
          SearchBox(hint: s.t('qa_search'), onChanged: (v) => setState(() => q = v)),
          if (shown.isEmpty) Padding(padding: const EdgeInsets.all(24), child: Center(child: Text(s.t('noResults')))),
          for (final e in groups.entries)
            Card(
              margin: const EdgeInsets.fromLTRB(8, 8, 8, 0),
              child: ExpansionTile(
                key: ValueKey('plat_${e.key}_$searching'),
                initiallyExpanded: searching || groups.length <= 3,
                leading: const Icon(Icons.public),
                title: Text(e.key, style: Theme.of(c).textTheme.titleMedium),
                subtitle: Text('${e.value.length} ${s.t('ov_accounts_n')}'),
                children: [for (final a in e.value) AccountCard(repo: repo, a: a)],
              ),
            ),
          const SizedBox(height: 80),
        ]);
      },
    );
  }
}

/// Emails: each one lists the sites under it (what it is, link, password), with a search box.
class EmailsPage extends StatefulWidget {
  const EmailsPage({super.key, required this.repo});
  final AtlasRepo repo;
  @override
  State<EmailsPage> createState() => _EmailsPageState();
}

class _EmailsPageState extends State<EmailsPage> {
  String q = '';

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    final repo = widget.repo;
    return StreamBuilder<List<EmailOverview>>(
      stream: repo.watchEmailOverview(),
      builder: (c, snap) {
        final all = snap.data ?? <EmailOverview>[];
        if (all.isEmpty) return Center(child: Text(s.t('empty')));
        final shown = searchFilter(q, all, (e) => [
              e.address,
              if (e.label != null) e.label!,
              for (final a in e.accounts) ...[a.sub ?? '', a.label, for (final p in a.children) p.label],
            ]);
        return ListView(children: [
          SearchBox(hint: s.t('qa_search'), onChanged: (v) => setState(() => q = v)),
          for (final e in shown)
            Card(
              margin: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(12, 8, 4, 8),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Row(children: [
                    const Icon(Icons.email),
                    const SizedBox(width: 8),
                    Expanded(
                        child: InkWell(
                            onTap: () => openEntity(c, repo, 'email', e.id),
                            child: Text(e.address, style: Theme.of(c).textTheme.titleMedium))),
                    Text('${e.accounts.length}', style: Theme.of(c).textTheme.bodySmall),
                    IconButton(
                        tooltip: s.t('qa_add_under'),
                        icon: const Icon(Icons.add_circle_outline),
                        onPressed: () => Navigator.of(c).push(MaterialPageRoute(builder: (_) => QuickAddPage(repo: repo, email: e.address)))),
                  ]),
                  if (e.accounts.isEmpty)
                    Padding(padding: const EdgeInsets.only(bottom: 4), child: Text(s.t('ov_plain_email'), style: Theme.of(c).textTheme.bodySmall)),
                  for (final a in e.accounts) _SiteRow(repo: repo, a: a),
                ]),
              ),
            ),
          const SizedBox(height: 80),
        ]);
      },
    );
  }
}

/// One site under an email: "Supabase · personality analysis app" with open / password actions.
class _SiteRow extends StatefulWidget {
  const _SiteRow({required this.repo, required this.a});
  final AtlasRepo repo;
  final LinkRef a;
  @override
  State<_SiteRow> createState() => _SiteRowState();
}

class _SiteRowState extends State<_SiteRow> {
  late Future<String?> _pw = const SecureSecretStore().read(pwKey(widget.a.id));
  AtlasRepo get repo => widget.repo;
  LinkRef get a => widget.a;

  Future<void> _setPw(BuildContext c) async {
    final s = S.of(c);
    final ctl = TextEditingController();
    final v = await showDialog<String>(
        context: c,
        builder: (d) => AlertDialog(
              title: Text(s.t('qa_pw')),
              content: TextField(controller: ctl, obscureText: true, autofocus: true),
              actions: [
                TextButton(onPressed: () => Navigator.pop(d), child: Text(s.t('cancel'))),
                FilledButton(onPressed: () => Navigator.pop(d, ctl.text), child: Text(s.t('save'))),
              ],
            ));
    ctl.dispose();
    if (v == null) return;
    const store = SecureSecretStore();
    if (v.isEmpty) {
      await store.delete(pwKey(a.id));
    } else {
      await store.write(pwKey(a.id), v);
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    final canOpen = safeWebUri(a.url ?? '') != null;
    return FutureBuilder<String?>(
      future: _pw,
      builder: (c, snap) {
        final pw = snap.data;
        return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          InkWell(
          onTap: () => openEntity(c, repo, 'account', a.id),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 2),
            child: Row(children: [
              const Icon(Icons.language, size: 18),
              const SizedBox(width: 8),
              Expanded(child: Text('${a.sub} · ${a.label}')),
              if (pw != null)
                IconButton(
                    tooltip: s.t('qa_copy_pw'),
                    icon: const Icon(Icons.key, size: 20),
                    visualDensity: VisualDensity.compact,
                    onPressed: () {
                      Clipboard.setData(ClipboardData(text: pw));
                      ScaffoldMessenger.of(c).showSnackBar(SnackBar(content: Text(s.t('qa_copied'))));
                    }),
              if (canOpen)
                IconButton(
                    tooltip: s.t('open_link'),
                    icon: const Icon(Icons.open_in_new, size: 20),
                    visualDensity: VisualDensity.compact,
                    onPressed: () => openWeb(c, a.url)),
              PopupMenuButton<String>(
                onSelected: (v) {
                  if (v == 'proj') {
                    Navigator.of(c).push(MaterialPageRoute(
                        builder: (_) => AddProjectsPage(repo: repo, accountId: a.id, title: '${a.sub} · ${a.label}')));
                  }
                  if (v == 'pw') {
                    _setPw(c).then((_) {
                      if (mounted) setState(() => _pw = const SecureSecretStore().read(pwKey(a.id)));
                    });
                  }
                },
                itemBuilder: (_) => [
                  PopupMenuItem(value: 'proj', child: Text(s.t('qa_add_project_to_site'))),
                  PopupMenuItem(value: 'pw', child: Text(pw == null ? s.t('qa_set_pw') : s.t('qa_change_pw'))),
                ],
              ),
            ]),
          ),
        ),
          for (final p in a.children)
            Padding(
              padding: const EdgeInsetsDirectional.only(start: 26),
              child: InkWell(
                onTap: () => openEntity(c, repo, 'project', p.id),
                child: Row(children: [
                  const Icon(Icons.folder_open, size: 16),
                  const SizedBox(width: 6),
                  Expanded(child: Text(p.label, style: Theme.of(c).textTheme.bodyMedium)),
                  if (safeWebUri(p.url ?? '') != null)
                    IconButton(
                        tooltip: s.t('open_link'),
                        icon: const Icon(Icons.open_in_new, size: 18),
                        visualDensity: VisualDensity.compact,
                        onPressed: () => openWeb(c, p.url)),
                ]),
              ),
            ),
        ]);
      },
    );
  }
}

/// Projects: main = the account (platform › name), sub = hosting/database/etc. with addresses.
class ProjectsPage extends StatefulWidget {
  const ProjectsPage({super.key, required this.repo});
  final AtlasRepo repo;
  @override
  State<ProjectsPage> createState() => _ProjectsPageState();
}

class _ProjectsPageState extends State<ProjectsPage> {
  String q = '';

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    final repo = widget.repo;
    return StreamBuilder<List<ProjectOverview>>(
      stream: repo.watchProjectOverview(),
      builder: (c, snap) {
        final all = snap.data ?? <ProjectOverview>[];
        if (all.isEmpty) return Center(child: Text(s.t('empty')));
        final shown = searchFilter(q, all, (p) => [
              p.name,
              p.status,
              for (final a in p.accounts) ...[a.sub ?? '', a.label],
              for (final r in p.resources) r.label,
            ]);
        return ListView(children: [
          SearchBox(hint: s.t('qa_search'), onChanged: (v) => setState(() => q = v)),
          if (shown.isEmpty) Padding(padding: const EdgeInsets.all(24), child: Center(child: Text(s.t('noResults')))),
          for (final p in shown)
            Card(
              margin: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
              child: InkWell(
                onTap: () => openEntity(c, repo, 'project', p.id),
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Row(children: [
                      const Icon(Icons.folder),
                      const SizedBox(width: 8),
                      Expanded(child: Text(p.name, style: Theme.of(c).textTheme.titleMedium)),
                      Text(p.status, style: Theme.of(c).textTheme.bodySmall),
                    ]),
                    if (p.accounts.isEmpty && p.resources.isEmpty)
                      Padding(padding: const EdgeInsets.only(top: 6), child: Text(s.t('ov_no_where'), style: TextStyle(color: Theme.of(c).colorScheme.error))),
                    _line(c, s.t('ov_main'), [
                      for (final a in p.accounts)
                        _chip('${a.sub} › ${a.label}', Icons.person, () => openEntity(c, repo, 'account', a.id)),
                    ]),
                    _line(c, s.t('ov_sub'), [
                      for (final r in p.resources)
                        _chip('${s.maybe('t_${r.sub}') ?? r.sub ?? ''} · ${r.label}', Icons.storage,
                            () => openEntity(c, repo, 'resource', r.id)),
                    ]),
                  ]),
                ),
              ),
            ),
          const SizedBox(height: 80),
        ]);
      },
    );
  }
}
