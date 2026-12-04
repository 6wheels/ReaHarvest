import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:reaharvest_library/reaharvest_library.dart';

import '../../l10n/app_localizations.dart';
import '../../state/navigation.dart';
import '../../state/providers.dart';
import '../../theme/app_theme.dart';
import '../kit/kit.dart';
import '../common/labels.dart';
import '../common/layout_labels.dart';
import '../to_sort/to_sort_page.dart';

/// Width of a segment of the display mode bar.
const _segmentWidth = 28.0;

/// Filter chips, saved views, "To sort" / "To adopt" and display mode, below
/// the search bar (SPEC §5.2). Chips offering a single value are hidden.
class FilterBar extends ConsumerWidget {
  const FilterBar({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final options = ref.watch(filterOptionsProvider);
    final navigation = ref.watch(navigationProvider);
    final filter = navigation.filter;
    final notifier = ref.read(navigationProvider.notifier);
    final owners = ref.watch(ownerNamesProvider);
    final configured = ref.watch(settingsProvider.select((s) => s.libraries));
    final toSort = ref.watch(toSortCountProvider);
    // Titles with a version to adopt, as shown once filtered.
    final toAdopt = {for (final (t, _) in ref.watch(toAdoptProvider)) t.id}
        .length;
    void set(TitleFilter f) => notifier.setFilter(f);

    final hasViews = ref.watch(
      navigationProvider.select((n) => n.savedViews.isNotEmpty),
    );
    final filters = <Widget>[
      for (final (:level, :values) in options.levels)
        if (_offered(values.length, filter.levels[level.key]))
          _MultiChoiceChip<String>(
            label: layoutLevelLabel(l10n, level),
            options: values,
            selected: filter.levels[level.key] ?? const {},
            labelOf: (v) => levelValueLabel(l10n, v),
            onChanged: (s) => set(filter.withLevel(level.key, s)),
          ),
      if (_offered(options.libraries.length, filter.libraries))
        _MultiChoiceChip(
          label: l10n.filterLibrary,
          options: [for (final l in options.libraries) l.id],
          selected: filter.libraries,
          // A saved filter may name a library without titles any more, or
          // even a removed one (raw id).
          labelOf: (id) =>
              configured.where((l) => l.id == id).firstOrNull?.displayName ??
              id,
          onChanged: (s) => set(filter.copyWith(libraries: s)),
        ),
      if (_offered(options.modes.length, filter.modes))
        _MultiChoiceChip(
          label: l10n.filterMode,
          options: options.modes,
          selected: filter.modes,
          labelOf: (m) => modeLabel(l10n, m),
          onChanged: (s) => set(filter.copyWith(modes: s)),
        ),
      if (_offered(options.statuses.length, filter.statuses))
        _MultiChoiceChip(
          label: l10n.filterStatus,
          options: options.statuses,
          selected: filter.statuses,
          labelOf: (s) => statusLabel(l10n, s),
          onChanged: (s) => set(filter.copyWith(statuses: s)),
        ),
      if (_offered(options.owners.length, filter.owners))
        _MultiChoiceChip(
          label: l10n.filterOwner,
          options: options.owners,
          selected: filter.owners,
          labelOf: (o) => owners[o] ?? l10n.unknownOwner,
          onChanged: (s) => set(filter.copyWith(owners: s)),
        ),
      if (_offered(options.tags.length, filter.tags))
        _MultiChoiceChip(
          label: l10n.filterTags,
          options: options.tags,
          selected: filter.tags,
          labelOf: (t) => t,
          same: (a, b) => a.toLowerCase() == b.toLowerCase(),
          onChanged: (s) => set(filter.copyWith(tags: s)),
        ),
      if (options.missingPlugins || filter.missingPlugins)
        Pill(
          l10n.filterMissingPlugins,
          icon: Icons.extension_off_outlined,
          active: filter.missingPlugins,
          onPressed: () =>
              set(filter.copyWith(missingPlugins: !filter.missingPlugins)),
        ),
      if (options.missingMedia || filter.missingMedia)
        Pill(
          l10n.filterMissingMedia,
          icon: Icons.music_off_outlined,
          active: filter.missingMedia,
          onPressed: () =>
              set(filter.copyWith(missingMedia: !filter.missingMedia)),
        ),
      if (options.noVersion || filter.noVersion)
        Pill(
          l10n.filterNoVersion,
          icon: Icons.layers_clear_outlined,
          active: filter.noVersion,
          onPressed: () => set(filter.copyWith(noVersion: !filter.noVersion)),
        ),
    ];
    final chips = <Widget>[
      ...filters,
      if (filters.isNotEmpty || hasViews) const _SavedViewsChip(),
      if (!filter.isEmpty)
        Pill(
          l10n.clearFilters,
          icon: Icons.close_rounded,
          onPressed: () => set(const TitleFilter()),
        ),
    ];

    final c = context.colors;
    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: Space.m,
        vertical: Space.sm,
      ),
      decoration: BoxDecoration(
        color: c.surface,
        border: Border(bottom: BorderSide(color: c.border)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Wrap(
              spacing: Space.sm,
              runSpacing: Space.sm,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: chips,
            ),
          ),
          const SizedBox(width: Space.m),
          if (toSort > 0) ...[
            Pill(
              l10n.toSort,
              count: toSort,
              icon: Icons.move_down_rounded,
              onPressed: () => openToSort(context),
            ),
            const SizedBox(width: Space.s),
          ],
          if (toAdopt > 0) ...[
            Pill(
              l10n.toAdopt,
              count: toAdopt,
              icon: Icons.add_task_rounded,
              active: filter.toAdopt,
              onPressed: () => set(filter.copyWith(toAdopt: !filter.toAdopt)),
            ),
            const SizedBox(width: Space.s),
          ],
          _DisplaySwitch(
            selected: navigation.displayMode,
            onChanged: notifier.setDisplayMode,
          ),
        ],
      ),
    );
  }
}

