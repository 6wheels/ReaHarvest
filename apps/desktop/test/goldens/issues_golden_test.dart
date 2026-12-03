@Tags(['golden'])
library;

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:reaharvest/ui/kit/kit.dart';

import 'golden_harness.dart';

void main() {
  goldenTest(
    'issues',
    (context) => Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        IssueList(
          'Issues',
          const [
            IssueEntry(
              'Media outside the version folder',
              details: ['../shared/kick.wav', 'audio-files/snare.wav'],
            ),
            IssueEntry(
              'Missing media',
              details: ['vocals-take3.wav'],
              hint: 'Files not found: locate them from REAPER.',
            ),
          ],
          actions: [
            IssueAction(
              'Organize the media of this version…',
              Icons.drive_file_move_outlined,
              () {},
            ),
            IssueAction('Render into Renders', Icons.output_rounded, () {}),
          ],
        ),
        IssueLine(
          labels: const ['Project directly in the title folder'],
          openLabel: 'Open To sort',
          onOpen: () {},
        ),
      ],
    ),
  );
}
