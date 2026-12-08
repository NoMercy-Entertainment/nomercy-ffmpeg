#!/usr/bin/env bash
# Minimal CI smoke gate: assert the freshly-built binary runs, reports the
# expected version, and exits cleanly. This is NOT the full codec suite — that
# is tests/tests.sh, run manually on real hardware by a contributor.
#
# Usage: smoke.sh <workspace_dir> <expected_version> [platform]
#
# Cross-exec note: a platform built for a different CPU arch OR OS than its
# smoke-test runner cannot be executed there, and HOW execution fails is not
# predictable: a different-arch ELF (linux-aarch64 on x86_64) is rejected by
# the kernel with "Exec format error" (126), but a same-arch foreign-OS ELF
# (freebsd-x86_64 on Linux) LOADS fine and then segfaults (139) because the
# syscall ABI differs. So for known cross-exec platforms we never execute at
# all — we validate the ELF header (magic + machine + OSABI branding) instead,
# which also catches a mislabeled or truncated artifact. Native platforms are
# always executed, so a broken native binary can never slip through.
set -uo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=lib/cpu-variant.sh
source "${HERE}/lib/cpu-variant.sh"
# shellcheck source=lib/whisper.sh
source "${HERE}/lib/whisper.sh"
# shellcheck source=lib/stemsplit.sh
source "${HERE}/lib/stemsplit.sh"
# shellcheck source=lib/lyricsalign.sh
source "${HERE}/lib/lyricsalign.sh"
# shellcheck source=lib/upscale.sh
source "${HERE}/lib/upscale.sh"
# shellcheck source=lib/jpegxl.sh
source "${HERE}/lib/jpegxl.sh"
# shellcheck source=lib/alpha-codecs.sh
source "${HERE}/lib/alpha-codecs.sh"
# shellcheck source=lib/autodir.sh
source "${HERE}/lib/autodir.sh"
# shellcheck source=lib/rubberband.sh
source "${HERE}/lib/rubberband.sh"
# shellcheck source=lib/soxr.sh
source "${HERE}/lib/soxr.sh"

WORKSPACE="${1:?workspace dir required}"
EXPECTED_VERSION="${2:?expected version required}"
PLATFORM="${3:-}"
# No platform given: take this machine's. An empty platform is nobody's
# platform, and the checks below would treat it as one that carries the ggml
# cpu dispatcher, which fails on macOS.
if [[ -z "${PLATFORM}" ]]; then
  PLATFORM="$(host_platform_tag)" || PLATFORM=""
fi

fail() { echo "❌ $*" >&2; exit 1; }
note() { echo "ℹ️  $*"; }
ok()   { echo "✅ $*"; }

# ggml CPU variant dispatcher: two checks. Defined up here, before the
# cross-exec early-return below, because the first of them needs no
# execution at all and must run even for a binary this runner cannot execute
# — see the call sites for why.
#
# 1. The binary must actually carry the dispatcher. This is what makes the
#    check below able to fail at all: a binary that never reads
#    NOMERCY_GGML_CPU "starts cleanly" with it set to anything, trivially, so
#    a check built only on process exit codes can never distinguish a
#    dispatcher-enabled build from an old one that predates this feature --
#    it would always pass, manufacturing confidence rather than catching a
#    regression. cpu_variant_dispatcher_compiled_in greps the binary for the
#    literal env-var name instead (see its comment in lib/cpu-variant.sh for
#    why that's reliable even stripped, and the empirical before/after
#    counts). Skipped on darwin: it legitimately never contains that string.
#    It is a grep over the file, not an execution, so unlike the startup
#    check below it also runs for cross-exec platforms (linux-aarch64,
#    freebsd-x86_64) that this runner cannot execute at all — windows-aarch64
#    is the same story on the PowerShell side. Those are exactly the
#    platforms with the least evidence behind them otherwise (aarch64 in
#    particular has never actually been executed by any CI runner here), so
#    skipping this check there would leave them with zero automated
#    dispatcher coverage.
#
# 2. NOMERCY_GGML_CPU must never stop the binary from starting, unset, forced
#    to the platform baseline (old hardware keeps working), or forced to
#    garbage (a bad override can't brick a machine). Needs no model, so
#    unlike tests/tests.sh's fuller, model-gated check (run manually, on real
#    hardware, with a real model) this runs on every CI build that can
#    actually execute the binary.
assert_cpu_variant_dispatcher_present() {  # bin, platform
  local bin="$1" platform="$2"

  if cpu_variant_is_darwin "${platform}"; then
    note "$(basename "${bin}"): ${platform} carries no ggml cpu dispatcher (fixed instruction level); dispatcher-presence check skipped"
    return
  fi

  if cpu_variant_dispatcher_compiled_in "${bin}"; then
    ok "$(basename "${bin}"): carries the ggml cpu dispatcher (NOMERCY_GGML_CPU compiled in)"
  else
    fail "$(basename "${bin}"): does not carry the ggml cpu dispatcher (NOMERCY_GGML_CPU not found in the binary)"
  fi
}

