#!/bin/bash
# Publish the website (https://comux.app) from a commit to the gh-pages branch.
#
# Only the files listed below are published. The rest of docs/ is repository
# documentation and stays out of the website. GitHub serves the branch itself:
# no runner is needed.
#
#   scripts/publish-site.sh [--ref origin/main] [--appcast FILE] [--dry-run]
#
# --appcast publishes FILE as appcast.xml, for a release that has just built it.
# Undo: git push --force-with-lease origin <previous gh-pages commit>:gh-pages
set -euo pipefail

# app-icon.png is the address of the first icon: search engines still ask for it.
SITE=(index.html CNAME appcast.xml robots.txt sitemap.xml favicon.ico app-icon.png assets cb7bffe2e5ac59fb52941f67c6a4eda2.txt)
REF=origin/main APPCAST='' DRY_RUN=0
# The one 32-hex .txt file in SITE is the IndexNow key; it is read from its name.
INDEXNOW_KEY_FILE="$(printf '%s\n' "${SITE[@]}" | grep -E '^[0-9a-f]{32}\.txt$' | head -n 1 || true)"

while [ $# -gt 0 ]; do
  case "$1" in
    --ref) REF="$2"; shift 2 ;;
    --appcast) APPCAST="$2"; shift 2 ;;
    --dry-run) DRY_RUN=1; shift ;;
    *) echo "unknown option: $1" >&2; exit 2 ;;
  esac
done

cd "$(git rev-parse --show-toplevel)"
git fetch --quiet origin
COMMIT="$(git rev-parse --verify "$REF^{commit}")"

GIT_INDEX_FILE="$(mktemp -d)/index"
export GIT_INDEX_FILE
trap 'rm -f "$GIT_INDEX_FILE"; rmdir "$(dirname "$GIT_INDEX_FILE")"' EXIT

for entry in "${SITE[@]}"; do
  git cat-file -e "$COMMIT:docs/$entry" || { echo "missing in $REF: docs/$entry" >&2; exit 1; }
  git ls-tree -r "$COMMIT" -- "docs/$entry" | sed $'s/\tdocs\\//\t/' | git update-index --add --index-info
done
# Serve the files as they are, without GitHub's page generator.
git update-index --add --cacheinfo "100644,$(git hash-object -w --stdin </dev/null),.nojekyll"
if [ -n "$APPCAST" ]; then
  git update-index --add --cacheinfo "100644,$(git hash-object -w -- "$APPCAST"),appcast.xml"
fi

TREE="$(git write-tree)"
PARENT="$(git rev-parse --verify --quiet refs/remotes/origin/gh-pages || true)"
if [ -n "$PARENT" ] && [ "$(git rev-parse "$PARENT^{tree}")" = "$TREE" ]; then
  echo "already online: $PARENT"
  exit 0
fi

git ls-tree -r --name-only "$TREE"
if [ "$DRY_RUN" = 1 ]; then exit 0; fi

# The branch is public: commit with the GitHub noreply address, not the local one.
EMAIL="$(gh api user --jq '"\(.id)+\(.login)@users.noreply.github.com"')"
export GIT_AUTHOR_EMAIL="$EMAIL" GIT_COMMITTER_EMAIL="$EMAIL"
NEW="$(git commit-tree "$TREE" ${PARENT:+-p "$PARENT"} -m "site: publish $(git rev-parse --short "$COMMIT")")"
git push origin "$NEW:refs/heads/gh-pages"
echo "published $NEW (from $COMMIT)"
# Tell IndexNow the home page changed. A failed call is printed and never fails the publish.
if [ -n "$INDEXNOW_KEY_FILE" ]; then
  curl -fsS -m 10 -o /dev/null "https://api.indexnow.org/indexnow?url=https://comux.app/&key=${INDEXNOW_KEY_FILE%.txt}" \
    || echo "IndexNow notification failed; the site is published" >&2
fi
