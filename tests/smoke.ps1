# Minimal CI smoke gate for Windows: assert ffmpeg.exe/ffprobe.exe run, report
# the expected version, and exit cleanly. NOT the full codec suite (tests.ps1).
#
# Cross-exec note (mirrors the same handling in smoke.sh): windows-aarch64 is
# built for ARM64, and the windows-latest runner is x64. Windows-on-ARM can run
# x64 binaries through emulation, but not the reverse, so an ARM64 PE cannot be
# executed here at all. For those platforms we never execute — we validate the
# PE header (MZ/PE signatures + Machine field) instead, which also catches a
# mislabeled or truncated artifact. Native platforms are always executed, so a
# broken native binary can never slip through.
param(
    [Parameter(Mandatory = $true)][string]$Workspace,
    [Parameter(Mandatory = $true)][string]$ExpectedVersion,
    [string]$Platform = ''
)
$ErrorActionPreference = 'Stop'

# No platform given: take this machine's. An empty platform is nobody's
# platform, and the checks below would run as if for one.
if (-not $Platform) {
    $Platform = if ($env:PROCESSOR_ARCHITECTURE -eq 'ARM64') { 'windows-aarch64' } else { 'windows-x86_64' }
}

$HERE = Split-Path -Parent $PSCommandPath
. "$HERE/lib/cpu-variant.ps1"
. "$HERE/lib/stemsplit.ps1"
. "$HERE/lib/lyricsalign.ps1"
. "$HERE/lib/upscale.ps1"
. "$HERE/lib/jpegxl.ps1"
. "$HERE/lib/alpha-codecs.ps1"
. "$HERE/lib/autodir.ps1"
. "$HERE/lib/rubberband.ps1"
. "$HERE/lib/soxr.ps1"

function Fail($msg) { Write-Host "❌ $msg"; exit 1 }
function Note($msg) { Write-Host "ℹ️  $msg" }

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
#    regression. Test-CpuVariantDispatcherPresent searches the binary for the
#    literal env-var name instead (see its comment in lib/cpu-variant.ps1 for
#    why that's reliable even stripped, and the empirical before/after
#    counts). Skipped on darwin: it legitimately never contains that string
#    (darwin never reaches THIS script — it's routed to smoke.sh instead,
#    which has the identical check; this PowerShell copy only exists so the
#    shape matches smoke.sh, in case Windows ever gains a darwin-like fixed
#    build). It is a search over the file, not an execution, so unlike the
#    startup check below it also runs for windows-aarch64, which this x64
#    runner cannot execute at all — that platform has never actually been
#    executed by any CI runner here, so skipping this check for it would
#    leave it with zero automated dispatcher coverage, same reasoning as
#    smoke.sh's linux-aarch64/freebsd-x86_64 cross-exec platforms.
#
# 2. NOMERCY_GGML_CPU must never stop the binary from starting, unset, forced
#    to the platform baseline (old hardware keeps working), or forced to
#    garbage (a bad override can't brick a machine). Needs no model, so
#    unlike tests/tests.ps1's fuller, model-gated check (run manually, on
#    real hardware, with a real model) this runs on every CI build that can
#    actually execute the binary.
function Assert-CpuVariantDispatcherPresent($bin, $platform) {
    if (Test-CpuVariantIsDarwin $platform) {
        Note "$(Split-Path $bin -Leaf): $platform carries no ggml cpu dispatcher (fixed instruction level); dispatcher-presence check skipped"
        return
    }

    if (Test-CpuVariantDispatcherPresent -Bin $bin) {
        Write-Host "✅ $(Split-Path $bin -Leaf): carries the ggml cpu dispatcher (NOMERCY_GGML_CPU compiled in)"
    } else {
        Fail "$(Split-Path $bin -Leaf): does not carry the ggml cpu dispatcher (NOMERCY_GGML_CPU not found in the binary)"
    }
}

