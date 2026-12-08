# Full codec + hardware suite for a nomercy-ffmpeg build.
#
# Hardware-accelerated encoders are gated on the host actually having the
# hardware (see lib/capabilities.ps1). A missing GPU is a skip with a recorded
# reason, never a failure — and never a silent pass either.
param (
    [string]$Workspace = $(throw "Workspace path is required"),
    [string]$Platform = 'windows-x86_64',
    [string]$JsonReport = ''
)

$HERE = Split-Path -Parent $PSCommandPath
. "$HERE/lib/capabilities.ps1"
. "$HERE/lib/report.ps1"
. "$HERE/lib/cpu-variant.ps1"
. "$HERE/lib/whisper.ps1"
. "$HERE/lib/stemsplit.ps1"
. "$HERE/lib/lyricsalign.ps1"
. "$HERE/lib/upscale.ps1"
. "$HERE/lib/jpegxl.ps1"
. "$HERE/lib/alpha-codecs.ps1"
. "$HERE/lib/autodir.ps1"
. "$HERE/lib/rubberband.ps1"
. "$HERE/lib/soxr.ps1"

# Several checks change into a scratch directory before they run ffmpeg, so a
# relative workspace (.\workspace) would stop resolving there.
if (Test-Path -LiteralPath $Workspace -PathType Container) {
    $Workspace = (Resolve-Path -LiteralPath $Workspace).Path
}

Report-Init -Platform $Platform

$TOTAL_WIDTH_TEXT = 54
$script:TOTAL_TESTS = 0
$script:PASSED_TESTS = 0
$script:SKIPPED_TESTS = 0
$script:FAILED_TESTS = 0

$TestRoot = "$Workspace\sample_files"
$SampleVideo = "$TestRoot\sample.mp4"
$SampleAudio = "$TestRoot\sample.wav"
$SampleImage = "$TestRoot\sample.png"
$SampleSubs = "$TestRoot\sample.ass"
$SampleSvg = "$TestRoot\sample.svg"
$AssSubPath = $SampleSubs -replace '\\','/'
$AssSubPath = $AssSubPath -replace ':','\\:'

Remove-Item -Recurse -Force -Path $TestRoot -ErrorAction SilentlyContinue
New-Item -ItemType Directory -Path $TestRoot -ErrorAction SilentlyContinue | Out-Null

# Counts the call sites at the bottom of this file so the progress counter can
# read "[3/26]". Anchored at line start so the definitions above never count.
function get_test_runs_count {
    $lines = Get-Content -Path $PSCommandPath
    $listed = @($lines | Where-Object { $_ -match '^(run_test|run_hw_test|run_platform_test|run_custom_test) "' }).Count
    # The lyricsalign checks run from a loop over Get-LyricsalignFunctions.
    return $listed + @(Get-LyricsalignFunctions).Count
}

$TOTAL_RUNS = get_test_runs_count

