#!/bin/sh
# Sets the app's bundle ID everywhere (all 6 targets, the App Group, entitlements, Info.plists,
# in-app purchase IDs and the screenshot script).
#
#   sh scripts/set-bundle-id.sh com.yourcompany.unboxr
#
# Extensions become com.yourcompany.unboxr.ExtractAction, .FileProvider, .Preview, .Thumbnail, .Widgets
# and the App Group becomes group.com.yourcompany.unboxr. Register the same IDs at
# developer.apple.com before the first signed build. A bundle ID can't change once a build is uploaded.
set -e
NEW="$1"
case "$NEW" in
  ""|*[!a-zA-Z0-9.-]*|.*|*.) echo "Usage: sh scripts/set-bundle-id.sh com.yourcompany.appname"; exit 1 ;;
esac
cd "$(dirname "$0")/.."
OLD=$(sed -n 's/^ *PRODUCT_BUNDLE_IDENTIFIER: *\([^ ]*\) *$/\1/p' project.yml | head -1)
OLD_PREFIX=$(sed -n 's/^ *bundleIdPrefix: *\([^ ]*\) *$/\1/p' project.yml | head -1)
NEW_PREFIX="${NEW%.*}"
[ "$OLD" = "$NEW" ] && { echo "Already $NEW"; exit 0; }
FILES=$(grep -rlF "$OLD" --exclude-dir=.git --exclude=set-bundle-id.sh .)
for f in $FILES; do
  # Escape dots so the old ID is matched literally.
  sed -i.bak "s/$(printf '%s' "$OLD" | sed 's/\./\\./g')/$NEW/g" "$f" && rm -f "$f.bak"
done
sed -i.bak "s/bundleIdPrefix: $OLD_PREFIX/bundleIdPrefix: $NEW_PREFIX/" project.yml && rm -f project.yml.bak
echo "Bundle ID: $OLD -> $NEW"
echo "App Group: group.$NEW"
grep -rlF "$NEW" --exclude-dir=.git --exclude=set-bundle-id.sh . | sed 's/^/  updated /'
