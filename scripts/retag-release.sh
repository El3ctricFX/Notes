#!/usr/bin/env bash
# Deletes a release tag locally AND on GitHub, then re-runs
# tag-release.sh to create and push it fresh. Use this when CI
# failed against a tag and you need to retry with the same
# version number, or when you tagged the wrong commit.
#
# Fix the problem, commit and push to main FIRST. The new tag points at
# whatever main is now.
#
# Usage:
#   ./scripts/retag-release.sh            (prompts for version)
#   ./scripts/retag-release.sh 0.1.6      (non-interactive version)

set -euo pipefail

if [ $# -ge 1 ]; then
  VERSION="$1"
else
  read -r -p "Version to retag (e.g. 0.1.6): " VERSION
fi

VERSION="${VERSION#v}"

if [ -z "$VERSION" ]; then
  echo "error: no version provided."
  exit 1
fi

if ! [[ "$VERSION" =~ ^[0-9]+\.[0-9]+\.[0-9]+(-[0-9A-Za-z.-]+)?$ ]]; then
  echo "error: version must look like X.Y.Z (got: $VERSION)"
  exit 1
fi

TAG="v$VERSION"

if [ ! -f package.json ] || [ ! -d src-tauri ]; then
  echo "error: run this from the repo root"
  exit 1
fi

if ! git rev-parse --git-dir >/dev/null 2>&1; then
  echo "error: not inside a git repository."
  exit 1
fi

if [ ! -x "./scripts/tag-release.sh" ]; then
  echo "error: ./scripts/tag-release.sh is missing or not executable."
  echo "Run: chmod +x ./scripts/*.sh"
  exit 1
fi

# Check first, so we never delete a tag and then fail to recreate it.
echo "Running checks before touching any tags…"
echo
if ! ./scripts/check.sh --no-git; then
  echo
  echo "error: checks failed. Nothing was deleted."
  exit 1
fi

echo
echo "This will:"
echo "  1. Delete tag $TAG locally (if it exists)"
echo "  2. Delete tag $TAG on origin (if it exists)"
echo "  3. Run ./scripts/tag-release.sh $VERSION to recreate and push it"
echo
read -r -p "Continue? [y/N] " CONFIRM
if [[ ! "$CONFIRM" =~ ^[Yy]$ ]]; then
  echo "Aborted."
  exit 0
fi

if git rev-parse "$TAG" >/dev/null 2>&1; then
  git tag -d "$TAG"
  echo "  ✓ deleted local tag $TAG"
else
  echo "  · no local tag $TAG (nothing to delete)"
fi

if git ls-remote --tags origin "refs/tags/$TAG" 2>/dev/null | grep -q "refs/tags/$TAG\$"; then
  git push --delete origin "$TAG"
  echo "  ✓ deleted remote tag $TAG"
else
  echo "  · no remote tag $TAG (nothing to delete)"
fi

echo
echo "Note: if the failed run left a draft release for $TAG on GitHub,"
echo "delete it there too so the new run starts clean."
echo
echo "Re-creating and pushing $TAG…"
echo
exec ./scripts/tag-release.sh "$VERSION"
