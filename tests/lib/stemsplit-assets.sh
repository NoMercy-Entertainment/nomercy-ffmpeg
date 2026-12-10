#!/usr/bin/env bash
# Fetch everything the stemsplit release gates need, pinned by SHA-256, and
# print the environment they read. Used by CI's smoke job and by anyone running
# the manual suite by hand:
#
#     tests/lib/stemsplit-assets.sh <platform> <dir>
#     eval "$(tests/lib/stemsplit-assets.sh linux-x86_64 ~/nm-assets)"
#
# What it fetches, and why each one is pinned:
#
#   * the ffmpeg-stemsplit v2.0.2 source archive -- its tests/ directory is the
#     suite the gates run (design D1). The archive is the tag's, so the checks
#     are the ones the filter was released with, not whatever the default
#     branch holds this afternoon.
#   * the tiny RoFormer models of that tag (design D2), a release asset.
#   * the Spleeter model, from the org's public models release, the same file
#     metal-gates fetches.
#   * the previous nomercy-ffmpeg release's binary for <platform>, the A/B
#     gate's reference: Spleeter stems must be byte-identical with it.
#
# Downloading a model and not checking what came back is how a green run ends
# up measuring something else, so a digest mismatch fails here, loudly. A file
# already in <dir> with the right digest is kept, so a persistent runner or a
# contributor's machine fetches each asset once.
#
# Everything lands under <dir>, in a fixed layout the checks rely on:
#
#     <dir>/ffmpeg-stemsplit/      the tag's whole tree (tests/ reads ../docs,
#                                  ../src and ../test.flac, so tests/ alone is
#                                  not enough)
#     <dir>/tiny/                  the tiny models
#     <dir>/spleeter-2stems-f16.gguf
#     <dir>/ref/<platform>/ffmpeg[.exe]
#                                  the previous release's binary; one
#                                  directory per platform, so a machine that
#                                  tests several platforms keeps them apart
#
# One run at a time per <dir>: the checks write their corpus and work files
# into it. Two platforms checked at once need two directories.
#
# The checks run with <dir> as the working directory and name every file by a
# relative path. That is not a style choice: on Windows, Git Bash turns an
# absolute path into C:/..., and the colon breaks avfilter's option parser the
# moment such a path lands in model=. Relative paths have no colon anywhere.
#
# Output: one STEMSPLIT_ASSETS_DIR=<dir> line on stdout (everything else goes to
# stderr), suitable for `>> "$GITHUB_ENV"` and for `eval`. Under MSYS the path
# is printed in the mixed C:/... form, which PowerShell, Git Bash and a native
# Python can all open.
set -euo pipefail

PLATFORM="${1:?usage: stemsplit-assets.sh <platform> <dir>}"
DIR="${2:?usage: stemsplit-assets.sh <platform> <dir>}"
REF_PLATFORM="${PLATFORM}"

STEMSPLIT_TAG=v2.0.2
# Every file below has two places to come from, tried in this order: the
# organisation's sources mirror on GitHub, then its origin. Forgejo's web
# routes (/FiLL/<repo>/archive/..., /releases/download/...) answered every
# client with a "Making sure you're not a bot!" page from 2026-12-05 on, so
# the origin of the archive is Forgejo's API, which serves the same bytes
# (checked on the v2.0.1 archive: the digest pinned here before).
MIRROR=https://github.com/NoMercy-CI-Mirrors/sources/releases/download
FORGEJO=https://forgejo.phillippepelzer.me/FiLL/ffmpeg-stemsplit
FORGEJO_API=https://forgejo.phillippepelzer.me/api/v1/repos/FiLL/ffmpeg-stemsplit
# The suite comes from the commit the tag points at (71f9dbb is v2.0.2). 2.0.2
# is 2.0.1 with one rule added, for Macs: Spleeter does not open a Metal
# device under use_gpu=1, says so and runs on the CPU, and the suite checks on
# a Mac that such a run does not report 'mtl'. (2.0.1 was 2.0.0 with two suite
# checks fixed that failed on a machine with a usable GPU.)
# Its devices block probes for lavapipe first and skips itself loudly where
# there is none (a runner without a Vulkan loader, or a machine with a real
# card); its cpu_fallback block runs in every build and expects the refusal on
# a machine without a hardware GPU. FILTER_SHA is the digest the stemsplit
# hand-over names for src/af_stemsplit.c at the release commit
# (docs/handover-2.0.0.md, which covers 2.0.2); it is asserted below, so "the
# filter in the archive is the tag's file" stays provable even if SUITE_REF
# ever moves off the tag, and it is the digest the build log of every platform
# must show.
SUITE_REF=71f9dbb
ARCHIVE_SHA=d5625c3ee9e5ee711e719d6078a06d1cbf8f8e337453652e2f725cd2d0e764db
FILTER_SHA=3b16213becfdd3a37ba3175bdba71567f5bf4406e682eee079920ff58fd570d7
# The tiny RoFormer models are the v1.1.0 release asset still: no model file
# and nothing in tests/make_tiny_models.sh or the converter changed between
# v1.1.0 and v2.0.2 (git diff --stat v1.1.0..v2.0.2 on those paths is empty),
# so the 2.0.2 suite's tiny tier runs on the same bytes 1.1.0's did.
TINY_TAG=v1.1.0
TINY_SHA=7b04652c855296e7d428ad5a130cf842e4da90eb16d2246fc7393284c42ea235
SPLEETER_URL=https://github.com/NoMercy-Entertainment/nomercy-stemsplit-models/releases/download/v2026.09.09/spleeter-2stems-f16.gguf
SPLEETER_SHA=155dc9d2e2eef70ad633af98134df29a5273defaeb98ef013d46251faa69d0ad