function generate_samples {
    $Total_Count = 0
    $Current_Count = 0
    $Start_Time = $null
    $End_Time = $null

    # Count needed samples
    if (-Not (Test-Path $SampleVideo)) { $Total_Count++ }
    if (-Not (Test-Path $SampleAudio)) { $Total_Count++ }
    if (-Not (Test-Path $SampleImage)) { $Total_Count++ }
    if (-Not (Test-Path $SampleSubs)) { $Total_Count++ }
    if (-Not (Test-Path $SampleSvg)) { $Total_Count++ }

    # Generate samples
    if (-Not (Test-Path $SampleVideo)) {
        $Start_Time = Get-Date
        $Current_Count++
        & "$Workspace\ffmpeg.exe" -hide_banner -y -f lavfi -i "testsrc=duration=10:size=1280x720:rate=30" -c:v libx264 -crf 23 "$SampleVideo" 2>&1 | Out-Null
        $elapsed = (New-TimeSpan -Start $Start_Time -End (Get-Date)).TotalSeconds.ToString('0')
        text_with_padding "     $ICON_PASS Sample video" "[${elapsed}s]"
    }

    if (-Not (Test-Path $SampleAudio)) {
        $Start_Time = Get-Date
        $Current_Count++
        & "$Workspace\ffmpeg.exe" -hide_banner -y -f lavfi -i "sine=frequency=1000:duration=10" -c:a pcm_s16le "$SampleAudio" 2>&1 | Out-Null
        $elapsed = (New-TimeSpan -Start $Start_Time -End (Get-Date)).TotalSeconds.ToString('0')
        text_with_padding "     $ICON_PASS Sample audio" "[${elapsed}s]"
    }

    if (-Not (Test-Path $SampleImage)) {
        $Start_Time = Get-Date
        $Current_Count++
        & "$Workspace\ffmpeg.exe" -hide_banner -y -f lavfi -i "testsrc=duration=1:size=640x480:rate=1" -frames:v 1 "$SampleImage" 2>&1 | Out-Null
        $elapsed = (New-TimeSpan -Start $Start_Time -End (Get-Date)).TotalSeconds.ToString('0')
        text_with_padding "     $ICON_PASS Sample image" "[${elapsed}s]"
    }

    if (-Not (Test-Path $SampleSubs)) {
        $Current_Count++
        $assContent = @(
            '[Script Info]'
            'Title: Test Subtitle'
            'ScriptType: v4.00+'
            ''
            '[V4+ Styles]'
            'Format: Name, Fontname, Fontsize, PrimaryColour, SecondaryColour, OutlineColour, BackColour, Bold, Italic, Underline, StrikeOut, ScaleX, ScaleY, Spacing, Angle, BorderStyle, Outline, Shadow, Alignment, MarginL, MarginR, MarginV, Encoding'
            'Style: Default,Arial,20,&H00FFFFFF,&H000000FF,&H00000000,&H00000000,0,0,0,0,100,100,0,0,1,2,0,2,10,10,10,0'
            ''
            '[Events]'
            'Format: Layer, Start, End, Style, Name, MarginL, MarginR, MarginV, Effect, Text'
            'Dialogue: 0,0:00:01.00,0:00:05.00,Default,,0,0,0,,Test subtitle'
        ) -join "`n"
        [System.IO.File]::WriteAllText($SampleSubs, $assContent)

        $elapsed = (New-TimeSpan -Start $Start_Time -End (Get-Date)).TotalSeconds.ToString('0')
        text_with_padding "     $ICON_PASS Sample subtitles" "[${elapsed}s]"
    }

    # A hand-written SVG: decoding it needs the librsvg decoder, so the librsvg
    # test below can only pass when librsvg was actually compiled in.
    if (-Not (Test-Path $SampleSvg)) {
        $Start_Time = Get-Date
        $Current_Count++
        $svgContent = '<svg xmlns="http://www.w3.org/2000/svg" width="64" height="64"><rect width="64" height="64" fill="#3355ff"/></svg>'
        [System.IO.File]::WriteAllText($SampleSvg, $svgContent)

        $elapsed = (New-TimeSpan -Start $Start_Time -End (Get-Date)).TotalSeconds.ToString('0')
        text_with_padding "     $ICON_PASS Sample SVG" "[${elapsed}s]"
    }

    if ($Current_Count -gt 0) {
        Write-Host ([string]::new('-', $TOTAL_WIDTH_TEXT))
    }
}

function text_with_padding {
    param (
        $text_before,
        $text_after,
        $extra_padding = 0
    )
    $text_length = $text_before.Length + $text_after.Length
    $padding = $TOTAL_WIDTH_TEXT - $text_length - $extra_padding
    Write-Host -NoNewline $text_before
    Write-Host -NoNewline (" " * $padding)
    Write-Host $text_after
}

function check_command {
    if (-Not (Test-Path "$Workspace\ffmpeg.exe")) {
        Write-Host "❌ FFmpeg executable not found in current directory"
        exit 1
    }
}

