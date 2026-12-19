#!/usr/bin/env bash
# Deploy the Flutter web build to GitHub Pages (branch: gh-pages).
#
# Usage (from the repo root):
#   SUPABASE_URL=... SUPABASE_ANON_KEY=... bash docs/deploy_pages.sh
#
# Builds web/, pushes it to gh-pages and (re)enables GitHub Pages.
set -euo pipefail

REPO_SLUG="rahulrajmodi10-cmyk/my_flutter_app"
BASE_HREF="/my_flutter_app/"

echo "==> building web release"
flutter build web --release \
  --base-href="$BASE_HREF" \
  --dart-define=SUPABASE_URL="${SUPABASE_URL:-}" \
  --dart-define=SUPABASE_ANON_KEY="${SUPABASE_ANON_KEY:-}"

# Worktrees detached at origin/gh-pages; pushed as HEAD -> gh-pages.
git worktree prune
WORKTREE="$(mktemp -d)"
cleanup() {
  git worktree remove --force "$WORKTREE" 2>/dev/null || true
  rm -rf "$WORKTREE"
}
trap cleanup EXIT

echo "==> preparing gh-pages branch"
git fetch origin gh-pages || true
git worktree add --detach "$WORKTREE" origin/gh-pages >/dev/null

mkdir -p "$WORKTREE"
git -C "$WORKTREE" rm -rf . >/dev/null 2>&1 || true
cp -r build/web/. "$WORKTREE"/
# GitHub Pages must not run Jekyll over these files.
touch "$WORKTREE/.nojekyll"
# SPA fallback for non-hash deep links.
cp "$WORKTREE/index.html" "$WORKTREE/404.html"

git -C "$WORKTREE" add -A
git -C "$WORKTREE" -c user.name="${GIT_NAME:-rahulrajmodi10-cmyk}" \
  -c user.email="${GIT_EMAIL:-rahulrajmodi10-cmyk@users.noreply.github.com}" \
  commit -m "Deploy web app to gh-pages" --quiet || echo "nothing to commit"
git -C "$WORKTREE" push origin HEAD:gh-pages --force

echo "==> enabling GitHub Pages"
gh api --method POST "repos/$REPO_SLUG/pages" \
  -f source[branch]=gh-pages -f source[path]=/ >/dev/null 2>&1 || \
gh api --method PUT "repos/$REPO_SLUG/pages" \
  -f source[branch]=gh-pages -f source[path]=/ >/dev/null 2>&1 || true

echo "==> done: https://rahulrajmodi10-cmyk.github.io/my_flutter_app/"
