#!/usr/bin/env bash
set -euo pipefail

REPO_ROOT=$(git rev-parse --show-toplevel 2>/dev/null || true)
if [[ -z "$REPO_ROOT" ]]; then
    echo "error: Not inside a Git repository." >&2
    exit 1
fi

cd "$REPO_ROOT"

FORCE=false
if [[ "${1:-}" == "--force" ]]; then
    FORCE=true
fi

CURRENT_HOOKS_PATH=$(git config --local --get core.hooksPath || true)
if [[ -n "$CURRENT_HOOKS_PATH" && "$CURRENT_HOOKS_PATH" != ".githooks" && "$FORCE" != "true" ]]; then
    echo "error: core.hooksPath is already set to '$CURRENT_HOOKS_PATH'. Re-run with --force to replace it with '.githooks'." >&2
    exit 1
fi

if [[ -d ".git/hooks" ]]; then
    EXISTING_HOOKS=$(find .git/hooks -maxdepth 1 -type f ! -name "*.sample" 2>/dev/null || true)
    if [[ -n "$EXISTING_HOOKS" && "$FORCE" != "true" ]]; then
        echo "error: Existing custom hooks found in .git/hooks:" >&2
        printf '%s\n' "$EXISTING_HOOKS" >&2
        echo "Review them and re-run with --force to use .githooks via core.hooksPath." >&2
        exit 1
    fi
fi

chmod +x .githooks/commit-msg .githooks/pre-commit
git config --local core.hooksPath .githooks

echo "Git hooks installed (core.hooksPath=.githooks)."