function run_test {
    param (
        $name,
        $command,
        $expected_output
    )

    $script:TOTAL_TESTS++
    $name = $name.ToUpper()
    text_with_padding "🧪 Testing ${name}" "[$script:TOTAL_TESTS/$TOTAL_RUNS]"
    $Start_Time = Get-Date
    $test_output = Invoke-Expression "$Workspace\ffmpeg.exe $command 2>&1" | Out-String
    $exit_code = $LASTEXITCODE
    $duration = [int](New-TimeSpan -Start $Start_Time -End (Get-Date)).TotalSeconds

    if ( $exit_code -eq 0 -and $test_output -cmatch $expected_output ) {
        text_with_padding "✅ ${name} test passed" "[ ${duration}s ]" 1
        $script:PASSED_TESTS++
        Report-Add -Name $name -Status passed -DurationSeconds $duration
    }
    else {
        text_with_padding "❌ ${name} test failed" "[ ${duration}s ]" 1
        $script:FAILED_TESTS++
        # Print the diagnosis. A red run that swallows its own output costs
        # another full round trip on whichever machine happens to own it.
        Write-Host "   exit=${exit_code}, expected to match: ${expected_output}"
        $tail = ($test_output -split "`r?`n" | Where-Object { $_ } | Select-Object -Last 12)
        $tail | ForEach-Object { Write-Host "   | $_" }
        $short = (($test_output -split "`r?`n" | Where-Object { $_ } | Select-Object -Last 3) -join ' ')
        Report-Add -Name $name -Status failed -DurationSeconds $duration -Reason "exit ${exit_code}; ${short}"
    }
}

# Same contract as run_test, but the encoder only runs when the host owns the
# hardware. Absent hardware skips WITH the reason recorded, so a skip can be
# audited later instead of being indistinguishable from a pass.
function run_hw_test {
    param (
        $name,
        $capability,
        $command,
        $expected_output
    )

    $reason = Hw-CapabilityReason -Feature $capability
    if (-not $reason) {
        run_test $name $command $expected_output
        return
    }

    $script:TOTAL_TESTS++
    $name = $name.ToUpper()
    text_with_padding "🧪 Testing ${name}" "[$script:TOTAL_TESTS/$TOTAL_RUNS]"
    text_with_padding "➖ ${name} was skipped" "[ 0s ]" 1
    Write-Host "   $reason"
    $script:SKIPPED_TESTS++
    Report-Add -Name $name -Status skipped -DurationSeconds 0 -Reason $reason
}

# Same contract again, for a component only some platforms build. Where it IS
# built, absence is a failure; everywhere else it is a skip carrying the reason,
# so "we never build it here" can never be confused with "it went missing".
# The platform list mirrors the build script's own guard — enabling a component
# for another platform means adding that platform here, and this test is what
# makes forgetting that visible.
function run_platform_test {
    param (
        $name,
        $platforms,
        $command,
        $expected_output
    )

    if (($platforms -split ' ') -contains $Platform) {
        run_test $name $command $expected_output
        return
    }

    $reason = "not built for ${Platform}; built on: $platforms"
    $script:TOTAL_TESTS++
    $name = $name.ToUpper()
    text_with_padding "🧪 Testing ${name}" "[$script:TOTAL_TESTS/$TOTAL_RUNS]"
    text_with_padding "➖ ${name} was skipped" "[ 0s ]" 1
    Write-Host "   $reason"
    $script:SKIPPED_TESTS++
    Report-Add -Name $name -Status skipped -DurationSeconds 0 -Reason $reason
}

# Same contract as run_test, but the test body is a scriptblock rather than a
# single ffmpeg command line: run_test's Invoke-Expression can only ever run
# ffmpeg.exe once with a fixed argument list, which cannot express a test that
# needs several ffmpeg invocations compared against each other (see
# lib/cpu-variant.ps1). The scriptblock returns a hashtable
# @{ Status = 'Pass'|'Fail'|'Skip'; Reason = <string>; Output = <string> } --
# a skip always carries its reason, recorded exactly like run_hw_test /
# run_platform_test do, never a silent pass.
function run_custom_test {
    param (
        $name,
        [scriptblock]$testBlock
    )

    $script:TOTAL_TESTS++
    $displayName = $name.ToUpper()
    text_with_padding "🧪 Testing ${displayName}" "[$script:TOTAL_TESTS/$TOTAL_RUNS]"
    $Start_Time = Get-Date
    $result = & $testBlock
    $duration = [int](New-TimeSpan -Start $Start_Time -End (Get-Date)).TotalSeconds

    switch ($result.Status) {
        'Skip' {
            text_with_padding "➖ ${displayName} was skipped" "[ ${duration}s ]" 1
            Write-Host "   $($result.Reason)"
            $script:SKIPPED_TESTS++
            Report-Add -Name $displayName -Status skipped -DurationSeconds $duration -Reason $result.Reason
        }
        'Pass' {
            text_with_padding "✅ ${displayName} test passed" "[ ${duration}s ]" 1
            $script:PASSED_TESTS++
            Report-Add -Name $displayName -Status passed -DurationSeconds $duration
        }
        default {
            text_with_padding "❌ ${displayName} test failed" "[ ${duration}s ]" 1
            $script:FAILED_TESTS++
            Write-Host "   $($result.Reason)"
            $tail = ($result.Output -split "`r?`n" | Where-Object { $_ } | Select-Object -Last 12)
            $tail | ForEach-Object { Write-Host "   | $_" }
            Report-Add -Name $displayName -Status failed -DurationSeconds $duration -Reason $result.Reason
        }
    }
}