function Assert-CpuVariantStartup($bin, $platform) {
    if (Test-CpuVariantIsDarwin $platform) {
        Note "$(Split-Path $bin -Leaf): $platform carries no ggml cpu dispatcher (fixed instruction level); NOMERCY_GGML_CPU startup check skipped"
        return
    }

    $baseline = Get-CpuVariantBaseline $platform
    $result = Test-CpuVariantStartup -FFmpegExe $bin -Baseline $baseline
    if ($result.Ok) {
        Write-Host "✅ $(Split-Path $bin -Leaf): starts cleanly with NOMERCY_GGML_CPU unset, forced to baseline ($baseline), and forced to a nonsense value"
    } else {
        Write-Host $result.Output
        Fail "$(Split-Path $bin -Leaf): NOMERCY_GGML_CPU startup guarantee failed (baseline $baseline)"
    }
}

# Platforms whose binary is built for a different CPU arch than this runner and
# therefore cannot be executed on it. Maps platform to the expected PE Machine
# value. Keep in sync with the build matrix if another Windows arch is added.
function Get-CrossExecMachine($platform) {
    switch ($platform) {
        'windows-aarch64' { return 0xAA64 }  # IMAGE_FILE_MACHINE_ARM64
        default           { return $null }
    }
}

# Reads the COFF Machine field: e_lfanew is a 4-byte LE offset at 0x3C, the
# "PE\0\0" signature sits there, and Machine is the 2 bytes immediately after.
function Get-PeMachine($path) {
    $fs = [System.IO.File]::OpenRead($path)
    try {
        $br = New-Object System.IO.BinaryReader($fs)
        if ($fs.Length -lt 0x40) { return $null }
        $fs.Position = 0
        if ($br.ReadUInt16() -ne 0x5A4D) { return $null }   # 'MZ'
        $fs.Position = 0x3C
        $peOff = $br.ReadInt32()
        if ($peOff -le 0 -or ($peOff + 6) -gt $fs.Length) { return $null }
        $fs.Position = $peOff
        if ($br.ReadUInt32() -ne 0x00004550) { return $null }  # 'PE\0\0'
        return $br.ReadUInt16()
    } finally { $fs.Close() }
}

function Assert-PeMachine($bin, $expected) {
    $got = Get-PeMachine $bin
    if ($null -eq $got) { Fail "$(Split-Path $bin -Leaf): not a valid PE image" }
    if ($got -ne $expected) {
        Fail ("{0}: PE machine=0x{1:X4}, expected 0x{2:X4}" -f (Split-Path $bin -Leaf), $got, $expected)
    }
}

# ggml Metal GPU backend, mirroring Assert-VulkanBackendPresent above. No
# platform this script's caller ever runs on (windows-x86_64, windows-aarch64)
# is a Mac, so Test-MetalPlatformHasBackend is always false in
# practice here and this always reports the skip note - kept in full anyway,
# the same reason Assert-VulkanBackendPresent above is, so the .ps1 and .sh
# sides stay easy to diff. Unlike Vulkan there is no startup half to add:
# nothing in this repo's own CI proves Metal actually runs (only the owner's
# Apple Silicon Mac can, via tools/metal/verify-on-mac.sh), so both checks are
# pure string searches over the artifact.
function Assert-MetalBackendPresent($bin, $platform) {
    if (-not (Test-MetalPlatformHasBackend $platform)) {
        Note "$(Split-Path $bin -Leaf): $platform carries no Metal by design (the two Mac builds only); check skipped"
        return
    }

    if (Test-MetalBackendPresent -Bin $bin) {
        Write-Host "✅ $(Split-Path $bin -Leaf): ggml Metal backend is linked in (embedded shader library present)"
    } else {
        Fail "$(Split-Path $bin -Leaf): does not carry the ggml Metal backend (or its embedded shader library)"
    }

    if (Test-MetalMetadataIsMtl -Bin $bin) {
        Write-Host "✅ $(Split-Path $bin -Leaf): backend metadata name 'MTL' is present"
    } else {
        Fail "$(Split-Path $bin -Leaf): does not carry the 'MTL' backend metadata string"
    }
}

$ffmpeg  = Join-Path $Workspace 'ffmpeg.exe'
$ffprobe = Join-Path $Workspace 'ffprobe.exe'

if (-not (Test-Path $ffmpeg))  { Fail "ffmpeg.exe not found at $ffmpeg" }
if (-not (Test-Path $ffprobe)) { Fail "ffprobe.exe not found at $ffprobe" }
if ((Get-Item $ffmpeg).Length  -eq 0) { Fail 'ffmpeg.exe is empty' }

