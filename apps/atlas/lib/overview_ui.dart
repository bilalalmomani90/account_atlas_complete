import 'package:atlas_core/atlas_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';
import 'detail.dart';
import 'integrations_page.dart' show SecureSecretStore;
import 'quick_add_page.dart';
import 'strings.dart';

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

/// Accounts grouped by platform, each group collapsible with a count.
class AccountsPage extends StatelessWidget {
  const AccountsPage({super.key, required this.repo});
  final AtlasRepo repo;
  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    return StreamBuilder<List<AccountOverview>>(
      stream: repo.watchAccountOverview(),
      builder: (c, snap) {
        final all = snap.data ?? <AccountOverview>[];
        if (all.isEmpty) return Center(child: Text(s.t('empty')));
        final groups = <String, List<AccountOverview>>{};
        for (final a in all) {
          groups.putIfAbsent(a.platform, () => []).add(a);
        }
        return ListView(children: [
          for (final e in groups.entries)
            Card(
              margin: const EdgeInsets.fromLTRB(8, 8, 8, 0),
              child: ExpansionTile(
                key: PageStorageKey('plat_${e.key}'),
                initiallyExpanded: groups.length <= 3,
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

  bool _match(EmailOverview e) {
    if (q.isEmpty) return true;
    final hay = [e.address, for (final a in e.accounts) '${a.sub} ${a.label} ${a.url ?? ''}'].join(' ').toLowerCase();
    return q.split(RegExp(r'\s+')).every(hay.contains);
  }

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    final repo = widget.repo;
    return StreamBuilder<List<EmailOverview>>(
      stream: repo.watchEmailOverview(),
      builder: (c, snap) {
        final all = snap.data ?? <EmailOverview>[];
        if (all.isEmpty) return Center(child: Text(s.t('empty')));
        final shown = all.where(_match).toList();
        return ListView(children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(8, 8, 8, 0),
            child: TextField(
              decoration: InputDecoration(prefixIcon: const Icon(Icons.search), hintText: s.t('qa_search'), border: const OutlineInputBorder()),
              onChanged: (v) => setState(() => q = v.trim().toLowerCase()),
            ),
          ),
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
class ProjectsPage extends StatelessWidget {
  const ProjectsPage({super.key, required this.repo});
  final AtlasRepo repo;
  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    return StreamBuilder<List<ProjectOverview>>(
      stream: repo.watchProjectOverview(),
      builder: (c, snap) {
        final all = snap.data ?? <ProjectOverview>[];
        if (all.isEmpty) return Center(child: Text(s.t('empty')));
        return ListView(children: [
          for (final p in all)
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
