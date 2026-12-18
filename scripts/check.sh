#!/usr/bin/env bash
# Sanity-checks the repo before you release.
#
# Usage:
#   ./scripts/check.sh            quick checks (a few seconds)
#   ./scripts/check.sh --full     also verifies the npm lockfile and runs
#                                 `cargo check --locked` (run inside nix-shell)
#   ./scripts/check.sh --no-git   skip the git checks (bump-version.sh uses this)
#
# Exits non-zero if anything is wrong. Warnings (!) don't fail the check.

set -uo pipefail

FULL=0
GIT=1
for arg in "$@"; do
  case "$arg" in
    --full)   FULL=1 ;;
    --no-git) GIT=0 ;;
    *) echo "usage: $0 [--full] [--no-git]"; exit 2 ;;
  esac
done

ERRORS=0
WARNINGS=0
ok()   { echo "  ✓ $1"; }
bad()  { echo "  ✗ $1"; ERRORS=$((ERRORS + 1)); }
warn() { echo "  ! $1"; WARNINGS=$((WARNINGS + 1)); }

if [ ! -f package.json ] || [ ! -d src-tauri ]; then
  echo "error: run this from the repo root"
  exit 2
fi
if ! command -v node >/dev/null 2>&1; then
  echo "error: node is required (run inside nix-shell)"
  exit 2
fi

# ── Required files ────────────────────────────────────────────────────
echo "Required files"
REQUIRED=(
  package.json
  package-lock.json
  src-tauri/tauri.conf.json
  src-tauri/Cargo.toml
  src-tauri/Cargo.lock
  src/index.html
  .github/workflows/release.yml
  flatpak/patchelf-0.18.0.tar.bz2
)
for f in "${REQUIRED[@]}"; do
  if [ -f "$f" ]; then ok "$f"; else bad "missing: $f"; fi
done