# The previous release: the one the A/B gate compares against. Bump all eight
# lines together when a release ships; the digests are the ones GitHub reports
# for the assets (gh release view --json assets).
REF_VERSION=v1.0.46
REF_BASE=https://github.com/NoMercy-Entertainment/nomercy-ffmpeg/releases/download/${REF_VERSION}
ref_digest() {
	case "$1" in
	linux-x86_64)    echo 5ca071485debe39af0e2ce13c50579f2d49c7a1eba775942dd8b23e0ea07756f ;;
	linux-aarch64)   echo 54179aa8b2f5e80955ed413f19f4ab58b275417f6ec73c2f0100a3cb8dd97071 ;;
	windows-x86_64)  echo 221c5562864e61354f1bab2c7fb5df13848d26e4041660899295561f7a8ce73c ;;
	windows-aarch64) echo b90c873de3fffe9a1576e65f6fe55afa3b12b07f00ec89be9c9a1caa220dad87 ;;
	darwin-x86_64)   echo b92e9e4db40cb9ee00288f29502f192a04a573337d7a3c7ab8baf9fd900ea660 ;;
	darwin-arm64)    echo 679833a7f47c5d15f5dd20adfa5fec2596f3505cdc1efec807345787d6c1dad3 ;;
	freebsd-x86_64)  echo 62e1f4c0c224e4fc988454b84450b94f8008a735b20bc1c765b0b27bb544dd83 ;;
	*) return 1 ;;
	esac
}

say() { echo "$*" >&2; }
die() { say "stemsplit-assets: $*"; exit 1; }

sha256_of() {
	if command -v sha256sum >/dev/null 2>&1; then sha256sum "$1" | cut -d' ' -f1
	else shasum -a 256 "$1" | cut -d' ' -f1; fi
}

# fetch <file> <sha256> <url>...: keep a file whose digest matches, refetch one
# whose digest does not. The URLs are tried in order; one that cannot be
# fetched or serves other bytes is named and the next is tried, and the run
# stops when none served the pinned file.
fetch() {
	local out="$1" want="$2" got url
	shift 2
	if [[ -f "${out}" ]]; then
		got="$(sha256_of "${out}")"
		if [[ "${got}" == "${want}" ]]; then say "cached:  $(basename "${out}")"; return 0; fi
		say "cached $(basename "${out}") has digest ${got}, expected ${want}: refetching"
	fi
	for url in "$@"; do
		rm -f "${out}.part"
		if ! curl -fsSL --retry 3 -o "${out}.part" "${url}"; then
			say "not served: ${url}"
			continue
		fi
		got="$(sha256_of "${out}.part")"
		if [[ "${got}" == "${want}" ]]; then
			mv "${out}.part" "${out}"
			say "fetched: $(basename "${out}") from ${url}"
			return 0
		fi
		say "other bytes: ${url} gave ${got} ($(wc -c <"${out}.part" | tr -d ' ') bytes), expected ${want}"
	done
	rm -f "${out}.part"
	die "$(basename "${out}"): no source served the file with digest ${want}"
}

# A path the platform's own tools can open. Git Bash would hand C:/... to a
# native program anyway, but a Python started from here cannot open /d/a/...,
# and PowerShell cannot open either.
native() {
	if command -v cygpath >/dev/null 2>&1; then cygpath -m "$1"; else echo "$1"; fi
}

ref_sha="$(ref_digest "${REF_PLATFORM}")" || die "no reference digest for platform '${REF_PLATFORM}'"
case "${PLATFORM}" in
windows-*) ref_ext=zip; ref_bin=ffmpeg.exe ;;
*)         ref_ext=tar.gz; ref_bin=ffmpeg ;;
esac

mkdir -p "${DIR}"
DIR="$(cd "${DIR}" && pwd)"

# 1. The source tree with the suite. Forgejo's archive unpacks as
#    ffmpeg-stemsplit/. A tree from an older run is replaced when its
#    marker names another ref.
fetch "${DIR}/ffmpeg-stemsplit-${SUITE_REF}.tar.gz" "${ARCHIVE_SHA}" \
	"${MIRROR}/ffmpeg-stemsplit-${STEMSPLIT_TAG#v}/ffmpeg-stemsplit-${SUITE_REF}.tar.gz" \
	"${FORGEJO_API}/archive/${SUITE_REF}.tar.gz"
