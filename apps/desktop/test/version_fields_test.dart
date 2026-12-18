import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:reaharvest/l10n/app_localizations.dart';
import 'package:reaharvest/theme/app_theme.dart';
import 'package:reaharvest/ui/kit/kit.dart';
import 'package:reaharvest/ui/to_sort/version_fields.dart';
import 'package:reaharvest_domain/reaharvest_domain.dart';
import 'package:reaharvest_repository/reaharvest_repository.dart';

/// The fields of a version of a fix (#303): order, folder following the
/// label, its switch.
void main() {
  const members = [
    Member(MemberId('m1'), 'Sam'),
    Member(MemberId('m2'), 'Max'),
  ];

  late List<FixVersion> changes;

  Future<void> pump(
    WidgetTester tester,
    FixVersion version, {
    List<Member> members = members,
  }) {
    changes = [];
    var current = version;
    return tester.pumpWidget(
      MaterialApp(
        theme: buildTheme(Brightness.dark),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          body: StatefulBuilder(
            builder: (context, setState) => SizedBox(
              width: 800,
              child: VersionFields(
                project: 'take.rpp',
                version: current,
                members: members,
                statuses: const {'mixing': 'Mixing'},
                onChanged: (v) {
                  changes.add(v);
                  setState(() => current = v);
                },
              ),
            ),
          ),
        ),
      ),
    );
  }

  Finder drop(String label) =>
      find.byWidgetPredicate((w) => w is Dropdown && w.label == label);
  Finder field(String label) => find.widgetWithText(TextField, label);
  String text(WidgetTester tester, String label) =>
      tester.widget<TextField>(field(label)).controller!.text;
  bool enabled(WidgetTester tester, String label) =>
      tester.widget<TextField>(field(label)).enabled ?? true;
  Future<void> toggle(WidgetTester tester) async {
    await tester.tap(find.byType(LightSwitch));
    await tester.pump();
  }

  const version = FixVersion('A/take.rpp', folder: 'Take', label: 'Take');

  testWidgets('the fields are laid out Label, Owner, Status, Folder', (
    tester,
  ) async {
    await pump(tester, version);
    double x(Finder f) => tester.getTopLeft(f).dx;
    double y(Finder f) => tester.getTopLeft(f).dy;
    final label = field('Label');
    final owner = drop('Owner');
    final status = drop('Status');
    final folder = field('Folder');

    expect(x(label), lessThan(x(owner)));
    expect(x(owner), lessThan(x(status)));
    expect(y(folder), greaterThan(y(status)));
    expect(x(find.byType(LightSwitch)), lessThan(x(folder)));
  });

  testWidgets('the folder follows the label as typed, made valid, '
      'read-only', (tester) async {
    await pump(tester, version);

    expect(enabled(tester, 'Folder'), isFalse);
    await tester.enterText(field('Label'), 'Mix: v2');
    await tester.pump();

    expect(text(tester, 'Folder'), 'Mix_ v2');
    expect(changes.last.label, 'Mix: v2');
    expect(changes.last.folder, 'Mix_ v2');
  });

  testWidgets('an empty label gives no folder error of its own', (
    tester,
  ) async {
    await pump(tester, version);
    await tester.enterText(field('Label'), '');
    await tester.pump();

    expect(find.text('A label is required'), findsOne);
    expect(find.text('Invalid folder name'), findsNothing);
  });

  testWidgets('a label that leaves no folder name shows the folder error', (
    tester,
  ) async {
    await pump(tester, version);
    for (final label in ['...', ' . ']) {
      await tester.enterText(field('Label'), label);
      await tester.pump();

      expect(find.text('Invalid folder name'), findsOne, reason: label);
      expect(find.text('A label is required'), findsNothing, reason: label);
    }
    await tester.enterText(field('Label'), 'ok');
    await tester.pump();
    expect(find.text('Invalid folder name'), findsNothing);
  });

  testWidgets('edited by hand, the folder no longer follows the label; '
      'switched off, it follows again', (tester) async {
    await pump(tester, version);
    await toggle(tester);
    expect(enabled(tester, 'Folder'), isTrue);

    await tester.enterText(field('Folder'), 'Mine');
    await tester.enterText(field('Label'), 'Other');
    await tester.pump();
    expect(text(tester, 'Folder'), 'Mine');
    expect(changes.last.folder, 'Mine');

    await toggle(tester);
    expect(enabled(tester, 'Folder'), isFalse);
    expect(text(tester, 'Folder'), 'Other');
    expect(changes.last.folder, 'Other');
    await tester.enterText(field('Label'), 'Third');
    await tester.pump();
    expect(text(tester, 'Folder'), 'Third');
  });

  testWidgets('a folder different from its label starts editable and is '
      'kept', (tester) async {
    await pump(
      tester,
      const FixVersion('A/take.rpp', folder: 'Assets', label: 'Take'),
    );

    expect(enabled(tester, 'Folder'), isTrue);
    await tester.enterText(field('Label'), 'New');
    await tester.pump();
    expect(text(tester, 'Folder'), 'Assets');
    // A reserved name is said, an invalid one refused.
    expect(find.textContaining('Reserved name'), findsOne);
    await tester.enterText(field('Folder'), 'a/b');
    await tester.pump();
    expect(find.text('Invalid folder name'), findsOne);
  });

  testWidgets('the owner chosen gives its name to the version', (tester) async {
    await pump(tester, version);
    await tester.tap(drop('Owner'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Max').last);
    await tester.pumpAndSettle();

    expect(changes.last.owner, const MemberId('m2'));
    expect(changes.last.ownerName, 'Max');
  });

  testWidgets('no member: no owner field, no owner name', (tester) async {
    await pump(tester, version, members: const []);

    expect(drop('Owner'), findsNothing);
    await tester.enterText(field('Label'), 'x');
    await tester.pump();
    expect(changes.last.ownerName, isNull);
  });
}