# espeak-ng's data (#126) ships next to the binary in every platform archive;
# the lyricsalign filter reads it from there by default. A file check, so it
# runs for windows-aarch64 too.
foreach ($f in @('phontab', 'phonindex', 'phondata', 'intonations', 'en_dict', 'nl_dict', 'lang/gmw/en-US')) {
    if (-not (Test-Path (Join-Path $Workspace "espeak-ng-data/$f"))) { Fail "espeak-ng-data/$f is missing from the archive (lyricsalign needs it)" }
}
Write-Host "✅ espeak-ng-data is in the archive ($((Get-ChildItem (Join-Path $Workspace 'espeak-ng-data') -Filter '*_dict').Count) dictionaries)"
if ((Get-Item $ffprobe).Length -eq 0) { Fail 'ffprobe.exe is empty' }

# ggml Vulkan GPU backend, mirroring smoke.sh. The presence checks are string
# searches over the file, so they run for windows-aarch64 too - the platform
# no runner here can execute and therefore the one with the least other
# evidence behind it.
function Assert-VulkanBackendPresent($bin, $platform) {
    if (-not (Test-VulkanPlatformHasBackend $platform)) {
        Note "$(Split-Path $bin -Leaf): $platform carries no Vulkan by design; check skipped"
        return
    }

    if (Test-VulkanBackendPresent -Bin $bin) {
        Write-Host "✅ $(Split-Path $bin -Leaf): ggml Vulkan backend and loader shim are both linked in"
    } else {
        Fail "$(Split-Path $bin -Leaf): does not carry the ggml Vulkan backend (or the loader shim it needs)"
    }

    # Asserted in BOTH directions. On Windows the guard must be absent, and an
    # assertion that only ever checks for presence would pass a Windows build
    # that had wrongly acquired it.
    if (Test-VulkanPlatformHasGuard $platform) {
        if (-not (Test-VulkanGuardPresent -Bin $bin)) {
            Fail "$(Split-Path $bin -Leaf): the ICD guard is missing from $platform, which needs it"
        }
        $verdicts = Test-VulkanGuardVocabularyIntact -Bin $bin
        if (-not $verdicts.Ok) {
            Write-Host $verdicts.Output
            Fail "$(Split-Path $bin -Leaf): the ICD guard's verdict vocabulary has been lost on $platform"
        }
        Write-Host "✅ $(Split-Path $bin -Leaf): ICD guard present, and all four verdict messages plus both escape hatches survive in the binary"
    } else {
        if (Test-VulkanGuardPresent -Bin $bin) {
            Fail "$(Split-Path $bin -Leaf): the ICD guard is compiled into $platform, which must not have it"
        }
        Write-Host "✅ $(Split-Path $bin -Leaf): ICD guard correctly absent on $platform"
    }
}

# stemsplit's support statement must name the backends use_gpu=auto may take
# on THIS build: 'vulkan.' where ggml-vulkan is linked in, 'none.' elsewhere.
# Baked in at compile time from GGML_USE_VULKAN in whisper.pc's Cflags, and
# the filter trusts it: a Vulkan build that says 'none.' never takes a GPU
# under auto. A string search, so it runs for windows-aarch64 too.
function Assert-StemsplitAutoBackends($bin, $platform) {
    $expected = Get-StemsplitAutoBackendsExpected $platform
    if (Test-StemsplitAutoBackendsAnnounced -Bin $bin -List $expected) {
        Write-Host "✅ $(Split-Path $bin -Leaf): stemsplit's support statement enables '$expected' for use_gpu=auto on $platform"
    } else {
        Fail "$(Split-Path $bin -Leaf): stemsplit's support statement must end 'Backends enabled for use_gpu=auto: $expected.' on $platform (GGML_USE_VULKAN in whisper.pc's Cflags decides it)"
    }
}

# Nothing may regress for a user without a GPU - the constraint that outranks
# every performance goal on this branch. A CI runner has no GPU.
function Assert-VulkanStartup($bin, $platform) {
    if (-not (Test-VulkanPlatformHasBackend $platform)) {
        Note "$(Split-Path $bin -Leaf): $platform carries no Vulkan; startup check skipped"
        return
    }
    $result = Test-VulkanStartup -FFmpegExe $bin
    if ($result.Ok) {
        if ($result.Output) { Write-Host $result.Output }
        Write-Host "✅ $(Split-Path $bin -Leaf): a ggml filter initialises and returns with no driver, with the loader pointed at nothing, and with the GPU switched off"
    } elseif ($result.Crash) {
        Write-Host $result.Output
        Fail "$(Split-Path $bin -Leaf): crashes or times out initialising a ggml filter on a machine with no usable GPU driver"
    } else {
        Write-Host $result.Output
        Note "$(Split-Path $bin -Leaf): could not instantiate a ggml filter on this build - the no-GPU guarantee is NOT asserted here"
    }
}

