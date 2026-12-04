#!/bin/bash
# Put one git source of the build into the organisation's sources mirror
# (https://github.com/NoMercy-CI-Mirrors/sources), as the build expects it.
#
#   mirror-git-source.sh [--upload] <name>-<version> '<commands>'
#
# <commands> are the git commands that fetch the source, written so that they
# leave it in a directory called `tree`:
#
#   mirror-git-source.sh --upload libbluray-1.5.3 \
#       'git clone --branch 1.5.3 https://github.com/NoMercy-CI-Mirrors/libbluray.git tree'
#
#   mirror-git-source.sh --upload libjxl-0.14.0 \
#       'git clone --depth 1 --branch v0.14.0 https://github.com/libjxl/libjxl.git tree
#        git -C tree submodule update --init --depth 1 third_party/highway third_party/brotli third_party/skcms'
#
# It packs `tree`, .git included, as <release>.tar.gz with <release>/ as the
# top directory and every entry owned by root, and prints the release name
# and the SHA-256. Those two go into the `fetch-source` line of the build.
# With --upload it also creates the release (needs `gh`, signed in with write
# access to the mirror) and checks the digest GitHub reports for the file.
#
# <release> is <name>-<version> when the commands end on a tag. On a branch
# or a bare commit the first twelve characters of the commit are added, so
# the name says exactly what is inside.
#
# Run it on Linux (WSL counts), not in Git Bash on Windows: the archive has
# to keep symbolic links and file modes as a clone on Linux has them.
set -u

upload=0
if [ "${1:-}" = "--upload" ]; then upload=1; shift; fi
if [ "$#" -ne 2 ]; then
    sed -n '2,27p' "$0" | sed 's/^# \{0,1\}//'
    exit 2
fi
key="$1"
commands="$2"
mirror="NoMercy-CI-Mirrors/sources"

if [ "$(uname -s)" != "Linux" ]; then
    echo "mirror-git-source: run this on Linux (WSL counts), not on $(uname -s)" >&2
    exit 1
fi
for tool in git tar gzip sha256sum; do
    command -v "$tool" >/dev/null 2>&1 || { echo "mirror-git-source: $tool is missing" >&2; exit 1; }
done
if [ "$upload" -eq 1 ] && ! command -v gh >/dev/null 2>&1; then
    echo "mirror-git-source: --upload needs gh" >&2
    exit 1
fi

out="$(pwd)"
work="$(mktemp -d)" || exit 1
trap 'rm -rf "$work"' EXIT

( cd "$work" && set -e && eval "$commands" ) || { echo "mirror-git-source: the commands failed" >&2; exit 1; }
if [ ! -d "$work/tree/.git" ]; then
    echo "mirror-git-source: the commands did not leave a git clone in a directory called tree" >&2
    exit 1
fi

cd "$work" || exit 1
head="$(git -C tree rev-parse HEAD)"
if [ -n "$(git -C tree status --porcelain)" ]; then
    echo "mirror-git-source: the tree has changes that are not in the commit" >&2
    exit 1
fi
case "$key" in *-[0-9]*) versioned=1 ;; *) versioned=0 ;; esac
if [ "$versioned" -eq 1 ] && git -C tree describe --tags --exact-match HEAD >/dev/null 2>&1 \
    && ! git -C tree symbolic-ref -q HEAD >/dev/null; then
    release="$key"
else
    release="$key-$(printf '%s' "$head" | cut -c1-12)"
fi

mv tree "$release"
tar --owner=0 --group=0 --numeric-owner --sort=name -cf - "$release" | gzip -6 >"$out/$release.tar.gz" || exit 1
sum="$(sha256sum "$out/$release.tar.gz" | cut -d' ' -f1)"
size="$(stat -c %s "$out/$release.tar.gz")"

echo "release: $release"
echo "commit:  $head"
echo "file:    $out/$release.tar.gz ($size bytes)"
echo "sha256:  $sum"
echo
echo "build line:  fetch-source $release $sum <directory>"

if [ "$upload" -eq 1 ]; then
    notes="$work/notes.md"
    {
        printf 'Commit: `%s`\n\n' "$head"
        printf 'SHA-256: `%s`\n\n' "$sum"
        printf 'The directory these commands of the NoMercy FFmpeg build give, `.git` included, '
        printf 'made on %s with %s and packed with `%s/` on top:\n\n' "$(date -u +%Y-%m-%d)" "$(git --version)" "$release"
        printf '```\n%s\n```\n' "$commands"
    } >"$notes"
    gh release create "$release" "$out/$release.tar.gz" -R "$mirror" --target main \
        --title "$release" --notes-file "$notes" || exit 1
    got="$(gh api "repos/$mirror/releases/tags/$release" --jq '.assets[0].digest')"
    if [ "$got" != "sha256:$sum" ]; then
        echo "mirror-git-source: GitHub reports $got for the uploaded file, expected sha256:$sum" >&2
        exit 1
    fi
    echo "uploaded and verified: https://github.com/$mirror/releases/tag/$release"
    echo "Add the row for it to the README of $mirror."
fi
