import 'package:material_ui/material_ui.dart' hide Title;

import '../../theme/app_theme.dart';
import 'led.dart';
import 'section_label.dart';

/// One issue of a version: the [label] of its kind, its [details] (one
/// line each, e.g. the media concerned) and, when there is no fix, a [hint]
/// telling what to do by hand.
class IssueEntry {
  const IssueEntry(this.label, {this.details = const [], this.hint});

  final String label;
  final List<String> details;
  final String? hint;
}

/// A fix of the issues of a version, offered as a small button.
class IssueAction {
  const IssueAction(this.label, this.icon, this.onPressed);

  final String label;
  final IconData icon;
  final VoidCallback onPressed;
}

/// Issues of a version (SPEC §5.8 step 3), under the [title] legend: one
/// amber light per issue, the label of its kind, its detail lines and its
/// hint in muted text, then the [actions] that fix them.
class IssueList extends StatelessWidget {
  const IssueList(
    this.title,
    this.entries, {
    super.key,
    this.actions = const [],
  });

  final String title;
  final List<IssueEntry> entries;
  final List<IssueAction> actions;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final text = Theme.of(context).textTheme;
    final muted = context.type.caption.copyWith(color: c.muted);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SectionLabel(title),
        const SizedBox(height: Space.xs),
        for (final entry in entries)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: Space.xxs),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: const EdgeInsets.only(top: Space.xs),
                  child: Led(c.ledAmber),
                ),
                const SizedBox(width: Space.s),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(entry.label, style: text.bodyMedium),
                      for (final line in entry.details)
                        Text(line, style: muted),
                      if (entry.hint case final hint?) Text(hint, style: muted),
                    ],
                  ),
                ),
              ],
            ),
          ),
        if (actions.isNotEmpty) ...[
          const SizedBox(height: Space.xs),
          Wrap(
            spacing: Space.xs,
            runSpacing: Space.xs,
            children: [
              for (final action in actions)
                TextButton.icon(
                  style: TextButton.styleFrom(
                    visualDensity: VisualDensity.compact,
                    textStyle: context.type.small,
                  ),
                  icon: Icon(action.icon, size: IconSize.m),
                  onPressed: action.onPressed,
                  label: Text(action.label),
                ),
            ],
          ),
        ],
      ],
    );
  }
}
