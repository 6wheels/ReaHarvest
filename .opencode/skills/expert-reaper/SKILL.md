---
name: expert-reaper
description: ReaHarvest expertise on REAPER and its files (RPP parsing and patches, media references, plugin states and caches, preferences, launch and detection) - questions, known traps, tests to require and blocking points. Loaded through the expertise table of docs/architecture/guardrails.md.
disable-model-invocation: true
---

# Expertise: REAPER and RPP

Read first: SPEC §4.2 (`EXTSTATE`), §4.3 (media), §5.3 (render, plugin caches), §5.6 (quoting), §5.7 (opening, detection), §7.3 (writing), `test/fixtures/README.md` (the corpus and its values).

The format has no official specification: **a fact is what REAPER was seen doing**. A behavior neither in SPEC.md nor in a fixture is unknown: mark it **[TO VALIDATE]**, and write the exact check the maintainer runs in REAPER (project, steps, what to look at, version). A guess, a forum post or the shape of one file is not a validation.

## Questions

- In which chunk does this line live? The same key means different things in `<ITEM`, `<SOURCE`, `<TRACK`, `<EXT` and at the root.
- Which forms does it take: absent, empty, raw, each of the three quotes, `<BIN`, relative, absolute, another system?
- What does REAPER do with it on its next save: keep, rewrite, sort, drop?
- Does the bug exist in REAPER? A doubt is checked there before any code (#271 was not a bug).

## Traps

- A file name in a project is not always a use of the file. Not uses: `ORIGINAL_FILENAME` in the `<EXT` of an item, and take names (`NAME` in an `<ITEM`), which REAPER sets to the file name (SPEC §4.3).
- The reverse: a sampler or an impulse response is named only inside a base64 plugin state, in UTF-8 or UTF-16 (SPEC §4.3).
- A subproject copied by REAPER into `Media/` can name its own media through an absolute path (fixture `subproject-child-imported`).
- An older project is Windows-1252: decoding then encoding again changes bytes outside the patch (SPEC §7.3).
- REAPER writes section and key names in uppercase and sorts them: compare without case, never by position (SPEC §4.2).
- A value of the user holding a line break, written raw, breaks the structure of the file (#335).
- `.rpp` and `.RPP`, `\` and `/`, CRLF even on Linux: all are in the corpus.
- `pgrep` exits with 1 when nothing matches: "not running", "running" and "the check failed" are three answers (#329).
- Searching each media name in each plugin state costs their product: read each state once (#342).

## Tests to require

- A patch on every project of the corpus: only the target bytes change, the rest is identical byte for byte.
- Each form of the value: absent, empty, each quote, non-ASCII, Windows-1252.
- A fixture saved by REAPER for a new structure; a special file is built by the test.

## Blocking in review

- A project written again from a model instead of patched.
- A regular expression on the whole text where the chunk matters.
- A REAPER behavior assumed, with neither a SPEC line, a fixture nor a **[TO VALIDATE]**.
