# Layers

## Packages

| Package | Layer | May import | Never imports |
|---|---|---|---|
| `domain` | Domain | `dart:core`, `async`, `collection`, `convert`, `math`, `typed_data` | `dart:io`, `dart:isolate`, Flutter, any other package of the workspace |
| `rpp` | Domain (file format) | same as `domain` | same as `domain` |
| `library` | Core | `domain`, `path`, `dart:io` | Flutter, `repository`, `index` |
| `reaper` | Core | `rpp`, `path`, `dart:io` | Flutter, `repository`, `index`, `library` |
| `repository` | Core | `domain`, `rpp`, `path`, `xxh3`, `dart:io` | Flutter, `index`, `library` |
| `index` | Core (cache) | `domain`, `repository` (types and pure functions), `sqlite3` | Flutter, `MountedFolderStorage` |
| `sync` (M2) | Core | `domain`, `repository`, `path`, `sqlite3`, `dart:io` | Flutter, `index`, `library`, `collab`, `MountedFolderStorage` |
| `collab` (M3) | Core (adapters of `CollabStore`) | `domain`, `path` | Flutter, `repository`, `index`, `library`, `sync`, `MountedFolderStorage` |
| `lints` | Tooling | `analyzer` | the app and the core |
| `apps/desktop` | App | everything above, Flutter, Riverpod | another package's `src/` |

A package exposes its API through its barrel (`lib/reaharvest_<name>.dart`).
The barrel exports what other packages need, not every file of `src/`:
internal modules (the planner of a fix, the virtual tree, the journal format)
stay private to their package.

`collab` is one package: each adapter is a folder of its `lib/src/`.

A package marked with a milestone does not exist yet. The change that creates
it adds its row to the table of the architecture check
(`packages/lints/lib/src/architecture/import_checks.dart`).

## Ports and adapters

- The ports are the abstract classes of `domain/ports.dart` (SPEC §7.2):
  `RepositoryStorage`, `CollabStore`, and the small `TaskReporter`. No other
  interface is added without a second implementation or a port of the spec.
- `MountedFolderStorage` (the `RepositoryStorage` adapter) is constructed in
  `apps/desktop/lib/main.dart` only, through a provider overridden there. Every
  other module receives a `RepositoryStorage`, or a top-level factory function
  when it has to cross an isolate boundary.
- A constant used by several modules (`tempSuffix`, file names) lives in
  `conventions.dart`, never in an adapter, so that importing it does not import
  the adapter.

## Inside the app

| Folder | Role | May import | Never |
|---|---|---|---|
| `lib/main.dart` | Entry point: builds the adapters, overrides the port providers | everything | business rules |
| `lib/state/services/` | One service per role (SPEC §7.2): resolve the library, run **one** package operation in an isolate, log it, ask for the rescan | packages, Riverpod | widgets, rules |
| `lib/state/views/` | Read providers: what a screen shows, computed from the index by package functions | packages, Riverpod | `dart:io` on the UI isolate, writes |
| `lib/state/infra/` | Tasks, library turns, window, logs | packages, Riverpod, platform plugins | rules |
| `lib/ui/` | Widgets: show proposals, collect choices, call services | Flutter, `reaharvest_domain`, `state/`, `ui/kit`, `ui/common`, `ui/shell`, `theme`, `l10n` | any other workspace package, `dart:io`, `dart:isolate`, `package:path`, another feature folder, a storage, a business rule ([ui.md](ui.md)) |
| `lib/ui/kit/` | Reusable components | Flutter, `theme` | `state/`, `l10n`, domain types |
| `lib/theme/` | Tokens | Flutter | everything else |

A rule found in a service, a provider or a widget moves down to a package
function, with its test, before anything is added next to it.

## Inside `repository`

`repository` holds several concerns. Each one is a folder of `lib/src/`, and a
folder depends only on the folders listed before it:

| Folder | Concern |
|---|---|
| `paths/` | Path helpers, naming conventions, reserved and excluded names, free names |
| `storage/` | `MountedFolderStorage`, JSON lines, hidden attribute, content hash |
| `project/` | Reading and writing a project (encoding, atomic write), project facts, targeted patches, names in plugin states |
| `titles/` | Node files, scaffolding, versions, titles, history, unsorted, adoption |
| `scan/` | The scan pipeline and its result |
| `fix/` | Fix types, proposals, facts, plan, preview, application |
| `migration/` | Migration folder, inventory, journal, guarded storage, undo, batch |

## Where does new code go?

| The code… | Goes to |
|---|---|
| decides something from data, without I/O | a pure function of the package that owns the concept (`domain`, or the folder of `repository`) |
| reads files to gather facts | the gathering module of its concern (`scan/`, `fix/gather_*`) |
| writes files | the apply module of its concern, through `RepositoryStorage` |
| is a rule already written somewhere | nowhere: call the existing one ([shared-rules.md](shared-rules.md)) |
| maps index rows | `index` rows module |
| wires a package operation to the interface | a service of `state/services/` |
| shapes data for a screen | a provider of `state/views/`, calling a package function |
| draws | `ui/`, with the kit and the tokens |