# Runs regardless of whether this runner can execute the binary at all — see
# the comment on Assert-CpuVariantDispatcherPresent above for why it has to
# come before the cross-exec early-return, not after it.
Assert-CpuVariantDispatcherPresent $ffmpeg $Platform
Assert-VulkanBackendPresent $ffmpeg $Platform
Assert-StemsplitAutoBackends $ffmpeg $Platform
Assert-MetalBackendPresent $ffmpeg $Platform

# Cross-exec platforms: never execute — validate PE headers and stop here.
$machine = Get-CrossExecMachine $Platform
if ($null -ne $machine) {
    Assert-PeMachine $ffmpeg  $machine
    Assert-PeMachine $ffprobe $machine
    Note ("Cross-exec ({0}): binaries cannot run on this x64 runner — validated PE headers instead (machine=0x{1:X4})." -f $Platform, $machine)
    Write-Host '✅ Smoke (presence + PE header) passed for cross-exec binaries.'
    exit 0
}

function Assert-Version($bin, $banner) {
    $out = & $bin -version 2>&1 | Out-String
    if ($LASTEXITCODE -ne 0) { Write-Host $out; Fail "$bin -version exited $LASTEXITCODE" }
    if ($out -notmatch [regex]::Escape($banner)) { Write-Host $out; Fail "missing '$banner' banner" }
    if ($out -notmatch [regex]::Escape($ExpectedVersion)) { Write-Host $out; Fail "expected version $ExpectedVersion not found" }
    Write-Host "✅ $(Split-Path $bin -Leaf) reports version $ExpectedVersion and exits 0"
}

Assert-Version $ffmpeg  'ffmpeg version'
Assert-Version $ffprobe 'ffprobe version'

foreach ($mode in @('still', 'animated', 'defaults')) {
    $result = Test-JpegXL -FFmpegExe $ffmpeg -Animated:($mode -eq 'animated') -DefaultSettings:($mode -eq 'defaults')
    if ($result.Status -ne 'Pass') { Write-Host $result.Output; Fail $result.Reason }
    Write-Host "✅ $($result.Output)"
}

foreach ($codec in @('hap', 'liboapv')) {
    $result = Test-AlphaCodec -FFmpegExe $ffmpeg -Codec $codec
    if ($result.Status -ne 'Pass') { Write-Host $result.Output; Fail $result.Reason }
    Write-Host "✅ $($result.Output)"
}

# rubberband (both engines, exact length, no start delay) and libsoxr:
# measured, not only listed.
$audioChecks = @(
    { Test-Rubberband -FFmpegExe $ffmpeg -Engine faster -Tempo 2 },
    { Test-Rubberband -FFmpegExe $ffmpeg -Engine faster -Pitch 0.5 },
    { Test-Rubberband -FFmpegExe $ffmpeg -Engine finer -Tempo 1.05 },
    { Test-Rubberband -FFmpegExe $ffmpeg -Engine finer -Pitch 2 },
    { Test-RubberbandEnginesDiffer -FFmpegExe $ffmpeg },
    { Test-Soxr -FFmpegExe $ffmpeg }
)
foreach ($check in $audioChecks) {
    $result = & $check
    if ($result.Status -ne 'Pass') { Write-Host $result.Output; Fail $result.Reason }
    Write-Host "✅ $($result.Output)"
}

