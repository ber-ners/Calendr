# Margin Changelog

All notable changes to **Margin** are documented in this file.

Margin follows [Semantic Versioning 2.0.0](https://semver.org/) and derives changelog entries from [Conventional Commits 1.0.0](https://www.conventionalcommits.org/en/v1.0.0/).

## Versioning & Tagging Policy

- **Baseline snapshot**: Initialized from the Calendr `1.26.4` source snapshot (`MARKETING_VERSION=1.26.4` in `Calendr.xcodeproj/project.pbxproj` and `assemble.env`) with a clean Margin Git history (upstream Calendr commit history and tags are not retained; upstream MIT License and copyright notices are preserved in `LICENSE`).
- **Independent Margin version line**:
  - `0.x.y` for pre-1.0 development milestones (`0.1.0` planned for Phase 3 daily-usable MVP, `0.2.0` for Phase 4 Quick Capture & Inbox).
  - `1.0.0` planned for Phase 5 initial public release (`MAJOR.MINOR.PATCH[-PRERELEASE]`).
  - `MARKETING_VERSION`, `CURRENT_PROJECT_VERSION`, and bundle identifier remain on the Calendr baseline until Phase 5 branding and release packaging.
- **Tag namespace**: Margin release tags use the `margin-vX.Y.Z` prefix (for example `margin-v0.1.0`, `margin-v1.0.0`) to keep release tags clearly scoped to Margin.
- **Release identity & publication gate**: Public GitHub Releases are published only from Developer ID Application-signed, notarized and Gatekeeper-assessed builds; ad-hoc or dry-run builds produce workflow artifacts only. `utils/package-release.sh` injects the release version into the bundle via `MARGIN_VERSION_OVERRIDE`, verifies the packaged `CFBundleShortVersionString` matches the release, ships the canonical `LICENSE` and `THIRD_PARTY_NOTICES.md`, and writes archives as `Margin-<version>.zip`/`.dmg` into a clean `.build/artifacts/` directory.
- **Changelog generation convention** (planned for future release automation):
  - `feat` -> **Added**
  - `fix` -> **Fixed**
  - `perf`, `refactor`, `style` -> **Changed**
  - `docs`, `test`, `build`, `ci`, `chore` -> **Engineering** (when user-relevant or milestone-worthy)
  - `BREAKING CHANGE` / `!` -> **Breaking Changes**
  - `revert` -> **Reverted**

No Margin release tags have been created yet (Phases 1–5 and CI/SemVer/Release automation completed under `[Unreleased]`; ready for initial `margin-v0.1.0` or `margin-v1.0.0` release tagging).

---

## [Unreleased]

### Added

- Add Margin branding (`CFBundleDisplayName = Margin`), native `AppIcon.appiconset` / `AppIcon.icns`, Calendr & Token Monitor MIT credits in `AboutViewController` and `THIRD_PARTY_NOTICES.md`, and VoiceOver accessibility + `nextKeyView` keyboard order across Edge Dock and Quick Capture.
- Add Quick Capture (`CapturePanel` / `CaptureView` / `CaptureStore` / `CaptureConverter`) from the Edge Dock or a configurable global shortcut (`.quickCapture`), with a searchable local Inbox that can convert captures into reminders or events.
- Connect the Edge Dock's Date, Tasks, Events, and Quick Add views to live EventKit data, with an Edge Dock settings tab and global shortcuts.
- Add public EventKit `updateEvent` / `updateReminder` / undated reminder APIs and edit mode for existing events and reminders.
- Add the Phase 3 Edge Dock dashboard ViewModel, task grouping, countdowns, preferences, and shortcut names.
- Add Phase 2 Edge Dock spring motion (`EdgeDockSpring`), Reduce Motion support, drag placement per display, and Always and Always Except Full-Screen modes.
- Wire the Phase 1 Edge Dock prototype into Calendr with mock modules, edge wake, click-through hit testing, panel fades, and non-activating text input.

### Changed

- Gate disabled Edge Dock queries, coalesce EventKit change bursts (`150ms`), eliminate idle/hidden timers, cache shape masks, and check authorization before querying.

### Engineering

- `ci(release): add Margin CI lint, SemVer calculator, and release packaging` — Add `.github/workflows/margin-ci.yml`, `.github/workflows/margin-release.yml`, `utils/ci-lint.sh`, `utils/semver-next.sh`, `utils/generate-changelog.sh`, `utils/package-release.sh`, and `utils/test-release-automation.sh`.
- `test(repo): pin Xcode Test Plan to en_US locale` — Configure deterministic `en_US` language/region in `CalendrTests/UnitTests.xctestplan`.
- `docs(repo): define Margin engineering rules and workflow in AGENTS.md` — Establish Margin architecture constraints, AppKit/RxSwift/EventKit boundaries, phase gates, Conventional Commits, Atomic Commits, and SemVer rules.
- `chore(repo): add git hooks for conventional commits and pre-commit checks` — Add `.githooks/commit-msg`, `.githooks/pre-commit`, and `utils/install-git-hooks.sh` using native Git hooks and shell scripts.
- `chore(repo): initialize Margin from Calendr 1.26.4 baseline` — Establish clean Margin repository root from Calendr 1.26.4 source snapshot without upstream commit history.

### Fixed

- `test(settings): pin en_US locale in SettingsViewModelTests` — Inject explicit `en_US` locale into `MockDateProvider` so `DateComponentsFormatter` tests pass deterministically regardless of host system locale.
