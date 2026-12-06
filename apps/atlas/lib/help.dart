import 'package:flutter/material.dart';
import 'strings.dart';

/// Numbered steps for [topic]: keys hp_<topic>_1, hp_<topic>_2, ... until one is missing.
List<String> helpSteps(BuildContext c, String topic) {
  final s = S.of(c);
  final out = <String>[];
  for (var i = 1;; i++) {
    final x = s.maybe('hp_${topic}_$i');
    if (x == null) break;
    out.add(x);
  }
  return out;
}

Widget numberedSteps(BuildContext c, List<String> steps) => Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (var i = 0; i < steps.length; i++)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              CircleAvatar(radius: 13, child: Text('${i + 1}', style: const TextStyle(fontSize: 13))),
              const SizedBox(width: 10),
              Expanded(child: Text(steps[i])),
            ]),
          ),
      ],
    );

Future<void> showHelp(BuildContext context, String topic) {
  final s = S.of(context);
  return showDialog<void>(
    context: context,
    builder: (c) => AlertDialog(
      title: Text(s.t('hp_how')),
      content: SingleChildScrollView(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
          Text(s.t('hp_${topic}_c'), style: const TextStyle(fontWeight: FontWeight.bold)),
          const SizedBox(height: 12),
          numberedSteps(c, helpSteps(c, topic)),
        ]),
      ),
      actions: [FilledButton(onPressed: () => Navigator.pop(c), child: Text(s.t('hp_close')))],
    ),
  );
}

/// The "?" button: opens the numbered how-to for [topic].
class HelpIcon extends StatelessWidget {
  const HelpIcon(this.topic, {super.key});
  final String topic;
  @override
  Widget build(BuildContext context) => IconButton(
        tooltip: S.of(context).t('help'),
        icon: const Icon(Icons.help_outline),
        visualDensity: VisualDensity.compact,
        onPressed: () => showHelp(context, topic),
      );
}

/// A one-line explanation above [child] (usually a button) plus a "?" with the numbered steps.
class Explained extends StatelessWidget {
  const Explained({super.key, required this.topic, required this.child});
  final String topic;
  final Widget child;
  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Padding(
        padding: const EdgeInsetsDirectional.only(start: 8, top: 8),
        child: Row(children: [
          Expanded(child: Text(s.t('hp_${topic}_c'), style: Theme.of(context).textTheme.bodySmall)),
          HelpIcon(topic),
        ]),
      ),
      child,
    ]);
  }
}

/// Collapsible "how do I use this page" card with numbered steps. Open the first time a page is
/// shown in a session, collapsed afterwards.
class StepsCard extends StatefulWidget {
  const StepsCard({super.key, required this.topic});
  final String topic;
  static final _seen = <String>{};
  @override
  State<StepsCard> createState() => _StepsCardState();
}

class _StepsCardState extends State<StepsCard> {
  late final bool _first = StepsCard._seen.add(widget.topic);

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    return ConstrainedBox(
      constraints: BoxConstraints(maxHeight: MediaQuery.of(context).size.height * 0.4),
      child: SingleChildScrollView(
        child: Card(
          margin: const EdgeInsets.fromLTRB(8, 8, 8, 0),
          child: ExpansionTile(
            leading: const Icon(Icons.lightbulb_outline),
            initiallyExpanded: _first,
            title: Text(s.t('hp_page_title')),
            subtitle: Text(s.t('hp_${widget.topic}_c')),
            childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
            expandedCrossAxisAlignment: CrossAxisAlignment.start,
            children: [numberedSteps(context, helpSteps(context, widget.topic))],
          ),
        ),
      ),
    );
  }
}
