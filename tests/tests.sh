#!/bin/bash
# Full codec + hardware suite for a nomercy-ffmpeg build.
#
# Usage: tests.sh <workspace> [--platform <name>] [--json <report path>]
#
# Hardware-accelerated encoders are gated on the host actually having the
# hardware (see lib/capabilities.sh). A missing GPU is a skip with a recorded
# reason, never a failure — and never a silent pass either.

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=lib/capabilities.sh
source "${HERE}/lib/capabilities.sh"
# shellcheck source=lib/report.sh
source "${HERE}/lib/report.sh"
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

Workspace="$1"
shift 2>/dev/null || true

Platform=""
ReportPath=""
while [[ $# -gt 0 ]]; do
	case "$1" in
	--platform)
		Platform="$2"
		shift 2
		;;
	--json)
		ReportPath="$2"
		shift 2
		;;
	*)
		echo "Error: unknown argument '$1'." >&2
		exit 1
		;;
	esac
done

if [[ -z "$Workspace" ]]; then
	echo "Error: Workspace path is required." >&2
	exit 1
fi

if [[ -L "$Workspace" ]]; then
	echo "Error: Workspace path cannot be a symbolic link." >&2
	exit 1
fi

# Several checks change into a scratch directory before they run ffmpeg, so a
# relative workspace (./workspace) would stop resolving there.
if [[ -d "$Workspace" ]]; then
	Workspace="$(cd "$Workspace" && pwd)"
fi

if [[ -z "$Platform" ]]; then
	Platform="$(host_platform_tag)" || Platform="$(uname -s | tr '[:upper:]' '[:lower:]')-$(uname -m)"
fi
report_init "$Platform"

TOTAL_WIDTH_TEXT=54
TOTAL_TESTS=0
PASSED_TESTS=0
SKIPPED_TESTS=0
FAILED_TESTS=0

FFMPEG="${Workspace}/ffmpeg"
TestRoot="${Workspace}/sample_files"
SampleVideo="${TestRoot}/sample.mp4"
SampleAudio="${TestRoot}/sample.wav"
SampleImage="${TestRoot}/sample.png"
SampleSubs="${TestRoot}/sample.ass"
SampleSvg="${TestRoot}/sample.svg"

rm -rf "${TestRoot}"
mkdir -p "${TestRoot}"

# Counts the call sites at the bottom of this file so the progress counter can
# read "[3/25]". Anchored at line start so the definitions above never count.
get_test_runs_count() {
	grep -cE '^(run_test|run_hw_test|run_platform_test|run_custom_test) "' "${BASH_SOURCE[0]}"
}

TOTAL_RUNS=$(get_test_runs_count)

