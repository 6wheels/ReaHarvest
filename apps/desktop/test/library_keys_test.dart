import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:reaharvest/state/navigation.dart';
import 'package:reaharvest/state/providers.dart';
import 'package:reaharvest/state/tasks.dart';
import 'package:reaharvest/ui/library/library_page.dart';
import 'package:reaharvest_domain/reaharvest_domain.dart' show MemberId;
import 'package:reaharvest_library/reaharvest_library.dart';

import 'foreground_shell.dart';
import 'helpers.dart';

/// The keys the library page handles wherever the focus is.
void main() {
  late ProviderContainer container;

  setUp(() {
    container = ProviderContainer(
      overrides: [
        initialSettingsProvider.overrideWithValue(
          AppSettings(identity: const LocalIdentity(MemberId('M'), 'Alice')),
        ),
        settingsProvider.overrideWith(MemorySettings.new),
        titlesProvider.overrideWithValue(const []),
        indexedLibrariesProvider.overrideWithValue(const {}),
        issuesProvider.overrideWithValue(const []),
        toSortProvider.overrideWithValue(const []),
      ],
    );
    addTearDown(container.dispose);
  });

  Future<void> ctrlF(WidgetTester tester) async {
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyF);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pump();
  }

  testWidgets('do nothing while a foreground task blocks the page', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await pumpShell(tester, container, const LibraryPage());
    await transition(tester);
    final search = tester.widget<TextField>(find.byType(TextField)).focusNode!;
    bool unfolded() => container.read(tasksZoneUnfoldedProvider);

    // Nothing has the focus: Escape folds the zone, Ctrl+F searches.
    void unfocus() => FocusManager.instance.rootScope.requestScopeFocus();
    container.read(tasksProvider.notifier).notify('Done');
    container.read(tasksZoneUnfoldedProvider.notifier).toggle();
    unfocus();
    await tester.pump();
    final end = Completer<void>();
    final running = holdTask(container, end.future);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    expect(unfolded(), isTrue);
    await ctrlF(tester);
    expect(search.hasFocus, isFalse);

    end.complete();
    await running;
    await transition(tester);
    unfocus();
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    expect(unfolded(), isFalse);
    await ctrlF(tester);
    expect(search.hasFocus, isTrue);
  });
}