assert_cpu_variant_startup() {  # bin, platform
  local bin="$1" platform="$2" baseline

  if cpu_variant_is_darwin "${platform}"; then
    note "$(basename "${bin}"): ${platform} carries no ggml cpu dispatcher (fixed instruction level); NOMERCY_GGML_CPU startup check skipped"
    return
  fi

  baseline="$(cpu_variant_baseline "${platform}")"
  local diag
  if diag="$(cpu_variant_startup_ok "${bin}" "${baseline}")"; then
    ok "$(basename "${bin}"): starts cleanly with NOMERCY_GGML_CPU unset, forced to baseline (${baseline}), and forced to a nonsense value"
  else
    echo "${diag}" >&2
    fail "$(basename "${bin}"): NOMERCY_GGML_CPU startup guarantee failed (baseline ${baseline})"
  fi
}

# Platforms whose binary is built for a different arch OR OS than its
# smoke-test runner and therefore cannot be executed there. Maps platform to
# the expected ELF e_machine (2 bytes LE at offset 18) and EI_OSABI (1 byte at
# offset 7, "any" to skip). Keep in sync with the build matrix if another
# cross-arch/cross-OS target is added.
cross_exec_spec() {
  case "$1" in
    linux-aarch64)   echo "b700:any" ;;  # EM_AARCH64; OSABI is SysV(00) or Linux(03)
    freebsd-x86_64)  echo "3e00:09"  ;;  # EM_X86_64;  ELFOSABI_FREEBSD
    *)               return 1 ;;
  esac
}

elf_bytes() {  # file, offset, length → lowercase hex string
  od -An -tx1 -j "$2" -N "$3" -- "$1" | tr -d ' \n'
}

assert_elf_header() {  # bin, machine_le_hex, osabi_hex|any
  local bin="$1" machine="$2" osabi="$3" got
  got="$(elf_bytes "${bin}" 0 4)"
  [[ "${got}" == "7f454c46" ]] || fail "$(basename "${bin}"): not an ELF file (magic=${got})"
  got="$(elf_bytes "${bin}" 18 2)"
  [[ "${got}" == "${machine}" ]] || fail "$(basename "${bin}"): ELF machine=${got}, expected ${machine}"
  if [[ "${osabi}" != "any" ]]; then
    got="$(elf_bytes "${bin}" 7 1)"
    [[ "${got}" == "${osabi}" ]] || fail "$(basename "${bin}"): ELF OSABI=${got}, expected ${osabi}"
  fi
}

