import 'package:atlas_core/atlas_core.dart';
import 'package:flutter/material.dart';
import 'help.dart';
import 'import_files.dart';
import 'strings.dart';

/// Pick a PDF / text / CSV / ZIP (or paste text): the app finds emails, sites and projects, shows
/// them for approval, and saves only what is ticked. Passwords found in the text are never saved.
class SmartImportPage extends StatefulWidget {
  const SmartImportPage({super.key, required this.repo});
  final AtlasRepo repo;
  @override
  State<SmartImportPage> createState() => _SmartImportPageState();
}

class _SmartImportPageState extends State<SmartImportPage> {
  final paste = TextEditingController();
  final unassignedEmail = TextEditingController();
  ParseResult? result;
  final offEmails = <int>{}; // unticked emails
  final offSites = <String>{}; // unticked "emailIndex:siteIndex"
  final offLoose = <int>{}; // unticked unassigned sites
  Set<String> known = {};
  List<String> notes = [];
  bool busy = false;

  @override
  void initState() {
    super.initState();
    widget.repo.watchEmails().first.then((l) {
      if (mounted) setState(() => known = {for (final e in l) e.address.toLowerCase()});
    });
  }

  @override
  void dispose() {
    paste.dispose();
    unassignedEmail.dispose();
    super.dispose();
  }

  String _problemText(S s, String code) {
    final i = code.indexOf(':');
    final kind = code.substring(0, i), name = code.substring(i + 1);
    final key = {'pdf_scanned': 'imp_pdf_scanned', 'too_big': 'imp_too_big', 'unsupported': 'imp_unsupported'}[kind] ?? 'imp_read_err';
    return '${s.t(key)} ($name)';
  }

  void _show(String text, List<String> problems) {
    final s = S.of(context);
    final r = parseImportText(text);
    setState(() {
      result = r;
      offEmails.clear();
      offSites.clear();
      offLoose.clear();
      notes = [for (final p in problems) _problemText(s, p)];
    });
  }

