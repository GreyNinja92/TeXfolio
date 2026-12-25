#!/bin/bash
# Prints the GitHub release notes for a version: its section of CHANGELOG.md,
# then how to install it. Fails if the changelog has no section for it.
# Usage: Tools/release-notes.sh <version> [zip]      e.g. Tools/release-notes.sh 0.1.0
set -euo pipefail

VERSION=${1:?usage: release-notes.sh <version> [zip]}
ZIP=${2:-}
REPO=https://github.com/GreyNinja92/TeXgalley
cd "$(dirname "$0")/.."

# GitHub shows every newline in release notes as a line break, so the changelog's
# wrapped lines are joined back into whole paragraphs and list items.
SECTION=$(awk -v version="$VERSION" '
  function flush() { if (text != "") print text; text = "" }
  /^## /              { flush(); inside = ($2 == version); next }
  !inside             { next }
  /^```/              { flush(); print; fence = !fence; next }
  fence               { print; next }
  /^[[:space:]]*$/    { flush(); print ""; next }
  /^[[:space:]]*([-*]|[0-9]+\.|#+|>) / { flush(); text = $0; next }
                      { sub(/^[[:space:]]+/, ""); text = (text == "" ? $0 : text " " $0) }
  END                 { flush() }
' CHANGELOG.md | sed "s#](docs/#]($REPO/blob/v$VERSION/docs/#g")

if [ -z "${SECTION//[[:space:]]/}" ]; then
  echo "CHANGELOG.md has no section for $VERSION. Add \"## $VERSION\" with what's new." >&2
  exit 1
fi

echo "$SECTION"
cat <<EOF

## Install

Requires macOS 27 on a Mac with Apple silicon, and a TeX distribution such as [MacTeX](https://tug.org/mactex/).

1. Download \`TeXgalley-$VERSION.zip\`, unzip it, and move TeXgalley to Applications, replacing any older version. Your settings, macros and shortcuts are kept.
2. This build isn't notarized by Apple, so macOS blocks it the first time. Open it once, then go to **System Settings ▸ Privacy & Security** and click **Open Anyway**.
EOF

if [ -n "$ZIP" ]; then
  printf '\nSHA-256 of `TeXgalley-%s.zip`: `%s`\n' "$VERSION" "$(shasum -a 256 "$ZIP" | cut -d' ' -f1)"
fi
printf '\nFull list of changes: [CHANGELOG.md](%s/blob/v%s/CHANGELOG.md)\n' "$REPO" "$VERSION"
