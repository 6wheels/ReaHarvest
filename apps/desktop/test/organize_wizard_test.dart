import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' hide Title;
import 'package:reaharvest/l10n/app_localizations.dart';
import 'package:reaharvest/state/library_catalog.dart';
import 'package:reaharvest/state/navigation.dart';
import 'package:reaharvest/state/pickers.dart';
import 'package:reaharvest/state/providers.dart';
import 'package:reaharvest/theme/app_theme.dart';
import 'package:reaharvest/ui/library_setup/known_values_editor.dart';
import 'package:reaharvest/ui/library_setup/organize_wizard.dart';
import 'package:reaharvest/ui/library_setup/organize_wizard_page.dart';
import 'package:reaharvest/ui/to_sort/to_sort_page.dart';
import 'package:reaharvest_domain/reaharvest_domain.dart';
import 'package:reaharvest_library/reaharvest_library.dart';

import 'helpers.dart';

/// Pickers answering with the paths queued in [answers], in order.
class _Pickers extends Pickers {
  _Pickers(this.answers);

  final List<String?> answers;

  @override
  Future<String?> folder({String? initial}) async => answers.removeAt(0);
}

/// Catalog without file system access, recording what is organized.
class _Catalog extends LibraryCatalog {
  _Catalog(super.ref);

  /// Problem of a repository folder.
  final problems = <String, OrganizeProblem>{};

  /// Failure of the next "organize": an exception, or null.
  Object? failure;

  /// Arguments of the organizations asked.
  final organized = <Map<String, Object?>>[];

  /// Repository and workspace asked to check, in order.
  final checked = <(String, String?)>[];

  @override
  Future<OrganizeProblem?> checkOrganizeFolders(
    String repository,
    String? workspace,
  ) async {
    checked.add((repository, workspace));
    return problems[repository];
  }

  @override
  Future<List<KnownValue>> prefillKnownValues(
    String folder,
    Layout layout,
  ) async => const [
    KnownValue('Band', [KnownValue('First album')]),
  ];

  @override
  Future<LibraryEntry> organize({
    required String displayName,
    required String repository,
    required String workspace,
    required Layout layout,
    required List<KnownValue> knownValues,
    required List<Member> members,
    required MemberId creator,
  }) async {
    organized.add({
      'name': displayName,
      'repository': repository,
      'workspace': workspace,
      'layout': layout.levels.first.key,
      'knownValues': knownValues,
      'members': members,
      'creator': creator,
    });
    if (failure case final error?) throw error;
    return LibraryEntry(
      id: const LibraryId('L'),
      displayName: displayName,
      workspaceRoot: workspace,
      repositoryRoot: repository,
    );
  }
}