  Future<void> _pick() async {
    final s = S.of(context);
    setState(() => busy = true);
    try {
      final r = await pickAndReadImportFiles();
      if (r == null || !mounted) return;
      if (r.texts.isEmpty) {
        setState(() {
          result = null;
          notes = [for (final p in r.problems) _problemText(s, p)];
          if (notes.isEmpty) notes = [s.t('imp_nothing')];
        });
      } else {
        _show(r.texts.map((x) => x.text).join('\n\n'), r.problems);
      }
    } catch (_) {
      if (mounted) setState(() => notes = [S.of(context).t('imp_read_err')]);
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> _save() async {
    final s = S.of(context);
    final r = result!;
    final emails = <ParsedEmail>[];
    for (var i = 0; i < r.emails.length; i++) {
      if (offEmails.contains(i)) continue;
      final e = ParsedEmail(r.emails[i].address);
      for (var j = 0; j < r.emails[i].sites.length; j++) {
        if (!offSites.contains('$i:$j')) e.sites.add(r.emails[i].sites[j]);
      }
      emails.add(e);
    }
    final loose = [for (var k = 0; k < r.unassigned.length; k++) if (!offLoose.contains(k)) r.unassigned[k]];
    final target = unassignedEmail.text.trim();
    setState(() => busy = true);
    try {
      final done = await widget.repo.applyParsedImport(emails,
          unassigned: loose, unassignedEmail: target.isEmpty ? null : target);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text('${s.t('imp_done')}: ${done.emails} ${s.t('emails')} · ${done.sites} ${s.t('imp_sites')} · ${done.projects} ${s.t('projects')}'
              '${done.failed == 0 ? '' : '\n${s.t('imp_failed')}: ${done.failed}'}')));
      Navigator.pop(context, true);
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Widget _siteTile(S s, ParsedSite x, bool on, ValueChanged<bool?> change) => CheckboxListTile(
        dense: true,
        value: on,
        onChanged: change,
        controlAffinity: ListTileControlAffinity.leading,
        title: Text(x.name),
        subtitle: Text([
          if (x.url != null) x.url!,
          if (x.username != null) '@${x.username}',
          for (final p in x.projects) '• ${p.name}',
        ].join('\n')),
        isThreeLine: x.projects.isNotEmpty,
      );

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    final r = result;
    return Scaffold(
      appBar: AppBar(title: Text(s.t('imp_title')), actions: const [HelpIcon('smartImport')]),
      body: ListView(padding: const EdgeInsets.all(16), children: [
        const StepsCard(topic: 'smartImport'),
        const SizedBox(height: 8),
        Text('1. ${s.t('imp_s1')}', style: Theme.of(context).textTheme.titleMedium),
        const SizedBox(height: 8),
        FilledButton.icon(
            style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(56)),
            onPressed: busy ? null : _pick,
            icon: const Icon(Icons.upload_file),
            label: Text(s.t('imp_pick'))),
        Padding(padding: const EdgeInsets.only(top: 4), child: Text(s.t('imp_pick_note'), style: Theme.of(context).textTheme.bodySmall)),
        const SizedBox(height: 12),
        TextField(
            controller: paste,
            minLines: 3,
            maxLines: 8,
            decoration: InputDecoration(labelText: s.t('imp_paste'), border: const OutlineInputBorder())),
        const SizedBox(height: 8),
        OutlinedButton.icon(
            onPressed: busy ? null : () => _show(paste.text, const []),
            icon: const Icon(Icons.auto_fix_high),
            label: Text(s.t('imp_go'))),
        for (final n in notes) Padding(padding: const EdgeInsets.only(top: 8), child: Text(n, style: TextStyle(color: Theme.of(context).colorScheme.error))),
        if (r != null) ...[
          const Divider(height: 32),
          Text('2. ${s.t('imp_s2')}', style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 4),
          if (r.isEmpty)
            Text(s.t('imp_nothing'))
          else ...[
            Text('${s.t('imp_found')}: ${r.emails.length} ${s.t('emails')} · ${r.siteCount} ${s.t('imp_sites')} · ${r.projectCount} ${s.t('projects')}'),
            Text(s.t('imp_note'), style: Theme.of(context).textTheme.bodySmall),
            if (r.passwordsSkipped > 0)
              Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: Text('${s.t('imp_pw_skipped')} (${r.passwordsSkipped})', style: TextStyle(color: Theme.of(context).colorScheme.tertiary))),
            const SizedBox(height: 8),
            for (var i = 0; i < r.emails.length; i++)
              Card(
                child: ExpansionTile(
                  initiallyExpanded: r.emails.length <= 5,
                  leading: Checkbox(
                      value: !offEmails.contains(i),
                      onChanged: (v) => setState(() => v == true ? offEmails.remove(i) : offEmails.add(i))),
                  title: Text(r.emails[i].address),
                  subtitle: Text('${known.contains(r.emails[i].address.toLowerCase()) ? s.t('imp_exists') : s.t('imp_new')} · ${r.emails[i].sites.length} ${s.t('imp_sites')}'),
                  children: [
                    for (var j = 0; j < r.emails[i].sites.length; j++)
                      _siteTile(s, r.emails[i].sites[j], !offSites.contains('$i:$j') && !offEmails.contains(i),
                          (v) => setState(() => v == true ? offSites.remove('$i:$j') : offSites.add('$i:$j'))),
                  ],
                ),
              ),
            if (r.unassigned.isNotEmpty) ...[
              const SizedBox(height: 8),
              Text(s.t('imp_unassigned'), style: Theme.of(context).textTheme.titleSmall),
              Text(s.t('imp_unassigned_note'), style: Theme.of(context).textTheme.bodySmall),
              const SizedBox(height: 4),
              TextField(
                  controller: unassignedEmail,
                  keyboardType: TextInputType.emailAddress,
                  decoration: InputDecoration(labelText: s.t('qa_email'), border: const OutlineInputBorder())),
              for (var k = 0; k < r.unassigned.length; k++)
                _siteTile(s, r.unassigned[k], !offLoose.contains(k),
                    (v) => setState(() => v == true ? offLoose.remove(k) : offLoose.add(k))),
            ],
            const Divider(height: 32),
            Text('3. ${s.t('imp_s3')}', style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 8),
            FilledButton.icon(
                style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(56)),
                onPressed: busy ? null : _save,
                icon: const Icon(Icons.check),
                label: Text(s.t('imp_save'))),
          ],
        ],
        const SizedBox(height: 40),
      ]),
    );
  }
}