# ggml Vulkan GPU backend: the same two-part shape as the CPU dispatcher
# above, and for the same reason. The presence checks are greps, so they run
# for the cross-exec platforms this runner cannot execute — linux-aarch64 and
# freebsd-x86_64 here, windows-aarch64 on the PowerShell side — and those are
# precisely the platforms with the least other evidence behind them. The
# startup check needs execution, so it runs past the early return.
assert_vulkan_backend_present() {  # bin, platform
  local bin="$1" platform="$2" diag

  if ! vulkan_platform_has_backend "${platform}"; then
    note "vulkan: skipped on ${platform} — it carries no Vulkan by design (the Mac builds get Metal instead, asserted separately below)"
    return 0
  fi

  if vulkan_backend_compiled_in "${bin}"; then
    ok "vulkan: ggml Vulkan backend and loader shim are both linked in"
  else
    fail "vulkan: ${bin} does not carry the ggml Vulkan backend (or the loader shim it needs)"
  fi

  # The guard is a separate question from the backend, with the OPPOSITE
  # expectation on Windows, so it is asserted in both directions rather than
  # only where it should be present. A guard appearing in a Windows build
  # would be as much of a regression as one vanishing from Linux, and only an
  # assertion that can fail both ways catches both.
  if vulkan_platform_has_guard "${platform}"; then
    vulkan_guard_compiled_in "${bin}" \
      || fail "vulkan: the ICD guard is missing from ${platform}, which needs it"
    if ! diag="$(vulkan_guard_vocabulary_intact "${bin}")"; then
      echo "${diag}"
      fail "vulkan: the ICD guard's verdict vocabulary has been lost on ${platform}"
    fi
    ok "vulkan: ICD guard present, and all four verdict messages plus both escape hatches survive in the binary (that the arms still USE them is asserted in the Mesa block of build-linux-x86_64.sh, which needs a machine with drivers)"
  else
    vulkan_guard_compiled_in "${bin}" \
      && fail "vulkan: the ICD guard is compiled into ${platform}, which must not have it"
    ok "vulkan: ICD guard correctly absent on ${platform}"
  fi
}

# stemsplit's support statement must name the backends use_gpu=auto may take
# on THIS build: "vulkan." where ggml-vulkan is linked in, "none." elsewhere.
# The list is baked in at compile time from GGML_USE_VULKAN in whisper.pc's
# Cflags (scripts/48-whisper.sh), and the filter trusts it: a Vulkan build
# that says "none." never takes a GPU under auto, silently and forever. A grep
# over the file, so it runs for the cross-exec platforms too.
assert_stemsplit_auto_backends() {  # bin, platform
  local bin="$1" platform="$2" expected
  expected="$(stemsplit_auto_backends_expected "${platform}")"
  if stemsplit_auto_backends_announced "${bin}" "${expected}"; then
    ok "stemsplit: the support statement enables '${expected}' for use_gpu=auto on ${platform}"
  else
    echo "   found: $(grep -ao 'Backends enabled for use_gpu=auto: [a-z, ]*\.' "${bin}" | sort -u | tr '\n' ' ')"
    fail "stemsplit: the support statement must end 'Backends enabled for use_gpu=auto: ${expected}.' on ${platform} (GGML_USE_VULKAN in whisper.pc's Cflags decides it)"
  fi
}

# Nothing may regress for a user without a GPU — the constraint that outranks
# every performance goal on this branch. A CI runner has no GPU, which makes it
# the most representative machine available for the case that produced every
# crash found here so far.
#
# This instantiates a real ggml filter rather than running `ffmpeg -version`.
# -version never builds a filtergraph and so never reaches the backend
# registry that actually crashes: it exits 0 even in configurations measured
# to segfault a real filter on the same machine. See vulkan_startup_ok.
#
# Three outcomes, not two. "Could not instantiate the filter here" is reported
# as exactly that and never as a pass — the whole reason this check was
# rewritten is that it used to claim coverage it did not have.
assert_vulkan_startup() {  # bin, platform
  local bin="$1" platform="$2" diag rc

  if ! vulkan_platform_has_backend "${platform}"; then
    note "vulkan: startup check skipped on ${platform} (no Vulkan linked)"
    return 0
  fi
  diag="$(vulkan_startup_ok "${bin}")"; rc=$?
  case ${rc} in
  0) if [[ -n "${WHISPER_TEST_MODEL:-}" && -f "${WHISPER_TEST_MODEL}" ]]; then
       ok "vulkan: a ggml filter runs a whisper model to completion as the runner is, with no driver findable, with the loader pointed at nothing, and with either escape hatch set"
     else
       ok "vulkan: a ggml filter initialises and returns with no driver, with the loader pointed at nothing, and with either escape hatch set (no whisper model here, so a full run is not asserted)"
     fi ;;
  1) echo "${diag}"
     fail "vulkan: the binary crashes or times out initialising a ggml filter on a machine with no usable GPU driver" ;;
  *) echo "${diag}"
     note "vulkan: could not instantiate a ggml filter on this build — the no-GPU guarantee is NOT asserted here" ;;
  esac
}