# Auto-created output folders (#134): mp4, mov, webm, mkv, audio, segment,
# tee, hls, image2, spritevtt, chapters_vtt and a file: output, each into its
# own missing folder, the files outside the file protocol (two-pass logs,
# -report, -vstats_file, filter stats files), plus pipe:1, a missing input and
# a missing filter file that must create none.
# Asserts the files, not the log. tests/lib/autodir.ps1 skips when an encoder
# or muxer is missing, but every release build carries libvpx, spritevtt and
# chapters_vtt, so here a skip is a failure (tests.ps1 keeps the skip).
foreach ($mode in (Get-AutoDirModes)) {
    $result = Test-AutoDir -FFmpegExe $ffmpeg -Mode $mode
    switch ($result.Status) {
        'Pass' { Write-Host "✅ Auto-created output folders: $($result.Output)" }
        'Skip' { Write-Host $result.Output; Fail "Auto-created output folders (${mode}): skipped on a release build: $($result.Reason)" }
        default { Write-Host $result.Output; Fail "Auto-created output folders (${mode}): $($result.Reason)" }
    }
}

# Needs to actually execute the binary, so only reachable here, past the
# cross-exec early-return.
Assert-CpuVariantStartup $ffmpeg $Platform
Assert-VulkanStartup $ffmpeg $Platform

# trailingsilence: assert it reports a real value on a generated fixture, not
# just that the command exited 0. 6s of tone padded with 5s of silence,
# trimmed to 11s, must detect the tail at the filter's own default duration=2
# threshold. -nostats (not -v error): ametadata's mode=print writes at
# AV_LOG_INFO, which -v error would silence along with everything else.
#
# $ErrorActionPreference = 'Stop' is set at the top of this script, and on
# Windows PowerShell 5.1 (not pwsh 7) a native command's stderr, once merged
# with 2>&1, is delivered as terminating ErrorRecords under that preference —
# the very first stderr line (ffmpeg logs its stream mapping there) aborts
# the script before the output can be captured. Scope the preference down to
# 'Continue' for just this call so the merged stream is plain text instead.
$prevEap = $ErrorActionPreference
$ErrorActionPreference = 'Continue'
$tsRaw = & $ffmpeg -hide_banner -nostats -f lavfi -i "sine=frequency=440:duration=6" `
    -af "apad=pad_dur=5,atrim=end=11,trailingsilence,ametadata=mode=print" -f null - 2>&1 | Out-String
$ErrorActionPreference = $prevEap

$tsMatches = [regex]::Matches($tsRaw, 'lavfi\.trailingsilence\.detected=(\S+)')
$tsOut = ''
if ($tsMatches.Count -gt 0) { $tsOut = $tsMatches[$tsMatches.Count - 1].Groups[1].Value }
# Guard the extraction itself: an empty string must fail loudly here, not
# compare quietly false against '1' a few lines down.
if ([string]::IsNullOrEmpty($tsOut)) { Fail 'trailingsilence: empty metadata extraction' }
if ($tsOut -ne '1') { Fail "trailingsilence did not detect the tail (got '$tsOut')" }
Write-Host "✅ trailingsilence detected the padded tail (detected=$tsOut)"

# libvmaf with no model option must load its built-in default model
# (vmaf_v0.6.1) and print a score. A build without the compiled-in models
# still has the filter: assert the score line, not the exit code. Every
# release build carries libvmaf, so a missing filter fails here too. INFO
# level because the score is logged at AV_LOG_INFO.
$prevEap = $ErrorActionPreference
$ErrorActionPreference = 'Continue'
$vmafOut = & $ffmpeg -hide_banner -nostats -loglevel info -f lavfi -i "testsrc=d=0.5:size=128x72:rate=10" `
    -lavfi "split[a][b];[a][b]libvmaf" -f null - 2>&1 | Out-String
$ErrorActionPreference = $prevEap
$vmafMatch = [regex]::Match($vmafOut, 'VMAF score: [0-9]+(\.[0-9]+)?')
if (-not $vmafMatch.Success) {
    Write-Host $vmafOut
    Fail 'libvmaf did not print a VMAF score with its built-in default model (vmaf_v0.6.1)'
}
Write-Host "✅ libvmaf loads its built-in default model (vmaf_v0.6.1): $($vmafMatch.Value)"

