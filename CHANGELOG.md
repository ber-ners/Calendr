# Margin Changelog

All notable changes to **Margin** are documented in this file.

Margin follows [Semantic Versioning 2.0.0](https://semver.org/) and derives changelog entries from [Conventional Commits 1.0.0](https://www.conventionalcommits.org/en/v1.0.0/).

## Versioning & Tagging Policy

- **Upstream Calendr baseline**: Branched from Calendr commit `5c2c4a6` (upstream tags `v1.0.0`–`v1.26.2`, `MARKETING_VERSION=1.26.4` in `Calendr.xcodeproj/project.pbxproj` and `assemble.env`). Upstream Git history and tags are preserved untouched.
- **Independent Margin version line**:
  - `0.x.y` for pre-1.0 development milestones (`0.1.0` planned for Phase 3 daily-usable MVP, `0.2.0` for Phase 4 Quick Capture & Inbox).
  - `1.0.0` planned for Phase 5 initial public release (`MAJOR.MINOR.PATCH[-PRERELEASE]`).
  - `MARKETING_VERSION`, `CURRENT_PROJECT_VERSION`, and bundle identifier remain on the Calendr baseline until Phase 5 branding and release packaging.
- **Tag namespace isolation**: Margin release tags use the `margin-vX.Y.Z` prefix (for example `margin-v0.1.0`, `margin-v1.0.0`) so they never conflict with upstream Calendr `v1.x.y` tags.
- **Changelog generation convention** (planned for future release automation):
  - `feat` -> **Added**
  - `fix` -> **Fixed**
  - `perf`, `refactor`, `style` -> **Changed**
  - `docs`, `test`, `build`, `ci`, `chore` -> **Engineering** (when user-relevant or milestone-worthy)
  - `BREAKING CHANGE` / `!` -> **Breaking Changes**
  - `revert` -> **Reverted**

No Margin release tags have been created yet (current stage: Phase 0.5 — Engineering Foundation).

---

## [Unreleased]

### Engineering

- `docs(repo): define Margin engineering rules and workflow in AGENTS.md` — Establish Margin architecture constraints, AppKit/RxSwift/EventKit boundaries, phase gates, Conventional Commits, Atomic Commits, and SemVer rules.
- `chore(repo): add git hooks for conventional commits and pre-commit checks` — Add `.githooks/commit-msg`, `.githooks/pre-commit`, and `utils/install-git-hooks.sh` using native Git hooks and shell scripts.

### Fixed

- `test(settings): pin en_US locale in SettingsViewModelTests` — Inject explicit `en_US` locale into `MockDateProvider` so `DateComponentsFormatter` tests pass deterministically regardless of host system locale.
