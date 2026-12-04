import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart' hide Title;
import 'package:reaharvest_domain/reaharvest_domain.dart';

import '../../l10n/app_localizations.dart';
import '../../state/navigation.dart';
import '../../state/providers.dart';
import '../../state/statistics.dart';
import '../kit/kit.dart';
import '../shell/over_library.dart';
import '../shell/studio_title_bar.dart';
import '../title_detail/title_detail_page.dart';
import 'statistics_view.dart';

/// Opens the statistics page over the library (SPEC §5.2).
Future<void> openStatistics(BuildContext context) =>
    Navigator.of(context).push(overLibraryRoute((_) => const StatisticsPage()));

/// Figures over all libraries or one of them, computed from the index. Back
/// with the back button, Escape or the mouse back button.
class StatisticsPage extends ConsumerStatefulWidget {
  const StatisticsPage({super.key});

  @override
  ConsumerState<StatisticsPage> createState() => _StatisticsPageState();
}

class _StatisticsPageState extends ConsumerState<StatisticsPage> {
  /// Library counted; all of them when null.
  LibraryId? _scope;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final entries = ref.watch(settingsProvider.select((s) => s.libraries));
    final indexed = ref.watch(indexedLibrariesProvider);
    final libraries = {
      for (final e in entries)
        e.id: (name: e.displayName, mode: indexed[e.id]?.mode),
    };
    // A library removed meanwhile counts as all of them.
    final scope = libraries.containsKey(_scope) ? _scope : null;
    return BackNavigation(
      child: Scaffold(
        body: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            StudioTitleBar(
              location: l10n.statistics,
              onBack: () => Navigator.of(context).maybePop(),
              trailing: SizedBox(
                width: _scopeWidth,
                child: Dropdown<LibraryId?>(
                  value: scope,
                  options: {
                    null: l10n.statsScopeAll,
                    for (final MapEntry(:key, :value) in libraries.entries)
                      key: value.name,
                  },
                  onChanged: (id) => setState(() => _scope = id),
                ),
              ),
            ),
            Expanded(
              child: StatisticsView(
                stats: ref.watch(statisticsProvider(scope)),
                libraries: scope == null ? libraries : null,
                onOpenTitle: (id) => openTitleDetail(context, id),
                onMissingPlugins: () {
                  final navigation = ref.read(navigationProvider);
                  ref
                      .read(navigationProvider.notifier)
                      .setFilter(
                        navigation.filter.copyWith(
                          missingPlugins: true,
                          libraries: {?scope},
                        ),
                      );
                  Navigator.of(context).maybePop();
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Width of the scope selector.
const _scopeWidth = 240.0;