# stemsplit release gates, 1.1.0's three plus 1.2.0's use_gpu=auto runs in
# the clean-exit loop (contract §7 rule 7 and §8; the design is
# docs/superpowers/specs/2026-10-31-stemsplit-1.1.0-ci-gates-design.md), the
# same three checks smoke.sh runs, through lib/stemsplit.ps1. They need the
# assets tests/lib/stemsplit-assets.sh fetches, which the workflow provides
# here, and STEMSPLIT_TEST_REQUIRED=1 there turns a skip into a failure: a
# fetch that quietly stopped supplying an asset must not leave these
# "passing" by never running.
function Invoke-StemsplitCheck($name, [scriptblock]$block) {
    $r = & $block
    switch ($r.Status) {
        'Pass' {
            ($r.Output -split "`r?`n" | Where-Object { $_ }) | ForEach-Object { Write-Host "   $_" }
            Write-Host "✅ $name"
        }
        'Skip' {
            if ($env:STEMSPLIT_TEST_REQUIRED -eq '1') { Write-Host $r.Output; Fail "${name}: skipped, but STEMSPLIT_TEST_REQUIRED=1" }
            Note "${name}: $($r.Reason)"
        }
        default {
            Write-Host $r.Output
            Fail "${name}: $($r.Reason)"
        }
    }
}
Invoke-StemsplitCheck 'stemsplit suite (the pinned tag) with the tiny RoFormer models and Spleeter' { Test-StemsplitSuite -FFmpegExe $ffmpeg -Platform $Platform }
Invoke-StemsplitCheck 'stemsplit 20/20 clean exits, Spleeter and RoFormer, and RoFormer under use_gpu=auto' { Test-StemsplitCleanExit -FFmpegExe $ffmpeg -Platform $Platform }
Invoke-StemsplitCheck 'stemsplit Spleeter stems byte-identical with the previous release' { Test-StemsplitSpleeterAB -FFmpegExe $ffmpeg -Platform $Platform }

# lyricsalign (#126): the real-model checks of tests/lib/lyricsalign.sh
# through lib/lyricsalign.ps1, the same shape as the stemsplit checks. CI
# fetches the assets on Linux only, so here they skip with a reason unless
# LYRICSALIGN_ASSETS_DIR is set; LYRICSALIGN_TEST_REQUIRED=1 turns a skip
# into a failure where a workflow does provide them.
function Invoke-LyricsalignCheck($name, $fn) {
    $r = Test-Lyricsalign -Function $fn -FFmpegExe $ffmpeg -Platform $Platform
    switch ($r.Status) {
        'Pass' {
            ($r.Output -split "`r?`n" | Where-Object { $_ }) | ForEach-Object { Write-Host "   $_" }
            Write-Host "✅ $name"
        }
        'Skip' {
            # Two checks may skip even when the assets are required: the GPU
            # check (only on a GPU runner) and the write-error check, which
            # needs /dev/full and so can never run on Windows.
            if ($env:LYRICSALIGN_TEST_REQUIRED -eq '1' -and $fn -notin @('test_lyricsalign_gpu', 'test_lyricsalign_write_error')) { Write-Host $r.Output; Fail "${name}: skipped, but LYRICSALIGN_TEST_REQUIRED=1" }
            Note "${name}: $($r.Reason)"
        }
        default {
            Write-Host $r.Output
            Fail "${name}: $($r.Reason)"
        }
    }
}
foreach ($fn in (Get-LyricsalignFunctions)) { Invoke-LyricsalignCheck "lyricsalign $($fn -replace '^test_lyricsalign_', '' -replace '_', ' ')" $fn }

# upscale (#107): the released filter's own tests against this binary, on the
# CPU, through lib/upscale.ps1. The same shape as the stemsplit checks: the
# workflow fetches the assets (tests/lib/upscale-assets.sh) where this runner
# can execute the binary, and UPSCALE_TEST_REQUIRED=1 there turns a skip into
# a failure.
$r = Test-UpscaleSuite -FFmpegExe $ffmpeg -Platform $Platform
$name = 'upscale: the released filter''s own tests, every model against PyTorch''s pictures'
switch ($r.Status) {
    'Pass' {
        ($r.Output -split "`r?`n" | Where-Object { $_ }) | ForEach-Object { Write-Host "   $_" }
        Write-Host "✅ $name"
    }
    'Skip' {
        if ($env:UPSCALE_TEST_REQUIRED -eq '1') { Write-Host $r.Output; Fail "${name}: skipped, but UPSCALE_TEST_REQUIRED=1" }
        Note "${name}: $($r.Reason)"
    }
    default {
        Write-Host $r.Output
        Fail "${name}: $($r.Reason)"
    }
}

Write-Host '✅ Smoke test passed.'
exit 0