/// Whether a value filter is offered: at least two values, or one of its
/// values is selected.
bool _offered(int values, Set<Object?>? selected) =>
    values > 1 || (selected?.isNotEmpty ?? false);

/// Display mode selector: a row of square switches in one frame, as high
/// as the filter switches; the selected one is lit.
class _DisplaySwitch extends StatelessWidget {
  const _DisplaySwitch({required this.selected, required this.onChanged});

  final DisplayMode selected;
  final ValueChanged<DisplayMode> onChanged;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final l10n = AppLocalizations.of(context);
    final modes = [
      (DisplayMode.cards, Icons.grid_view_rounded, l10n.displayCards),
      (DisplayMode.list, Icons.view_list_rounded, l10n.displayList),
      (DisplayMode.tree, Icons.account_tree_outlined, l10n.displayTree),
    ];
    return Container(
      height: Sizes.control,
      padding: const EdgeInsets.all(Space.xxs),
      decoration: BoxDecoration(
        color: c.raised,
        borderRadius: BorderRadius.circular(Radii.s),
        border: Border.all(color: c.border),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        spacing: Space.xxs,
        children: [
          for (final (mode, icon, tooltip) in modes)
            Tooltip(
              message: tooltip,
              child: PressableSurface(
                color: mode == selected
                    ? c.accent.withValues(alpha: Alpha.tint)
                    : Colors.transparent,
                radius: Radii.xs,
                onTap: () => onChanged(mode),
                child: SizedBox(
                  width: _segmentWidth,
                  height: Sizes.segment,
                  child: Icon(
                    icon,
                    size: IconSize.s,
                    color: mode == selected ? c.accent : c.muted,
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// Chip opening a menu of checkable values. From the keyboard: the arrows
/// move through the values, Space checks or unchecks one, Enter or Escape
/// closes the menu.
class _MultiChoiceChip<T> extends StatefulWidget {
  const _MultiChoiceChip({
    super.key,
    required this.label,
    required this.options,
    required this.selected,
    required this.labelOf,
    required this.onChanged,
    this.same = _equal,
  });

  final String label;
  final List<T> options;
  final Set<T> selected;
  final String Function(T) labelOf;
  final ValueChanged<Set<T>> onChanged;

  /// Whether two values are the same one (e.g. ignoring case).
  final bool Function(T, T) same;

  static bool _equal(Object? a, Object? b) => a == b;

  @override
  State<_MultiChoiceChip<T>> createState() => _MultiChoiceChipState<T>();
}

class _MultiChoiceChipState<T> extends State<_MultiChoiceChip<T>> {
  final _menu = MenuController();

  /// The first value, focused when the menu opens.
  final _first = FocusNode();

  @override
  void dispose() {
    _first.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final _MultiChoiceChip(
      :label,
      :options,
      :selected,
      :labelOf,
      :onChanged,
      :same,
    ) = widget;
    bool isChecked(T v) => selected.any((s) => same(s, v));
    // Selected values no longer offered stay listed, to be cleared.
    final values = [
      ...options,
      ...selected.where((s) => !options.any((o) => same(o, s))),
    ];
    final text = switch (selected.length) {
      0 => label,
      1 => '$label$labelSeparator${labelOf(selected.single)}',
      final n => '$label$labelSeparator$n',
    };
    return MenuAnchor(
      controller: _menu,
      alignmentOffset: const Offset(0, Space.xs),
      onOpen: () => focusMenuEntry(_first),
      menuChildren: [
        MenuLegend(label),
        for (final (i, v) in values.indexed)
          // Space (and a click) toggles the value, Enter closes.
          CallbackShortcuts(
            bindings: {
              const SingleActivator(LogicalKeyboardKey.enter): _menu.close,
              const SingleActivator(LogicalKeyboardKey.numpadEnter):
                  _menu.close,
            },
            child: MenuItemButton(
              focusNode: i == 0 ? _first : null,
              closeOnActivate: false,
              leadingIcon: ChoiceLight(checked: isChecked(v)),
              onPressed: () => onChanged(
                isChecked(v)
                    ? {
                        for (final s in selected)
                          if (!same(s, v)) s,
                      }
                    : {...selected, v},
              ),
              child: Text(labelOf(v)),
            ),
          ),
      ],
      builder: (context, controller, _) => Pill(
        text,
        menuOpen: controller.isOpen,
        active: selected.isNotEmpty,
        onPressed: () =>
            controller.isOpen ? controller.close() : controller.open(),
      ),
    );
  }
}

/// Chip opening the saved views; its first entry is focused on opening, so
/// that the keyboard (arrows, Enter, Escape) drives the menu.
class _SavedViewsChip extends ConsumerStatefulWidget {
  const _SavedViewsChip();

  @override
  ConsumerState<_SavedViewsChip> createState() => _SavedViewsChipState();
}

class _SavedViewsChipState extends ConsumerState<_SavedViewsChip> {
  final _first = FocusNode();

  @override
  void dispose() {
    _first.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final views = ref.watch(navigationProvider.select((n) => n.savedViews));
    final notifier = ref.read(navigationProvider.notifier);
    return MenuAnchor(
      alignmentOffset: const Offset(0, Space.xs),
      onOpen: () => focusMenuEntry(_first),
      menuChildren: [
        MenuLegend(l10n.views),
        if (views.isEmpty)
          MenuItemButton(onPressed: null, child: Text(l10n.noSavedView)),
        for (final (i, v) in views.indexed)
          MenuItemButton(
            focusNode: i == 0 ? _first : null,
            onPressed: () => notifier.applyView(v),
            trailingIcon: IconButton(
              tooltip: l10n.deleteView,
              iconSize: IconSize.s,
              visualDensity: VisualDensity.compact,
              onPressed: () => notifier.deleteView(v.name),
              icon: const Icon(Icons.close_rounded),
            ),
            child: Text(v.name),
          ),
        const Padding(
          padding: EdgeInsets.symmetric(vertical: Space.xs),
          child: Divider(height: Sizes.hairline),
        ),
        MenuItemButton(
          // The first entry when no view is saved yet.
          focusNode: views.isEmpty ? _first : null,
          leadingIcon: const Icon(Icons.bookmark_add_outlined),
          onPressed: () async {
            final name = await _askViewName(context);
            if (name != null) notifier.saveView(name);
          },
          child: Text(l10n.saveView),
        ),
      ],
      builder: (context, controller, _) => Pill(
        l10n.views,
        icon: Icons.bookmark_outline_rounded,
        menuOpen: controller.isOpen,
        onPressed: () =>
            controller.isOpen ? controller.close() : controller.open(),
      ),
    );
  }

  static Future<String?> _askViewName(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final controller = TextEditingController();
    void submit(BuildContext context) {
      final name = controller.text.trim();
      if (name.isNotEmpty) Navigator.of(context).pop(name);
    }

    return showGlassDialog<String>(
      context,
      (context) => AlertDialog(
        title: Text(l10n.saveView),
        content: TextField(
          controller: controller,
          autofocus: true,
          decoration: InputDecoration(labelText: l10n.viewName),
          onSubmitted: (_) => submit(context),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: Text(l10n.cancel),
          ),
          FilledButton(
            onPressed: () => submit(context),
            child: Text(actionLabel(l10n.saveView)),
          ),
        ],
      ),
    );
  }
}