void main() {
  late _Catalog catalog;
  late List<String?> picks;
  var cancelled = 0;
  LibraryEntry? done;

  Future<void> pumpWizard(WidgetTester tester, {Widget? home}) async {
    tester.view.physicalSize = const Size(1280, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    cancelled = 0;
    done = null;
    picks = [];
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          initialSettingsProvider.overrideWithValue(
            AppSettings(identity: const LocalIdentity(MemberId('M'), 'Alice')),
          ),
          settingsProvider.overrideWith(MemorySettings.new),
          pickersProvider.overrideWith((ref) => _Pickers(picks)),
          libraryCatalogProvider.overrideWith((ref) => catalog = _Catalog(ref)),
          toSortProvider.overrideWithValue(const []),
          issuesProvider.overrideWithValue(const []),
        ],
        child: MaterialApp(
          theme: buildTheme(Brightness.dark),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home:
              home ??
              Scaffold(
                body: SingleChildScrollView(
                  child: OrganizeWizard(
                    onCancel: () => cancelled++,
                    onDone: (entry) => done = entry,
                  ),
                ),
              ),
        ),
      ),
    );
    // The catalog is created on first use: create it now.
    ProviderScope.containerOf(tester.element(find.byType(MaterialApp)))
        .read(libraryCatalogProvider);
  }

  Finder continueButton() => find.widgetWithText(FilledButton, 'Continue');

  Future<void> tapText(WidgetTester tester, String text) async {
    await tester.tap(find.text(text));
    await tester.pumpAndSettle();
  }

  /// Chooses the repository then the workspace, from the folders step.
  Future<void> chooseFolders(
    WidgetTester tester,
    String repository,
    String workspace,
  ) async {
    picks.addAll([repository, workspace]);
    await tester.tap(find.text('Choose…').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Choose…').last);
    await tester.pumpAndSettle();
  }

  testWidgets('the name is required and kept when going back', (tester) async {
    await pumpWizard(tester);
    expect(find.text('STEP 1 OF 5'), findsOneWidget);
    expect(tester.widget<FilledButton>(continueButton()).onPressed, isNull);
    await tester.enterText(find.byType(TextField), 'Typed');
    await tester.pump();
    expect(tester.widget<FilledButton>(continueButton()).onPressed, isNotNull);
    await tapText(tester, 'Continue');
    // Choosing the repository folder does not change the name.
    await chooseFolders(tester, '/drive/Band', '/work/Band');
    await tapText(tester, 'Back');
    expect(find.widgetWithText(TextField, 'Typed'), findsOneWidget);

    await tester.enterText(find.byType(TextField), ' ');
    await tester.pump();
    expect(tester.widget<FilledButton>(continueButton()).onPressed, isNull);
    await tapText(tester, 'Back');
    expect(cancelled, 1);
  });

  testWidgets('Enter in the name goes on only when Continue is enabled', (
    tester,
  ) async {
    await pumpWizard(tester);
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    expect(find.text('STEP 1 OF 5'), findsOneWidget);

    await tester.enterText(find.byType(TextField), 'Band');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    expect(find.text('STEP 2 OF 5'), findsOneWidget);
  });

  testWidgets('the workspace can be chosen before the repository', (
    tester,
  ) async {
    await pumpWizard(tester);
    await tester.enterText(find.byType(TextField), 'Band');
    await tester.pump();
    await tapText(tester, 'Continue');

    picks.add('/work/Band');
    await tester.tap(find.text('Choose…').last);
    await tester.pumpAndSettle();
    // Nothing to check yet, and no way to go on.
    expect(catalog.checked, isEmpty);
    expect(tester.widget<FilledButton>(continueButton()).onPressed, isNull);

    picks.add('/drive/Band');
    await tester.tap(find.text('Choose…').first);
    await tester.pumpAndSettle();
    expect(catalog.checked, [('/drive/Band', '/work/Band')]);
    expect(tester.widget<FilledButton>(continueButton()).onPressed, isNotNull);
  });

  testWidgets('the folders are required and checked', (tester) async {
    await pumpWizard(tester);
    await tester.enterText(find.byType(TextField), 'Band');
    await tester.pump();
    await tapText(tester, 'Continue');
    expect(find.text('STEP 2 OF 5'), findsOneWidget);
    expect(tester.widget<FilledButton>(continueButton()).onPressed, isNull);

    catalog.problems['/drive/Held'] = OrganizeProblem.alreadyLibrary;
    await chooseFolders(tester, '/drive/Held', '/work/Held');
    expect(catalog.checked, [
      ('/drive/Held', null),
      ('/drive/Held', '/work/Held'),
    ]);
    expect(
      find.text(
        'This folder already holds a ReaHarvest library. Set it aside by '
        'hand before organizing the folder again.',
      ),
      findsOneWidget,
    );
    expect(tester.widget<FilledButton>(continueButton()).onPressed, isNull);

    for (final (problem, text) in [
      (OrganizeProblem.sameFolder, 'two different folders'),
      (OrganizeProblem.nested, 'inside the other'),
      (OrganizeProblem.overlap, 'inside another library'),
      (OrganizeProblem.invalidFile, 'unreadable'),
    ]) {
      catalog.problems['/drive/Held'] = problem;
      picks.add('/drive/Held');
      await tester.tap(find.text('Choose…').first);
      await tester.pumpAndSettle();
      expect(find.textContaining(text), findsOneWidget);
    }

    // A cancelled dialog changes nothing.
    picks.add(null);
    await tester.tap(find.text('Choose…').first);
    await tester.pumpAndSettle();
    expect(find.textContaining('unreadable'), findsOneWidget);

    catalog.problems.clear();
    picks.add('/drive/Band');
    await tester.tap(find.text('Choose…').first);
    await tester.pumpAndSettle();
    expect(tester.widget<FilledButton>(continueButton()).onPressed, isNotNull);
  });

  /// Goes through the first two steps.
  Future<void> toMembers(WidgetTester tester) async {
    await tester.enterText(find.byType(TextField), 'Band');
    await tester.pump();
    await tapText(tester, 'Continue');
    await chooseFolders(tester, '/drive/Band', '/work/Band');
    await tapText(tester, 'Continue');
    expect(find.text('STEP 3 OF 5'), findsOneWidget);
  }

  testWidgets('the local member is first, stays, and can be renamed', (
    tester,
  ) async {
    await pumpWizard(tester);
    await toMembers(tester);
    expect(find.widgetWithText(TextField, 'Alice'), findsOneWidget);
    expect(find.byTooltip('Remove this member'), findsNothing);

    await tapText(tester, 'Add a member');
    expect(find.byTooltip('Remove this member'), findsOneWidget);
    // An empty or repeated name blocks Continue.
    expect(tester.widget<FilledButton>(continueButton()).onPressed, isNull);
    await tester.enterText(find.byType(TextField).last, 'alice');
    await tester.pump();
    expect(find.text('Name already used'), findsOneWidget);
    expect(tester.widget<FilledButton>(continueButton()).onPressed, isNull);
    await tester.enterText(find.byType(TextField).last, 'Bob');
    await tester.pump();
    await tester.enterText(find.byType(TextField).first, 'Alice B');
    await tester.pump();
    expect(tester.widget<FilledButton>(continueButton()).onPressed, isNotNull);

    await tester.tap(find.byTooltip('Remove this member'));
    await tester.pumpAndSettle();
    expect(find.byTooltip('Remove this member'), findsNothing);
    await tapText(tester, 'Add a member');
    await tester.enterText(find.byType(TextField).last, 'Bob');
    await tester.pump();
    await tapText(tester, 'Back');
    await tapText(tester, 'Continue');
    // Back keeps what was entered.
    expect(find.widgetWithText(TextField, 'Alice B'), findsOneWidget);
    expect(find.widgetWithText(TextField, 'Bob'), findsOneWidget);
  });

  testWidgets('a member just added has the focus', (tester) async {
    await pumpWizard(tester);
    await toMembers(tester);
    await tapText(tester, 'Add a member');
    final editable = find.descendant(
      of: find.byType(TextField).last,
      matching: find.byType(EditableText),
    );
    expect(tester.widget<EditableText>(editable).focusNode.hasFocus, isTrue);
    expect(
      tester
          .widget<EditableText>(
            find.descendant(
              of: find.byType(TextField).first,
              matching: find.byType(EditableText),
            ),
          )
          .focusNode
          .hasFocus,
      isFalse,
    );
    await tester.enterText(find.byType(TextField).last, 'Bob');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    expect(find.text('STEP 4 OF 5'), findsOneWidget);
  });

  testWidgets('the layout and the known values are chosen, then organized', (
    tester,
  ) async {
    await pumpWizard(tester);
    await toMembers(tester);
    await tapText(tester, 'Continue');
    expect(find.text('STEP 4 OF 5'), findsOneWidget);
    // Classic is selected, the free tree is not offered.
    expect(find.text('Free tree'), findsNothing);
    expect(find.byType(KnownValuesEditor), findsOneWidget);
    expect(find.text('Band'), findsWidgets);

    await tapText(tester, 'Film-oriented');
    expect(find.byType(KnownValuesEditor), findsOneWidget);
    await tapText(tester, 'Back');
    await tapText(tester, 'Continue');
    expect(find.text('STEP 4 OF 5'), findsOneWidget);
    await tapText(tester, 'Continue');

    expect(find.text('STEP 5 OF 5'), findsOneWidget);
    expect(find.text('/drive/Band'), findsOneWidget);
    expect(find.text('/work/Band'), findsOneWidget);
    expect(catalog.organized, isEmpty);

    await tapText(tester, 'Organize');
    final asked = catalog.organized.single;
    expect(asked['name'], 'Band');
    expect(asked['repository'], '/drive/Band');
    expect(asked['workspace'], '/work/Band');
    expect(asked['layout'], 'project');
    expect(asked['creator'], const MemberId('M'));
    expect(asked['members'], [const Member(MemberId('M'), 'Alice')]);
    expect(done?.repositoryRoot, '/drive/Band');
  });

  testWidgets('a failed organization says what was written', (tester) async {
    await pumpWizard(tester);
    await toMembers(tester);
    await tapText(tester, 'Continue');
    await tapText(tester, 'Continue');

    catalog.failure = const OrganizeFailure([
      '/drive/Band/.collab/c.json',
    ], 'x');
    await tapText(tester, 'Organize');
    expect(find.textContaining('/drive/Band/.collab/c.json'), findsOneWidget);
    expect(done, isNull);

    catalog.failure = const OrganizeFailure([], 'x');
    await tapText(tester, 'Organize');
    expect(find.textContaining('Nothing was written'), findsOneWidget);

    // A folder refused at the last moment sends back to the folders.
    catalog.failure = const OrganizeException(OrganizeProblem.alreadyLibrary);
    await tapText(tester, 'Organize');
    expect(find.text('STEP 2 OF 5'), findsOneWidget);
    expect(find.textContaining('already holds'), findsOneWidget);
  });

  testWidgets('the page opens "To sort" once the folder is organized', (
    tester,
  ) async {
    await pumpWizard(tester, home: const OrganizeWizardPage());
    await toMembers(tester);
    await tapText(tester, 'Continue');
    await tapText(tester, 'Continue');
    await tapText(tester, 'Organize');
    expect(find.byType(OrganizeWizardPage), findsNothing);
    expect(find.byType(ToSortPage), findsOneWidget);
  });

  testWidgets('the page goes back from its first step', (tester) async {
    await pumpWizard(
      tester,
      home: Builder(
        builder: (context) => TextButton(
          onPressed: () => openOrganizeWizard(Navigator.of(context)),
          child: const Text('Open'),
        ),
      ),
    );
    await tapText(tester, 'Open');
    expect(find.byType(OrganizeWizardPage), findsOneWidget);
    await tapText(tester, 'Back');
    expect(find.byType(OrganizeWizardPage), findsNothing);
  });
}