# Main execution
Write-Host ([string]::new('-', $TOTAL_WIDTH_TEXT))
Write-Host '  NoMercy FFmpeg Test Suite'
Write-Host ([string]::new('-', $TOTAL_WIDTH_TEXT))

check_command
generate_samples

# Basic tests
run_test "version" "-version" "ffmpeg version"
run_test "libx264" "-y -i $SampleVideo -c:v libx264 $TestRoot\test_h264.mp4" "x264"
run_test "libx265" "-y -i $SampleVideo -c:v libx265 $TestRoot\test_h265.mp4" "x265"
run_test "libvpx" "-y -i $SampleVideo -c:v libvpx-vp9 -frames:v 1 $TestRoot\test_vp9.webm" "vp9"
run_test "libaom" "-y -i $SampleVideo -c:v libaom-av1 -frames:v 1 $TestRoot\test_av1.mkv" "av1"
run_test "libtheora" "-y -i $SampleVideo -c:v libtheora -frames:v 1 $TestRoot\test_theora.ogv" "theora"
run_test "libfdk_aac" "-y -i $SampleAudio -c:a libfdk_aac $TestRoot\test_aac.m4a" "aac"
run_test "libopus" "-y -i $SampleAudio -c:a libopus $TestRoot\test_opus.opus" "opus"
run_test "libmp3lame" "-y -i $SampleAudio -c:a libmp3lame $TestRoot\test_mp3.mp3" "mp3"
run_test "libwebp" "-y -i $SampleImage -c:v libwebp -f webp $TestRoot\test_webp.webp" "webp"
run_test "libopenjpeg" "-y -i $SampleImage -c:v libopenjpeg $TestRoot\test_jp2.jp2" "openjpeg"
run_custom_test "jpegxl_still" { Test-JpegXL -FFmpegExe "$Workspace\ffmpeg.exe" }
run_custom_test "jpegxl_animation" { Test-JpegXL -FFmpegExe "$Workspace\ffmpeg.exe" -Animated }
run_custom_test "jpegxl_defaults" { Test-JpegXL -FFmpegExe "$Workspace\ffmpeg.exe" -DefaultSettings }
run_custom_test "hap_alpha" { Test-AlphaCodec -FFmpegExe "$Workspace\ffmpeg.exe" -Codec hap }
run_custom_test "apv_alpha" { Test-AlphaCodec -FFmpegExe "$Workspace\ffmpeg.exe" -Codec liboapv }
run_custom_test "rubberband_tempo" { Test-Rubberband -FFmpegExe "$Workspace\ffmpeg.exe" -Engine faster -Tempo 2 }
run_custom_test "rubberband_pitch" { Test-Rubberband -FFmpegExe "$Workspace\ffmpeg.exe" -Engine faster -Pitch 0.5 }
run_custom_test "rubberband_finer_tempo" { Test-Rubberband -FFmpegExe "$Workspace\ffmpeg.exe" -Engine finer -Tempo 1.05 }
run_custom_test "rubberband_finer_pitch" { Test-Rubberband -FFmpegExe "$Workspace\ffmpeg.exe" -Engine finer -Pitch 2 }
run_custom_test "rubberband_engines" { Test-RubberbandEnginesDiffer -FFmpegExe "$Workspace\ffmpeg.exe" }
run_custom_test "soxr" { Test-Soxr -FFmpegExe "$Workspace\ffmpeg.exe" }
run_platform_test "librsvg" "linux-x86_64 windows-x86_64 darwin-x86_64" "-y -i $SampleSvg -frames:v 1 $TestRoot\test_svg.png" "svg"
run_test "libass" "-y -i '${SampleVideo}' -vf ass='${AssSubPath}' '${TestRoot}/test_ass.mp4'" "ass"
# Auto-created output folders (#134): each asserts the written files.
run_custom_test "auto_mkdir_mp4" { Test-AutoDir -FFmpegExe "$Workspace\ffmpeg.exe" -Mode Mp4 }
run_custom_test "auto_mkdir_mov" { Test-AutoDir -FFmpegExe "$Workspace\ffmpeg.exe" -Mode Mov }
run_custom_test "auto_mkdir_webm" { Test-AutoDir -FFmpegExe "$Workspace\ffmpeg.exe" -Mode Webm }
run_custom_test "auto_mkdir_mkv" { Test-AutoDir -FFmpegExe "$Workspace\ffmpeg.exe" -Mode Mkv }
run_custom_test "auto_mkdir_audio" { Test-AutoDir -FFmpegExe "$Workspace\ffmpeg.exe" -Mode Audio }
run_custom_test "auto_mkdir_segment" { Test-AutoDir -FFmpegExe "$Workspace\ffmpeg.exe" -Mode Segment }
run_custom_test "auto_mkdir_tee" { Test-AutoDir -FFmpegExe "$Workspace\ffmpeg.exe" -Mode Tee }
run_custom_test "auto_mkdir_hls" { Test-AutoDir -FFmpegExe "$Workspace\ffmpeg.exe" -Mode Hls }
run_custom_test "auto_mkdir_image2" { Test-AutoDir -FFmpegExe "$Workspace\ffmpeg.exe" -Mode Image2 }
run_custom_test "auto_mkdir_spritevtt" { Test-AutoDir -FFmpegExe "$Workspace\ffmpeg.exe" -Mode SpriteVtt }
run_custom_test "auto_mkdir_chapters_vtt" { Test-AutoDir -FFmpegExe "$Workspace\ffmpeg.exe" -Mode ChaptersVtt }
run_custom_test "auto_mkdir_file_prefix" { Test-AutoDir -FFmpegExe "$Workspace\ffmpeg.exe" -Mode FilePrefix }
run_custom_test "auto_mkdir_pipe" { Test-AutoDir -FFmpegExe "$Workspace\ffmpeg.exe" -Mode Pipe }
run_custom_test "auto_mkdir_input" { Test-AutoDir -FFmpegExe "$Workspace\ffmpeg.exe" -Mode Input }
run_custom_test "auto_mkdir_passlog" { Test-AutoDir -FFmpegExe "$Workspace\ffmpeg.exe" -Mode PassLog }
run_custom_test "auto_mkdir_x264pass" { Test-AutoDir -FFmpegExe "$Workspace\ffmpeg.exe" -Mode X264Pass }
run_custom_test "auto_mkdir_report" { Test-AutoDir -FFmpegExe "$Workspace\ffmpeg.exe" -Mode Report }
run_custom_test "auto_mkdir_vstats" { Test-AutoDir -FFmpegExe "$Workspace\ffmpeg.exe" -Mode Vstats }
run_custom_test "auto_mkdir_filterstats" { Test-AutoDir -FFmpegExe "$Workspace\ffmpeg.exe" -Mode FilterStats }
run_custom_test "auto_mkdir_readonly" { Test-AutoDir -FFmpegExe "$Workspace\ffmpeg.exe" -Mode ReadOnly }
run_custom_test "auto_mkdir_x264stats" { Test-AutoDir -FFmpegExe "$Workspace\ffmpeg.exe" -Mode X264Stats }
run_custom_test "auto_mkdir_x264dump" { Test-AutoDir -FFmpegExe "$Workspace\ffmpeg.exe" -Mode X264Dump }
run_custom_test "auto_mkdir_x265pass" { Test-AutoDir -FFmpegExe "$Workspace\ffmpeg.exe" -Mode X265Pass }
run_custom_test "auto_mkdir_x265csv" { Test-AutoDir -FFmpegExe "$Workspace\ffmpeg.exe" -Mode X265Csv }
run_custom_test "auto_mkdir_vmaf" { Test-AutoDir -FFmpegExe "$Workspace\ffmpeg.exe" -Mode Vmaf }

