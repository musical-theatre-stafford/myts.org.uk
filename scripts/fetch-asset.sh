#!/usr/bin/env bash
#
# fetch-asset.sh — the ONLY way the Claude issue bot downloads files.
#
# Usage:
#   scripts/fetch-asset.sh <https-url> <destination-path>
#   scripts/fetch-asset.sh /tmp/github-images/<file> <destination-path>
#
# The second form copies an image the Claude action has ALREADY downloaded:
# images dragged into an issue are fetched by the action itself and appear in
# the issue text as /tmp/github-images/... paths, not web links.
#
# Why a wrapper instead of plain `curl`: the bot reads untrusted text (issue
# comments, PDF contents), so a raw `curl` permission would let an injected
# instruction send data anywhere. This script:
#   - only does HTTPS GETs (no uploads, no POST, no other protocols);
#   - attaches $GH_ATTACHMENT_TOKEN ONLY for github.com/user-attachments links
#     (curl won't forward it on the redirect to GitHub's storage host);
#   - refuses any URL that contains the token, so it can't be smuggled out;
#   - only writes inside the repo checkout or /tmp, and caps the file size.
#
# It narrows the risk rather than removing it — see the security notes in
# .github/workflows/claude.yml.

set -euo pipefail

URL="${1:?usage: fetch-asset.sh <https-url | /tmp/github-images/file> <destination>}"
DEST="${2:?usage: fetch-asset.sh <https-url | /tmp/github-images/file> <destination>}"
IMAGES_DIR=/tmp/github-images

case "$URL" in
  https://*) MODE=download ;;
  "$IMAGES_DIR"/*) MODE=copy ;;
  *) echo "refused: source must be an https:// URL or a file in $IMAGES_DIR" >&2; exit 1 ;;
esac

TOKEN="${GH_ATTACHMENT_TOKEN:-}"
if [ -n "$TOKEN" ] && [[ "$URL" == *"$TOKEN"* ]]; then
  echo "refused: URL contains a credential" >&2
  exit 1
fi
# Also refuse anything that looks like a GitHub/Anthropic credential (e.g. the
# checkout token stored in .git/config).
if printf '%s' "$URL" | grep -qiE 'gh[pousr]_[A-Za-z0-9]{20,}|github_pat_|x-access-token|sk-ant-'; then
  echo "refused: URL contains a credential" >&2
  exit 1
fi

# Destination must resolve inside the repo checkout or /tmp.
REPO_ROOT="$(git rev-parse --show-toplevel 2>/dev/null || pwd)"
mkdir -p "$(dirname "$DEST")"
DEST_DIR="$(cd "$(dirname "$DEST")" && pwd -P)"
case "$DEST_DIR/" in
  "$(cd "$REPO_ROOT" && pwd -P)"/*|/tmp/*|/private/tmp/*) ;;
  *) echo "refused: destination must be inside the repo or /tmp" >&2; exit 1 ;;
esac
case "$DEST_DIR" in
  */.git|*/.git/*) echo "refused: cannot write into .git" >&2; exit 1 ;;
esac

OUT="$DEST_DIR/$(basename "$DEST")"

if [ "$MODE" = copy ]; then
  # Resolve symlinks/.. and insist the real file is still inside IMAGES_DIR.
  SRC="$(cd "$(dirname "$URL")" 2>/dev/null && pwd -P)/$(basename "$URL")"
  REAL_IMAGES="$(cd "$IMAGES_DIR" 2>/dev/null && pwd -P)" || { echo "refused: $IMAGES_DIR does not exist" >&2; exit 1; }
  case "$SRC" in "$REAL_IMAGES"/*) ;; *) echo "refused: source is outside $IMAGES_DIR" >&2; exit 1 ;; esac
  [ -f "$SRC" ] && [ ! -L "$SRC" ] || { echo "refused: not a regular file: $URL" >&2; exit 1; }
  [ "$(wc -c < "$SRC")" -le 52428800 ] || { echo "refused: file is over 50 MB" >&2; exit 1; }
  cp "$SRC" "$OUT"
  echo "saved $OUT ($(wc -c < "$OUT" | tr -d ' ') bytes)"
  exit 0
fi

CURL=(curl -sS --fail -L --proto '=https' --proto-redir '=https'
      --max-redirs 5 --max-time 180 --max-filesize 52428800
      -o "$OUT")

if [[ "$URL" == https://github.com/user-attachments/* ]]; then
  [ -n "$TOKEN" ] || { echo "GH_ATTACHMENT_TOKEN is not set" >&2; exit 1; }
  "${CURL[@]}" -H "Authorization: Bearer $TOKEN" "$URL"
else
  "${CURL[@]}" "$URL"
fi

echo "saved $OUT ($(wc -c < "$OUT" | tr -d ' ') bytes)"
