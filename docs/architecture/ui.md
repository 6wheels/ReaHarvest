# Flutter layer

Rules of `apps/desktop/lib`, on top of [rules.md](rules.md) and
[layers.md](layers.md). From the design review of the interface
(2026-12-21). Checks marked **auto** run in the architecture check
([guardrails.md](guardrails.md)); the others are checked by the review.

## Layers of the interface

| Rule | Check |
|---|---|
| `ui/` imports Flutter, `reaharvest_domain`, `state/`, `ui/kit/`, `ui/common/`, `ui/shell/`, `theme/` and `l10n` only. A type of another workspace package that a screen shows (a fix, a plan operation, a figure) reaches it through `state/views/`, which exports it | auto |
| No `dart:io`, `dart:isolate`, `package:path`, `Process`, `exit`, `window_manager` or platform globals in `ui/` | auto |
| A feature folder (`ui/library/`, `ui/to_sort/`…) imports no other feature folder. Screens open each other through `ui/routes.dart` | auto |
| No provider or notifier is declared in `ui/`; no top-level mutable `var`, no static mutable field, no top-level `GlobalKey` except the app navigator key in `ui/shell/app_navigator.dart` | auto |
| `FlutterError.onError` and `PlatformDispatcher.onError` are assigned in `main.dart` only | auto |
| No rule in a widget: permissions (read-only, free tree, collab ownership, can move, can fix), validations, proposals, sorting and grouping come from `state/views/` or a package. A widget reads booleans and values | review; auto for `isReadOnly`, `isFreeTree`, `createdBy`, `LibraryMode.collab` in `ui/` |
| A dialog collects values and hands them to its caller, which acts. A widget whose name ends in `Dialog` calls no service; one that starts a foreground action is opened with `showActionDialog` | auto for the services, once they are in `state/services/` (#389, #371); review for `showActionDialog` |

## Widgets

| Rule | Check |
|---|---|
| A part of the interface with a name is a widget class. No method or named function returns a `Widget` (except `build`); a builder closure passed inline stays under 15 lines | auto |
| `build` is pure: it assigns no field, changes no collection of the `State`, writes no provider, starts no I/O, schedules nothing, and creates no controller, focus node, timer, `TextPainter`, `DateFormat` or `RegExp` | auto |
| `build` and every method stay within 50 lines and nesting 4 ([rules.md](rules.md#budgets)); a long tree is split into widget classes | auto |
| What has a `dispose()` is created and disposed by the same `State`. A widget that receives a controller or a focus node never disposes it; the parameters are named `controller` and `focusNode` | review |
| A dialog with state is a `StatefulWidget`, never a `StatefulBuilder` capturing local variables | auto |
| Text is measured only through the kit's text metrics helper, cached per style and text scaler | auto |
| Date and number formatters are cached per locale, never built per item | review |

## State and Riverpod

| Rule | Check |
|---|---|
| A `State` holds short-lived interface state only: hover, focus, animation, controllers. Form, wizard, selection and choice state, or any state with async work, is a notifier of `state/views/` | auto (mutable fields) + review |
| `ref.watch` is called only in `build` or in a provider body; never in a getter, a helper or an event handler. Handlers use `ref.read` | auto |
| A widget reading part of a provider uses `select`. A screen never watches a whole collection to find one item: it watches `titleProvider(id)` or an equivalent family | review |
| A lazy list or grid does not watch selection or hover: each item watches `provider.select((s) => s == id)` | review + rebuild-count test |
| Families are keyed by identifiers or records of identifiers, and are `autoDispose` when they grow with navigation | review |
| State that must survive a rescan (selection, choices of the user) lives in a notifier keyed by stable ids | review |
| Switching the display mode keeps the context: search, filters, sort of the list, collapsed groups of the tree and selected title live in the navigation state, never in the widget of one mode (decision of 2026-12-21) | review + widget test |
| Secondary figures (statistics page, figures of a title) are computed when their page or tab opens, in an isolate, never kept up to date in the background. An index change while the page is open recomputes once, keeping the figures shown until the new ones arrive (decision of 2026-12-21) | review |

## Async

| Rule | Check |
|---|---|
| After every `await` in a `State` method, `if (!mounted) return;` comes before any use of `context`, `setState` or `widget`; `context.mounted` in a function taking a context | auto (`use_build_context_synchronously` + check) |
| No `.then(` and no unawaited service call in `ui/`. Loads go through a provider (`AsyncValue`); actions are awaited | auto |
| Every failure reaches the notification zone through one helper; the error popup is for unexpected errors only | review |

## Lists and performance

Budgets B4 to B6 of `docs/performance.md` hold for every display mode and
every page; each has its benchmark (cards, list, tree, To sort).

| Rule | Check |
|---|---|
| A collection that grows with the library is shown by a lazy list, from a view model memoized on its inputs: no sort, group or filter of library-sized data in `build`, nothing linear per keystroke, hover or selection | review + benchmark |
| A list whose items can reorder gives each item a `ValueKey(id)` and its builder a `findChildIndexCallback` | review |
| Heights are measured, never estimated by copying the layout metrics of another widget | review |
| A looping animation respects `disableAnimations` and `TickerMode`, and sits under a `RepaintBoundary`. One-off transitions use implicit widgets with `Motion` tokens | review |
| `BackdropFilter` and `ImageFilter.blur` appear only in the kit and the theme: one blur per surface, clipped | auto |
| A controller costly per instance (animation, ticker) is created on first use, not per item | review |

## Theme

| Rule | Check |
|---|---|
| `theme/tokens/` holds values only, one file per family; `theme/material/` builds the Material styles from the tokens; nothing else lives in `theme/` | auto |
| Literals are allowed in `theme/tokens/` only | auto (`no_hard_coded_style`) |
| A value that differs by brightness is a field of `AppColors` that interpolates, never an `if (dark)` | review |
| One type ramp: screens and kit read `context.type`. `Theme.of(context).textTheme` and `.colorScheme` are read only in `theme/` and `ui/kit/` | auto |
| Every `ThemeExtension` has a full `copyWith`, interpolates every field, and a test covers the list of its fields | review |

## Kit

| Rule | Check |
|---|---|
| A kit component knows nothing of the domain: it imports Flutter and `theme/` only; texts come in as parameters | auto |
| It enters the kit when two screens need it, or when its issue names it as shared. One public widget per file | review |
| API: inputs take `value` and `onChanged` (`ValueChanged<T>`); actions take `onPressed`; disabled is a null callback; exclusive variants are an enum or named constructors, never two booleans; only the primary content is positional | review |
| An interactive component is focusable, activates on Enter and Space, exposes its role and state through `Semantics`, and has a widget test for keyboard and semantics | review |
| A pattern written twice in screens (confirmation, selected row, hover, legend, status pill, outcome light, wizard frame, field groups) is a kit component | review |

## Showcase and tests

| Rule | Check |
|---|---|
| One file per showcase section under `lib/showcase/sections/`, owning its specimen state; the shell holds the global controls only | auto (file budget) |
| A specimen is written once, in its section, and imported by tests; no copy in a golden test | review |
| One test file per module or kit component. In test files, `main` and `group` closures are exempt from the function budget; each `test` or `testWidgets` body stays within 50 lines | auto |
| A screen has a golden per meaningful state, and a rebuild-count test for its interactions that touch a list | review |

## Target structure

```
lib/main.dart                 entry: adapters, ports, error hooks
lib/bootstrap/                settings recovery loop (dart:io), out of ui/
lib/state/services/           one service per role (layers.md)
lib/state/views/              view models: titles, title rows, list and tree
                              views, capabilities, version alerts and labels,
                              To sort view, choices and selection, wizards,
                              statistics (off the UI isolate)
lib/state/infra/              tasks, turns, foreground phase, window, logs
lib/theme/tokens/             spacing, motion, typography, colors, accents
lib/theme/material/           build_theme, text_theme, button, field and
                              console-key themes, glow
lib/ui/routes.dart            openTitleDetail, openToSort, openStatistics
lib/ui/kit/                   + ConfirmDialog, askText, SelectionEdge,
                              HoverBuilder, StatusPill, AlertLine,
                              OutcomeLed, MenuChip, Legend, WizardStep,
                              WizardPage, Swatch, GlassPanel, Readout,
                              text metrics, MeasuredList, FormRow, PathRow
lib/ui/common/                action dialog, failures: shared by screens, not in
                              the kit since they read `state/` or `l10n`
lib/ui/library/               page, shortcuts, overview/, filter/, cards/,
                              list/, tree/, rows/, actions/, search/
lib/ui/title_detail/          page, tabs, header/, version/
lib/ui/to_sort/               page, list (mapping only), header, tiles,
                              finish, fix preview, plan view
lib/ui/library_setup/         wizard frames, steps/, editors and dialogs apart
lib/ui/shell/                 app navigator, dialog host, tasks zone, popup
lib/showcase/                 app, controls, layout, mocks, sections/
```