# Hardware acceleration — each runs only where the hardware exists.
run_hw_test "NVENC" nvenc "-y -i $SampleVideo -c:v h264_nvenc $TestRoot\test_nvenc.mp4" "nvenc"
run_hw_test "VPL" vpl "-y -i $SampleVideo -c:v h264_vpl $TestRoot\test_vpl.mp4" "vpl"
run_hw_test "AMF" amf "-y -i $SampleVideo -c:v h264_amf $TestRoot\test_amf.mp4" "amf"
run_hw_test "VIDEOTOOLBOX" videotoolbox "-y -i $SampleVideo -c:v h264_videotoolbox $TestRoot\test_vt.mp4" "videotoolbox"

# Direct3D 12 decoding is compiled into every Windows build. Presence only:
# whether a GPU and a driver are there is the machine's business, the path
# being in the binary is the build's. It was missing from every x86_64 build
# up to v1.0.45 without anything saying so.
run_test "d3d12va" "-hide_banner -hwaccels | findstr d3d12va" "d3d12va"

# Additional format tests
run_test "libbluray" "-hide_banner -protocols | findstr bluray" "bluray"
run_test "libdvdread" "-hide_banner -version | findstr dvdread" "dvdread"
run_test "libcdio" "-hide_banner -version | findstr cdio" "cdio"
run_test "libfribidi" "-hide_banner -version | findstr fribidi" "fribidi"
run_test "libsrt" "-hide_banner -version | findstr srt" "srt"
run_test "libxml2" "-hide_banner -version | findstr xml" "xml"

