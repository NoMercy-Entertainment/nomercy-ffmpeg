#!/usr/bin/env bash
# Fetch everything the upscale check needs, pinned by SHA-256, and print the
# environment it reads. Used by CI's smoke job and by anyone running the check
# by hand:
#
#     tests/lib/upscale-assets.sh <dir>
#     eval "$(tests/lib/upscale-assets.sh ~/nm-assets)"
#
# What it fetches, and why each one is pinned:
#
#   * the ffmpeg-upscale v0.1.1 source archive -- its tests/filter.test.sh is
#     the suite the check runs. The archive is the tag's, so the tests are the
#     ones the filter was released with.
#   * the package of that suite's files: models, frames and short videos, and
#     PyTorch's pictures of them. A pre-release of the models repository
#     (test-fixtures-<date>); some models in it are named like published ones
#     and are not them, which is why it is one package and never the latest
#     release.
#   * the two RRDBNet models, from the models release itself: 67 MB each, so
#     they are not in the package. The suite leaves their tests out without
#     them, and tests/lib/upscale.sh takes that for a failure.
#
# Downloading a model and not checking what came back is how a green run ends
# up measuring something else, so a digest mismatch fails here, loudly. A file
# already in <dir> with the right digest is kept, so a persistent runner or a
# contributor's machine fetches each asset once.
#
# Everything lands under <dir>, in a fixed layout the check relies on:
#
#     <dir>/ffmpeg-upscale/          the tag's whole tree (tests/ reads
#                                    ../src/vf_upscale.c for the version the
#                                    binary has to report)
#     <dir>/upscale-test-fixtures/   the package, unpacked, with the two
#                                    RRDBNet models put beside its files
#
# One run at a time per <dir>: the suite writes its work files into it.
#
# Output: one UPSCALE_ASSETS_DIR=<dir> line on stdout (everything else goes to
# stderr), suitable for `>> "$GITHUB_ENV"` and for `eval`. Under MSYS the path
# is printed in the mixed C:/... form, which PowerShell, Git Bash and a native
# Python can all open.
set -euo pipefail

DIR="${1:?usage: upscale-assets.sh <dir>}"

UPSCALE_TAG=v0.1.1
# Forgejo's API, not its web routes, for the reason tests/lib/stemsplit-assets.sh
# gives. No sources mirror for this filter (the owner's decision of
# 2026-12-08), so the archive has one place to come from.
FORGEJO_API=https://forgejo.phillippepelzer.me/api/v1/repos/FiLL/ffmpeg-upscale
# The suite comes from the commit the tag points at (6190403 is v0.1.1).
# FILTER_SHA is the digest of src/vf_upscale.c at that commit; it is asserted
# below, and it is the digest the build log of every platform must show
# (scripts/70-upscale.sh prints it).
SUITE_REF=6190403
ARCHIVE_SHA=43de6c345bb540b9079916b285c63e5ae88e807e67c17c32ce7e0ad93bbf089c
FILTER_SHA=8d2a118d5d1a351be53144b82e40137296cda01f9dc55296a07da43bbe7dcb1f
# The suite's files. Made at a531c6e of the filter's repository; nothing the
# package holds changed between that commit and v0.1.1 (the tests that were
# added need no new file).
MODELS=https://github.com/NoMercy-Entertainment/nomercy-upscale-models/releases/download
FIXTURES_TAG=test-fixtures-2026.12.08.2231
FIXTURES_SHA=4ba6efe793c1cc97d1879b1ac4f7b33ed213dfca040ddee3201c672fc4a3b739
# The two RRDBNet models of the models release. A model's digest does not
# change from release to release unless the model does.
MODELS_TAG=v2026.12.08.2231
X4PLUS_SHA=29adef275e014db8b7039028ad86a283bacab5f1f0de3b18282a4dff192b59de
X2PLUS_SHA=1b9f5b856ebe4382ea111a9cdc37267b6cbc328d0726606f2f55f1fd1c6a8d2b

say() { echo "$*" >&2; }
die() { say "upscale-assets: $*"; exit 1; }

sha256_of() {
	if command -v sha256sum >/dev/null 2>&1; then sha256sum "$1" | cut -d' ' -f1
	else shasum -a 256 "$1" | cut -d' ' -f1; fi
}

