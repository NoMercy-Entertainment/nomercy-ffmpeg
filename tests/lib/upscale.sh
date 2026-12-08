#!/bin/bash
# The upscale video filter (#107): the filter's own tests, run against the
# binary under test.
#
# One function, following run_custom_test's exit-code protocol in tests.sh:
# 0 pass, 2 skip (reason on a "SKIP: " line), anything else fail.
#
#   test_upscale_suite   tests/filter.test.sh of the released ffmpeg-upscale
#                        tag: every model the filter knows against PyTorch's
#                        pictures of the same frames, tiles, the video model
#                        and its cuts, and what the filter has to refuse. It
#                        computes on the CPU (use_gpu=0), so the result does
#                        not depend on the runner's GPU. Its tests of losing
#                        a GPU need the filter repository's own dev build and
#                        are left out here, by the suite itself and by name.
#
# It needs the assets tests/lib/upscale-assets.sh fetches, in its layout,
# named by one variable (one run at a time per directory: the suite writes
# its work files into it):
#
#   UPSCALE_ASSETS_DIR   the directory given to upscale-assets.sh. Unset, an
#                        upscale-assets/ directory next to the binary under
#                        test is used if present. Without one the check SKIPs
#                        with a reason.
#
# The suite runs its ffmpeg with bare file names from its own work directory:
# on Windows a path has a colon, and a colon ends an option in a filtergraph.
# It is bash with a Python checker (python3 or python, with numpy).
#
# FFMPEG (set by tests.sh) is the binary under test.

# Resolve the assets into UP_ASSETS (an absolute path), or print a SKIP line
# and fail.
_upscale_inputs() {
	local bindir f
	bindir="$(cd "$(dirname "${FFMPEG}")" && pwd)"
	UP_ASSETS="${UPSCALE_ASSETS_DIR:-}"
	[[ -z "${UP_ASSETS}" && -d "${bindir}/upscale-assets" ]] && UP_ASSETS="${bindir}/upscale-assets"
	if [[ -z "${UP_ASSETS}" || ! -d "${UP_ASSETS}" ]]; then
		echo "SKIP: no upscale assets in this environment (run tests/lib/upscale-assets.sh <dir> and set UPSCALE_ASSETS_DIR=<dir>; an upscale-assets directory next to the binary is found without it)"
		return 1
	fi
	UP_ASSETS="$(cd "${UP_ASSETS}" && pwd)"
	UP_SUITE="${UP_ASSETS}/ffmpeg-upscale/tests/filter.test.sh"
	UP_FIXTURES="${UP_ASSETS}/upscale-test-fixtures"
	# The tag whose suite and filter the assets hold (tests/lib/upscale-assets.sh).
	UPSCALE_SUITE_TAG="$(cat "${UP_ASSETS}/ffmpeg-upscale/.nm-suite-tag" 2>/dev/null || echo unknown)"
	for f in "${UP_SUITE}" "${UP_ASSETS}/ffmpeg-upscale/tests/check.py" "${UP_ASSETS}/ffmpeg-upscale/src/vf_upscale.c" \
		"${UP_FIXTURES}/SHA256SUMS" "${UP_FIXTURES}/realesr-animevideov3.gguf" "${UP_FIXTURES}/AnimeSR_v2.gguf"; do
		if [[ ! -f "${f}" ]]; then
			echo "SKIP: ${f} is missing (re-run tests/lib/upscale-assets.sh)"
			return 1
		fi
	done
	UP_FFMPEG="$(cd "$(dirname "${FFMPEG}")" && pwd)/$(basename "${FFMPEG}")"
	return 0
}

# A python with numpy, or a SKIP line. The suite looks for python3 and then
# python by itself; this only says why when there is neither.
_upscale_python() {
	local p
	for p in python3 python; do
		"${p}" -c 'import numpy' >/dev/null 2>&1 && return 0
	done
	echo "SKIP: python with numpy is needed for the upscale suite's checker and is not installed (pip install numpy)"
	return 1
}

test_upscale_suite() {
	local ffmpeg="${FFMPEG:?FFMPEG must point at the binary under test}"
	local rc passed failed work log

	_upscale_inputs || return 2
	_upscale_python || return 2

	# A fresh work directory under the assets. The old one is removed as far
	# as the OS allows: on Windows a file a crashed run still holds open
	# cannot be deleted, and that must not stop the next run.
	work="${UP_ASSETS}/work"
	rm -rf "${work}" 2>/dev/null || true
	mkdir -p "${work}"
	log="${UP_ASSETS}/suite.log"

	echo "assets: ${UP_ASSETS}"
	echo "suite:  ${UP_SUITE} (ffmpeg-upscale ${UPSCALE_SUITE_TAG})"
	bash "${UP_SUITE}" "${UP_FFMPEG}" "${UP_FIXTURES}" "${work}" >"${log}" 2>&1
	rc=$?

	passed="$(grep -c '^ok ' "${log}")"
	failed="$(grep -c '^FAIL ' "${log}")"
	echo "suite: passed ${passed}, failed ${failed} (exit ${rc})"
	# Which build and which backend the suite saw, and what it left out, by
	# name, so a run that proved less than it looks cannot be mistaken for a
	# full one.
	grep -E "^ +cpu variant '" "${log}" | sed 's/^ */   /'
	grep -E '^skip ' "${log}" | sed 's/^/   /'

	if ! grep -qxF 'the filter: all passed' "${log}" || [[ "${rc}" != "0" || "${failed}" != "0" ]]; then
		echo "--- failures ---"
		grep -A1 -E '^FAIL ' "${log}" | sed 's/^/   /'
		echo "--- last lines ---"
		tail -20 "${log}"
		echo "FAIL: the upscale ${UPSCALE_SUITE_TAG} suite did not pass (full log: ${log}; every ffmpeg run keeps its own log in ${work})"
		return 1
	fi
	# The two RRDBNet models are 67 MB each and not in the tests' package;
	# upscale-assets.sh puts them beside it. Without them the suite leaves
	# their group out and still says "all passed", which here is not enough.
	if grep -q '^skip  the tests of the RRDBNet models' "${log}"; then
		echo "FAIL: the suite left the RRDBNet tests out: the two models are not in ${UP_FIXTURES} (re-run tests/lib/upscale-assets.sh)"
		return 1
	fi
	[[ "${passed}" -gt 0 ]] || { echo "FAIL: the suite passed nothing"; return 1; }
	return 0
}