# ggml Metal GPU backend (2026-09-27-metal-backend plan, Task 3): both Mac
# builds, and unlike Vulkan there is no startup check to add here. Global
# Constraint of that plan is that nothing in this repo's own CI proves Metal
# actually runs -- only the owner's Apple Silicon Mac can, via
# tools/metal/verify-on-mac.sh -- so both checks below are pure greps over the
# artifact, same reasoning as the Vulkan presence check above: it needs no
# execution, so it runs for every platform this runner cannot execute at
# all, which today is every platform metal_platform_has_backend does not
# already exclude.
assert_metal_backend_present() {  # bin, platform
  local bin="$1" platform="$2"

  if ! metal_platform_has_backend "${platform}"; then
    note "metal: skipped on ${platform} — Metal is in the two Mac builds only"
    return 0
  fi

  if metal_backend_compiled_in "${bin}"; then
    ok "metal: ggml Metal backend is linked in (embedded shader library present)"
  else
    fail "metal: ${bin} does not carry the ggml Metal backend (or its embedded shader library)"
  fi

  # There is deliberately no static assertion on the `MTL` metadata name here.
  #
  # There was one, and it went wrong twice. First as a substring search, which
  # PASSED on v1.0.42 — a build with no Metal at all — because that binary
  # carries an unrelated "UHD_MTL". Then as an exact NUL-delimited match, which
  # FAILED on the Apple Silicon runner against a build that does carry Metal
  # and had reported lavfi.whisper.backend=mtl seconds earlier in the same job.
  #
  # That second failure was not what it looked like. It was not macOS, not
  # `tr`, not the locale: measured on the runner itself, `LC_ALL=C tr` passed
  # all 122,674,224 bytes through and found the match. It was `grep -q` under
  # the `set -uo pipefail` at the top of this file — grep exits on first match,
  # `tr` dies of SIGPIPE with ~120 MB still to write, and pipefail reports the
  # pipeline as failed. A match was returned as "not found". See the long note
  # in lib/cpu-variant.sh where that function used to live.
  #
  # It stays removed, but because execution proves it better, not because it
  # could not be written: the Metal gates run the binary and require the filter
  # itself to report `mtl` (.github/workflows/mac-runner-check.yml, and
  # tools/metal/verify-on-mac.sh gate 1), and darwin-arm64 is executed by a
  # real runner on every CI run. A filter saying what it actually ran on beats
  # a string search for what it might have been compiled with.
}

ffmpeg_bin="${WORKSPACE}/ffmpeg"
ffprobe_bin="${WORKSPACE}/ffprobe"

[[ -f "${ffmpeg_bin}"  ]] || fail "ffmpeg binary not found at ${ffmpeg_bin}"
[[ -f "${ffprobe_bin}" ]] || fail "ffprobe binary not found at ${ffprobe_bin}"
[[ -s "${ffmpeg_bin}"  ]] || fail "ffmpeg binary is empty"
[[ -s "${ffprobe_bin}" ]] || fail "ffprobe binary is empty"
chmod +x "${ffmpeg_bin}" "${ffprobe_bin}" 2>/dev/null || true

# espeak-ng's data (#126) ships next to the binary in every platform archive;
# the lyricsalign filter reads it from there by default. A file check, so it
# runs for the cross-exec platforms too: a tarball that lost the directory
# would make the filter fail on every machine it reaches.
for f in phontab phonindex phondata intonations en_dict nl_dict lang/gmw/en-US; do
  [[ -e "${WORKSPACE}/espeak-ng-data/${f}" ]] || fail "espeak-ng-data/${f} is missing from the archive (lyricsalign needs it)"
