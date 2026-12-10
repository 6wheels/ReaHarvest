# Performance budgets

Measurable budgets of the desktop application. They make the performance
targets of SPEC §8 concrete, and the benchmarks below check them.

## Reference conditions

- **Library**: a synthetic library of **1,000 titles** with one `.RPP` each
  (classic layout: 20 artists × 5 albums × 10 titles), built by the benchmark
  tool from the fixtures in `test/fixtures/`. Every referenced media exists
  with its real name, 1 KB each: the scan only checks that media exist, it
  never reads them. The generator is seeded, so every run builds the same
  library. The 100 GB of media of SPEC §8 matter for the copies of the
  synchronization, measured in M2.
- **Build**:
  - B1 and B7: release build (`flutter build windows`);
  - B2 and B3: the scan compiled ahead of time (`dart build cli`), the same
    machine code as in release;
  - B4 to B6: profile mode (`flutter drive --profile`), since integration
    tests do not run in release.

  Debug timings never count.
- **Machine**: the maintainer's Windows PC is the reference. The CI Windows
  runner gets twice each budget (×2), because its timings vary from one run
  to the next.
- **Cold start**: no running instance, and a data folder prepared with its
  settings and an up-to-date index. The operating system's file cache is not
  flushed.
- **Result**: the median of 5 runs, after one warm-up run that is not counted.

## Budgets

| # | Measure | From → to | Budget (reference) | Budget (CI) |
|---|---|---|---|---|
| B1 | Cold start | process start → window shown with the title list served from the index | < 1 s | < 2 s |
| B2 | First full scan | scan started → scan done, nothing indexed yet | < 30 s | < 60 s |
| B3 | Rescan with no change | scan started → scan done, library unchanged since the index | < 2 s | < 4 s |
| B4 | Scrolling the title list | each frame while scrolling the 1,000 titles from top to bottom | 90 % of frames < 16 ms, none > 50 ms | 90 % < 32 ms, none > 100 ms |
| B5 | Search | keystroke → filtered list displayed (one character added, 1,000 titles) | < 100 ms | < 200 ms |
| B6 | Interface during a scan | each frame while B2 runs | none > 50 ms | none > 100 ms |
| B7 | Quit | "Quit" chosen, no task running → process ended | < 500 ms | < 1 s |

Rules attached to the budgets:

- B3 reads no file content: dates and sizes only, checked by counting the
  files the scan opens (SPEC §8, cloud folders with on-demand files).
- B4 to B6 are measured on the frame build and raster times reported by the
  engine (`FrameTiming`).
- B1 measures what the user sees: it stops at the window shown, not at the
  first frame built by Dart.
- B7 is measured with the tray icon shown and with it hidden.

## Benchmarks

- One command runs every benchmark and prints each measure against its budget.
  A measure over its budget makes the command fail.
- The benchmarks do not run on every pull request. They run in a CI workflow
  started by hand or weekly on the Windows runner, which keeps each result as
  an artifact.
- The command, on Windows with Flutter installed, from the repository root:

  ```
  dart tool/perf/bench.dart [--ci]
  ```

  It builds the reference library (`dart run tool/perf/make_library.dart
  <folder>`, seeded), runs a warm-up then 5 counted runs of each measure, and
  prints a table measure / result / budget, also written to
  `tmp/perf/results.txt`. It exits with 1 when a measure is over its budget.
  `--ci` compares with the CI column.
- B1 and B7 run the release build with `--dart-define=REAHARVEST_PERF=true`:
  the application then writes timestamped marks to `perf-marks.txt` in its
  data folder and quits itself one second after its first frame. B1 ends at
  the mark `window-visible`: the window first seen visible, polled from the
  first frame on, within 2 ms of the window seen from outside the process
  (#214). The command also prints the median of each startup mark
  (`main`, `first-frame`, `window-event`, `window-visible`) since the process
  start.
- B2 and B3 run `packages/index/bin/bench_scan.dart`, built ahead of time with
  `dart build cli` (the SQLite library is a build hook, which
  `dart compile exe` does not run), and check that the rescan reads no file
  content.
- B4 to B6 run `apps/desktop/integration_test/perf/perf_test.dart` with
  `flutter drive --profile`.
- The workflow `.github/workflows/perf.yml` runs `bench.dart --ci` on the
  Windows runner, by hand or every Monday, and keeps the table as the artifact
  `perf-results`.

## Changing a budget

A budget changes only by a dated decision in `DECISIONS.md`, then in this file.
A slower result is never accepted by raising the budget in the same pull
request.