MANIFEST=$(ls flatpak/*.yml 2>/dev/null | head -n1 || true)
if [ -n "$MANIFEST" ]; then ok "$MANIFEST"; else bad "missing: flatpak/<app-id>.yml"; fi

if [ ! -f src-tauri/Cargo.lock ]; then
  echo "      (Cargo.lock is created by your first build: cargo tauri dev)"
fi

# Bail out early if the basics are missing, the later checks would just spew.
if [ "$ERRORS" -gt 0 ]; then
  echo
  echo "✗ $ERRORS problem(s). Fix the missing files above and re-run."
  exit 1
fi

# ── Versions ──────────────────────────────────────────────────────────
echo
echo "Versions (all must match tauri.conf.json)"
V_CONF=$(node -p "require('./src-tauri/tauri.conf.json').version")
PRODUCT=$(node -p "require('./src-tauri/tauri.conf.json').productName")
V_PKG=$(node -p "require('./package.json').version")
V_LOCK=$(node -p "require('./package-lock.json').version")
V_LOCK_ROOT=$(node -p "const l=require('./package-lock.json'); (l.packages && l.packages['']) ? l.packages[''].version : ''")
CRATE=$(awk -F'"' '/^name *= *"/{print $2; exit}' src-tauri/Cargo.toml)
V_CARGO=$(awk -F'"' '/^version *= *"/{print $2; exit}' src-tauri/Cargo.toml)
V_CARGO_LOCK=$(awk -v n="$CRATE" '$0 == "name = \"" n "\"" {getline; split($0, a, "\""); print a[2]; exit}' src-tauri/Cargo.lock)

same() {
  if [ "$2" = "$V_CONF" ]; then ok "$1: $2"; else bad "$1 is '$2' but tauri.conf.json says '$V_CONF'"; fi
}
same "package.json"                  "$V_PKG"
same "package-lock.json"             "$V_LOCK"
same "package-lock.json (packages)"  "$V_LOCK_ROOT"
same "Cargo.toml"                    "$V_CARGO"
same "Cargo.lock ($CRATE)"           "$V_CARGO_LOCK"

# ── Flatpak manifest ──────────────────────────────────────────────────
echo
echo "Flatpak manifest"
EXPECTED_DEB="${PRODUCT}_${V_CONF}_amd64.deb"
FOUND_DEBS=$(grep -oE '[^ /]+_(amd64|arm64)\.deb' "$MANIFEST" | sort -u || true)
DEB_COUNT=$(grep -cF "$EXPECTED_DEB" "$MANIFEST" || true)

if [ "$FOUND_DEBS" = "$EXPECTED_DEB" ] && [ "$DEB_COUNT" -eq 2 ]; then
  ok "deb filename is $EXPECTED_DEB (2 references)"
else
  bad "deb filename mismatch. Expected only '$EXPECTED_DEB' (twice), found: $(echo "$FOUND_DEBS" | tr '\n' ' ')"
fi

APPID=$(sed -n 's/^app-id: *//p' "$MANIFEST" | head -n1)
CMD=$(sed -n 's/^command: *//p' "$MANIFEST" | head -n1)

if [ "$(basename "$MANIFEST" .yml)" = "$APPID" ]; then
  ok "file name matches app-id ($APPID)"
else
  bad "manifest file name '$(basename "$MANIFEST")' doesn't match app-id '$APPID'"
fi
if [ "$CMD" = "$CRATE" ]; then
  ok "command '$CMD' matches the binary name"
else
  bad "command is '$CMD' but the binary (Cargo package name) is '$CRATE'"
fi
if grep -qF "/app/usr/bin/$CRATE" "$MANIFEST"; then
  ok "manifest patches /app/usr/bin/$CRATE"
else
  bad "manifest never references /app/usr/bin/$CRATE"
fi

# ── Workflow ──────────────────────────────────────────────────────────
echo
echo "Workflow"
WF=.github/workflows/release.yml
if grep -qF "$MANIFEST" "$WF"; then
  ok "workflow points at $MANIFEST"
else
  bad "workflow doesn't reference $MANIFEST"
fi
if grep -qF "${PRODUCT}_" "$WF"; then
  ok "workflow uses product name '$PRODUCT'"
else
  bad "workflow doesn't mention '${PRODUCT}_' (deb name will be wrong)"
fi

if command -v actionlint >/dev/null 2>&1; then
  if actionlint "$WF"; then ok "actionlint passed"; else bad "actionlint found problems"; fi
elif python3 -c "import yaml" >/dev/null 2>&1; then
  if python3 -c "import yaml,sys; [yaml.safe_load(open(f)) for f in sys.argv[1:]]" "$WF" "$MANIFEST"; then
    ok "YAML parses"
  else
    bad "YAML syntax error"
  fi
else
  echo "  · skipped YAML check (no actionlint or python yaml)"
fi

# ── Frontend ──────────────────────────────────────────────────────────
echo
echo "Frontend"
DIST=$(node -p "require('./src-tauri/tauri.conf.json').build.frontendDist")
if [ -f "src-tauri/$DIST/index.html" ]; then
  ok "frontendDist ($DIST) contains index.html"
else
  bad "src-tauri/$DIST/index.html not found (check build.frontendDist)"
fi

# ── Git ───────────────────────────────────────────────────────────────
if [ "$GIT" -eq 1 ] && git rev-parse --git-dir >/dev/null 2>&1; then
  echo
  echo "Git"
  for f in "${REQUIRED[@]}" "$MANIFEST"; do
    if git ls-files --error-unmatch "$f" >/dev/null 2>&1; then
      :
    else
      bad "$f is not tracked by git (CI won't see it). Commit it, and check .gitignore"
    fi
  done
  [ "$ERRORS" -eq 0 ] && ok "all required files are tracked"

  if [ -n "$(git status --porcelain)" ]; then
    warn "uncommitted changes in working tree"
  else
    ok "working tree is clean"
  fi
  if git rev-parse origin/main >/dev/null 2>&1; then
    if [ "$(git rev-parse HEAD)" = "$(git rev-parse origin/main)" ]; then
      ok "in sync with origin/main (as of last fetch)"
    else
      warn "HEAD differs from origin/main (unpushed or unfetched commits)"
    fi
  fi
fi

# ── Full checks ───────────────────────────────────────────────────────
if [ "$FULL" -eq 1 ]; then
  echo
  echo "Full checks"
  if npm ci --dry-run >/dev/null 2>&1; then
    ok "package-lock.json is in sync with package.json (npm ci)"
  else
    bad "npm ci would fail: package-lock.json out of sync. Run: npm install"
  fi
  if command -v cargo >/dev/null 2>&1; then
    echo "  … running cargo check --locked (first run is slow)"
    if cargo check --locked --manifest-path src-tauri/Cargo.toml 2>&1 | tail -n 5; then
      if [ "${PIPESTATUS[0]}" -eq 0 ]; then ok "cargo check passed"; else bad "cargo check failed"; fi
    fi
  else
    warn "cargo not found, skipped (run inside nix-shell)"
  fi
fi

# ── Summary ───────────────────────────────────────────────────────────
echo
if [ "$ERRORS" -gt 0 ]; then
  echo "✗ $ERRORS problem(s), $WARNINGS warning(s)"
  exit 1
fi
echo "✓ All good ($WARNINGS warning(s))"
