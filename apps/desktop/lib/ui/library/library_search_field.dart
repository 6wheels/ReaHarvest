import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:reaharvest_domain/reaharvest_domain.dart' as domain show Title;

import '../../l10n/app_localizations.dart';
import '../../state/navigation.dart';
import '../../state/providers.dart';
import '../../theme/app_theme.dart';
import '../title_detail/title_detail_page.dart';
import 'title_actions.dart';

/// Search bar, focused on startup; shows the restored or applied query.
/// Search field of the library title bar: filters the titles as one types;
/// a discreet button or Escape clears it.
class LibrarySearchField extends ConsumerStatefulWidget {
  const LibrarySearchField({
    super.key,
    required this.focusNode,
    this.autofocus = true,
  });

  final FocusNode focusNode;

  /// Focused on startup (the showcase turns it off).
  final bool autofocus;

  @override
  ConsumerState<LibrarySearchField> createState() => _LibrarySearchFieldState();
}

class _LibrarySearchFieldState extends ConsumerState<LibrarySearchField> {
  late final _controller = TextEditingController(
    text: ref.read(navigationProvider).query,
  );

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _clear() {
    _controller.clear();
    ref.read(navigationProvider.notifier).setQuery('');
  }

  /// The title found, when the search is not empty and has exactly one
  /// result.
  domain.Title? _single() {
    if (ref.read(navigationProvider).query.isEmpty) return null;
    final results = ref.read(visibleTitlesProvider);
    return results.length == 1 ? results.single : null;
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(navigationProvider.select((n) => n.query), (_, query) {
      if (query != _controller.text) _controller.text = query;
    });
    final l10n = AppLocalizations.of(context);
    final empty = ref.watch(navigationProvider.select((n) => n.query.isEmpty));
    final c = context.colors;
    final mac = defaultTargetPlatform == TargetPlatform.macOS;
    final shortcut = mac ? '⌘F' : 'CTRL+F';
    final single = ref.watch(
      visibleTitlesProvider.select((t) => t.length == 1 ? t.single : null),
    );
    final memberId = ref.watch(
      settingsProvider.select((s) => s.identity.memberId),
    );
    String? hint;
    if (!empty && single != null) {
      hint = quickVersion(single, memberId) != null
          ? l10n.searchShortcutsBoth(mac ? '⌘' : 'Ctrl')
          : l10n.searchShortcutDetail;
    }
    // Natural height, centered in the title bar; the hint hangs below it.
    return Center(
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          // Ctrl+Enter (⌘+Enter on macOS) opens the only title in REAPER.
          CallbackShortcuts(
            bindings: {
              SingleActivator(
                LogicalKeyboardKey.enter,
                control: !mac,
                meta: mac,
              ): () {
                if (_single() case final title?) {
                  openLatestInReaper(context, ref, title);
                }
              },
            },
            // Escape clears the search; once empty, it goes on to the page
            // (closes the overview).
            child: Focus(
              canRequestFocus: false,
              skipTraversal: true,
              onKeyEvent: (_, event) {
                if (event is! KeyDownEvent ||
                    event.logicalKey != LogicalKeyboardKey.escape ||
                    _controller.text.isEmpty) {
                  return KeyEventResult.ignored;
                }
                _clear();
                return KeyEventResult.handled;
              },
              child: TextField(
                controller: _controller,
                focusNode: widget.focusNode,
                textAlignVertical: TextAlignVertical.center,
                autofocus: widget.autofocus,
                onChanged: ref.read(navigationProvider.notifier).setQuery,
                // Enter opens the detail of the only title found, else of the
                // title in the overview.
                onSubmitted: (_) {
                  if (_single() case final title?) {
                    openTitleDetail(context, title.id);
                  } else if (ref.read(overviewProvider) case final title?) {
                    openTitleDetail(context, title);
                  }
                },
                style: Theme.of(context).textTheme.bodyMedium,
                cursorColor: c.accent,
                decoration: InputDecoration(
                  hintText: l10n.searchHint,
                  hintStyle: context.type.body.copyWith(color: c.muted),
                  prefixIcon: const Icon(
                    Icons.search_rounded,
                    size: IconSize.m,
                  ),
                  // The shortcut while empty, then a button clearing it.
                  suffixIcon: empty
                      ? Padding(
                          padding: const EdgeInsets.only(right: Space.s),
                          child: Text(
                            shortcut,
                            style: context.type.legendSmall,
                          ),
                        )
                      : Padding(
                          padding: const EdgeInsets.only(right: Space.xxs),
                          child: IconButton(
                            tooltip: l10n.clearSearch,
                            onPressed: _clear,
                            // Explicit: the field restyles its suffix buttons.
                            // Smaller than the theme size, so that the field
                            // keeps its height.
                            style: IconButton.styleFrom(
                              fixedSize: const Size.square(Sizes.mini),
                              minimumSize: Size.zero,
                              padding: EdgeInsets.zero,
                              iconSize: IconSize.s,
                            ).merge(Theme.of(context).iconButtonTheme.style),
                            icon: const Icon(Icons.close_rounded),
                          ),
                        ),
                  suffixIconConstraints: const BoxConstraints(),
                  fillColor: c.background,
                  contentPadding: const EdgeInsets.symmetric(
                    vertical: Space.sm,
                    horizontal: Space.s,
                  ),
                ),
              ),
            ),
          ),
          if (hint != null)
            Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              child: IgnorePointer(
                // Below the field, the title bar keeps its height.
                child: FractionalTranslation(
                  translation: const Offset(0, 1),
                  child: Padding(
                    padding: const EdgeInsets.only(top: Space.xxs),
                    child: Text(
                      hint,
                      textAlign: TextAlign.center,
                      style: context.type.legendSmall
                          .merge(AppText.italic)
                          .copyWith(color: c.muted),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