done
ok "espeak-ng-data is in the archive ($(ls "${WORKSPACE}/espeak-ng-data" | grep -c '_dict$') dictionaries)"

# Runs regardless of whether this runner can execute the binary at all — see
# the comment on assert_cpu_variant_dispatcher_present above for why it has
# to come before the cross-exec early-return, not after it.
assert_cpu_variant_dispatcher_present "${ffmpeg_bin}" "${PLATFORM}"
assert_vulkan_backend_present "${ffmpeg_bin}" "${PLATFORM}"
assert_stemsplit_auto_backends "${ffmpeg_bin}" "${PLATFORM}"
assert_metal_backend_present "${ffmpeg_bin}" "${PLATFORM}"

# Cross-exec platforms: never execute — validate ELF headers and stop here.
if spec="$(cross_exec_spec "${PLATFORM}")"; then
  machine="${spec%%:*}"; osabi="${spec##*:}"
  assert_elf_header "${ffmpeg_bin}"  "${machine}" "${osabi}"
  assert_elf_header "${ffprobe_bin}" "${machine}" "${osabi}"
  note "Cross-exec (${PLATFORM}): binaries cannot run on this runner — validated ELF headers instead (machine=${machine}, osabi=${osabi})."
  ok "Smoke (presence + ELF header) passed for cross-exec binaries."
  exit 0
fi

assert_version() {  # bin, banner
  local bin="$1" banner="$2" out code
  out="$("${bin}" -version 2>&1)"; code=$?
  if [[ ${code} -ne 0 ]]; then
    echo "${out}"; fail "$(basename "${bin}") -version exited ${code}"
  fi
  echo "${out}" | grep -q "${banner}" || { echo "${out}"; fail "missing '${banner}' banner"; }
  echo "${out}" | grep -q "${EXPECTED_VERSION}" || { echo "${out}"; fail "expected version ${EXPECTED_VERSION} not found"; }
  ok "$(basename "${bin}") reports version ${EXPECTED_VERSION} and exits 0"
}

assert_version "${ffmpeg_bin}" "ffmpeg version"
assert_version "${ffprobe_bin}" "ffprobe version"

# Exercise both wrappers, not just their presence in the codec list. Missing
# JPEG XL support must fail the release gate on every executable platform.
for check in test_jpegxl_still test_jpegxl_animation test_jpegxl_defaults; do
  FFMPEG="${ffmpeg_bin}" "${check}" || fail "JPEG XL round-trip: ${check}"
done
ok "JPEG XL lossless RGBA round-trips and default encoder settings"

for check in test_hap_alpha test_apv_alpha; do
  FFMPEG="${ffmpeg_bin}" "${check}" || fail "Alpha codec round-trip: ${check}"
done
ok "HAP and APV retain the alpha gradient in three frames"

# rubberband (both engines, exact length, no start delay) and libsoxr:
# measured, not only listed.
for check in test_rubberband_tempo test_rubberband_pitch test_rubberband_finer_tempo \
    test_rubberband_finer_pitch test_rubberband_engines_differ test_soxr; do
  FFMPEG="${ffmpeg_bin}" "${check}" || fail "${check}"
done
ok "rubberband changes tempo and pitch on both engines without delay; soxr resamples"

# Auto-created output folders (#134): mp4, mov, webm, mkv, audio, segment,
# tee, hls, image2, spritevtt, chapters_vtt and a file: output, each into its
# own missing folder, the files outside the file protocol (two-pass logs,
# -report, -vstats_file, filter stats files), plus pipe:1, a missing input and
# a missing filter file that must create none.
# Asserts the files, not the log. tests/lib/autodir.sh skips when an encoder
# or muxer is missing, but every release build carries libvpx, spritevtt and
# chapters_vtt, so here a skip is a failure (tests.sh keeps the skip).
for check in $(autodir_checks); do
  out="$(FFMPEG="${ffmpeg_bin}" "${check}" 2>&1)"; rc=$?
  case ${rc} in
  0) ok "Auto-created output folders: ${out##*$'\n'}" ;;
  2) echo "${out}"
     fail "Auto-created output folders: ${check}: skipped on a release build" ;;
  *) echo "${out}"
     fail "Auto-created output folders: ${check}" ;;
  esac