# fetch <file> <sha256> <url>: keep a file whose digest matches, refetch one
# whose digest does not, and stop when the URL does not serve the pinned file.
fetch() {
	local out="$1" want="$2" url="$3" got
	if [[ -f "${out}" ]]; then
		got="$(sha256_of "${out}")"
		if [[ "${got}" == "${want}" ]]; then say "cached:  $(basename "${out}")"; return 0; fi
		say "cached $(basename "${out}") has digest ${got}, expected ${want}: refetching"
	fi
	rm -f "${out}.part"
	curl -fsSL --retry 3 -o "${out}.part" "${url}" || die "$(basename "${out}"): ${url} could not be fetched"
	got="$(sha256_of "${out}.part")"
	if [[ "${got}" != "${want}" ]]; then
		say "other bytes: ${url} gave ${got} ($(wc -c <"${out}.part" | tr -d ' ') bytes), expected ${want}"
		rm -f "${out}.part"
		die "$(basename "${out}"): the source did not serve the file with digest ${want}"
	fi
	mv "${out}.part" "${out}"
	say "fetched: $(basename "${out}") from ${url}"
}

# A path the platform's own tools can open (see tests/lib/stemsplit-assets.sh).
native() {
	if command -v cygpath >/dev/null 2>&1; then cygpath -m "$1"; else echo "$1"; fi
}

mkdir -p "${DIR}"
DIR="$(cd "${DIR}" && pwd)"

# 1. The source tree with the suite. Forgejo's archive unpacks as
#    ffmpeg-upscale/. A tree from an older run is replaced when its marker
#    names another ref.
fetch "${DIR}/ffmpeg-upscale-${SUITE_REF}.tar.gz" "${ARCHIVE_SHA}" "${FORGEJO_API}/archive/${SUITE_REF}.tar.gz"
if [[ ! -f "${DIR}/ffmpeg-upscale/tests/filter.test.sh" || "$(cat "${DIR}/ffmpeg-upscale/.nm-suite-ref" 2>/dev/null)" != "${SUITE_REF}" ]]; then
	rm -rf "${DIR}/ffmpeg-upscale"
	tar -xzf "${DIR}/ffmpeg-upscale-${SUITE_REF}.tar.gz" -C "${DIR}"
	echo "${SUITE_REF}" >"${DIR}/ffmpeg-upscale/.nm-suite-ref"
	echo "${UPSCALE_TAG}" >"${DIR}/ffmpeg-upscale/.nm-suite-tag"
	say "unpacked: ffmpeg-upscale/ at ${SUITE_REF} (suite for ${UPSCALE_TAG})"
fi
for f in tests/filter.test.sh tests/check.py src/vf_upscale.c; do
	[[ -f "${DIR}/ffmpeg-upscale/${f}" ]] || die "the archive did not yield ffmpeg-upscale/${f}"
done
# The filter under test must be the released one: the file in this tree must
# be the tag's, byte for byte, or the suite would be checking another filter.
got="$(sha256_of "${DIR}/ffmpeg-upscale/src/vf_upscale.c")"
[[ "${got}" == "${FILTER_SHA}" ]] || die "src/vf_upscale.c at ${SUITE_REF} is ${got}, not the ${UPSCALE_TAG} file (${FILTER_SHA})"
say "verified: src/vf_upscale.c is the ${UPSCALE_TAG} file"

# 2. The suite's files. A folder from another package is replaced when its
#    marker names another tag.
fetch "${DIR}/${FIXTURES_TAG}.tar.gz" "${FIXTURES_SHA}" "${MODELS}/${FIXTURES_TAG}/upscale-test-fixtures.tar.gz"
if [[ ! -f "${DIR}/upscale-test-fixtures/SHA256SUMS" || "$(cat "${DIR}/upscale-test-fixtures/.nm-fixtures-tag" 2>/dev/null)" != "${FIXTURES_TAG}" ]]; then
	rm -rf "${DIR}/upscale-test-fixtures"
	tar -xzf "${DIR}/${FIXTURES_TAG}.tar.gz" -C "${DIR}"
	echo "${FIXTURES_TAG}" >"${DIR}/upscale-test-fixtures/.nm-fixtures-tag"
	say "unpacked: upscale-test-fixtures/ ($(ls "${DIR}/upscale-test-fixtures" | wc -l | tr -d ' ') entries, ${FIXTURES_TAG})"
fi
for f in SHA256SUMS realesr-animevideov3.gguf AnimeSR_v2.gguf f1.gbr ref-realesr-animevideov3.gbr v1.gbr ref-v1.gbr; do
	[[ -f "${DIR}/upscale-test-fixtures/${f}" ]] || die "the package did not yield upscale-test-fixtures/${f}"
done

# 3. The two RRDBNet models, beside the package's files, where the suite
#    looks for them.
fetch "${DIR}/upscale-test-fixtures/RealESRGAN_x4plus.gguf" "${X4PLUS_SHA}" "${MODELS}/${MODELS_TAG}/RealESRGAN_x4plus.gguf"
fetch "${DIR}/upscale-test-fixtures/RealESRGAN_x2plus.gguf" "${X2PLUS_SHA}" "${MODELS}/${MODELS_TAG}/RealESRGAN_x2plus.gguf"

echo "UPSCALE_ASSETS_DIR=$(native "${DIR}")"
