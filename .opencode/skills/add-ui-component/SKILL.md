---
name: add-ui-component
description: Add or rework a ReaHarvest UI component. The component goes into the shared kit and into the showcase first, before any screen uses it. It uses theme tokens only, and gets a golden test in both themes. Use whenever an issue adds or changes a reusable visual component (button, field, panel, row, badge, dialog part…).
---

# Add a UI component

Arguments, from the request: the component name, and optionally the issue number.

Order: **component, then showcase, then golden test, then screens**. The Design says where the component lives (`docs/architecture/ui.md`, "Kit") and whether its showcase part goes to another issue. Without a showcase section, the user validates the look on the golden images: open them on the user's screen (`Invoke-Item`), a link is not enough.

## Steps

1. **Look for an existing component**: check the kit, `apps/desktop/lib/ui/kit/` (one file per component, exported by `kit/kit.dart`), and the other files of `apps/desktop/lib/ui/`. When one fits, or fits with a parameter, propose to reuse or extend it, and stop there unless the user disagrees.
2. **Map the tokens**: list every color, spacing, radius, text style, size and duration the component needs, each mapped to an existing token of `apps/desktop/lib/theme/app_theme.dart` (`Space`, `Radii`, `AppColors`, `Fonts`, `context.legend`, `context.readout`…). Write no literal value: no `Color(…)`, no hard-coded `EdgeInsets` numbers, radius, font size or `Duration`.
3. **Write the component in the kit, or where the Design puts it**:
   - a public widget with a doc comment;
   - one file per component, `ui/kit/<name>.dart`, exported by `ui/kit/kit.dart`;
   - states as the issue specifies them; simple states on LEDs, with color and animation where possible, no extra icon or shape unless asked;
   - texts come from ARB, in both files.
4. **Add it to the showcase**: a section in `apps/desktop/lib/main_showcase.dart`, on mock data, showing every state (default, hover or focus when relevant, disabled, error, busy) in both themes. The showcase must compile the first time; a change to `main()` needs a full restart. Tell the user how to see it (`flutter run -d windows -t lib/main_showcase.dart` in `apps/desktop`). **Wait for the user to validate the look.**
5. **Golden test**: `apps/desktop/test/goldens/<name>_golden_test.dart`, tagged `@Tags(['golden'])`.
   - Cover the main states in the dark and light themes, with the app fonts loaded (Inter, JetBrains Mono).
   - Generate the images on Windows, the platform the CI compares them on (glyph rasterization differs between operating systems): in `apps/desktop`, run `flutter test --tags golden --update-goldens test/goldens/<name>_golden_test.dart`.
   - Commit the images.
6. **Widget test** of the behavior (taps, keyboard, semantics), counted in the `app` coverage suite.
7. **Only then** use the component in the screens the issue names.

## Stop conditions

- A needed value has no token: stop and propose the new token (name, value in each theme). Never add a literal.
- The component is not in the scope of the current issue: stop and ask.
- The user has not validated the look: change no screen.
- Not running on Windows: stop and ask. Never commit golden images made on another platform.
- `flutter analyze` or the tests fail: fix them, or stop and report the output.