done

# Needs to actually execute the binary, so only reachable here, past the
# cross-exec early-return.
assert_cpu_variant_startup "${ffmpeg_bin}" "${PLATFORM}"
assert_vulkan_startup "${ffmpeg_bin}" "${PLATFORM}"

# trailingsilence: assert it reports a real value on a generated fixture, not
# just that the command exited 0. 6s of tone padded with 5s of silence,
# trimmed to 11s, must detect the tail at the filter's own default duration=2
# threshold. -nostats (not -v error): ametadata's mode=print writes at
# AV_LOG_INFO, which -v error would silence along with everything else.
ts_out=$("${ffmpeg_bin}" -hide_banner -nostats -f lavfi -i "sine=frequency=440:duration=6" \
    -af "apad=pad_dur=5,atrim=end=11,trailingsilence,ametadata=mode=print" -f null - 2>&1 \
  | sed -n 's/^.*lavfi\.trailingsilence\.detected=//p' | tail -1)
# Guard the extraction itself: an empty string must fail loudly here, not
# compare quietly false against "1" a few lines down.
[[ -n "${ts_out}" ]] || fail "trailingsilence: empty metadata extraction"
[[ "${ts_out}" == "1" ]] || fail "trailingsilence did not detect the tail (got '${ts_out}')"
ok "trailingsilence detected the padded tail (detected=${ts_out})"

# libvmaf with no model option must load its built-in default model
# (vmaf_v0.6.1) and print a score. The models are compiled in by meson only
# when xxd (or a stand-in) exists, and a build without them still has the
# filter: assert the score line, not the exit code. Every release build
# carries libvmaf, so a missing filter fails here too. INFO level because
# the score is logged at AV_LOG_INFO.
vmaf_out="$("${ffmpeg_bin}" -hide_banner -nostats -loglevel info \
    -f lavfi -i "testsrc=d=0.5:size=128x72:rate=10" \
    -lavfi "split[a][b];[a][b]libvmaf" -f null - 2>&1)" || true
if [[ ! "${vmaf_out}" =~ VMAF\ score:\ [0-9]+(\.[0-9]+)? ]]; then
  echo "${vmaf_out}"
  fail "libvmaf did not print a VMAF score with its built-in default model (vmaf_v0.6.1)"
fi
ok "libvmaf loads its built-in default model (vmaf_v0.6.1): ${BASH_REMATCH[0]}"

# whisper filter options (#112), with a real model. Only where the workflow
# fetched one (the linux-x86_64 job); everywhere else they skip with a note.
# That job also sets WHISPER_TEST_REQUIRED=1, which turns a skip into a
# failure: a fetch step that quietly stopped supplying the model must not
# leave these tests "passing" by never running.
run_whisper_check() {  # name, function
  local name="$1" func="$2" out rc
  out="$(FFMPEG="${ffmpeg_bin}" Platform="${PLATFORM}" "${func}" 2>&1)"; rc=$?
  case ${rc} in
  0) echo "${out}" | sed 's/^/   /'
     ok "${name}" ;;
  2) if [[ "${WHISPER_TEST_REQUIRED:-0}" == "1" ]]; then
       echo "${out}"
       fail "${name}: skipped, but WHISPER_TEST_REQUIRED=1"
     fi
     note "${name}: $(echo "${out}" | sed -n 's/^SKIP: //p' | head -1)" ;;
  *) echo "${out}"
     fail "${name} (exit ${rc})" ;;
  esac
}
run_whisper_check "whisper options (dtw, word_timestamps, prompt, beam search)" test_whisper_options
run_whisper_check "whisper default output unchanged from the reference build" test_whisper_defaults_unchanged
run_whisper_check "whisper language=eval and language=lock (FFmpeg 9.1)" test_whisper_language_modes
run_whisper_check "whisper dtw survives 0.12 s windows (#113)" test_whisper_dtw_short_window
run_whisper_check "whisper loads its model once per run (#114)" test_whisper_model_loaded_once
run_whisper_check "whisper default thread count is not slower than one thread (#115)" test_whisper_default_threads
run_whisper_check "whisper vad_model with the default thread count (#115)" test_whisper_vad_threads
run_whisper_check "whisper segments end inside the window that produced them (#119)" test_whisper_segment_ends

