#!/usr/bin/env bash
set -euo pipefail

MODE="${1:-run}"
ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
APP_NAME="contextera"
BUILD_DIR="${CONTEXTERA_BUILD_DIR:-/tmp/contextera-materials-build}"
APP_BUNDLE="$BUILD_DIR/Build/Products/Debug/$APP_NAME.app"
APP_BINARY="$APP_BUNDLE/Contents/MacOS/$APP_NAME"

case "$MODE" in
  run|--debug|--logs|--telemetry|--verify) ;;
  *) echo "usage: $0 [run|--debug|--logs|--telemetry|--verify]" >&2; exit 2 ;;
esac

# Keep the packaged icon in sync with the vector master without regenerating every run.
ICON_MASTER="$ROOT_DIR/Contextera/Assets.xcassets/AppIcon.appiconset/icon_512x512@2x.png"
if [[ ! -f "$ICON_MASTER" || "$ROOT_DIR/DesignSystem/Brand/ContexteraBrandGeometry.swift" -nt "$ICON_MASTER" || "$ROOT_DIR/script/render_brand_assets.swift" -nt "$ICON_MASTER" ]]; then
  "$ROOT_DIR/script/render_brand_assets.sh"
fi

pkill -x "$APP_NAME" >/dev/null 2>&1 || true
xcodebuild -quiet -project "$ROOT_DIR/Contextera.xcodeproj" -scheme Contextera \
  -configuration Debug -destination 'platform=macOS' -derivedDataPath "$BUILD_DIR" \
  CODE_SIGNING_ALLOWED=YES CODE_SIGN_IDENTITY=- build

case "$MODE" in
  --debug) lldb -- "$APP_BINARY" ;;
  --logs)
    /usr/bin/open -n "$APP_BUNDLE"
    /usr/bin/log stream --info --style compact --predicate 'process == "contextera"'
    ;;
  --telemetry)
    /usr/bin/open -n "$APP_BUNDLE"
    /usr/bin/log stream --info --style compact --predicate 'subsystem == "MertBaran.Contextera"'
    ;;
  --verify)
    /usr/bin/open -n "$APP_BUNDLE"
    for attempt in 1 2 3 4 5; do
      if pgrep -x "$APP_NAME" >/dev/null; then
        echo "Built and launched: $APP_BUNDLE"
        exit 0
      fi
      sleep 1
    done
    echo "Build succeeded, but the app process was not found." >&2
    exit 1
    ;;
  run) /usr/bin/open -n "$APP_BUNDLE" ;;
esac