# AV1 codec tests
run_test "libdav1d" "-hide_banner -decoders" "dav1d"
run_test "librav1e" "-hide_banner -encoders" "rav1e"

# Stemsplit filter
run_test "stemsplit" "-hide_banner -filters | findstr stemsplit" "stemsplit"

# ggml CPU variant dispatcher: the baseline/nonsense override guarantee always
# runs; the full variant-selection check runs only when a stemsplit model is
# available (see lib/cpu-variant.ps1) -- real CI has no model, so it SKIPs
# with a reason there rather than faking a pass.
run_custom_test "cpu_variant" { Test-CpuVariant -FFmpegExe "$Workspace\ffmpeg.exe" -Platform $Platform }

# whisper filter options (#112). Needs ggml-base.en.bin and jfk.wav (see
# lib/whisper.ps1); without them both skip with a reason. The defaults check
# also needs a v1.0.44 ffmpeg.exe in WHISPER_TEST_REFERENCE_FFMPEG.
run_custom_test "whisper_options" { Test-WhisperOptions -FFmpegExe "$Workspace\ffmpeg.exe" -Platform $Platform }
run_custom_test "whisper_defaults" { Test-WhisperDefaultsUnchanged -FFmpegExe "$Workspace\ffmpeg.exe" -Platform $Platform }
# language=eval and language=lock, the two values FFmpeg 9.1 added.
run_custom_test "whisper_language_modes" { Test-WhisperLanguageModes -FFmpegExe "$Workspace\ffmpeg.exe" -Platform $Platform }
# #113 dtw on very short windows, #114 one model load per run, #115 VAD
# threads (the last also needs ggml-silero-v5.1.2.bin in WHISPER_TEST_VAD_MODEL).
run_custom_test "whisper_dtw_short" { Test-WhisperDtwShortWindow -FFmpegExe "$Workspace\ffmpeg.exe" -Platform $Platform }
run_custom_test "whisper_load_once" { Test-WhisperModelLoadedOnce -FFmpegExe "$Workspace\ffmpeg.exe" -Platform $Platform }
run_custom_test "whisper_threads" { Test-WhisperDefaultThreads -FFmpegExe "$Workspace\ffmpeg.exe" -Platform $Platform }
run_custom_test "whisper_vad_threads" { Test-WhisperVadThreads -FFmpegExe "$Workspace\ffmpeg.exe" -Platform $Platform }
# #119 segments and words end inside their window (also needs the VAD model).
run_custom_test "whisper_segment_ends" { Test-WhisperSegmentEnds -FFmpegExe "$Workspace\ffmpeg.exe" -Platform $Platform }

