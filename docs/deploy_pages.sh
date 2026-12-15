#!/usr/bin/env bash
# Deploy the Flutter web build to GitHub Pages (branch: gh-pages).
#
# Run from the repo root after `flutter build web`:
#   bash docs/deploy_pages.sh
#
# It copies build/web into a temporary git worktree on the gh-pages branch
# and pushes it, then asks GitHub to serve that branch as the Pages site.
set -euo pipefail

REPO_SLUG="rahulrajmodi10-cmyk/my_flutter_app"
BASE_HREF="/my_flutter_app/"

echo "==> building web release"
flutter build web --release \
  --base-href="$BASE_HREF" \
  --dart-define=SUPABASE_URL="${SUPABASE_URL:-}" \
  --dart-define=SUPABASE_ANON_KEY="${SUPABASE_ANON_KEY:-}"

WORKTREE="$(mktemp -d)"
trap 'rm -rf "$WORKTREE"' EXIT

echo "==> preparing gh-pages branch"
git fetch origin gh-pages 2>/dev/null || true
rm -rf "$WORKTREE"/*
if git rev-parse --verify origin/gh-pages >/dev/null 2>&1; then
  git worktree add -B gh-pages "$WORKTREE" origin/gh-pages >/dev/null 2>&1 ||
    git worktree add --detach "$WORKTREE" origin/gh-pages >/dev/null 2>&1
else
  git worktree add --detach "$WORKTREE" >/dev/null 2>&1
  git -C "$WORKTREE" checkout --orphan gh-pages >/dev/null 2>&1
  git -C "$WORKTREE" rm -rf . >/dev/null 2>&1 || true
fi

cp -r build/web/. "$WORKTREE"/
# GitHub Pages must not run Jekyll over these files.
touch "$WORKTREE/.nojekyll"
# SPA fallback for non-hash deep links.
cp "$WORKTREE/index.html" "$WORKTREE/404.html"

git -C "$WORKTREE" add -A
git -C "$WORKTREE" -c user.name="${GIT_NAME:-rahulrajmodi10-cmyk}" \
  -c user.email="${GIT_EMAIL:-rahulrajmodi10-cmyk@users.noreply.github.com}" \
  commit -m "Deploy web app to gh-pages" --quiet || echo "nothing to commit"
git -C "$WORKTREE" push origin gh-pages --force

echo "==> enabling GitHub Pages"
gh api --method POST "repos/$REPO_SLUG/pages" \
  -f source[branch]=gh-pages -f source[path]=/ 2>/dev/null ||
gh api --method PUT "repos/$REPO_SLUG/pages" \
  -f source[branch]=gh-pages -f source[path]=/ 2>/dev/null || true

echo "==> done: https://rahulrajmodi10-cmyk.github.io/my_flutter_app/"