generate_samples() {
	local Total_Count=0
	local Current_Count=0
	local Start_Time End_Time

	# Count needed samples
	[[ ! -f "$SampleVideo" ]] && ((Total_Count++))
	[[ ! -f "$SampleAudio" ]] && ((Total_Count++))
	[[ ! -f "$SampleImage" ]] && ((Total_Count++))
	[[ ! -f "$SampleSubs" ]] && ((Total_Count++))
	[[ ! -f "$SampleSvg" ]] && ((Total_Count++))

	# Generate samples
	if [[ ! -f "$SampleVideo" ]]; then
		Start_Time=$(date +%s)
		Current_Count=$((Current_Count + 1))
		text_with_padding "📹 Generating sample video" "[$Current_Count/$Total_Count]" 1
		ffmpeg_command="-hide_banner -y -f lavfi -i \"testsrc=duration=10:size=1280x720:rate=30\" -c:v libx264 -crf 23 \"$SampleVideo\""
		output=$(eval "${Workspace}/ffmpeg $ffmpeg_command" 2>&1)
		exit_code=$?
		End_Time=$(date +%s)
		if [[ $exit_code -ne 0 ]]; then
			text_with_padding "❌ Error generating sample video" "[$((End_Time - Start_Time))s]" 1
			echo "$output"
			exit 1
		fi
		text_with_padding "✅ Sample video generated" "[$((End_Time - Start_Time))s]" 1
	fi

	if [[ ! -f "$SampleAudio" ]]; then
		Start_Time=$(date +%s)
		Current_Count=$((Current_Count + 1))
		text_with_padding "🔊 Generating sample audio" "[$Current_Count/$Total_Count]" 1
		ffmpeg_command="-hide_banner -y -f lavfi -i \"sine=frequency=1000:duration=10\" -c:a pcm_s16le \"$SampleAudio\""
		output=$(eval "${Workspace}/ffmpeg $ffmpeg_command" 2>&1)
		exit_code=$?
		End_Time=$(date +%s)
		if [[ $exit_code -ne 0 ]]; then
			text_with_padding "❌ Error generating sample audio" "[$((End_Time - Start_Time))s]" 1
			echo "$output"
			exit 1
		fi
		text_with_padding "✅ Sample audio generated" "[$((End_Time - Start_Time))s]" 1
	fi

	if [[ ! -f "$SampleImage" ]]; then
		Start_Time=$(date +%s)
		Current_Count=$((Current_Count + 1))
		text_with_padding "🖼️ Generating sample image" "[$Current_Count/$Total_Count]"
		ffmpeg_command="-hide_banner -y -f lavfi -i \"testsrc=duration=1:size=640x480:rate=1\" -frames:v 1 \"$SampleImage\""
		output=$(eval "${Workspace}/ffmpeg $ffmpeg_command" 2>&1)
		exit_code=$?
		End_Time=$(date +%s)
		if [[ $exit_code -ne 0 ]]; then
			text_with_padding "❌ Error generating sample image" "[$((End_Time - Start_Time))s]" 1
			echo "$output"
			exit 1
		fi
		text_with_padding "✅ Sample image generated" "[$((End_Time - Start_Time))s]" 1
	fi

	if [[ ! -f "$SampleSubs" ]]; then
		{
			echo "[Script Info]"
			echo "Title: Test Subtitle"
			echo "ScriptType: v4.00+"
			echo ""
			echo "[V4+ Styles]"
			echo "Format: Name, Fontname, Fontsize, PrimaryColour, SecondaryColour, OutlineColour, BackColour, Bold, Italic, Underline, StrikeOut, ScaleX, ScaleY, Spacing, Angle, BorderStyle, Outline, Shadow, Alignment, MarginL, MarginR, MarginV, Encoding"
			echo "Style: Default,Arial,20,&H00FFFFFF,&H000000FF,&H00000000,&H00000000,0,0,0,0,100,100,0,0,1,2,0,2,10,10,10,0"
			echo ""
			echo "[Events]"
			echo "Format: Layer, Start, End, Style, Name, MarginL, MarginR, MarginV, Effect, Text"
			echo "Dialogue: 0,0:00:01.00,0:00:05.00,Default,,0,0,0,,Test subtitle"
		} >$SampleSubs
		End_Time=$(date +%s)
		text_with_padding "✅ Sample subtitles generated" "[$((End_Time - Start_Time))s]" 1
	fi

	# A hand-written SVG: decoding it needs the librsvg decoder, so the librsvg
	# test below can only pass when librsvg was actually compiled in.
	if [[ ! -f "$SampleSvg" ]]; then
		Start_Time=$(date +%s)
		Current_Count=$((Current_Count + 1))
		printf '%s\n' '<svg xmlns="http://www.w3.org/2000/svg" width="64" height="64"><rect width="64" height="64" fill="#3355ff"/></svg>' >"$SampleSvg"
		End_Time=$(date +%s)
		text_with_padding "✅ Sample SVG generated" "[$((End_Time - Start_Time))s]" 1
	fi

	if [ $Total_Count -gt 0 ]; then
		printf "%${TOTAL_WIDTH_TEXT}s\n" | tr ' ' '-' # Print a horizontal line
	fi
}

