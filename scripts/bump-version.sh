#!/usr/bin/env bash
# Bumps the version across every file that needs it.
#
# Usage:
#   ./scripts/bump-version.sh 0.1.2
#
# Files updated:
#   - package.json
#   - package-lock.json
#   - src-tauri/tauri.conf.json
#   - src-tauri/Cargo.toml
#   - src-tauri/Cargo.lock
#   - flatpak/io.github.el3ctricfx.notes.yml  (deb filename, appears twice)
#
# Afterwards it runs ./scripts/check.sh. Then review, commit, push, and run
# ./scripts/tag-release.sh <version>.

set -euo pipefail

if [ $# -ne 1 ]; then
  echo "usage: $0 <version>"
  echo "example: $0 0.1.2"
  exit 1
fi

NEW="${1#v}"

# X.Y.Z, optionally with a -prerelease suffix
if ! [[ "$NEW" =~ ^[0-9]+\.[0-9]+\.[0-9]+(-[0-9A-Za-z.-]+)?$ ]]; then
  echo "error: version must look like X.Y.Z (got: $NEW)"
  exit 1
fi

if [ ! -f package.json ] || [ ! -d src-tauri ]; then
  echo "error: run this from the repo root"
  exit 1
fi

MANIFEST=flatpak/io.github.el3ctricfx.notes.yml
if [ ! -f "$MANIFEST" ]; then
  echo "error: $MANIFEST not found"
  exit 1
fi

OLD=$(node -p "require('./package.json').version")

# Product name and crate name are read from the config so the deb filename
# always matches what Tauri actually produces.
PRODUCT=$(node -p "require('./src-tauri/tauri.conf.json').productName")
CRATE=$(awk -F'"' '/^name *= *"/{print $2; exit}' src-tauri/Cargo.toml)
if [ -z "$PRODUCT" ] || [ -z "$CRATE" ]; then
  echo "error: could not read productName / crate name"
  exit 1
fi

echo "Bumping $OLD -> $NEW  (product: $PRODUCT, crate: $CRATE)"
echo

# 1. package.json + package-lock.json (npm handles both)
npm version "$NEW" --no-git-tag-version --allow-same-version > /dev/null
echo "  ✓ package.json"
echo "  ✓ package-lock.json"

# 2. tauri.conf.json: first "version" key only
sed -i "0,/\"version\": *\"[^\"]*\"/s//\"version\": \"$NEW\"/" src-tauri/tauri.conf.json
echo "  ✓ src-tauri/tauri.conf.json"

# 3. Cargo.toml: first `version = "..."` line only
sed -i "0,/^version = \".*\"/s//version = \"$NEW\"/" src-tauri/Cargo.toml
echo "  ✓ src-tauri/Cargo.toml"

# 4. Cargo.lock: the version line right under our own package entry
if [ -f src-tauri/Cargo.lock ]; then
  sed -i "/^name = \"$CRATE\"\$/{n;s/^version = \".*\"/version = \"$NEW\"/}" src-tauri/Cargo.lock
  echo "  ✓ src-tauri/Cargo.lock"
else
  echo "  · src-tauri/Cargo.lock not found (run a build to generate it, then commit it)"
fi

# 5. Flatpak manifest: both <Product>_<version>_amd64.deb references.
#    [^_]+ matches any old version, including prerelease suffixes.
ESCAPED_PRODUCT=$(printf '%s' "$PRODUCT" | sed -E 's/[][\\.^$*+?(){}|]/\\&/g')
sed -i -E "s/${ESCAPED_PRODUCT}_[^_]+_(amd64|arm64)\\.deb/${PRODUCT}_${NEW}_amd64.deb/g" "$MANIFEST"
echo "  ✓ $MANIFEST"

echo
if [ -x ./scripts/check.sh ]; then
  ./scripts/check.sh --no-git || { echo; echo "Fix the ✗ items above before tagging."; exit 1; }
fi

echo
echo "Next: commit + push, then ./scripts/tag-release.sh $NEW"
