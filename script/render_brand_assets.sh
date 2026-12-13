#!/usr/bin/env bash
set -euo pipefail
ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
RENDER_DIR="$(mktemp -d /tmp/contextera-brand-render.XXXXXX)"
trap 'rm -rf "$RENDER_DIR"' EXIT
swiftc "$ROOT_DIR/DesignSystem/Brand/ContexteraBrandGeometry.swift" \
  "$ROOT_DIR/script/render_brand_assets.swift" -o "$RENDER_DIR/render-brand"
"$RENDER_DIR/render-brand" "$ROOT_DIR"