# stemsplit release gates, 1.1.0's three plus 1.2.0's use_gpu=auto runs in
# the clean-exit loop (contract §7 rule 7 and §8; the design is
# docs/superpowers/specs/2026-10-31-stemsplit-1.1.0-ci-gates-design.md). The
# same shape as the whisper checks: they need the assets
# tests/lib/stemsplit-assets.sh fetches, which the workflow provides on every
# platform whose binary this runner can execute, and STEMSPLIT_TEST_REQUIRED=1
# there turns a skip into a failure for the same reason as above.
run_stemsplit_check() {  # name, function
  local name="$1" func="$2" out rc
  out="$(FFMPEG="${ffmpeg_bin}" Platform="${PLATFORM}" "${func}" 2>&1)"; rc=$?
  case ${rc} in
  0) echo "${out}" | sed 's/^/   /'
     ok "${name}" ;;
  2) if [[ "${STEMSPLIT_TEST_REQUIRED:-0}" == "1" ]]; then
       echo "${out}"
       fail "${name}: skipped, but STEMSPLIT_TEST_REQUIRED=1"
     fi
     note "${name}: $(echo "${out}" | sed -n 's/^SKIP: //p' | head -1)" ;;
  *) echo "${out}"
     fail "${name} (exit ${rc})" ;;
  esac
}
# The tag whose suite the assets hold, written by tests/lib/stemsplit-assets.sh.
STEMSPLIT_SUITE_TAG="$(cat "${STEMSPLIT_ASSETS_DIR:-$(dirname "${ffmpeg_bin}")/stemsplit-assets}/ffmpeg-stemsplit/.nm-suite-tag" 2>/dev/null || echo "(pinned tag)")"
run_stemsplit_check "stemsplit ${STEMSPLIT_SUITE_TAG} suite with the tiny RoFormer models and Spleeter" test_stemsplit_suite
run_stemsplit_check "stemsplit 20/20 clean exits, Spleeter and RoFormer, and RoFormer under use_gpu=auto" test_stemsplit_clean_exit
run_stemsplit_check "stemsplit Spleeter stems byte-identical with the previous release" test_stemsplit_spleeter_ab

