import 'package:atlas_core/atlas_core.dart';
import 'package:flutter/material.dart';
import 'help.dart';
import 'strings.dart';

/// User-defined fields of one record. Definitions are per entity type; values per record.
class CustomFieldsSection extends StatelessWidget {
  const CustomFieldsSection({super.key, required this.repo, required this.entity, required this.id});
  final AtlasRepo repo;
  final String entity, id;

  void _err(BuildContext c, Object e) {
    final s = S.of(c);
    final m = e is FieldValueError ? '${s.t('cf_invalid')} (${s.t('cf_t_${e.reason}')})' : s.t('cf_invalid');
    ScaffoldMessenger.of(c).showSnackBar(SnackBar(content: Text(m)));
  }

  Future<void> _set(BuildContext c, FieldRow f) async {
    final s = S.of(c);
    String? v;
    switch (f.type) {
      case 'bool':
        v = await showDialog<String>(
            context: c,
            builder: (d) => SimpleDialog(title: Text(f.name), children: [
                  for (final o in const ['true', 'false', ''])
                    SimpleDialogOption(
                        onPressed: () => Navigator.pop(d, o), child: Text(o.isEmpty ? s.t('cf_clear') : s.t('cf_$o'))),
                ]));
      case 'choice':
        v = await showDialog<String>(
            context: c,
            builder: (d) => SimpleDialog(title: Text(f.name), children: [
                  for (final o in [...f.options, ''])
                    SimpleDialogOption(onPressed: () => Navigator.pop(d, o), child: Text(o.isEmpty ? s.t('cf_clear') : o)),
                ]));
      case 'date':
        final now = DateTime.now();
        final p = await showDatePicker(
            context: c,
            initialDate: DateTime.tryParse(f.value ?? '') ?? now,
            firstDate: DateTime(1990),
            lastDate: DateTime(2100));
        if (p != null) {
          v = '${p.year.toString().padLeft(4, '0')}-${p.month.toString().padLeft(2, '0')}-${p.day.toString().padLeft(2, '0')}';
        }
      default:
        final ctl = TextEditingController(text: f.value ?? '');
        v = await showDialog<String>(
            context: c,
            builder: (d) => AlertDialog(
                  title: Text(f.name),
                  content: TextField(
                      controller: ctl,
                      autofocus: true,
                      keyboardType: f.type == 'number' ? const TextInputType.numberWithOptions(decimal: true) : null),
                  actions: [
                    TextButton(onPressed: () => Navigator.pop(d), child: Text(s.t('cancel'))),
                    FilledButton(onPressed: () => Navigator.pop(d, ctl.text), child: Text(s.t('save'))),
                  ],
                ));
    }
    if (v == null) return;
    try {
      await repo.setFieldValue(f.defId, id, v);
    } catch (e) {
      if (c.mounted) _err(c, e);
    }
  }

  Future<void> _add(BuildContext c) async {
    final s = S.of(c);
    final name = TextEditingController(), opts = TextEditingController();
    var type = 'text';
    final ok = await showDialog<bool>(
        context: c,
        builder: (d) => StatefulBuilder(
            builder: (d, setS) => AlertDialog(
                  title: Text(s.t('cf_add')),
                  content: SingleChildScrollView(
                      child: Column(mainAxisSize: MainAxisSize.min, children: [
                    TextField(controller: name, decoration: InputDecoration(labelText: s.t('cf_name'))),
                    DropdownButtonFormField<String>(
                      initialValue: type,
                      decoration: InputDecoration(labelText: s.t('cf_type')),
                      items: [for (final t in fieldTypes) DropdownMenuItem(value: t, child: Text(s.t('cf_t_$t')))],
                      onChanged: (v) => setS(() => type = v ?? 'text'),
                    ),
                    if (type == 'choice')
                      TextField(controller: opts, decoration: InputDecoration(labelText: s.t('cf_options'))),
                  ])),
                  actions: [
                    TextButton(onPressed: () => Navigator.pop(d, false), child: Text(s.t('cancel'))),
                    FilledButton(onPressed: () => Navigator.pop(d, true), child: Text(s.t('save'))),
                  ],
                )));
    if (ok != true) return;
    try {
      await repo.addFieldDef(entity, name.text,
          valueType: type,
          options: [for (final o in opts.text.split(RegExp(r'[,،;]')).map((x) => x.trim())) if (o.isNotEmpty) o]);
    } on ArgumentError {
      if (c.mounted) _err(c, 'x');
    }
  }

  String _show(BuildContext c, FieldRow f) {
    final s = S.of(c);
    if (f.value == null) return '—';
    if (f.type == 'bool') return s.t('cf_${f.value}');
    return f.value!;
  }

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    return StreamBuilder<List<FieldRow>>(
      stream: repo.watchFields(entity, id),
      builder: (c, snap) {
        final rows = snap.data ?? const <FieldRow>[];
        return Card(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            ListTile(
              title: Text(s.t('cf_title'), style: Theme.of(c).textTheme.titleMedium),
              trailing: Wrap(crossAxisAlignment: WrapCrossAlignment.center, children: [
                const HelpIcon('customFields'),
                TextButton.icon(label: Text(s.t('cf_add')), icon: const Icon(Icons.add), onPressed: () => _add(c)),
              ]),
            ),
            for (final f in rows)
              ListTile(
                dense: true,
                title: Text(f.name),
                subtitle: Text(_show(c, f)),
                onTap: () => _set(c, f),
                trailing: IconButton(
                    tooltip: s.t('delete'),
                    icon: const Icon(Icons.delete_outline, size: 20),
                    onPressed: () => repo.removeFieldDef(f.defId)),
              ),
          ]),
        );
      },
    );
  }
}
