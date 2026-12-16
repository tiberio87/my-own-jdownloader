#!/bin/sh
# Build phase of the Safari extension (project.yml): the Click'n'Load files come from the desktop extension (extension/), so both stay
# one code. icons.js is an ES module there; here it becomes a plain content script (window.myjdIcons, see cnl-bridge.js).
set -e
src="$SRCROOT/../extension"
dst="$TARGET_BUILD_DIR/$UNLOCALIZED_RESOURCES_FOLDER_PATH"
mkdir -p "$dst/cnl" "$dst/icons"
cp "$src/cnl-main.js" "$src/cnl-bridge.js" "$src/rules_cnl.json" "$dst/"
cp "$src/cnl/jdcheck.js" "$dst/cnl/"
cp "$src/icons/icon48.png" "$src/icons/icon128.png" "$dst/icons/"
{ sed 's/^export const icon /const icon /' "$src/icons.js"; echo 'globalThis.myjdIcons = { icon }'; } > "$dst/icons-classic.js"
grep -q '^const icon ' "$dst/icons-classic.js" || { echo "error: icons.js has no 'export const icon' any more"; exit 1; }
# The version of the app (MARKETING_VERSION, from build.sh) in the manifest.
sed -i '' "s/\"version\": \"[^\"]*\"/\"version\": \"$MARKETING_VERSION\"/" "$dst/manifest.json"
