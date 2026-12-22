---
name: expert-platform
description: ReaHarvest expertise on platforms and distribution (Windows runner, window and tray, native packages, CI workflows, installer, signed updates, releases, macOS and Linux) - questions, known traps, tests to require and blocking points. Loaded through the expertise table of docs/architecture/guardrails.md.
disable-model-invocation: true
---

# Expertise: platform and distribution

Read first: SPEC §8 (distribution, footprint, identifiers), §5.1 (portable mode, one instance, window and tray), `.github/workflows/`, budgets B1 and B7 of `docs/performance.md`.

The distribution part is written before its code, from SPEC.md: **review it after the first release**, and drop what proved useless.

The members are not technical: an installation or an update that fails halfway leaves them without the application, and nobody beside them.

## Questions

- What happens to a member two versions late, offline, or with the application open during the update?
- What stays after an update, after an uninstall, and where: settings, index, sync state, logs?
- Portable or installed: how does the code know, and is it the same answer everywhere?
- What does it weigh, and what does it cost at startup (SPEC §8, B1)?
- Is it checked on Windows, or only assumed for macOS and Linux? Then it is **[TO VALIDATE]**.
- What can someone do with the key, the token or the workflow permission used here?

## Traps

- An update replaces files in use: it never starts while a task runs, and the running instance must have released them (SPEC §8, one instance per data folder).
- The update is signed with a key of our own, apart from the code signing of the installer. Check in the documentation of the version used which algorithm it verifies, and test that a wrong signature is **refused**.
- A lost private key ends the updates of every installed copy: say where it is kept.
- A window shown before a frame is drawn flashes white (#224).
- A native package brings a build on each system: Linux needs its libraries in CI, macOS is not built on pull requests.
- A version written in two places differs one day: `pubspec.yaml` is the only source (SPEC §8).
- A job without a time limit hangs until the limit of GitHub: about twice its usual time, as the others.

## Tests to require

- Install, launch, update from the previous release, uninstall: in CI, on the real artifacts, with the data checked at each step.
- The refusals: wrong signature, lower version, portable mode, task running.
- The measure of the size of the release folder and of B1, before and after, for a new native dependency.

## Blocking in review

- A secret printed, written in an artifact, or readable from a pull request of a fork.
- A workflow permission wider than its job needs.
- User data in a folder that an update or an uninstall replaces.
- Administrator rights asked.

Documentation: https://winsparkle.org, https://jrsoftware.org/ishelp/, https://docs.github.com/en/actions/security-for-github-actions
