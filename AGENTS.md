# Repository instructions

Write and maintain repository documentation in English.

For Flutter UI, theme, component, or animation changes, read and follow
[docs/design-system.md](docs/design-system.md). It defines the shared styling,
accessibility, motion, dependency boundaries, and validation scope.

Keep shared design rules in that document and update it with intentional
design-system changes; do not create competing per-screen style guides.

## Project and validation workflow

- `F:/solar-todo/Pomodoist` is the primary project. Keep
  `F:/solar-todo/refrence/lumen-focus` read-only. Use its behavior and
  architecture as reference without copying GPL-3.0 source into Pomodoist.
- Flutter is pinned by the root `.fvmrc` at `3.47.0`. The local
  `.fvm/flutter_sdk` link may be absent. Do not treat another project's FVM
  SDK as an exact local verification environment. GitHub Actions installs the
  pinned version from `.fvmrc`.
- The personal remote is `origin` at `https://github.com/roamnce/Solar-todo.git`.
  The original project is `upstream` at
  `https://github.com/Kabanya/Pomodoist.git`. Local `main` tracks
  `origin/main`. The original full-history branch is retained locally as
  `upstream-history`. Push ordinary work only to `origin` unless the user
  explicitly authorizes an upstream push.
- GitHub Actions is the preferred validation environment when local disk space
  is constrained. `validate.yml` runs the full Flutter analysis and test suite.
  `android-focus.yml` runs the Android platform contract test and a development
  debug APK build when Android or Focus sources change. Both workflows resolve
  dependencies in the cloud from the lockfile.
- Do not run local `flutter pub get`, `flutter analyze`, `flutter test`, or
  Flutter/Android builds by default. They can download large dependencies and
  consume local disk space. Use GitHub Actions for verification and builds.
  Run a local Flutter command only when the user explicitly requests it or the
  required SDK and dependencies are already available without a new download.
- After every push that changes source or workflows, inspect the GitHub Actions
  run with GitHub CLI. Read the failed step log before changing code. Treat
  passed Android Focus CI and full Validate as separate signals.
- Keep Git LFS complete for `apps/flutter/assets/pomo/model/pomo.glb.gz`. Never
  enable `lfs.allowincompletepush` to bypass a missing object. Verify with
  `git lfs fsck` before pushing.
- The Android Focus source map is maintained at
  `docs/android-focus-source-map.md`. The current Android foreground service
  implementation is intentionally independent of the Lumen reference.

## GitHub Actions quota and storage rules

- Keep the personal repository private unless the user intentionally chooses to
  publish the source. Public repositories make standard runner minutes free,
  but they do not remove the finite disk space of each hosted runner.
- Treat exact GitHub quota numbers as changeable. Check the current GitHub plan
  and Actions billing documentation before relying on a number from an article.
- Use standard Ubuntu runners for ordinary validation. Avoid macOS runners and
  larger runners unless the platform itself is being validated.
- Keep `concurrency.cancel-in-progress` enabled for fast-changing validation
  workflows so stale runs do not consume another full build.
- Scope dependency caches to lockfiles. Do not cache `build/`, APKs, full
  downloaded SDKs, or other generated output as a general-purpose cache.
- CI-only artifacts should use the shortest useful `retention-days`. The
  Android Focus debug APK is for short personal testing and uses one day.
  Artifact deletion does not recover storage time already consumed in the
  billing period.
- Clean runner disk space before large Android builds. A hosted runner's
  temporary disk can fill even when repository storage and Actions minutes are
  available.
- Do not add scheduled artifact deletion unless retention settings are
  insufficient. GitHub retention already deletes expired artifacts, and extra
  cleanup jobs consume Actions minutes themselves.