text_with_padding() {
	local text_before=$1
	local text_after=$2
	local extra_padding=${3:-0}
	local text_length=$((${#text_before} + ${#text_after}))
	local padding=$((TOTAL_WIDTH_TEXT - text_length - extra_padding))
	printf "%s%*s%s\n" "$text_before" "$padding" " " "$text_after"
}

check_command() {
	if [[ ! -f ${Workspace}/ffmpeg ]]; then
		printf "%s\n" "❌ FFmpeg executable not found in current directory"
		exit 1
	fi
	if [[ ! -x ${Workspace}/ffmpeg ]]; then
		chmod +x ${Workspace}/ffmpeg
	fi
}

run_test() {
	local name=$1
	local command=$2
	local expected_output=$3
	local test_output
	local exit_code
	local duration

	TOTAL_TESTS=$((TOTAL_TESTS + 1))
	name=$(echo $name | tr '[:lower:]' '[:upper:]')

	text_with_padding "🧪 Testing ${name}" "[${TOTAL_TESTS}/${TOTAL_RUNS}]" 1
	Start_Time=$(date +%s)

	test_output=$(eval "${Workspace}/ffmpeg $command" 2>&1)
	exit_code=$?
	End_Time=$(date +%s)
	duration=$((End_Time - Start_Time))

	if [[ $exit_code -eq 0 ]] && echo "$test_output" | grep -q "$expected_output"; then
		text_with_padding "✅ ${name} test passed" "[${duration}s]" 1
		PASSED_TESTS=$((PASSED_TESTS + 1))
		report_add "${name}" passed "${duration}"
	else
		text_with_padding "❌ ${name} test failed" "[${duration}s]" 1
		FAILED_TESTS=$((FAILED_TESTS + 1))
		# Print the diagnosis. A red run that swallows its own output costs
		# another full round trip on whichever machine happens to own it.
		echo "   exit=${exit_code}, expected to match: ${expected_output}"
		echo "$test_output" | tail -12 | sed 's/^/   | /'
		report_add "${name}" failed "${duration}" \
			"exit ${exit_code}; $(echo "$test_output" | tail -3 | tr '\n' ' ')"
	fi
}

# Same contract as run_test, but the encoder only runs when the host owns the
# hardware. Absent hardware skips WITH the reason recorded, so a skip can be
# audited later instead of being indistinguishable from a pass.
run_hw_test() {
	local name=$1
	local capability=$2
	local command=$3
	local expected_output=$4
	local reason

	if reason=$(hw_capability_reason "$capability"); then
		run_test "$name" "$command" "$expected_output"
		return
	fi

	TOTAL_TESTS=$((TOTAL_TESTS + 1))
	name=$(echo $name | tr '[:lower:]' '[:upper:]')
	text_with_padding "🧪 Testing ${name}" "[${TOTAL_TESTS}/${TOTAL_RUNS}]" 1
	text_with_padding "➖ ${name} was skipped" "[0s]" 1
	echo "   ${reason}"
	SKIPPED_TESTS=$((SKIPPED_TESTS + 1))
	report_add "${name}" skipped 0 "${reason}"
}

# Same contract again, for a component only some platforms build. Where it IS
# built, absence is a failure; everywhere else it is a skip carrying the reason,
# so "we never build it here" can never be confused with "it went missing".
# The platform list mirrors the build script's own guard — enabling a component
# for another platform means adding that platform here, and this test is what
# makes forgetting that visible.
run_platform_test() {
	local name=$1
	local platforms=$2
	local command=$3
	local expected_output=$4
	local reason

	case " ${platforms} " in
	*" ${Platform} "*)
		run_test "$name" "$command" "$expected_output"
		return
		;;
	esac

	reason="not built for ${Platform}; built on: ${platforms}"
	TOTAL_TESTS=$((TOTAL_TESTS + 1))
	name=$(echo $name | tr '[:lower:]' '[:upper:]')
	text_with_padding "🧪 Testing ${name}" "[${TOTAL_TESTS}/${TOTAL_RUNS}]" 1
	text_with_padding "➖ ${name} was skipped" "[0s]" 1
	echo "   ${reason}"
	SKIPPED_TESTS=$((SKIPPED_TESTS + 1))
	report_add "${name}" skipped 0 "${reason}"
}

# Same contract as run_test, but the test body is a shell function rather than
# a single ffmpeg command line: run_test evals "${Workspace}/ffmpeg $command",
# so it can only ever run ffmpeg once with a fixed argument list, which cannot
# express a test that needs several ffmpeg invocations compared against each
# other (see lib/cpu-variant.sh). The function communicates its result purely
# through its exit code, the same three-way split every run_* helper in this
# file already uses: 0 is a pass, 2 is a skip (with the reason on a line
# starting "SKIP: ", recorded exactly like run_hw_test/run_platform_test do --
# never a silent pass), anything else is a failure with the full output shown.
run_custom_test() {
	local name=$1
	local func=$2
	local test_output
	local exit_code
	local duration
	local reason

	TOTAL_TESTS=$((TOTAL_TESTS + 1))
	name=$(echo $name | tr '[:lower:]' '[:upper:]')

	text_with_padding "🧪 Testing ${name}" "[${TOTAL_TESTS}/${TOTAL_RUNS}]" 1
	Start_Time=$(date +%s)

	test_output=$("$func" 2>&1)
	exit_code=$?
	End_Time=$(date +%s)
	duration=$((End_Time - Start_Time))

	if [[ $exit_code -eq 2 ]]; then
		reason=$(echo "$test_output" | grep -m1 '^SKIP: ' | sed 's/^SKIP: //')
		[[ -z "$reason" ]] && reason="skipped"
		text_with_padding "➖ ${name} was skipped" "[${duration}s]" 1
		echo "   ${reason}"
		SKIPPED_TESTS=$((SKIPPED_TESTS + 1))
		report_add "${name}" skipped "${duration}" "${reason}"
	elif [[ $exit_code -eq 0 ]]; then
		text_with_padding "✅ ${name} test passed" "[${duration}s]" 1
		PASSED_TESTS=$((PASSED_TESTS + 1))
		report_add "${name}" passed "${duration}"
	else
		text_with_padding "❌ ${name} test failed" "[${duration}s]" 1
		FAILED_TESTS=$((FAILED_TESTS + 1))
		echo "   exit=${exit_code}"
		echo "$test_output" | tail -12 | sed 's/^/   | /'
		report_add "${name}" failed "${duration}" \
			"exit ${exit_code}; $(echo "$test_output" | tail -3 | tr '\n' ' ')"
	fi
}

# Main execution
printf "%${TOTAL_WIDTH_TEXT}s\n" | tr ' ' '-' # Print a horizontal line
printf "%s\n" "        _   _       __  __                      "
printf "%s\n" "       | \ | | ___ |  \/  | ___ _ __ ___ _   _  "
printf "%s\n" "       |  \| |/ _ \| |\/| |/ _ \ '__/ __| | | | "
printf "%s\n" "       | |\  | (_) | |  | |  __/ | | (__| |_| | "
printf "%s\n" "       |_| \_|\___/|_|  |_|\___|_|  \___|\__, | "
printf "%s\n" "         _____ _____ __  __ ____  _____ _|___/  "
printf "%s\n" "        |  ___|  ___|  \/  |  _ \| ____/ ___|   "
printf "%s\n" "        | |_  | |_  | |\/| | |_) |  _|| |  _    "
printf "%s\n" "        |  _| |  _| | |  | |  __/| |__| |_| |   "
printf "%s\n" "        |_|   |_|   |_|  |_|_|   |_____\____|   "
printf "%s\n" ""
printf "%${TOTAL_WIDTH_TEXT}s\n" | tr ' ' '-' # Print a horizontal line

check_command
generate_samples

# Basic tests
run_test "version" "-version" "ffmpeg version"
run_test "libx264" "-y -i ${SampleVideo} -c:v libx264 ${TestRoot}/test_h264.mp4" "x264"
run_test "libx265" "-y -i ${SampleVideo} -c:v libx265 ${TestRoot}/test_h265.mp4" "x265"
run_test "libvpx" "-y -i ${SampleVideo} -c:v libvpx-vp9 -frames:v 1 ${TestRoot}/test_vp9.webm" "vp9"
run_test "libaom" "-y -i ${SampleVideo} -c:v libaom-av1 -frames:v 1 ${TestRoot}/test_av1.mkv" "av1"
run_test "libtheora" "-y -i ${SampleVideo} -c:v libtheora -frames:v 1 ${TestRoot}/test_theora.ogv" "theora"
run_test "libfdk_aac" "-y -i ${SampleAudio} -c:a libfdk_aac ${TestRoot}/test_aac.m4a" "aac"
run_test "libopus" "-y -i ${SampleAudio} -c:a libopus ${TestRoot}/test_opus.opus" "opus"
run_test "libmp3lame" "-y -i ${SampleAudio} -c:a libmp3lame ${TestRoot}/test_mp3.mp3" "mp3"
run_test "libwebp" "-y -i ${SampleImage} -c:v libwebp -f webp ${TestRoot}/test_webp.webp" "webp"
run_test "libopenjpeg" "-y -i ${SampleImage} -c:v libopenjpeg ${TestRoot}/test_jp2.jp2" "openjpeg"
run_custom_test "jpegxl_still" "test_jpegxl_still"
run_custom_test "jpegxl_animation" "test_jpegxl_animation"
run_custom_test "jpegxl_defaults" "test_jpegxl_defaults"
run_custom_test "hap_alpha" "test_hap_alpha"
run_custom_test "apv_alpha" "test_apv_alpha"
run_custom_test "rubberband_tempo" "test_rubberband_tempo"
run_custom_test "rubberband_pitch" "test_rubberband_pitch"
run_custom_test "rubberband_finer_tempo" "test_rubberband_finer_tempo"
run_custom_test "rubberband_finer_pitch" "test_rubberband_finer_pitch"
run_custom_test "rubberband_engines" "test_rubberband_engines_differ"
run_custom_test "soxr" "test_soxr"
run_platform_test "librsvg" "linux-x86_64 windows-x86_64 darwin-x86_64" "-y -i ${SampleSvg} -frames:v 1 ${TestRoot}/test_svg.png" "svg"
run_test "libass" "-y -i ${SampleVideo} -vf \"ass=${SampleSubs}\" ${TestRoot}/test_ass.mp4" "ass"
# Auto-created output folders (#134): each asserts the written files.
run_custom_test "auto_mkdir_mp4" "test_autodir_mp4"
run_custom_test "auto_mkdir_mov" "test_autodir_mov"
run_custom_test "auto_mkdir_webm" "test_autodir_webm"
run_custom_test "auto_mkdir_mkv" "test_autodir_mkv"
run_custom_test "auto_mkdir_audio" "test_autodir_audio"
run_custom_test "auto_mkdir_segment" "test_autodir_segment"
run_custom_test "auto_mkdir_tee" "test_autodir_tee"
run_custom_test "auto_mkdir_hls" "test_autodir_hls"
run_custom_test "auto_mkdir_image2" "test_autodir_image2"
run_custom_test "auto_mkdir_spritevtt" "test_autodir_spritevtt"
run_custom_test "auto_mkdir_chapters_vtt" "test_autodir_chapters_vtt"
run_custom_test "auto_mkdir_file_prefix" "test_autodir_file_prefix"
run_custom_test "auto_mkdir_pipe" "test_autodir_pipe"
run_custom_test "auto_mkdir_input" "test_autodir_input"
run_custom_test "auto_mkdir_passlog" "test_autodir_passlog"
run_custom_test "auto_mkdir_x264pass" "test_autodir_x264pass"
run_custom_test "auto_mkdir_report" "test_autodir_report"
run_custom_test "auto_mkdir_vstats" "test_autodir_vstats"
run_custom_test "auto_mkdir_filterstats" "test_autodir_filterstats"
run_custom_test "auto_mkdir_readonly" "test_autodir_readonly"
run_custom_test "auto_mkdir_x264stats" "test_autodir_x264stats"
run_custom_test "auto_mkdir_x264dump" "test_autodir_x264dump"
run_custom_test "auto_mkdir_x265pass" "test_autodir_x265pass"
run_custom_test "auto_mkdir_x265csv" "test_autodir_x265csv"
run_custom_test "auto_mkdir_vmaf" "test_autodir_vmaf"

# Hardware acceleration — each runs only where the hardware exists.
run_hw_test "NVENC" nvenc "-y -i ${SampleVideo} -c:v h264_nvenc ${TestRoot}/test_nvenc.mp4" "nvenc"
run_hw_test "VPL" vpl "-y -i ${SampleVideo} -c:v h264_vpl ${TestRoot}/test_vpl.mp4" "vpl"
run_hw_test "AMF" amf "-y -i ${SampleVideo} -c:v h264_amf ${TestRoot}/test_amf.mp4" "amf"
run_hw_test "VIDEOTOOLBOX" videotoolbox "-y -i ${SampleVideo} -c:v h264_videotoolbox ${TestRoot}/test_vt.mp4" "videotoolbox"

# Additional format tests
run_test "libbluray" "-hide_banner -protocols | grep bluray" "bluray"
run_test "libdvdread" "-hide_banner -version | grep dvdread" "dvdread"
run_test "libcdio" "-hide_banner -version | grep cdio" "cdio"
run_test "libfribidi" "-hide_banner -version | grep fribidi" "fribidi"
run_test "libsrt" "-hide_banner -version | grep srt" "srt"
run_test "libxml2" "-hide_banner -version | grep xml" "xml"

# AV1 codec tests
run_test "libdav1d" "-hide_banner -decoders" "dav1d"
run_test "librav1e" "-hide_banner -encoders" "rav1e"

# Stemsplit filter
run_test "stemsplit" "-hide_banner -filters | grep stemsplit" "stemsplit"

# ggml CPU variant dispatcher: the baseline/nonsense override guarantee always
# runs; the full variant-selection check runs only when a stemsplit model is
# available (see lib/cpu-variant.sh) -- real CI has no model, so it SKIPs
# with a reason there rather than faking a pass.
run_custom_test "cpu_variant" "test_cpu_variant"

# whisper filter options (#112): dtw, word_timestamps, prompt, prompt_file,
# beam_size, best_of. Needs ggml-base.en.bin and jfk.wav (see lib/whisper.sh);
# without them both SKIP with a reason. The defaults check also needs a
# v1.0.44 reference binary in WHISPER_TEST_REFERENCE_FFMPEG.
run_custom_test "whisper_options" "test_whisper_options"
run_custom_test "whisper_defaults" "test_whisper_defaults_unchanged"
# language=eval and language=lock, the two values FFmpeg 9.1 added.
run_custom_test "whisper_language_modes" "test_whisper_language_modes"
# #113 dtw on very short windows, #114 one model load per run, #115 VAD
# threads (the last also needs ggml-silero-v5.1.2.bin in WHISPER_TEST_VAD_MODEL).
run_custom_test "whisper_dtw_short" "test_whisper_dtw_short_window"
run_custom_test "whisper_load_once" "test_whisper_model_loaded_once"
run_custom_test "whisper_threads" "test_whisper_default_threads"
run_custom_test "whisper_vad_threads" "test_whisper_vad_threads"
# #119 segments and words end inside their window (also needs the VAD model).
run_custom_test "whisper_segment_ends" "test_whisper_segment_ends"

# stemsplit release gates (lib/stemsplit.sh; 1.1.0's three, with 1.2.0's
# use_gpu=auto runs in the clean-exit loop): the stemsplit tag's own
# suite with the tiny RoFormer models, 20/20 clean exits, and Spleeter stems
# byte-identical with the previous release. They need the assets
# tests/lib/stemsplit-assets.sh fetches (STEMSPLIT_ASSETS_DIR, or a
# stemsplit-assets/ directory next to the binary); without them all three SKIP
# with a reason. On the platforms CI cannot execute, this is where they run.
run_custom_test "stemsplit_suite" "test_stemsplit_suite"
run_custom_test "stemsplit_clean_exit" "test_stemsplit_clean_exit"
run_custom_test "stemsplit_spleeter_ab" "test_stemsplit_spleeter_ab"

# lyricsalign (#126): the filter is present, and with the assets
# tests/lib/lyricsalign-assets.sh fetches (LYRICSALIGN_ASSETS_DIR, or a
# lyricsalign-assets/ directory next to the binary) the real-model checks of
# lib/lyricsalign.sh: the JFK port gates, determinism, the init failures and
# the behaviours of the issue. Without the assets every check SKIPs with a
# reason; use_gpu=1 runs only with LYRICSALIGN_TEST_GPU=1.
run_test "lyricsalign" "-hide_banner -filters | grep lyricsalign" "lyricsalign"
run_custom_test "lyricsalign_shape" "test_lyricsalign_shape"
run_custom_test "lyricsalign_jfk_gate_c" "test_lyricsalign_jfk_gate_c"
run_custom_test "lyricsalign_gate_a" "test_lyricsalign_gate_a"
run_custom_test "lyricsalign_deterministic" "test_lyricsalign_deterministic"
run_custom_test "lyricsalign_init_failures" "test_lyricsalign_init_failures"
run_custom_test "lyricsalign_destination_pipe" "test_lyricsalign_destination_pipe"
run_custom_test "lyricsalign_empty_line" "test_lyricsalign_empty_line"
run_custom_test "lyricsalign_blend_zero" "test_lyricsalign_blend_zero"
run_custom_test "lyricsalign_no_alignment" "test_lyricsalign_no_alignment"
run_custom_test "lyricsalign_text_forms" "test_lyricsalign_text_forms"
run_custom_test "lyricsalign_odd_lines" "test_lyricsalign_odd_lines"
run_custom_test "lyricsalign_backing_lengths" "test_lyricsalign_backing_lengths"
run_custom_test "lyricsalign_short_audio" "test_lyricsalign_short_audio"
run_custom_test "lyricsalign_word_labels" "test_lyricsalign_word_labels"
run_custom_test "lyricsalign_joined_words" "test_lyricsalign_joined_words"
run_custom_test "lyricsalign_onset_options" "test_lyricsalign_onset_options"
run_custom_test "lyricsalign_long_walkback" "test_lyricsalign_long_walkback"
run_custom_test "lyricsalign_silence_floor" "test_lyricsalign_silence_floor"
run_custom_test "lyricsalign_output_closed" "test_lyricsalign_output_closed"
run_custom_test "lyricsalign_write_error" "test_lyricsalign_write_error"
run_custom_test "lyricsalign_unicode_paths" "test_lyricsalign_unicode_paths"
run_custom_test "lyricsalign_output_format" "test_lyricsalign_output_format"
run_custom_test "lyricsalign_metadata" "test_lyricsalign_metadata"
run_custom_test "lyricsalign_gpu" "test_lyricsalign_gpu"

# upscale (#107): the filter is present, and with the assets
# tests/lib/upscale-assets.sh fetches (UPSCALE_ASSETS_DIR, or an
# upscale-assets/ directory next to the binary) the released filter's own
# tests run against this binary, on the CPU (lib/upscale.sh). Without the
# assets the suite SKIPs with a reason.
run_test "upscale" "-hide_banner -filters | grep upscale" "upscale"
run_custom_test "upscale_suite" "test_upscale_suite"

# Beat detection: a 174 BPM click track must come back as 174, not as the
# 116 the old tempo prior turned it into (nomercy-ffmpeg issue #57).
run_test "beatdetect" "-f lavfi -i \"aevalsrc=(sin(2*PI*1200*t)*exp(-45*mod(t\\,60/174))+0.9*sin(2*PI*70*t)*exp(-18*mod(t\\,60/174)))*0.7:s=44100:d=20\" -af beatdetect -f null -" "lavfi.beatdetect.bpm=17"

# OCR subtitle encoder
run_test "ocr_subtitle" "-hide_banner -encoders" "ocr_subtitle"

# Print summary
printf "%${TOTAL_WIDTH_TEXT}s\n" | tr ' ' '-' # Print a horizontal line
text_with_padding "📊 Summary:" ""
text_with_padding "Passed tests:" "${PASSED_TESTS}"
text_with_padding "Skipped tests:" "${SKIPPED_TESTS}"
text_with_padding "Failed tests:" "${FAILED_TESTS}"
text_with_padding "Total tests:" "${TOTAL_TESTS}"
printf "%${TOTAL_WIDTH_TEXT}s\n" | tr ' ' '-' # Print a horizontal line
echo ""

if [[ -n "$ReportPath" ]]; then
	report_write "$ReportPath" "${Workspace}/ffmpeg"
	echo "📄 Report written to ${ReportPath}"
fi

rm -rf "${TestRoot}"

# Exit with failure if any tests failed
if [ "${FAILED_TESTS}" -gt 0 ]; then
	exit $FAILED_TESTS
fi
exit 0
