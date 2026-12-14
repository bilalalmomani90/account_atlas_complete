import 'package:atlas_core/atlas_core.dart';
import 'package:flutter/material.dart';
import 'help.dart';
import 'integrations_page.dart' show SecureSecretStore;
import 'strings.dart';

String pwKey(String accountId) => 'acct_pw_$accountId';

/// A project (name + its own link) under a site.
class ProjPair {
  final name = TextEditingController();
  final url = TextEditingController();
  void dispose() {
    name.dispose();
    url.dispose();
  }
}

/// Editable list of projects; the owner keeps [items] and disposes them.
class ProjectRowsEditor extends StatefulWidget {
  const ProjectRowsEditor({super.key, required this.items});
  final List<ProjPair> items;
  @override
  State<ProjectRowsEditor> createState() => _ProjectRowsEditorState();
}

class _ProjectRowsEditorState extends State<ProjectRowsEditor> {
  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      for (var k = 0; k < widget.items.length; k++)
        Container(
          margin: const EdgeInsets.only(top: 8),
          padding: const EdgeInsets.all(8),
          decoration: BoxDecoration(border: Border.all(color: Theme.of(context).dividerColor), borderRadius: BorderRadius.circular(8)),
          child: Column(children: [
            Row(children: [
              const Icon(Icons.folder_open, size: 18),
              const SizedBox(width: 6),
              Expanded(child: Text('${s.t('qa_project_n')} ${k + 1}', style: Theme.of(context).textTheme.labelLarge)),
              IconButton(
                  tooltip: s.t('delete'),
                  icon: const Icon(Icons.close, size: 18),
                  visualDensity: VisualDensity.compact,
                  onPressed: () => setState(() => widget.items.removeAt(k).dispose())),
            ]),
            TextField(controller: widget.items[k].name, decoration: InputDecoration(labelText: s.t('qa_project_name'), border: const OutlineInputBorder())),
            const SizedBox(height: 8),
            TextField(
                controller: widget.items[k].url,
                keyboardType: TextInputType.url,
                decoration: InputDecoration(labelText: s.t('qa_project_url'), border: const OutlineInputBorder())),
          ]),
        ),
      TextButton.icon(
          onPressed: () => setState(() => widget.items.add(ProjPair())),
          icon: const Icon(Icons.add),
          label: Text(s.t('qa_add_project'))),
    ]);
  }
}

List<QuickProject> collectProjects(List<ProjPair> items) => [
      for (final p in items)
        if (p.name.text.trim().isNotEmpty || p.url.text.trim().isNotEmpty) QuickProject(name: p.name.text, url: p.url.text)
    ];

class _Row {
  final site = TextEditingController();
  final url = TextEditingController();
  final projects = <ProjPair>[];
  final user = TextEditingController();
  final pw = TextEditingController();
  final siteNode = FocusNode();
  bool showPw = false;
  void dispose() {
    siteNode.dispose();
    for (final c in [site, url, user, pw]) {
      c.dispose();
    }
    for (final p in projects) {
      p.dispose();
    }
  }
}

/// The simple way to record things: write the email, then list the sites under it. One screen, one Save.
class QuickAddPage extends StatefulWidget {
  const QuickAddPage({super.key, required this.repo, this.email});
  final AtlasRepo repo;
  /// When set, the email is fixed (adding more sites under an existing email).
  final String? email;
  @override
  State<QuickAddPage> createState() => _QuickAddPageState();
}

class _QuickAddPageState extends State<QuickAddPage> {
  final email = TextEditingController();
  final emailNode = FocusNode();
  final rows = <_Row>[_Row()];
  List<String> knownEmails = [], knownSites = [];
  bool busy = false;

  @override
  void initState() {
    super.initState();
    if (widget.email != null) email.text = widget.email!;
    widget.repo.watchEmails().first.then((l) {
      if (mounted) setState(() => knownEmails = [for (final e in l) e.address]);
    });
    widget.repo.watchPlatforms().first.then((l) {
      if (mounted) setState(() => knownSites = [for (final p in l) p.name]);
    });
  }

  @override
  void dispose() {
    emailNode.dispose();
    email.dispose();
    for (final r in rows) {
      r.dispose();
    }
    super.dispose();
  }

