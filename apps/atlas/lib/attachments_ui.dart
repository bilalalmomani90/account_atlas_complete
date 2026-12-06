import 'dart:io';
import 'dart:math';
import 'dart:typed_data';
import 'package:atlas_core/atlas_core.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'integrations_page.dart';
import 'help.dart';
import 'strings.dart';

AttachmentStore? _store;

/// Key lives only in the OS secure store (separate from the database key).
Future<AttachmentStore> openAttachmentStore(AtlasRepo repo) async {
  if (_store != null) return _store!;
  const sec = SecureSecretStore();
  var hex = await sec.read('attachment_key');
  if (hex == null) {
    final r = Random.secure();
    hex = [for (var i = 0; i < 32; i++) r.nextInt(256).toRadixString(16).padLeft(2, '0')].join();
    await sec.write('attachment_key', hex);
  }
  final key = [for (var i = 0; i < 64; i += 2) int.parse(hex.substring(i, i + 2), radix: 16)];
  final base = await getApplicationSupportDirectory();
  return _store = AttachmentStore(repo, Directory(p.join(base.path, 'attachments')), key);
}

class AttachmentsSection extends StatelessWidget {
  const AttachmentsSection({super.key, required this.repo, required this.entity, required this.id});
  final AtlasRepo repo;
  final String entity, id;

  void _msg(BuildContext c, String m) {
    if (c.mounted) ScaffoldMessenger.of(c).showSnackBar(SnackBar(content: Text(m)));
  }

  Future<void> _add(BuildContext c) async {
    final s = S.of(c);
    final res = await FilePicker.platform.pickFiles(withData: true);
    final f = res?.files.single;
    if (f == null || f.bytes == null) return;
    try {
      await (await openAttachmentStore(repo)).add(entity, id, f.name, f.bytes!);
    } on AttachmentTooLarge {
      _msg(c, s.t('at_tooBig'));
    }
  }

  Future<void> _save(BuildContext c, Attachment a) async {
    final s = S.of(c);
    try {
      final bytes = await (await openAttachmentStore(repo)).read(a.id);
      await FilePicker.platform.saveFile(fileName: a.fileName, bytes: Uint8List.fromList(bytes));
    } on AttachmentCorrupt {
      _msg(c, s.t('at_corrupt'));
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    return FutureBuilder<AttachmentStore>(
      future: openAttachmentStore(repo),
      builder: (c, snap) {
        final store = snap.data;
        return Card(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            ListTile(
              title: Text(s.t('at_title'), style: Theme.of(c).textTheme.titleMedium),
              subtitle: Text(s.t('at_note'), style: Theme.of(c).textTheme.bodySmall),
              trailing: Wrap(crossAxisAlignment: WrapCrossAlignment.center, children: [
                const HelpIcon('attachments'),
                TextButton.icon(label: Text(s.t('at_add')), icon: const Icon(Icons.attach_file), onPressed: store == null ? null : () => _add(c)),
              ]),
            ),
            if (store != null)
              StreamBuilder<List<Attachment>>(
                stream: store.watch(entity, id),
                builder: (c, snap) => Column(children: [
                  for (final a in snap.data ?? const <Attachment>[])
                    ListTile(
                      dense: true,
                      leading: const Icon(Icons.insert_drive_file_outlined),
                      title: Text(a.fileName),
                      subtitle: Text('${(a.size / 1024).toStringAsFixed(1)} KB'),
                      onTap: () => _save(c, a),
                      trailing: IconButton(
                          tooltip: s.t('delete'), icon: const Icon(Icons.delete_outline, size: 20), onPressed: () => store.remove(a.id)),
                    ),
                ]),
              ),
          ]),
        );
      },
    );
  }
}