# lyricsalign (#126): the real-model checks of tests/lib/lyricsalign.sh, the
# same shape as the whisper checks. They need the assets
# tests/lib/lyricsalign-assets.sh fetches, which the workflow provides on the
# Linux x64 jobs, where LYRICSALIGN_TEST_REQUIRED=1 turns a skip into a
# failure for the same reason as above.
run_lyricsalign_check() {  # name, function
  local name="$1" func="$2" out rc
  out="$(FFMPEG="${ffmpeg_bin}" Platform="${PLATFORM}" "${func}" 2>&1)"; rc=$?
  case ${rc} in
  0) echo "${out}" | sed 's/^/   /'
     ok "${name}" ;;
  2) if [[ "${LYRICSALIGN_TEST_REQUIRED:-0}" == "1" && "${func}" != test_lyricsalign_gpu ]]; then
       echo "${out}"
       fail "${name}: skipped, but LYRICSALIGN_TEST_REQUIRED=1"
     fi
     note "${name}: $(echo "${out}" | sed -n 's/^SKIP: //p' | head -1)" ;;
  *) echo "${out}"
     fail "${name} (exit ${rc})" ;;
  esac
}
run_lyricsalign_check "lyricsalign JSON shape, one line per text line, ordered times" test_lyricsalign_shape
run_lyricsalign_check "lyricsalign JFK gate (c): every word within 40 ms of the prototype" test_lyricsalign_jfk_gate_c
run_lyricsalign_check "lyricsalign JFK gate (a): emissions within 0.05 nats of the prototype" test_lyricsalign_gate_a
run_lyricsalign_check "lyricsalign two runs are byte-identical" test_lyricsalign_deterministic
run_lyricsalign_check "lyricsalign init failures name their cause" test_lyricsalign_init_failures
run_lyricsalign_check "lyricsalign destination=- equals pipe:1; none logs" test_lyricsalign_destination_pipe
run_lyricsalign_check "lyricsalign an empty text line is an empty marker" test_lyricsalign_empty_line
run_lyricsalign_check "lyricsalign blend=0 writes every line" test_lyricsalign_blend_zero
run_lyricsalign_check "lyricsalign text longer than the audio is no_alignment, exit 0" test_lyricsalign_no_alignment
run_lyricsalign_check "lyricsalign BOM, CRLF and blank lines" test_lyricsalign_text_forms
run_lyricsalign_check "lyricsalign lines espeak cannot speak" test_lyricsalign_odd_lines
run_lyricsalign_check "lyricsalign backing shorter and longer than the vocals" test_lyricsalign_backing_lengths
run_lyricsalign_check "lyricsalign half a second of audio" test_lyricsalign_short_audio
run_lyricsalign_check "lyricsalign word labels per lyric token" test_lyricsalign_word_labels
run_lyricsalign_check "lyricsalign words keep their text when espeak joins two tokens (#131)" test_lyricsalign_joined_words
run_lyricsalign_check "lyricsalign soft_walkback and unheard_island: defaults, range, JFK unchanged (#130)" test_lyricsalign_onset_options
run_lyricsalign_check "lyricsalign long_walkback: default, range, a walk through a hum is cut (#141)" test_lyricsalign_long_walkback
run_lyricsalign_check "lyricsalign silence_floor: default, range, no phone in a silent gap, silent_frames (#142)" test_lyricsalign_silence_floor
run_lyricsalign_check "lyricsalign output closed early" test_lyricsalign_output_closed
run_lyricsalign_check "lyricsalign write error fails the run" test_lyricsalign_write_error
run_lyricsalign_check "lyricsalign non-ASCII paths" test_lyricsalign_unicode_paths
run_lyricsalign_check "lyricsalign output format unchanged" test_lyricsalign_output_format
run_lyricsalign_check "lyricsalign frame metadata" test_lyricsalign_metadata
run_lyricsalign_check "lyricsalign use_gpu=1 within 40 ms of the CPU (GPU runners)" test_lyricsalign_gpu

# upscale (#107): the released filter's own tests against this binary, on the
# CPU (tests/lib/upscale.sh). The same shape as the stemsplit checks: it needs
# the assets tests/lib/upscale-assets.sh fetches, which the workflow provides
# on every platform whose binary this runner can execute, and
# UPSCALE_TEST_REQUIRED=1 there turns a skip into a failure for the same
# reason.
upscale_name="upscale: the released filter's own tests, every model against PyTorch's pictures"
upscale_out="$(FFMPEG="${ffmpeg_bin}" Platform="${PLATFORM}" test_upscale_suite 2>&1)"; upscale_rc=$?
case ${upscale_rc} in
0) echo "${upscale_out}" | sed 's/^/   /'
   ok "${upscale_name}" ;;
2) if [[ "${UPSCALE_TEST_REQUIRED:-0}" == "1" ]]; then
     echo "${upscale_out}"
     fail "${upscale_name}: skipped, but UPSCALE_TEST_REQUIRED=1"
   fi
   note "${upscale_name}: $(echo "${upscale_out}" | sed -n 's/^SKIP: //p' | head -1)" ;;
*) echo "${upscale_out}"
   fail "${upscale_name} (exit ${upscale_rc})" ;;
esac

ok "Smoke test passed."