  Widget _auto(TextEditingController c, FocusNode node, List<String> options, String label, {bool enabled = true, TextInputType? type}) =>
      RawAutocomplete<String>(
        textEditingController: c,
        focusNode: node,
        optionsBuilder: (v) {
          final q = v.text.trim().toLowerCase();
          if (q.isEmpty) return const Iterable<String>.empty();
          return options.where((o) => o.toLowerCase().contains(q) && o.toLowerCase() != q).take(6);
        },
        fieldViewBuilder: (ctx, ctl, node, _) =>
            TextField(controller: ctl, focusNode: node, enabled: enabled, keyboardType: type, decoration: InputDecoration(labelText: label, border: const OutlineInputBorder())),
        optionsViewBuilder: (ctx, onSel, opts) => Align(
          alignment: AlignmentDirectional.topStart,
          child: Material(
            elevation: 4,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 220, maxWidth: 360),
              child: ListView(shrinkWrap: true, children: [
                for (final o in opts) ListTile(dense: true, title: Text(o), onTap: () => onSel(o)),
              ]),
            ),
          ),
        ),
      );

  Widget _field(TextEditingController c, String label, {TextInputType? type, bool obscure = false, Widget? suffix}) => TextField(
        controller: c,
        keyboardType: type,
        obscureText: obscure,
        decoration: InputDecoration(labelText: label, border: const OutlineInputBorder(), suffixIcon: suffix),
      );

  Future<void> _save() async {
    final s = S.of(context);
    final used = rows.where((r) => r.site.text.trim().isNotEmpty || r.url.text.trim().isNotEmpty || r.projects.isNotEmpty).toList();
    setState(() => busy = true);
    try {
      final entries = [
        for (final r in used)
          QuickEntry(
            site: r.site.text.trim().isNotEmpty ? r.site.text : _hostOf(r.url.text),
            url: r.url.text,
            username: r.user.text,
            projects: collectProjects(r.projects),
          )
      ];
      final res = await widget.repo.quickAdd(email.text, entries);
      const store = SecureSecretStore();
      for (var i = 0; i < used.length; i++) {
        if (used[i].pw.text.isNotEmpty) await store.write(pwKey(res.accountIds[i]), used[i].pw.text);
      }
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('${s.t('qa_saved')} (${used.length})')));
      Navigator.pop(context, true);
    } on FormatException catch (e) {
      final k = {'email': 'qa_err_email', 'site': 'qa_err_site', 'url': 'qa_err_url', 'project': 'qa_err_project'}[e.message] ?? 'qa_err_email';
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(s.t(k))));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  /// Site name from the link when the name was left empty: "https://app.supabase.com/x" -> "supabase".
  String _hostOf(String raw) {
    final u = safeWebUri(raw);
    if (u == null) return '';
    final parts = u.host.split('.');
    return parts.length >= 2 ? parts[parts.length - 2] : u.host;
  }

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    return Scaffold(
      appBar: AppBar(title: Text(s.t('qa_title')), actions: const [HelpIcon('quick')]),
      body: ListView(padding: const EdgeInsets.all(16), children: [
        const StepsCard(topic: 'quick'),
        const SizedBox(height: 8),
        Text('1. ${s.t('qa_s1')}', style: Theme.of(context).textTheme.titleMedium),
        const SizedBox(height: 8),
        _auto(email, emailNode, knownEmails, s.t('qa_email'), enabled: widget.email == null, type: TextInputType.emailAddress),
        const SizedBox(height: 20),
        Text('2. ${s.t('qa_s2')}', style: Theme.of(context).textTheme.titleMedium),
        Text(s.t('qa_pw_note'), style: Theme.of(context).textTheme.bodySmall),
        for (var i = 0; i < rows.length; i++)
          Card(
            margin: const EdgeInsets.only(top: 12),
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Column(children: [
                Row(children: [
                  Expanded(child: Text('${s.t('qa_site_n')} ${i + 1}', style: Theme.of(context).textTheme.titleSmall)),
                  if (rows.length > 1)
                    IconButton(
                        tooltip: s.t('delete'),
                        icon: const Icon(Icons.close),
                        onPressed: () => setState(() => rows.removeAt(i).dispose())),
                ]),
                _auto(rows[i].site, rows[i].siteNode, knownSites, s.t('qa_site')),
                const SizedBox(height: 8),
                _field(rows[i].url, s.t('qa_url'), type: TextInputType.url),
                const SizedBox(height: 8),
                _field(rows[i].user, s.t('qa_user')),
                const SizedBox(height: 8),
                _field(rows[i].pw, s.t('qa_pw'),
                    obscure: !rows[i].showPw,
                    suffix: IconButton(
                        icon: Icon(rows[i].showPw ? Icons.visibility_off : Icons.visibility),
                        onPressed: () => setState(() => rows[i].showPw = !rows[i].showPw))),
                const Divider(height: 24),
                Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: Text(s.t('qa_projects'), style: Theme.of(context).textTheme.titleSmall)),
                Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: Text(s.t('qa_projects_note'), style: Theme.of(context).textTheme.bodySmall)),
                ProjectRowsEditor(items: rows[i].projects),
              ]),
            ),
          ),
        const SizedBox(height: 8),
        OutlinedButton.icon(
            onPressed: () => setState(() => rows.add(_Row())), icon: const Icon(Icons.add), label: Text(s.t('qa_more'))),
        const SizedBox(height: 20),
        Text('3. ${s.t('qa_s3')}', style: Theme.of(context).textTheme.titleMedium),
        const SizedBox(height: 8),
        FilledButton.icon(
            onPressed: busy ? null : _save, icon: const Icon(Icons.check), label: Text(s.t('save'))),
        const SizedBox(height: 40),
      ]),
    );
  }
}

/// Add projects (name + own link) under a site that already exists.
class AddProjectsPage extends StatefulWidget {
  const AddProjectsPage({super.key, required this.repo, required this.accountId, required this.title});
  final AtlasRepo repo;
  final String accountId, title;
  @override
  State<AddProjectsPage> createState() => _AddProjectsPageState();
}

class _AddProjectsPageState extends State<AddProjectsPage> {
  final items = <ProjPair>[ProjPair()];
  bool busy = false;

  @override
  void dispose() {
    for (final p in items) {
      p.dispose();
    }
    super.dispose();
  }

  Future<void> _save() async {
    final s = S.of(context);
    final list = collectProjects(items);
    if (list.isEmpty) return;
    setState(() => busy = true);
    try {
      await widget.repo.addProjectsToAccount(widget.accountId, list);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('${s.t('qa_saved')} (${list.length})')));
      Navigator.pop(context, true);
    } on FormatException catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(s.t(e.message == 'url' ? 'qa_err_url' : 'qa_err_project'))));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    return Scaffold(
      appBar: AppBar(title: Text(widget.title)),
      body: ListView(padding: const EdgeInsets.all(16), children: [
        Text(s.t('qa_projects_note')),
        ProjectRowsEditor(items: items),
        const SizedBox(height: 16),
        FilledButton.icon(onPressed: busy ? null : _save, icon: const Icon(Icons.check), label: Text(s.t('save'))),
      ]),
    );
  }
}
