#!/usr/bin/env bash
# Package an assembled Margin/Calendr .app into signed-verified zip + dmg artifacts
# with SHA-256 checksums. Native bash + macOS tooling only.
set -euo pipefail

die() {
    printf 'package-release: error: %s\n' "$*" >&2
    exit 1
}

info() {
    printf 'package-release: %s\n' "$*"
}

usage() {
    cat <<'EOF'
Usage: utils/package-release.sh [options]

Options:
  --version X.Y.Z        Release version (default: MARKETING_VERSION from assemble.env,
                         otherwise the version computed by utils/semver-next.sh)
  --skip-build           Use an existing .build/*.app instead of running assemble.sh release
  --output-dir <dir>     Artifact directory (default: .build/release)
  -h, --help             Show this help
EOF
}

REPO_ROOT=$(git rev-parse --show-toplevel 2>/dev/null) || die "not inside a Git repository"
cd "$REPO_ROOT"

VERSION=""
SKIP_BUILD=false
OUTPUT_DIR=".build/release"

while [[ $# -gt 0 ]]; do
    case "$1" in
        --version)
            shift
            VERSION="${1:-}"
            [[ -n "$VERSION" ]] || die "--version requires a value"
            ;;
        --version=*)
            VERSION="${1#*=}"
            [[ -n "$VERSION" ]] || die "--version requires a value"
            ;;
        --skip-build)
            SKIP_BUILD=true
            ;;
        --output-dir)
            shift
            OUTPUT_DIR="${1:-}"
            [[ -n "$OUTPUT_DIR" ]] || die "--output-dir requires a value"
            ;;
        --output-dir=*)
            OUTPUT_DIR="${1#*=}"
            [[ -n "$OUTPUT_DIR" ]] || die "--output-dir requires a value"
            ;;
        -h|--help)
            usage
            exit 0
            ;;
        *)
            die "unknown option: $1"
            ;;
    esac
    shift
done

if [[ -z "$VERSION" ]]; then
    if [[ -f assemble.env ]]; then
        VERSION=$(awk -F= '/^MARKETING_VERSION=/ { print $2; exit }' assemble.env)
    fi
    if [[ -z "$VERSION" ]]; then
        VERSION=$(bash utils/semver-next.sh --format env | awk -F= '$1 == "NEXT_VERSION" { print $2; exit }')
    fi
fi
[[ -n "$VERSION" ]] || die "unable to determine a release version"

if [[ "$SKIP_BUILD" != true ]]; then
    info "assembling release build"
    ./assemble.sh release
fi

APP_PATH=""
for candidate in .build/Margin.app .build/Calendr.app; do
    if [[ -d "$candidate" ]]; then
        APP_PATH="$candidate"
        break
    fi
done
if [[ -z "$APP_PATH" ]]; then
    APP_PATH=$(find .build -maxdepth 1 -type d -name '*.app' -print 2>/dev/null | head -n 1)
fi
[[ -n "$APP_PATH" ]] || die "no assembled .app found under .build/ (run without --skip-build first)"
[[ -d "$APP_PATH" ]] || die "app bundle is not a directory: $APP_PATH"

APP_NAME=$(basename "$APP_PATH" .app)
info "verifying code signature of $APP_PATH"
if ! codesign --verify --deep --strict "$APP_PATH"; then
    die "codesign verification failed for $APP_PATH"
fi

mkdir -p "$OUTPUT_DIR"
ZIP_NAME="${APP_NAME}-${VERSION}.zip"
DMG_NAME="${APP_NAME}-${VERSION}.dmg"
ZIP_PATH="$OUTPUT_DIR/$ZIP_NAME"
DMG_PATH="$OUTPUT_DIR/$DMG_NAME"

info "creating $ZIP_PATH"
ditto -c -k --sequesterRsrc --keepParent "$APP_PATH" "$ZIP_PATH"

info "creating $DMG_PATH"
hdiutil create -volname "${APP_NAME}-${VERSION}" -srcfolder "$APP_PATH" -ov -format UDZO "$DMG_PATH" >/dev/null

(
    cd "$OUTPUT_DIR"
    shasum -a 256 "$ZIP_NAME" > "$ZIP_NAME.sha256"
    shasum -a 256 "$DMG_NAME" > "$DMG_NAME.sha256"
)

info "release artifacts for $APP_NAME $VERSION:"
printf '  %s\n' "$ZIP_PATH"
printf '  %s\n' "$ZIP_PATH.sha256"
printf '  %s\n' "$DMG_PATH"
printf '  %s\n' "$DMG_PATH.sha256"
echo "checksums:"
cat "$ZIP_PATH.sha256" "$DMG_PATH.sha256"