# stemsplit release gates (lib/stemsplit.ps1, through Git Bash; 1.1.0's
# three, with 1.2.0's use_gpu=auto runs in the clean-exit loop): the
# stemsplit tag's own suite with the tiny RoFormer models, 20/20 clean exits,
# and Spleeter stems byte-identical with the previous release. They need the
# assets tests/lib/stemsplit-assets.sh fetches (STEMSPLIT_ASSETS_DIR, or a
# stemsplit-assets\ directory next to the binary); without them, or without
# Git Bash, all three skip with a reason. On windows-aarch64, which CI cannot
# execute, this is where they run.
run_custom_test "stemsplit_suite" { Test-StemsplitSuite -FFmpegExe "$Workspace\ffmpeg.exe" -Platform $Platform }
run_custom_test "stemsplit_clean_exit" { Test-StemsplitCleanExit -FFmpegExe "$Workspace\ffmpeg.exe" -Platform $Platform }
run_custom_test "stemsplit_spleeter_ab" { Test-StemsplitSpleeterAB -FFmpegExe "$Workspace\ffmpeg.exe" -Platform $Platform }

# lyricsalign (#126, lib/lyricsalign.ps1, through Git Bash): the filter is
# present, and with the assets tests/lib/lyricsalign-assets.sh fetches
# (LYRICSALIGN_ASSETS_DIR, or a lyricsalign-assets\ directory next to the
# binary) the real-model checks of lib/lyricsalign.sh. Without the assets, or
# without Git Bash, every check skips with a reason.
run_test "lyricsalign" "-hide_banner -filters | findstr lyricsalign" "lyricsalign"
# A plain script block, on purpose: run_custom_test invokes it at once, so $fn
# still holds this iteration's name. GetNewClosure() would run the block in a
# module of its own, where the dot-sourced Test-Lyricsalign is not visible once
# tests.ps1 is itself called from verify-rc.ps1 (the RC verify path): the RC
# verify of v1.0.46-rc on windows-x86_64 died on exactly that.
foreach ($fn in (Get-LyricsalignFunctions)) {
    $label = $fn -replace '^test_', ''
    run_custom_test $label { Test-Lyricsalign -Function $fn -FFmpegExe "$Workspace\ffmpeg.exe" -Platform $Platform }
}

# upscale (#107, lib/upscale.ps1, through Git Bash): the filter is present,
# and with the assets tests/lib/upscale-assets.sh fetches (UPSCALE_ASSETS_DIR,
# or an upscale-assets\ directory next to the binary) the released filter's
# own tests run against this binary, on the CPU. Without the assets, or
# without Git Bash, the suite skips with a reason.
run_test "upscale" "-hide_banner -filters | findstr upscale" "upscale"
run_custom_test "upscale_suite" { Test-UpscaleSuite -FFmpegExe "$Workspace\ffmpeg.exe" -Platform $Platform }

# Beat detection: a 174 BPM click track must come back as 174, not as the
# 116 the old tempo prior turned it into (nomercy-ffmpeg issue #57).
run_test "beatdetect" "-f lavfi -i `"aevalsrc=(sin(2*PI*1200*t)*exp(-45*mod(t\,60/174))+0.9*sin(2*PI*70*t)*exp(-18*mod(t\,60/174)))*0.7:s=44100:d=20`" -af beatdetect -f null -" "lavfi.beatdetect.bpm=17"

# OCR subtitle encoder
run_test "ocr_subtitle" "-hide_banner -encoders" "ocr_subtitle"

# Print summary
Write-Host ([string]::new('-', $TOTAL_WIDTH_TEXT))
text_with_padding "📊 Summary:" ""
text_with_padding "Passed tests:" "$script:PASSED_TESTS"
text_with_padding "Skipped tests:" "$script:SKIPPED_TESTS"
text_with_padding "Failed tests:" "$script:FAILED_TESTS"
text_with_padding "Total tests:" "$script:TOTAL_TESTS"
Write-Host ([string]::new('-', $TOTAL_WIDTH_TEXT))
Write-Host ""

if ($JsonReport) {
    Report-Write -Path $JsonReport -Binary "$Workspace\ffmpeg.exe"
    Write-Host "📄 Report written to $JsonReport"
}

Remove-Item -Recurse -Force -Path $TestRoot -ErrorAction SilentlyContinue

# Exit with failure if any tests failed
if ($FAILED_TESTS -gt 0) {
    exit $FAILED_TESTS
}
exit 0
