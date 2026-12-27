import 'package:atlas_core/atlas_core.dart';
import 'package:flutter/material.dart';
import 'help.dart';
import 'overview_ui.dart';
import 'pages.dart';
import 'quick_add_page.dart';
import 'smart_import_page.dart';
import 'strings.dart';

/// The first screen: search on top and a few big plain buttons. Everything else is under "More".
class HomePage extends StatelessWidget {
  const HomePage({super.key, required this.repo, required this.integrations, required this.onTheme, required this.onLang});
  final AtlasRepo repo;
  final IntegrationService integrations;
  final VoidCallback onTheme, onLang;

  void _open(BuildContext c, int index) => Navigator.of(c).push(MaterialPageRoute(
      builder: (_) => Shell(repo: repo, integrations: integrations, onTheme: onTheme, onLang: onLang, initial: index, pushed: true)));

  Widget _big(BuildContext c, IconData icon, String title, String sub, VoidCallback go, {bool main = false}) {
    final cs = Theme.of(c).colorScheme;
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Material(
        color: main ? cs.primaryContainer : cs.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(16),
        child: InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: go,
          child: Padding(
            padding: const EdgeInsets.all(18),
            child: Row(children: [
              Icon(icon, size: 36),
              const SizedBox(width: 16),
              Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(title, style: Theme.of(c).textTheme.titleMedium),
                const SizedBox(height: 2),
                Text(sub, style: Theme.of(c).textTheme.bodySmall),
              ])),
            ]),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    return Scaffold(
      appBar: AppBar(title: Text(s.t('home_title')), actions: [
        const HelpIcon('home'),
        TextButton(onPressed: onLang, child: Text(s.t('lang'))),
        IconButton(tooltip: s.t('theme'), onPressed: onTheme, icon: const Icon(Icons.brightness_6)),
      ]),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 640),
          child: ListView(padding: const EdgeInsets.all(16), children: [
            const StepsCard(topic: 'home'),
            GlobalSearch(repo: repo, rest: Column(children: [
              const SizedBox(height: 16),
            _big(context, Icons.add_circle, s.t('home_add_t'), s.t('home_add_s'),
                () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => QuickAddPage(repo: repo))), main: true),
            _big(context, Icons.upload_file, s.t('home_import_t'), s.t('home_import_s'),
                () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => SmartImportPage(repo: repo)))),
            _big(context, Icons.email, s.t('home_mine_t'), s.t('home_mine_s'), () => _open(context, 3)),
            _big(context, Icons.backup, s.t('home_backup_t'), s.t('home_backup_s'), () => _open(context, 10)),
            _big(context, Icons.more_horiz, s.t('home_more_t'), s.t('home_more_s'),
                () => Navigator.of(context).push(MaterialPageRoute(
                    builder: (_) => MorePage(open: (i) => _open(context, i))))),
            ])),
          ]),
        ),
      ),
    );
  }
}

class MorePage extends StatelessWidget {
  const MorePage({super.key, required this.open});
  final void Function(int) open;
  // index in Shell -> key (the label is s.t(key), the one-line explanation is s.t('more_<key>'))
  static const items = <(int, String, IconData)>[
    (1, 'platforms', Icons.public), (2, 'accounts', Icons.person), (4, 'identities', Icons.badge),
    (5, 'projects', Icons.folder), (6, 'resources', Icons.storage), (8, 'graph', Icons.hub),
    (9, 'activity', Icons.history), (11, 'integrations', Icons.cable), (12, 'syncNav', Icons.sync_alt),
    (13, 'security', Icons.shield), (14, 'audit', Icons.fact_check),
  ];
  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    return Scaffold(
      appBar: AppBar(title: Text(s.t('more_title')), actions: const [HelpIcon('more')]),
      body: ListView(children: [
        const StepsCard(topic: 'more'),
        for (final it in items)
          ListTile(
            leading: Icon(it.$3),
            title: Text(s.t(it.$2)),
            subtitle: Text(s.t('more_${it.$2}')),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => open(it.$1),
          ),
      ]),
    );
  }
}
