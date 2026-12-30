import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' hide Title;
import 'package:reaharvest/state/infra/foreground.dart';
import 'package:reaharvest/state/providers.dart';
import 'package:reaharvest/state/tasks.dart';
import 'package:reaharvest/state/version_actions.dart';
import 'package:reaharvest/ui/kit/kit.dart';
import 'package:reaharvest/ui/title_detail/title_tags.dart';
import 'package:reaharvest_domain/reaharvest_domain.dart';

import 'foreground_shell.dart';

const _title = Title(
  id: NodeId('t'),
  libraryId: LibraryId('l'),
  path: 'Artist/Song',
  levels: {'title': 'Song'},
  tags: ['live'],
);

/// Changes the tags in a foreground task that lasts until [end].
class _Actions extends VersionActions {
  _Actions(super.ref);

  final calls = <String>[];
  late Completer<void> end;

  Future<void> _hold(String call) {
    calls.add(call);
    return ref
        .read(tasksProvider.notifier)
        .run((_) => call, (_) => end.future, foreground: true, quiet: true);
  }

  @override
  Future<void> addTag(Title title, String tag) => _hold('add $tag');

  @override
  Future<void> removeTag(Title title, String tag) => _hold('remove $tag');
}

/// The tags of a title while their action runs.
void main() {
  late ProviderContainer container;
  late _Actions actions;

  Future<void> pump(WidgetTester tester) async {
    container = ProviderContainer(
      overrides: [
        titlesProvider.overrideWithValue(const []),
        versionActionsProvider.overrideWith((ref) => actions = _Actions(ref)),
      ],
    );
    addTearDown(container.dispose);
    container.read(versionActionsProvider);
    actions.end = Completer<void>();
    await pumpShell(
      tester,
      container,
      const Column(children: [TitleTags(_title), Text('Elsewhere')]),
    );
  }

  Future<void> end(WidgetTester tester) async {
    actions.end.complete();
    await transition(tester);
    expect(container.read(foregroundPhaseProvider), ForegroundPhase.free);
  }

  testWidgets('a click during the wait leaves the tag field open', (
    tester,
  ) async {
    await pump(tester);
    await tester.tap(find.byIcon(Icons.add_rounded));
    await transition(tester);
    await tester.enterText(find.byType(TextField), 'demo');
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.testTextInput.receiveAction(TextInputAction.done);
    expect(actions.calls, ['add demo']);

    await tester.tap(find.text('Elsewhere'), warnIfMissed: false);
    await transition(tester);
    expect(find.byType(TextField), findsOne);
    await end(tester);
    expect(find.byType(TextField), findsOne);

    await tester.tap(find.text('Elsewhere'));
    await transition(tester);
    expect(find.byType(TextField), findsNothing);
  });

  testWidgets('the removal keeps its dialog open, in progress', (tester) async {
    await pump(tester);
    Future<void> remove() async {
      await tester.tap(find.byTooltip('Remove the tag live'));
      await transition(tester);
    }

    await remove();
    await tester.tap(find.text('Cancel'));
    await transition(tester);
    expect(actions.calls, isEmpty);

    await remove();
    await tester.tap(find.byType(FilledButton));
    await transition(tester);
    final dialog = find.byType(ConfirmDialog);
    expect(tester.widget<ConfirmDialog>(dialog).busy, isTrue);
    expect(actions.calls, ['remove live']);
    await end(tester);
    expect(dialog, findsNothing);
  });
}
