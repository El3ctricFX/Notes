#!/usr/bin/env bash
# Creates and pushes the release tag, which starts the GitHub Actions build.
#
# Usage:
#   ./scripts/tag-release.sh 0.1.2
#
# Refuses to run unless the tree is clean, main is pushed, the version files
# agree with the tag, and ./scripts/check.sh passes.

set -euo pipefail

if [ $# -ne 1 ]; then
  echo "usage: $0 <version>"
  exit 1
fi

VERSION="${1#v}"
V="v$VERSION"

if ! [[ "$VERSION" =~ ^[0-9]+\.[0-9]+\.[0-9]+(-[0-9A-Za-z.-]+)?$ ]]; then
  echo "error: version must look like X.Y.Z (got: $VERSION)"
  exit 1
fi

if [ ! -f package.json ] || [ ! -d src-tauri ]; then
  echo "error: run this from the repo root"
  exit 1
fi

if [ -n "$(git status --porcelain)" ]; then
  echo "error: working tree is dirty. commit and push first."
  exit 1
fi

git fetch origin --quiet

BRANCH=$(git rev-parse --abbrev-ref HEAD)
if [ "$BRANCH" != "main" ]; then
  echo "error: you're on '$BRANCH', not main."
  exit 1
fi

LOCAL=$(git rev-parse HEAD)
REMOTE=$(git rev-parse origin/main 2>/dev/null || echo "")
if [ "$LOCAL" != "$REMOTE" ]; then
  echo "error: local main is not in sync with origin/main."
  echo "  local:  $LOCAL"
  echo "  remote: $REMOTE"
  echo "Push (or pull) first, then run this script."
  exit 1
fi

CONF_VERSION=$(node -p "require('./src-tauri/tauri.conf.json').version")
if [ "$CONF_VERSION" != "$VERSION" ]; then
  echo "error: tauri.conf.json says $CONF_VERSION but you're tagging $VERSION."
  echo "Run ./scripts/bump-version.sh $VERSION, commit, push, then try again."
  exit 1
fi

echo "Running checks…"
echo
if ! ./scripts/check.sh --no-git; then
  echo
  echo "error: checks failed. Fix the ✗ items above, then try again."
  exit 1
fi

if git rev-parse "$V" >/dev/null 2>&1; then
  echo "error: tag $V already exists locally."
  echo "(To redo a release: ./scripts/retag-release.sh $VERSION)"
  exit 1
fi

if git ls-remote --tags origin "refs/tags/$V" | grep -q "refs/tags/$V\$"; then
  echo "error: tag $V already exists on origin."
  echo "(To redo a release: ./scripts/retag-release.sh $VERSION)"
  exit 1
fi

git tag "$V"
git push origin "$V"

REPO=$(git remote get-url origin | sed -E 's#^(git@github\.com:|https://github\.com/)##; s#\.git$##')
echo
echo "Tag $V pushed. CI should start in a few seconds."
echo "Watch: https://github.com/$REPO/actions"
