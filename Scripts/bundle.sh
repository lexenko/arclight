#!/bin/zsh
# Builds Arclight.app (release) into ./dist, ad-hoc signed. Use full Xcode for SwiftUI macros.
# The same binary inside the bundle also serves the CLI and MCP:
#   dist/Arclight.app/Contents/MacOS/arclight mcp
set -euo pipefail
cd "$(dirname "$0")/.."

# Release jobs supply the tag. Local builds follow the newest versioned changelog entry.
VERSION="${VERSION:-$(awk '/^## \[[0-9]/ {print substr($2, 2, length($2)-2); exit}' CHANGELOG.md)}"
[[ "$VERSION" =~ '^[0-9]+\.[0-9]+\.[0-9]+(-[0-9A-Za-z.]+)?$' ]] || { echo "Invalid version: $VERSION" >&2; exit 2; }
BUNDLE_VERSION="${VERSION%%-*}"
OUTPUT="dist"
APP_NAME="Arclight"
# Keep local packages separate without changing the display name of a release candidate.
PACKAGE="${ARCLIGHT_PREVIEW:-${ARCLIGHT_PACKAGE:-}}"
if [[ -n "$PACKAGE" ]]; then
  [[ "$PACKAGE" =~ '^[a-zA-Z0-9][a-zA-Z0-9._-]*$' ]] || exit 2
  OUTPUT="dist/$PACKAGE"
  [[ ! -L "$OUTPUT" ]] || exit 2
fi
if [[ -n "${ARCLIGHT_PREVIEW:-}" ]]; then
  APP_NAME="Arclight Preview"
fi
build_options=(-c release -Xswiftc -warnings-as-errors)
if [[ -n "${ARCLIGHT_BUILD_PATH:-}" ]]; then
  build_options+=(--scratch-path "$ARCLIGHT_BUILD_PATH")
fi
swift build "${build_options[@]}"
BIN="$(swift build "${build_options[@]}" --show-bin-path)/arclight"

APP="$OUTPUT/Arclight.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp CHANGELOG.md LICENSE "$APP/Contents/Resources/"
cp "$BIN" "$APP/Contents/MacOS/arclight"
cp -R "${BIN:h}/Arclight_ArclightPrompts.bundle" "$APP/Contents/Resources/"
# Debug symbols are 60% of the binary: they go to dist/Arclight.dSYM (for crash reports), not into the app.
rm -rf "$OUTPUT/Arclight.dSYM"
dsymutil "$BIN" -o "$OUTPUT/Arclight.dSYM"
strip "$APP/Contents/MacOS/arclight"

# App icon from Resources/AppIcon.png (1024²).
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT
ICONSET="$WORK/AppIcon.iconset"
mkdir -p "$ICONSET"
for s in 16 32 128 256 512; do
  sips -z $s $s Resources/AppIcon.png --out "$ICONSET/icon_${s}x${s}.png" >/dev/null
  sips -z $((s*2)) $((s*2)) Resources/AppIcon.png --out "$ICONSET/icon_${s}x${s}@2x.png" >/dev/null
done
iconutil -c icns "$ICONSET" -o "$APP/Contents/Resources/AppIcon.icns"

REVISION="$(git rev-parse --short=10 HEAD 2>/dev/null || echo local)"
cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleName</key><string>${APP_NAME}</string>
  <key>CFBundleDisplayName</key><string>${APP_NAME}</string>
  <key>CFBundleIdentifier</key><string>com.xndrpr.arclight</string>
  <key>CFBundleExecutable</key><string>arclight</string>
  <key>CFBundleIconFile</key><string>AppIcon</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>${BUNDLE_VERSION}</string>
  <key>ArclightRelease</key><string>${VERSION}</string>
  <key>ArclightPreview</key><string>${ARCLIGHT_PREVIEW:-}</string>
  <key>ArclightRevision</key><string>${REVISION}</string>
  <key>CFBundleVersion</key><string>${BUNDLE_VERSION}</string>
  <key>LSMinimumSystemVersion</key><string>14.0</string>
  <key>NSHighResolutionCapable</key><true/>
  <key>NSPrincipalClass</key><string>NSApplication</string>
  <key>LSApplicationCategoryType</key><string>public.app-category.video</string>
  <key>CFBundleDocumentTypes</key>
  <array>
    <dict>
      <key>CFBundleTypeName</key><string>Arclight Project</string>
      <key>CFBundleTypeRole</key><string>Editor</string>
      <key>LSHandlerRank</key><string>Owner</string>
      <key>LSItemContentTypes</key><array><string>com.xndrpr.arclight.project</string></array>
    </dict>
  </array>
  <key>UTExportedTypeDeclarations</key>
  <array>
    <dict>
      <key>UTTypeIdentifier</key><string>com.xndrpr.arclight.project</string>
      <key>UTTypeDescription</key><string>Arclight Project</string>
      <key>UTTypeConformsTo</key><array><string>com.apple.package</string><string>public.directory</string></array>
      <key>UTTypeTagSpecification</key><dict><key>public.filename-extension</key><array><string>arclight</string></array></dict>
    </dict>
  </array>
</dict>
</plist>
PLIST

# Signing. Default: ad-hoc ("-"), which is enough to run on the Mac that built it.
# With an Apple Developer ID (paid account) set DEVELOPER_ID="Developer ID Application: Name (TEAMID)"
# and optionally NOTARY_PROFILE (from `xcrun notarytool store-credentials`) to notarize, so the app
# opens on any Mac without warnings. See docs/install.md.
xattr -cr "$APP"
if [[ -n "${DEVELOPER_ID:-}" ]]; then
  codesign --force --options runtime --timestamp --sign "$DEVELOPER_ID" "$APP"
  if [[ -n "${NOTARY_PROFILE:-}" ]]; then
    ditto -c -k --keepParent "$APP" "$WORK/Arclight-notarize.zip"
    xcrun notarytool submit "$WORK/Arclight-notarize.zip" --keychain-profile "$NOTARY_PROFILE" --wait
    xcrun stapler staple "$APP"
    xcrun stapler validate "$APP"
  fi
else
  codesign --force --sign - --timestamp=none "$APP"
fi
codesign --verify --strict "$APP"
{
  cat Prompts/Constitution/Identity.md
  echo
  cat Prompts/Constitution/Principles.md
} | diff -u - <("$APP/Contents/MacOS/arclight" prompts constitution)
du -sh "$APP"
echo "Built $APP"
