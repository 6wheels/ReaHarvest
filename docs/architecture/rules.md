# Design rules

Each rule is short and checkable. The checks marked **auto** run in CI
([guardrails.md](guardrails.md)); the others are checked by the review.

## Budgets

| Measure | Limit | Counted | Check |
|---|---|---|---|
| Lines of a `lib/` file | 400 | physical lines; generated files excluded | auto |
| Lines of a test file | 800 | physical lines | auto |
| Lines of a function or method | 50 | from its signature to its closing brace, doc comment excluded | auto |
| Block nesting inside a function | 4 | `if`, `for`, `while`, `switch`, `try`, closures | auto |
| Mutable fields of a class | 4 | non-`final` fields, and `final` fields holding a growable `List`, `Map` or `Set` | auto |

A budget is a ceiling, not a target. Splitting along a responsibility is the
goal; splitting a function into `_part1` and `_part2` is not.

## Responsibilities

- A file holds one concept: a type and its rules, one pipeline phase, one
  service. Its name says which.
- A class has one reason to change. A class whose fields group into
  unrelated families is two classes.
- A function does one step. A function that validates, decides, then builds
  a report is three functions.
- Private helpers that several files need move to a shared module of the
  package; they are not copied.

## Data flow: facts, plan, apply

1. **Gather**: a function reads storage and returns an immutable facts value.
   It decides nothing.
2. **Plan**: a pure function takes facts and returns a value (a plan, a
   result, issues). It is unit-tested on in-memory data.
3. **Apply**: one function executes the plan through a port, in order, and
   reports what it did.

Writes never happen in the middle of a gather or a plan. Example: the scan
plans the node files to create and writes them at its end, before the index
is updated (decision of 2026-12-21).

## State

- **No blackboard.** A pipeline phase is a function: its inputs are
  parameters, its outputs are return values. A phase never reads a field that
  another phase filled.
- `late final` is allowed for a lazy value computed from constructor inputs
  only. A `late` field assigned in the middle of a method is a bug waiting.
- Values are immutable once built. A collection returned by a public member
  is unmodifiable, or a fresh copy.
- A cache is keyed by every input of the value it holds. A fact that depends
  on the neighbours of a file is not cached under the path of the file alone.

## Dispatch

- A sealed hierarchy is dispatched by an exhaustive `switch` expression, in
  **one** place per concern. Scattered `is` checks on its subtypes are not
  allowed.
- When subtypes differ only by parameters, the `switch` returns a small
  record of those parameters (for example a `FixScope`), and the rest of the
  code reads the record.

## Contracts

- One type, one role. A result, a cache entry, a persisted row and a view
  model are different types when their readers differ.
- No meaning inside a string: a value whose shape depends on a kind (a
  path list, an id, `a\nb\nc`) is a typed field or a sealed payload.
- Reports describe what happened to the user. Code never reads a report to
  decide something: decisions read typed values.
- Domain types that are compared or used as keys implement `==` and
  `hashCode`. Types with more than three fields have a `copyWith`.
- Records are for local tuples. A value crossing a package boundary is a
  class.

## Errors

- One read-failure policy (`isReadFailure`): I/O errors and malformed
  content. Programming errors (`TypeError`, `StateError`, `RangeError`) are
  never treated as a corrupted file.
- A parser throws `FormatException` for malformed input, never a cast error.
- `catch (_)` and `on Object` carry a comment saying why and what is kept.
- An error is never hidden by a later one (`finally` that can throw).

## Concurrency and performance

- The UI isolate never runs file I/O, parsing, hashing or a query whose cost
  grows with the library. Package operations run in `Isolate.run`.
- No algorithm over library-sized inputs is quadratic: use maps and sets,
  index by key, search names in one pass. A cost that grows with the product
  of two inputs is written down with its bound, or rewritten.
- Bytes are `Uint8List`, read in chunks; files are never held twice in
  memory to be compared.
- A file whose size and modification date did not change is not read again
  (on-demand cloud files, SPEC §3.0).
- SQL filters use the indexes: ranges, not `substr` on a key.

## Paths

- Library paths are relative, `/`-separated, built and compared with the
  helpers of `library_path.dart` only.
- Every comparison states its case policy (`caseSensitive:`). Two modules
  that follow the same paths use the same policy.
- A path coming from outside a module is checked for `..`, `.` and empty
  segments before any destructive operation.

## Persistence

- Atomic write: temporary file, flushed to disk with
  `RandomAccessFile.flush` (never `IOSink.flush`, which only hands the bytes
  to the operating system), then renamed.
- No destructive operation without trash, history or journal, and explicit
  confirmation (AGENTS.md).
- On-disk formats (journal, `.node.json`, `.library.json`, settings) are
  parsed and written in one module each; the rest of the code sees typed
  values.
- Every on-disk format carries a version. Any change of the format bumps
  it, and a reader refuses a version it does not know: a file is never
  rewritten by a version of the application that does not understand it.
  No compatibility code before the first release (README).

## Riverpod

- Families are keyed by identifiers or records of identifiers, never by an
  object without `==`. A family that grows with navigation is `autoDispose`.
- Providers wire and select; they do not hold rules.
- A service method does one package operation; two operations in a row are
  one package function.

## Tests

- Each rule is testable alone, on in-memory values, without running a whole
  scan or batch.
- Characterization tests freeze behaviour before a refactor.
- `MemoryStorage` behaves like the real storage where data safety depends on
  it: case-insensitive paths, missing folders, missing files.
- One test file per module under test; a test file over its budget is split
  by behaviour.
