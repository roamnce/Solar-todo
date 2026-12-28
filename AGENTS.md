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
- Keep Git LFS complete for `apps/flutter/assets/pomo/model/pomo.glb.gz`. Never
  enable `lfs.allowincompletepush` to bypass a missing object. Verify with
  `git lfs fsck` before pushing.
- The Android Focus source map is maintained at
  `docs/android-focus-source-map.md`. The current Android foreground service
  implementation is intentionally independent of the Lumen reference.