if [[ ! -f "${DIR}/ffmpeg-stemsplit/tests/run_tests.sh" || "$(cat "${DIR}/ffmpeg-stemsplit/.nm-suite-ref" 2>/dev/null)" != "${SUITE_REF}" ]]; then
	rm -rf "${DIR}/ffmpeg-stemsplit"
	tar -xzf "${DIR}/ffmpeg-stemsplit-${SUITE_REF}.tar.gz" -C "${DIR}"
	echo "${SUITE_REF}" >"${DIR}/ffmpeg-stemsplit/.nm-suite-ref"
	echo "${STEMSPLIT_TAG}" >"${DIR}/ffmpeg-stemsplit/.nm-suite-tag"
	say "unpacked: ffmpeg-stemsplit/ at ${SUITE_REF} (suite for ${STEMSPLIT_TAG})"
fi
for f in tests/run_tests.sh tests/gen_audio.py docs/integration.md src/af_stemsplit.c; do
	[[ -f "${DIR}/ffmpeg-stemsplit/${f}" ]] || die "the archive did not yield ffmpeg-stemsplit/${f}"
done
# The filter under test must be the released one: the file in this tree must
# be the tag's, byte for byte, or the suite would be checking a later filter.
got="$(sha256_of "${DIR}/ffmpeg-stemsplit/src/af_stemsplit.c")"
[[ "${got}" == "${FILTER_SHA}" ]] || die "src/af_stemsplit.c at ${SUITE_REF} is ${got}, not the ${STEMSPLIT_TAG} file (${FILTER_SHA})"
say "verified: src/af_stemsplit.c is the ${STEMSPLIT_TAG} file"

# 2. The tiny RoFormer models.
fetch "${DIR}/stemsplit-tiny-models-${TINY_TAG}.tar.xz" "${TINY_SHA}" \
	"${MIRROR}/stemsplit-tiny-models-${TINY_TAG#v}/stemsplit-tiny-models-${TINY_TAG}.tar.xz" \
	"${FORGEJO}/releases/download/${TINY_TAG}/stemsplit-tiny-models-${TINY_TAG}.tar.xz"
if [[ ! -f "${DIR}/tiny/tiny-mel-v1.gguf" ]]; then
	rm -rf "${DIR}/tiny"
	tar -xJf "${DIR}/stemsplit-tiny-models-${TINY_TAG}.tar.xz" -C "${DIR}"
	say "unpacked: tiny/ ($(ls "${DIR}/tiny" | wc -l | tr -d ' ') entries)"
fi
[[ -f "${DIR}/tiny/tiny-mel-v1.gguf" && -f "${DIR}/tiny/tiny-bs-v1.gguf" ]] || die "the tiny tarball did not yield tiny-mel-v1.gguf and tiny-bs-v1.gguf"

# 3. The Spleeter model.
fetch "${DIR}/spleeter-2stems-f16.gguf" "${SPLEETER_SHA}" "${SPLEETER_URL}"

# 4. The previous release's binary for this platform.
ref_archive="${DIR}/ffmpeg-${REF_PLATFORM}-${REF_VERSION}.${ref_ext}"
fetch "${ref_archive}" "${ref_sha}" "${REF_BASE}/ffmpeg-9.0-${REF_PLATFORM}-${REF_VERSION}.${ref_ext}"
ref_dir="${DIR}/ref/${REF_PLATFORM}"
if [[ ! -f "${ref_dir}/${ref_bin}" ]]; then
	rm -rf "${ref_dir}"
	mkdir -p "${ref_dir}"
	case "${ref_ext}" in
	zip)
		# unzip is not on every Windows runner (GitHub's image of 2026-12-07
		# has none on the PATH); Windows' own tar.exe reads zip files too.
		if command -v unzip >/dev/null 2>&1; then
			(cd "${ref_dir}" && unzip -o -q "${ref_archive}" "${ref_bin}")
		elif [[ -x /c/Windows/System32/tar.exe ]]; then
			(cd "${ref_dir}" && /c/Windows/System32/tar.exe -xf "$(native "${ref_archive}")" "${ref_bin}")
		else
			die "neither unzip nor Windows' tar.exe is here to unpack ${ref_archive} with"
		fi ;;
	tar.gz) tar -xzf "${ref_archive}" -C "${ref_dir}" "./${ref_bin}" ;;
	esac
	chmod +x "${ref_dir}/${ref_bin}" 2>/dev/null || true
	say "unpacked: ref/${REF_PLATFORM}/${ref_bin} (${REF_VERSION})"
fi
[[ -f "${ref_dir}/${ref_bin}" ]] || die "the ${REF_VERSION} archive did not yield ${ref_bin}"

echo "STEMSPLIT_ASSETS_DIR=$(native "${DIR}")"
