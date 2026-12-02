# Real-model tests for the whisper filter options of issue #112.
# Mirrors tests/lib/whisper.sh check for check -- see that file for the
# reasoning behind each one. Kept in lockstep with the bash version.
#
#   Test-WhisperOptions          the new options do what they say
#   Test-WhisperDefaultsUnchanged without them, output is that of a reference
#                                 build (v1.0.44), byte for byte once its
#                                 segment ends are bounded to their window (#119)
#   Test-WhisperSegmentEnds      segments and words end inside the window
#                                 that produced them (#119)
#
# Inputs: WHISPER_TEST_MODEL (ggml-base.en.bin), WHISPER_TEST_AUDIO (jfk.wav)
# and, for the defaults check, WHISPER_TEST_REFERENCE_FFMPEG (a v1.0.44
# ffmpeg.exe). Unset, ggml-base.en.bin and jfk.wav next to the binary are
# used if present; otherwise both tests skip with a reason.
#
# ffmpeg runs through System.Diagnostics.Process, not `& ffmpeg > file`:
# PowerShell re-encodes redirected native output line by line (UTF-16 on
# Windows PowerShell 5.1), which would make every byte comparison here
# meaningless. Works on Windows PowerShell 5.1 and pwsh 7.

function Get-WhisperTestInputs {
    param([string]$FFmpegExe)
    $binDir = Split-Path -Parent $FFmpegExe
    $model = $env:WHISPER_TEST_MODEL
    $audio = $env:WHISPER_TEST_AUDIO
    if (-not $model -and (Test-Path (Join-Path $binDir 'ggml-base.en.bin'))) { $model = Join-Path $binDir 'ggml-base.en.bin' }
    if (-not $audio -and (Test-Path (Join-Path $binDir 'jfk.wav'))) { $audio = Join-Path $binDir 'jfk.wav' }
    if (-not $model -or -not (Test-Path $model) -or -not $audio -or -not (Test-Path $audio)) {
        return $null
    }
    return @{ Model = (Resolve-Path $model).Path; Audio = (Resolve-Path $audio).Path }
}

# A scratch directory with the model as model.bin. avfilter treats ':' as its
# option separator, so a drive letter in model= or prompt_file= breaks the
# filter description; running in here with leaf names avoids that.
function New-WhisperTestDir {
    param([string]$Model)
    $dir = Join-Path ([System.IO.Path]::GetTempPath()) ("nm-whisper-" + [guid]::NewGuid().ToString('N'))
    New-Item -ItemType Directory -Path $dir | Out-Null
    $target = Join-Path $dir 'model.bin'
    try {
        New-Item -ItemType HardLink -Path $target -Target $Model -ErrorAction Stop | Out-Null
    } catch {
        Copy-Item -Path $Model -Destination $target
    }
    return $dir
}

# Runs the filter over the clip, stdout to $OutFile as raw bytes, stderr to
# $ErrFile. CPU only, one filter thread, and the baseline ggml variant when
# $Ctx.Baseline is set (the defaults check).
#
# stdin is redirected and closed at once, and ffmpeg also gets -nostdin: on
# Windows PowerShell 5.1 started from another shell, an ffmpeg that inherited
# stdin sat for over ten minutes on a plain `-h filter=whisper` (seen while
# writing this file).
function Invoke-NativeToFiles {
    param(
        [string]$Exe,
        [string]$Arguments,
        [string]$WorkDir,
        [string]$OutFile,
        [string]$ErrFile,
        [string]$Baseline = ''
    )
    $psi = New-Object System.Diagnostics.ProcessStartInfo
    $psi.FileName = $Exe
    $psi.WorkingDirectory = $WorkDir
    $psi.Arguments = $Arguments
    $psi.UseShellExecute = $false
    $psi.RedirectStandardInput = $true
    $psi.RedirectStandardOutput = $true
    $psi.RedirectStandardError = $true
    if ($Baseline) { $psi.EnvironmentVariables['NOMERCY_GGML_CPU'] = $Baseline }
    $p = [System.Diagnostics.Process]::Start($psi)
    $p.StandardInput.Close()
    $errTask = $p.StandardError.ReadToEndAsync()
    $fs = [System.IO.File]::Create($OutFile)
    try { $p.StandardOutput.BaseStream.CopyTo($fs) } finally { $fs.Dispose() }
    $p.WaitForExit()
    [System.IO.File]::WriteAllText($ErrFile, $errTask.Result)
    return $p.ExitCode
}

function Invoke-WhisperRun {
    param(
        [string]$Exe,
        [hashtable]$Ctx,
        [string]$OutFile,
        [string]$ErrFile,
        [string]$Options
    )
    # $Ctx.Threads: '' leaves ffmpeg's default (every logical core, #115),
    # anything else is passed to -filter_threads; unset means 1.
    # $Ctx.LogLevel, when set, is passed as -loglevel.
    $threads = if ($Ctx.ContainsKey('Threads')) { $Ctx.Threads } else { '1' }
    $extra = ''
    if ($threads) { $extra += " -filter_threads $threads" }
    if ($Ctx.LogLevel) { $extra += " -loglevel $($Ctx.LogLevel)" }
    $arguments = ('-hide_banner -nostdin -nostats{2} -i "{0}" -af "whisper=model=model.bin:use_gpu=0:{1}" -f null -' -f $Ctx.Audio, $Options, $extra)
    return (Invoke-NativeToFiles -Exe $Exe -Arguments $arguments -WorkDir $Ctx.Dir -OutFile $OutFile -ErrFile $ErrFile -Baseline $Ctx.Baseline)
}

function Test-SameBytes {
    param([string]$A, [string]$B)
    return (Get-FileHash -Algorithm SHA256 $A).Hash -eq (Get-FileHash -Algorithm SHA256 $B).Hash
}

function Get-WhisperNormalized {
    param([string]$Text)
    return [regex]::Replace($Text.ToLowerInvariant(), '[^\w]+', '')
}

# Same rules as _whisper_check_json in whisper.sh. Returns '' when the file
# passes, otherwise the reason. $Mode is '' or 'words'; $NoDtwFile, when
# given, must have at least one word start that differs.
function Test-WhisperJson {
    param([string]$Path, [string]$Mode = '', [string]$NoDtwFile = '')

    function Read-Segments([string]$File) {
        $text = [System.IO.File]::ReadAllText($File, [System.Text.Encoding]::UTF8)
        $lines = @($text -split "`n" | Where-Object { $_ -ne '' })
        if ($lines.Count -eq 0) { throw "${File}: no output at all" }
        $objs = @()
        $i = 0
        foreach ($line in $lines) {
            $i++
            try { $objs += , ($line | ConvertFrom-Json) } catch { throw "${File}:${i}: not valid JSON: $line" }
        }
        if ($null -eq $objs[0].detected_language) { throw "${File}: first line is not the detected_language line" }
        if ($objs.Count -lt 2) { throw "${File}: no segments after the language line" }
        return , @($objs | Select-Object -Skip 1)
    }

    try {
        $segs = Read-Segments $Path
        $n = 0
        foreach ($s in $segs) {
            $n++
            foreach ($k in 'start', 'end', 'text', 'language') {
                if ($null -eq $s.$k) { return "${Path}: segment $n has no '$k'" }
            }
            # FFmpeg 9.1: every segment names the language whisper used for its window.
            if ([string]$s.language -cnotmatch '^[a-z]{2,3}$') { return "${Path}: segment ${n}: language is not a language code: $($s.language)" }
            if ($Mode -ne 'words') {
                if ($null -ne $s.words) { return "${Path}: segment $n has a words array nobody asked for" }
                continue
            }
            $w = @($s.words)
            if ($null -eq $s.words -or $w.Count -eq 0) { return "${Path}: segment $n has no words" }
            $prev = $null
            foreach ($x in $w) {
                if ($x.p -lt 0 -or $x.p -gt 1) { return "${Path}: segment ${n}: p out of range ($($x.p))" }
                if (-not ($s.start -le $x.start -and $x.start -le $x.end -and $x.end -le $s.end)) {
                    return "${Path}: segment ${n}: word '$($x.text)' [$($x.start), $($x.end)] outside [$($s.start), $($s.end)]"
                }
                if ($null -ne $prev -and $x.start -lt $prev) { return "${Path}: segment ${n}: word starts go backwards at '$($x.text)'" }
                $prev = $x.start
            }
            $joined = ($w | ForEach-Object { $_.text }) -join ' '
            if ((Get-WhisperNormalized $joined) -ne (Get-WhisperNormalized $s.text)) {
                return "${Path}: segment ${n}: words '$joined' do not make up text '$($s.text)'"
            }
        }
        if ($NoDtwFile) {
            $other = Read-Segments $NoDtwFile
            $a = ($segs | ForEach-Object { $_.words | ForEach-Object { $_.start } }) -join ','
            $b = ($other | ForEach-Object { $_.words | ForEach-Object { $_.start } }) -join ','
            if ($a -eq $b) { return "${Path}: every word start equals the run without DTW; DTW did not take effect" }
        }
    } catch {
        return $_.Exception.Message
    }
    return ''
}

function Test-WhisperOptions {
    param([string]$FFmpegExe, [string]$Platform)

    $lines = New-Object System.Collections.Generic.List[string]
    $inputs = Get-WhisperTestInputs -FFmpegExe $FFmpegExe
    if (-not $inputs) {
        return @{ Status = 'Skip'; Reason = 'no whisper model and clip in this environment (set WHISPER_TEST_MODEL to ggml-base.en.bin and WHISPER_TEST_AUDIO to jfk.wav)'; Output = '' }
    }
    $dir = New-WhisperTestDir -Model $inputs.Model
    # No forced variant here: the baseline is several times slower, and these
    # checks only compare runs of one binary. See _whisper_run in whisper.sh.
    $ctx = @{ Dir = $dir; Audio = $inputs.Audio; Baseline = '' }

    function Fail([string]$Reason) {
        $lines.Add("FAIL: $Reason")
        return @{ Status = 'Fail'; Reason = $Reason; Output = ($lines -join "`n") }
    }
    function F([string]$Name) { return (Join-Path $dir $Name) }
    function Run([string]$Out, [string]$Err, [string]$Opts) {
        return (Invoke-WhisperRun -Exe $FFmpegExe -Ctx $ctx -OutFile (F $Out) -ErrFile (F $Err) -Options $Opts)
    }
    function ErrHas([string]$Err, [string]$Pattern) {
        return [System.IO.File]::ReadAllText((F $Err)) -match $Pattern
    }

    try {
        $lines.Add("model: $($inputs.Model)")
        $lines.Add("audio: $($inputs.Audio)")

        # 1. Plain JSON.
        if ((Run 'plain.json' 'plain.err' 'format=json:destination=-') -ne 0) { return (Fail 'format=json run exited non-zero') }
        $why = Test-WhisperJson (F 'plain.json')
        if ($why) { return (Fail $why) }
        $lines.Add('plain json OK')

        # 2. -h filter=whisper lists the six options.
        $null = Invoke-NativeToFiles -Exe $FFmpegExe -Arguments '-hide_banner -nostdin -h filter=whisper' -WorkDir $dir -OutFile (F 'help.txt') -ErrFile (F 'help.err')
        $help = [System.IO.File]::ReadAllText((F 'help.txt'))
        foreach ($opt in 'dtw', 'word_timestamps', 'prompt', 'prompt_file', 'beam_size', 'best_of') {
            if ($help -notmatch "(?m)^ +$opt ") { return (Fail "-h filter=whisper does not list $opt") }
        }
        $lines.Add('-h filter=whisper lists all six options')

        # 3. A missing prompt_file fails and names the path.
        if ((Run 'x.out' 'missing.err' 'format=json:destination=-:prompt_file=no-such-prompt.txt') -eq 0) { return (Fail 'a missing prompt_file did not fail') }
        if (-not (ErrHas 'missing.err' 'no-such-prompt\.txt')) { return (Fail 'the prompt_file error does not name the path') }
        $lines.Add('missing prompt_file fails and names the path')

        # 4. prompt_file wins over prompt, and prompts do change the output.
        [System.IO.File]::WriteAllText((F 'prompt.txt'), "Hello Kennedy.`n")
        if ((Run 'both.json' 'both.err' 'format=json:destination=-:prompt=Zebra zebra zebra:prompt_file=prompt.txt') -ne 0) { return (Fail 'prompt + prompt_file run failed') }
        if ((Run 'file.json' 'file.err' 'format=json:destination=-:prompt=Hello Kennedy.') -ne 0) { return (Fail 'prompt run failed') }
        if ((Run 'zebra.json' 'zebra.err' 'format=json:destination=-:prompt=Zebra zebra zebra') -ne 0) { return (Fail 'prompt run failed') }
        if (-not (Test-SameBytes (F 'both.json') (F 'file.json'))) { return (Fail 'with both set, the output is not the prompt_file output') }
        if (Test-SameBytes (F 'both.json') (F 'zebra.json')) { return (Fail 'the two prompts give identical output, so this check cannot tell which one won') }
        if (-not (ErrHas 'both.err' 'using prompt_file')) { return (Fail 'no warning that prompt_file overrides prompt') }
        $lines.Add('prompt_file wins over prompt (and the prompts do change the output)')

        # 5. Beam search.
        if ((Run 'beam.json' 'beam.err' 'format=json:destination=-:beam_size=5:best_of=3') -ne 0) { return (Fail 'beam_size=5:best_of=3 failed') }
        $why = Test-WhisperJson (F 'beam.json')
        if ($why) { return (Fail $why) }
        if (Test-SameBytes (F 'beam.json') (F 'plain.json')) { return (Fail 'beam_size=5 gives the same output as greedy decoding; was it applied?') }
        if ((Run 'x.out' 'beam9.err' 'format=json:destination=-:beam_size=9') -eq 0 -or -not (ErrHas 'beam9.err' 'beam_size')) {
            return (Fail "beam_size=9 (above whisper.cpp's 8 decoders) was not rejected")
        }
        $lines.Add('beam search changes the output; beam_size above 8 is rejected')

        # 6. DTW really on; unknown and mismatched presets fail.
        if ((Run 'dtw.json' 'dtw.err' 'format=json:destination=-:dtw=base.en:word_timestamps=1') -ne 0) { return (Fail 'dtw=base.en:word_timestamps=1 failed') }
        if (-not (ErrHas 'dtw.err' 'DTW on \(preset base\.en\); flash attention turned off')) { return (Fail "no 'flash attention turned off' line with dtw=base.en") }
        if (ErrHas 'dtw.err' 'not supported with flash_attn') { return (Fail 'whisper.cpp still switched DTW off because of flash attention') }
        if ((Run 'x.out' 'bogus.err' 'format=json:destination=-:dtw=bogus') -eq 0 -or -not (ErrHas 'bogus.err' "Unknown dtw preset 'bogus'.*large\.v3\.turbo")) {
            return (Fail 'an unknown dtw preset did not fail with the list of presets')
        }
        foreach ($preset in 'base', 'large.v3') {
            if ((Run 'x.out' 'mis.err' "format=json:destination=-:dtw=$preset") -eq 0 -or -not (ErrHas 'mis.err' ("dtw=" + [regex]::Escape($preset) + " does not match this model"))) {
                return (Fail "dtw=$preset on base.en did not fail naming the preset")
            }
        }
        $lines.Add('DTW active with base.en; unknown and mismatched presets fail')

        # 7. Word timestamps without and with DTW.
        if ((Run 'words.json' 'words.err' 'format=json:destination=-:word_timestamps=1') -ne 0) { return (Fail 'word_timestamps=1 failed') }
        $why = Test-WhisperJson (F 'words.json') 'words'
        if ($why) { return (Fail $why) }
        $why = Test-WhisperJson (F 'dtw.json') 'words' (F 'words.json')
        if ($why) { return (Fail $why) }
        $lines.Add('word timestamps OK, and DTW changes the word starts')

        # 8. word_timestamps with format=srt warns and changes nothing.
        if ((Run 'a.srt' 'a.err' 'format=srt:destination=-:word_timestamps=1') -ne 0) { return (Fail 'srt run with word_timestamps failed') }
        if ((Run 'b.srt' 'b.err' 'format=srt:destination=-') -ne 0) { return (Fail 'srt run failed') }
        if ((Get-Item (F 'b.srt')).Length -eq 0) { return (Fail 'format=srt wrote nothing') }
        if (-not (ErrHas 'a.err' 'word_timestamps only applies to format=json')) { return (Fail 'no warning for word_timestamps with format=srt') }
        if (-not (Test-SameBytes (F 'a.srt') (F 'b.srt'))) { return (Fail 'word_timestamps changed the srt output') }
        $lines.Add('word_timestamps with format=srt warns and leaves the output alone')

        # 9. destination=- and an escaped pipe:1 write the same bytes.
        if ((Run 'pipe.json' 'pipe.err' 'format=json:destination=pipe\\:1') -ne 0) { return (Fail 'destination=pipe\:1 failed') }
        if ((Get-Item (F 'pipe.json')).Length -eq 0) { return (Fail 'destination=pipe\:1 wrote nothing') }
        if (-not (Test-SameBytes (F 'plain.json') (F 'pipe.json'))) { return (Fail 'destination=- and pipe\:1 differ') }
        $lines.Add('destination=- and destination=pipe\:1 give the same bytes')

        return @{ Status = 'Pass'; Reason = ''; Output = ($lines -join "`n") }
    } finally {
        Remove-Item -Recurse -Force -Path $dir -ErrorAction SilentlyContinue
    }
}

# #113: dtw on a window shorter than ~160 ms used to abort the process.
function Test-WhisperDtwShortWindow {
    param([string]$FFmpegExe, [string]$Platform)

    $inputs = Get-WhisperTestInputs -FFmpegExe $FFmpegExe
    if (-not $inputs) {
        return @{ Status = 'Skip'; Reason = 'no whisper model and clip in this environment (set WHISPER_TEST_MODEL to ggml-base.en.bin and WHISPER_TEST_AUDIO to jfk.wav)'; Output = '' }
    }
    $dir = New-WhisperTestDir -Model $inputs.Model
    $lines = New-Object System.Collections.Generic.List[string]
    try {
        # Same four cuts as whisper.sh; each aborted the unpatched build.
        foreach ($ss in '0.4', '2.0', '5.0', '8.6') {
            $short = Join-Path $dir 'short.wav'
            $cut = ('-hide_banner -nostdin -loglevel error -y -ss {0} -t 0.12 -i "{1}" -c:a pcm_s16le "{2}"' -f $ss, $inputs.Audio, $short)
            if ((Invoke-NativeToFiles -Exe $FFmpegExe -Arguments $cut -WorkDir $dir -OutFile (Join-Path $dir 'cut.out') -ErrFile (Join-Path $dir 'cut.err')) -ne 0) {
                return @{ Status = 'Fail'; Reason = "could not cut a 0.12 s clip at $ss s"; Output = ($lines -join "`n") }
            }
            $ctx = @{ Dir = $dir; Audio = $short; Baseline = '' }
            $out = Join-Path $dir 'short.json'
            $err = Join-Path $dir 'short.err'
            $code = Invoke-WhisperRun -Exe $FFmpegExe -Ctx $ctx -OutFile $out -ErrFile $err -Options 'format=json:destination=-:dtw=base.en:word_timestamps=1:queue=30'
            if ($code -ne 0) {
                return @{ Status = 'Fail'; Reason = "dtw on the 0.12 s window at $ss s exited $code"; Output = ($lines -join "`n") }
            }
            if ([System.IO.File]::ReadAllText($err) -notmatch 'run transcription at 0 ms, 1920/1920 samples') {
                return @{ Status = 'Fail'; Reason = "the cut at $ss s was never transcribed, so it proves nothing"; Output = ($lines -join "`n") }
            }
            foreach ($line in [System.IO.File]::ReadAllLines($out)) {
                if ($line.Trim()) {
                    try { $null = $line | ConvertFrom-Json } catch {
                        return @{ Status = 'Fail'; Reason = "cut at $ss s: a line is not valid JSON: $line"; Output = ($lines -join "`n") }
                    }
                }
            }
            $lines.Add("cut at $ss s: transcribed with dtw, exit 0")
        }
        return @{ Status = 'Pass'; Reason = ''; Output = ($lines -join "`n") }
    } finally {
        Remove-Item -Recurse -Force -Path $dir -ErrorAction SilentlyContinue
    }
}

# FFmpeg 9.1: language=eval and language=lock (see test_whisper_language_modes
# in whisper.sh for the reasoning behind each step).
function Test-WhisperLanguageModes {
    param([string]$FFmpegExe, [string]$Platform)

    $inputs = Get-WhisperTestInputs -FFmpegExe $FFmpegExe
    if (-not $inputs) {
        return @{ Status = 'Skip'; Reason = 'no whisper model and clip in this environment (set WHISPER_TEST_MODEL to ggml-base.en.bin and WHISPER_TEST_AUDIO to jfk.wav)'; Output = '' }
    }
    $dir = New-WhisperTestDir -Model $inputs.Model
    try {
        $ctx = @{ Dir = $dir; Audio = $inputs.Audio; Baseline = '' }
        $auto = Join-Path $dir 'auto.json'
        if ((Invoke-WhisperRun -Exe $FFmpegExe -Ctx $ctx -OutFile $auto -ErrFile (Join-Path $dir 'auto.err') -Options 'language=auto:format=json:destination=-') -ne 0) {
            return @{ Status = 'Fail'; Reason = 'the language=auto run failed'; Output = '' }
        }
        $why = Test-WhisperJson $auto
        if ($why) { return @{ Status = 'Fail'; Reason = $why; Output = '' } }
        foreach ($mode in 'eval', 'lock') {
            $out = Join-Path $dir "$mode.json"
            if ((Invoke-WhisperRun -Exe $FFmpegExe -Ctx $ctx -OutFile $out -ErrFile (Join-Path $dir "$mode.err") -Options "language=${mode}:format=json:destination=-") -ne 0) {
                return @{ Status = 'Fail'; Reason = "language=$mode is refused"; Output = '' }
            }
            if (-not (Test-SameBytes $auto $out)) {
                return @{ Status = 'Fail'; Reason = "language=$mode does not give the language=auto output on an English-only model"; Output = '' }
            }
        }
        $notes = @("language=eval and language=lock are accepted and give the language=auto output ($((Get-Item $auto).Length) bytes)")

        $nlErr = Join-Path $dir 'nl.err'
        if ((Invoke-WhisperRun -Exe $FFmpegExe -Ctx $ctx -OutFile (Join-Path $dir 'nl.json') -ErrFile $nlErr -Options 'language=nl:format=json:destination=-') -eq 0) {
            return @{ Status = 'Fail'; Reason = 'language=nl was accepted on an English-only model'; Output = '' }
        }
        if ([System.IO.File]::ReadAllText($nlErr) -notmatch 'requested but multilingual model not provided') {
            return @{ Status = 'Fail'; Reason = 'language=nl on an English-only model failed for another reason'; Output = '' }
        }
        $notes += 'a language code is still refused on an English-only model'

        $multi = $env:WHISPER_TEST_MULTILINGUAL_MODEL
        $beside = Join-Path (Split-Path -Parent $FFmpegExe) 'ggml-tiny.bin'
        if (-not $multi -and (Test-Path $beside)) { $multi = $beside }
        if (-not $multi -or -not (Test-Path $multi)) {
            $notes += 'note: no multilingual model (set WHISPER_TEST_MULTILINGUAL_MODEL to ggml-tiny.bin), so the lock itself was not checked'
            return @{ Status = 'Pass'; Reason = ''; Output = ($notes -join "`n") }
        }
        Copy-Item -Path (Resolve-Path $multi).Path -Destination (Join-Path $dir 'multi.bin')
        foreach ($mode in 'lock', 'eval') {
            $arguments = ('-hide_banner -nostdin -nostats -filter_threads 1 -i "{0}" -af "whisper=model=multi.bin:use_gpu=0:language={1}:format=json:destination=-" -f null -' -f $inputs.Audio, $mode)
            $code = Invoke-NativeToFiles -Exe $FFmpegExe -Arguments $arguments -WorkDir $dir -OutFile (Join-Path $dir "multi-$mode.json") -ErrFile (Join-Path $dir "multi-$mode.err")
            if ($code -ne 0) { return @{ Status = 'Fail'; Reason = "language=$mode failed on the multilingual model"; Output = '' } }
        }
        $lockLog = [System.IO.File]::ReadAllText((Join-Path $dir 'multi-lock.err'))
        $match = [regex]::Match($lockLog, 'Locked auto-detected language: ([a-z]+)')
        if (-not $match.Success) {
            return @{ Status = 'Fail'; Reason = 'language=lock did not say which language it locked on'; Output = '' }
        }
        $locked = $match.Groups[1].Value
        $first = @([System.IO.File]::ReadAllLines((Join-Path $dir 'multi-lock.json')))[0]
        if (-not $first.Contains(('"detected_language":"{0}"' -f $locked))) {
            return @{ Status = 'Fail'; Reason = "language=lock locked on '$locked', but the first JSON line names another language"; Output = $first }
        }
        if ([System.IO.File]::ReadAllText((Join-Path $dir 'multi-eval.err')) -match 'Locked auto-detected language') {
            return @{ Status = 'Fail'; Reason = 'language=eval locked the language'; Output = '' }
        }
        $notes += "language=lock locks on the detected language ($locked); language=eval does not lock"
        return @{ Status = 'Pass'; Reason = ''; Output = ($notes -join "`n") }
    } finally {
        Remove-Item -Recurse -Force -Path $dir -ErrorAction SilentlyContinue
    }
}

# #114: the model is loaded once per run, and a missing model still fails.
function Test-WhisperModelLoadedOnce {
    param([string]$FFmpegExe, [string]$Platform)

    $inputs = Get-WhisperTestInputs -FFmpegExe $FFmpegExe
    if (-not $inputs) {
        return @{ Status = 'Skip'; Reason = 'no whisper model and clip in this environment (set WHISPER_TEST_MODEL to ggml-base.en.bin and WHISPER_TEST_AUDIO to jfk.wav)'; Output = '' }
    }
    $dir = New-WhisperTestDir -Model $inputs.Model
    try {
        $ctx = @{ Dir = $dir; Audio = $inputs.Audio; Baseline = ''; LogLevel = 'debug' }
        $out = Join-Path $dir 'once.json'
        $err = Join-Path $dir 'once.err'
        if ((Invoke-WhisperRun -Exe $FFmpegExe -Ctx $ctx -OutFile $out -ErrFile $err -Options 'format=json:destination=-') -ne 0) {
            return @{ Status = 'Fail'; Reason = 'the debug-log run failed'; Output = '' }
        }
        $n = ([regex]::Matches([System.IO.File]::ReadAllText($err), 'loading model from')).Count
        if ($n -ne 1) {
            return @{ Status = 'Fail'; Reason = "the model was loaded $n time(s) in one run, expected exactly 1"; Output = '' }
        }
        $why = Test-WhisperJson $out
        if ($why) { return @{ Status = 'Fail'; Reason = $why; Output = '' } }

        $bad = ('-hide_banner -nostdin -nostats -i "{0}" -af "whisper=model=no-such-model.bin:use_gpu=0" -f null -' -f $inputs.Audio)
        $code = Invoke-NativeToFiles -Exe $FFmpegExe -Arguments $bad -WorkDir $dir -OutFile (Join-Path $dir 'bad.out') -ErrFile (Join-Path $dir 'bad.err')
        if ($code -eq 0) { return @{ Status = 'Fail'; Reason = 'a missing model did not fail the run'; Output = '' } }
        if ([System.IO.File]::ReadAllText((Join-Path $dir 'bad.err')) -notmatch 'Failed to initialize whisper context from model: no-such-model\.bin') {
            return @{ Status = 'Fail'; Reason = 'a missing model does not fail with the model path in the message'; Output = '' }
        }
        return @{ Status = 'Pass'; Reason = ''; Output = "the model is loaded once per run; a missing model fails (exit $code) and names the path" }
    } finally {
        Remove-Item -Recurse -Force -Path $dir -ErrorAction SilentlyContinue
    }
}

# #115, the root cause: threads=auto gives av_cpu_count() + 1 threads and one
# thread too many made whisper ~16x slower. The default must be no slower than
# one thread, with the same output. See test_whisper_default_threads.
function Test-WhisperDefaultThreads {
    param([string]$FFmpegExe, [string]$Platform)

    $inputs = Get-WhisperTestInputs -FFmpegExe $FFmpegExe
    if (-not $inputs) {
        return @{ Status = 'Skip'; Reason = 'no whisper model and clip in this environment (set WHISPER_TEST_MODEL to ggml-base.en.bin and WHISPER_TEST_AUDIO to jfk.wav)'; Output = '' }
    }
    $dir = New-WhisperTestDir -Model $inputs.Model
    try {
        $one = @{ Dir = $dir; Audio = $inputs.Audio; Baseline = ''; Threads = '1' }
        $auto = @{ Dir = $dir; Audio = $inputs.Audio; Baseline = ''; Threads = '' }
        $sw = [System.Diagnostics.Stopwatch]::StartNew()
        if ((Invoke-WhisperRun -Exe $FFmpegExe -Ctx $one -OutFile (Join-Path $dir 'one.json') -ErrFile (Join-Path $dir 'one.err') -Options 'format=json:destination=-') -ne 0) {
            return @{ Status = 'Fail'; Reason = 'the one-thread run failed'; Output = '' }
        }
        $t1 = $sw.ElapsedMilliseconds
        $sw.Restart()
        if ((Invoke-WhisperRun -Exe $FFmpegExe -Ctx $auto -OutFile (Join-Path $dir 'auto.json') -ErrFile (Join-Path $dir 'auto.err') -Options 'format=json:destination=-') -ne 0) {
            return @{ Status = 'Fail'; Reason = 'the default-thread run failed'; Output = '' }
        }
        $tn = $sw.ElapsedMilliseconds
        $msg = "one thread: $t1 ms, default threads: $tn ms"
        if ($tn -gt ([math]::Floor($t1 * 3 / 2) + 2000)) {
            return @{ Status = 'Fail'; Reason = "the default thread count is slower than one thread ($tn ms vs $t1 ms)"; Output = $msg }
        }
        if (-not (Test-SameBytes (Join-Path $dir 'one.json') (Join-Path $dir 'auto.json'))) {
            return @{ Status = 'Fail'; Reason = 'the output depends on the thread count'; Output = $msg }
        }

        # The rule: by default at most half the logical CPUs (half the
        # physical cores, D16); a thread count set on purpose is followed.
        $cpus = [Environment]::ProcessorCount
        $m = [regex]::Match([System.IO.File]::ReadAllText((Join-Path $dir 'auto.err')), 'whisper: (\d+) threads\.')
        if (-not $m.Success) { return @{ Status = 'Fail'; Reason = "no 'whisper: N threads.' line in the log"; Output = $msg } }
        $n = [int]$m.Groups[1].Value
        if ($n -lt 1 -or ($cpus -ge 2 -and $n -gt [math]::Floor($cpus / 2))) {
            return @{ Status = 'Fail'; Reason = "the default uses $n threads on $cpus CPUs; expected at most half"; Output = $msg }
        }
        $msg += "; default: $n thread(s) on $cpus CPU(s)"
        if ($cpus -ge 3) {
            $three = @{ Dir = $dir; Audio = $inputs.Audio; Baseline = ''; Threads = '3' }
            if ((Invoke-WhisperRun -Exe $FFmpegExe -Ctx $three -OutFile (Join-Path $dir 'three.json') -ErrFile (Join-Path $dir 'three.err') -Options 'format=json:destination=-') -ne 0) {
                return @{ Status = 'Fail'; Reason = 'the -filter_threads 3 run failed'; Output = $msg }
            }
            if ([System.IO.File]::ReadAllText((Join-Path $dir 'three.err')) -notmatch 'whisper: 3 threads\.') {
                return @{ Status = 'Fail'; Reason = '-filter_threads 3 was not followed'; Output = $msg }
            }
            $msg += '; -filter_threads 3 gives exactly 3'
        }
        return @{ Status = 'Pass'; Reason = ''; Output = $msg }
    } finally {
        Remove-Item -Recurse -Force -Path $dir -ErrorAction SilentlyContinue
    }
}

# #115: vad_model with the default thread count is not dramatically slower,
# and VAD output does not depend on the thread count.
function Test-WhisperVadThreads {
    param([string]$FFmpegExe, [string]$Platform)

    $inputs = Get-WhisperTestInputs -FFmpegExe $FFmpegExe
    if (-not $inputs) {
        return @{ Status = 'Skip'; Reason = 'no whisper model and clip in this environment (set WHISPER_TEST_MODEL to ggml-base.en.bin and WHISPER_TEST_AUDIO to jfk.wav)'; Output = '' }
    }
    $vad = $env:WHISPER_TEST_VAD_MODEL
    $nextTo = Join-Path (Split-Path -Parent $FFmpegExe) 'ggml-silero-v5.1.2.bin'
    if (-not $vad -and (Test-Path $nextTo)) { $vad = $nextTo }
    if (-not $vad -or -not (Test-Path $vad)) {
        return @{ Status = 'Skip'; Reason = 'no VAD model in this environment (set WHISPER_TEST_VAD_MODEL to ggml-silero-v5.1.2.bin)'; Output = '' }
    }
    $dir = New-WhisperTestDir -Model $inputs.Model
    $lines = New-Object System.Collections.Generic.List[string]
    try {
        Copy-Item -Path $vad -Destination (Join-Path $dir 'vad.bin')
        $default = @{ Dir = $dir; Audio = $inputs.Audio; Baseline = ''; Threads = '' }

        $sw = [System.Diagnostics.Stopwatch]::StartNew()
        if ((Invoke-WhisperRun -Exe $FFmpegExe -Ctx $default -OutFile (Join-Path $dir 'novad.json') -ErrFile (Join-Path $dir 'novad.err') -Options 'format=json:destination=-') -ne 0) {
            return @{ Status = 'Fail'; Reason = 'the run without VAD failed'; Output = '' }
        }
        $t0 = $sw.ElapsedMilliseconds
        $sw.Restart()
        if ((Invoke-WhisperRun -Exe $FFmpegExe -Ctx $default -OutFile (Join-Path $dir 'vad.json') -ErrFile (Join-Path $dir 'vad.err') -Options 'format=json:destination=-:vad_model=vad.bin') -ne 0) {
            return @{ Status = 'Fail'; Reason = 'the run with vad_model failed'; Output = '' }
        }
        $t1 = $sw.ElapsedMilliseconds
        if ([System.IO.File]::ReadAllText((Join-Path $dir 'vad.err')) -notmatch 'VAD detected') {
            return @{ Status = 'Fail'; Reason = 'VAD never ran, so the timing proves nothing'; Output = '' }
        }
        $why = Test-WhisperJson (Join-Path $dir 'vad.json')
        if ($why) { return @{ Status = 'Fail'; Reason = $why; Output = '' } }
        $lines.Add("default threads: $t0 ms without VAD, $t1 ms with VAD")
        if ($t1 -gt (3 * $t0 + 5000)) {
            return @{ Status = 'Fail'; Reason = "vad_model makes the run more than 3x slower ($t1 ms vs $t0 ms)"; Output = ($lines -join "`n") }
        }

        $one = @{ Dir = $dir; Audio = $inputs.Audio; Baseline = ''; Threads = '1' }
        if ((Invoke-WhisperRun -Exe $FFmpegExe -Ctx $one -OutFile (Join-Path $dir 'vad1.json') -ErrFile (Join-Path $dir 'vad1.err') -Options 'format=json:destination=-:vad_model=vad.bin') -ne 0) {
            return @{ Status = 'Fail'; Reason = 'the one-thread VAD run failed'; Output = ($lines -join "`n") }
        }
        if (-not (Test-SameBytes (Join-Path $dir 'vad.json') (Join-Path $dir 'vad1.json'))) {
            return @{ Status = 'Fail'; Reason = 'VAD output depends on the thread count'; Output = ($lines -join "`n") }
        }
        $lines.Add('VAD output is the same with one thread and with the default')
        return @{ Status = 'Pass'; Reason = ''; Output = ($lines -join "`n") }
    } finally {
        Remove-Item -Recurse -Force -Path $dir -ErrorAction SilentlyContinue
    }
}

# The windows a run transcribed, from the "run transcription at X ms, N/M
# samples" lines ffmpeg logs at the default level: X is where the window
# started and N the samples it held. In order, as @{ Start; End } in ms.
function Get-WhisperWindows {
    param([string]$ErrFile)
    $text = [System.IO.File]::ReadAllText($ErrFile)
    $wins = New-Object System.Collections.Generic.List[object]
    foreach ($m in [regex]::Matches($text, 'run transcription at (\d+) ms, (\d+)/\d+ samples')) {
        $s = [int64]$m.Groups[1].Value
        # Clamp: the end whisper.cpp gives a segment since v1.9.6, the window's
        # audio counted in its own 10 ms steps (see whisper.sh, _whisper_bound_reference).
        $n = [int64]$m.Groups[2].Value
        $wins.Add(@{ Start = $s; End = $s + [int64][math]::Floor($n * 1000 / 16000); Clamp = $s + [int64][math]::Floor($n * 100 / 16000) * 10 })
    }
    return ,$wins
}

# #119: every segment, and every word in it, ends inside the window that
# produced it (the last window starting at or before it). The windows are
# back to back, so this also puts the end before the next window's start and
# before the clip's end. Refuses to pass when no window is shorter than 30 s.
# Returns '' or the reason.
function Test-WhisperSegmentsInWindows {
    param([string]$JsonPath, [string]$ErrFile)
    $wins = Get-WhisperWindows -ErrFile $ErrFile
    if ($wins.Count -eq 0) { return "$ErrFile has no 'run transcription' lines, so the windows are unknown" }
    $shortest = ($wins | ForEach-Object { $_.End - $_.Start } | Measure-Object -Minimum).Minimum
    if ($shortest -ge 30000) { return 'every window is 30 s or longer; nothing here can show a segment running past its window' }
    $lines = @([System.IO.File]::ReadAllText($JsonPath) -split "`n" | Where-Object { $_ })
    $segs = @($lines | Select-Object -Skip 1 | ForEach-Object { $_ | ConvertFrom-Json })
    if ($segs.Count -eq 0) { return "$JsonPath has no segments" }
    $prevEnd = $null
    $atEdge = 0
    $n = 0
    foreach ($s in $segs) {
        $n++
        $w = @($wins | Where-Object { $_.Start -le $s.start })
        if ($w.Count -eq 0) { return "segment $n starts at $($s.start) ms, before the first window" }
        $ws = $w[-1].Start
        $we = $w[-1].End
        if ($s.end -gt $we) { return "segment $n ends at $($s.end) ms, past its window [$ws, $we] (#119): '$($s.text)'" }
        if ($null -ne $prevEnd -and $s.start -lt $prevEnd) { return "segment $n starts at $($s.start) ms, before the previous one ended at ${prevEnd}: the segments overlap (#119)" }
        foreach ($x in @($s.words)) {
            if ($x.end -gt $we) { return "segment ${n}: word '$($x.text)' ends at $($x.end) ms, past the window's end $we (#119)" }
        }
        if ($s.end -eq $we) { $atEdge++ }
        $prevEnd = $s.end
    }
    Write-Verbose "${JsonPath}: $($segs.Count) segment(s) inside their $($wins.Count) window(s) (shortest $shortest ms), $atEdge ending exactly at a window's end"
    return ''
}

# The reference build (v1.0.44) lets a segment run past its window's audio
# (#119); this build bounds it. For the defaults comparison the reference's
# output is bounded the same way, from the windows the run under test
# logged: a segment's end becomes its window's end when it lay past it, and
# a segment that starts in the padding is left out (this build drops it).
# Everything else is kept byte for byte. Returns @{ Reason; Note }: Reason
# is '' on success, Note says what was bounded.
function Get-WhisperBoundedReference {
    param([string]$Src, [string]$Fmt, [string]$NewErr, [string]$RefErr, [string]$Dst)
    $wins = Get-WhisperWindows -ErrFile $NewErr
    if ($wins.Count -eq 0) { return @{ Reason = "$NewErr has no 'run transcription' lines, so the windows are unknown"; Note = '' } }
    $a = ($wins | ForEach-Object { "$($_.Start)-$($_.End)" }) -join ' '
    $b = ((Get-WhisperWindows -ErrFile $RefErr) | ForEach-Object { "$($_.Start)-$($_.End)" }) -join ' '
    if ($a -ne $b) { return @{ Reason = "the two builds cut different windows: $a under test, $b in the reference"; Note = '' } }
    $bound = {
        param([int64]$start, [int64]$end)
        $w = @($wins | Where-Object { $_.Start -le $start })
        if ($w.Count -eq 0 -or $start -ge $w[-1].End) { return $null }
        return [int64][math]::Min($end, $w[-1].Clamp)
    }
    $data = [System.IO.File]::ReadAllText($Src)
    $changed = 0
    $dropped = 0
    $out = New-Object System.Collections.Generic.List[string]
    if ($Fmt -eq 'json') {
        foreach ($line in ($data -split "`n")) {
            $m = [regex]::Match($line, '^(\{"start":(\d+),"end":)(\d+)(,.*)$')
            if (-not $m.Success) { $out.Add($line); continue }
            $e = & $bound ([int64]$m.Groups[2].Value) ([int64]$m.Groups[3].Value)
            if ($null -eq $e) { $dropped++; continue }
            if ($e -ne [int64]$m.Groups[3].Value) { $changed++ }
            $out.Add("$($m.Groups[1].Value)$e$($m.Groups[4].Value)")
        }
        $result = $out -join "`n"
    } elseif ($Fmt -eq 'srt') {
        $toMs = { param($h, $mi, $s, $ml) (([int64]$h * 60 + [int64]$mi) * 60 + [int64]$s) * 1000 + [int64]$ml }
        $stamp = { param([int64]$t) '{0:00}:{1:00}:{2:00},{3:000}' -f [int64][math]::Floor($t / 3600000), [int64]([math]::Floor($t / 60000) % 60), [int64]([math]::Floor($t / 1000) % 60), [int64]($t % 1000) }
        $n = 0  # the filter numbers cues from 0
        foreach ($block in ($data -split "`n`n")) {
            $lines = $block -split "`n"
            $m = $null
            if ($lines.Count -gt 1 -and $lines[0] -match '^\d+$') {
                $m = [regex]::Match($lines[1], '^(\d\d):(\d\d):(\d\d),(\d\d\d) --> (\d\d):(\d\d):(\d\d),(\d\d\d)$')
            }
            if ($null -eq $m -or -not $m.Success) { $out.Add($block); continue }
            $g = $m.Groups
            $start = & $toMs $g[1].Value $g[2].Value $g[3].Value $g[4].Value
            $end = & $toMs $g[5].Value $g[6].Value $g[7].Value $g[8].Value
            $e = & $bound $start $end
            if ($null -eq $e) { $dropped++; continue }
            if ($e -ne $end) { $changed++ }
            $rest = @($lines | Select-Object -Skip 2)
            $out.Add((@("$n", "$(& $stamp $start) --> $(& $stamp $e)") + $rest) -join "`n")
            $n++
        }
        $result = $out -join "`n`n"
    } else {
        return @{ Reason = "unknown format $Fmt"; Note = '' }
    }
    [System.IO.File]::WriteAllText($Dst, $result, (New-Object System.Text.UTF8Encoding $false))
    return @{ Reason = ''; Note = "reference ${Fmt}: $changed segment end(s) bounded to their window, $dropped segment(s) in the padding left out" }
}

# #119: whisper pads every window to 30 s, and a segment without a closing
# timestamp token ended where that padding ends, not where the window's
# audio does. With vad_model the windows are cut at speech, so segments ran
# up to 30 s past them and overlapped their successors; even at the default
# queue, jfk.wav's 2944 ms windows ended at 3000 ms. Both runs are checked
# with Test-WhisperSegmentsInWindows. Needs the Silero model like
# Test-WhisperVadThreads; otherwise Skip.
function Test-WhisperSegmentEnds {
    param([string]$FFmpegExe, [string]$Platform)

    $inputs = Get-WhisperTestInputs -FFmpegExe $FFmpegExe
    if (-not $inputs) {
        return @{ Status = 'Skip'; Reason = 'no whisper model and clip in this environment (set WHISPER_TEST_MODEL to ggml-base.en.bin and WHISPER_TEST_AUDIO to jfk.wav)'; Output = '' }
    }
    $vad = $env:WHISPER_TEST_VAD_MODEL
    $nextTo = Join-Path (Split-Path -Parent $FFmpegExe) 'ggml-silero-v5.1.2.bin'
    if (-not $vad -and (Test-Path $nextTo)) { $vad = $nextTo }
    if (-not $vad -or -not (Test-Path $vad)) {
        return @{ Status = 'Skip'; Reason = 'no VAD model in this environment (set WHISPER_TEST_VAD_MODEL to ggml-silero-v5.1.2.bin)'; Output = '' }
    }
    $dir = New-WhisperTestDir -Model $inputs.Model
    $lines = New-Object System.Collections.Generic.List[string]
    try {
        Copy-Item -Path $vad -Destination (Join-Path $dir 'vad.bin')
        $ctx = @{ Dir = $dir; Audio = $inputs.Audio; Baseline = ''; Threads = '1' }
        foreach ($mode in 'queue', 'vad') {
            $opts = 'format=json:destination=-:word_timestamps=1'
            if ($mode -eq 'vad') { $opts += ':vad_model=vad.bin' }
            $out = Join-Path $dir "$mode.json"
            $err = Join-Path $dir "$mode.err"
            if ((Invoke-WhisperRun -Exe $FFmpegExe -Ctx $ctx -OutFile $out -ErrFile $err -Options $opts) -ne 0) {
                return @{ Status = 'Fail'; Reason = "the $mode run failed"; Output = ($lines -join "`n") }
            }
            if ($mode -eq 'vad' -and [System.IO.File]::ReadAllText($err) -notmatch 'VAD detected') {
                return @{ Status = 'Fail'; Reason = 'VAD never cut a window, so no window shorter than the queue was transcribed'; Output = ($lines -join "`n") }
            }
            $why = Test-WhisperJson $out 'words'
            if ($why) { return @{ Status = 'Fail'; Reason = $why; Output = ($lines -join "`n") } }
            $why = Test-WhisperSegmentsInWindows -JsonPath $out -ErrFile $err
            if ($why) { return @{ Status = 'Fail'; Reason = $why; Output = ($lines -join "`n") } }
            $wins = Get-WhisperWindows -ErrFile $err
            $lines.Add("${mode}: every segment and word ends inside its window ($($wins.Count) windows)")
        }
        return @{ Status = 'Pass'; Reason = ''; Output = ($lines -join "`n") }
    } finally {
        Remove-Item -Recurse -Force -Path $dir -ErrorAction SilentlyContinue
    }
}

# FFmpeg 9.1 added a "language" field to every segment line; the reference
# build (v1.0.44) has none. Writes $Src without that field, byte for byte
# otherwise. Reason is set when a segment line has no such field or names
# another language than the first line does. Same rules as
# _whisper_strip_language in whisper.sh.
function Remove-WhisperLanguageField {
    param([string]$Src, [string]$Dst)
    $utf8 = New-Object System.Text.UTF8Encoding($false)
    $lines = [System.IO.File]::ReadAllText($Src, $utf8) -split "`n"
    $stream = $null
    try { $stream = ($lines[0] | ConvertFrom-Json).detected_language } catch { }
    if (-not $stream) { return @{ Reason = "${Src}: the first line names no language"; Note = '' } }
    $out = New-Object System.Collections.Generic.List[string]
    $out.Add($lines[0])
    $n = 0
    for ($i = 1; $i -lt $lines.Count; $i++) {
        $line = $lines[$i]
        if ($line -eq '') { $out.Add($line); continue }
        $m = [regex]::Match($line, ',"language":"([a-z]{2,3})"\}$')
        if (-not $m.Success) { return @{ Reason = "${Src}:$($i + 1): no language field at the end of the line"; Note = '' } }
        if ($m.Groups[1].Value -cne $stream) { return @{ Reason = "${Src}:$($i + 1): language '$($m.Groups[1].Value)', but the stream's is '$stream'"; Note = '' } }
        $out.Add($line.Substring(0, $m.Index) + '}')
        $n++
    }
    if ($n -eq 0) { return @{ Reason = "${Src}: no segment lines"; Note = '' } }
    [System.IO.File]::WriteAllText($Dst, ($out -join "`n"), $utf8)
    return @{ Reason = ''; Note = "language field: $n segment line(s), all '$stream'" }
}

function Test-WhisperDefaultsUnchanged {
    param([string]$FFmpegExe, [string]$Platform)

    $inputs = Get-WhisperTestInputs -FFmpegExe $FFmpegExe
    if (-not $inputs) {
        return @{ Status = 'Skip'; Reason = 'no whisper model and clip in this environment (set WHISPER_TEST_MODEL to ggml-base.en.bin and WHISPER_TEST_AUDIO to jfk.wav)'; Output = '' }
    }
    $ref = $env:WHISPER_TEST_REFERENCE_FFMPEG
    if (-not $ref -or -not (Test-Path $ref)) {
        return @{ Status = 'Skip'; Reason = 'no reference ffmpeg (set WHISPER_TEST_REFERENCE_FFMPEG to a v1.0.44 build)'; Output = '' }
    }
    $dir = New-WhisperTestDir -Model $inputs.Model
    $ctx = @{ Dir = $dir; Audio = $inputs.Audio; Baseline = (Get-CpuVariantBaseline $Platform) }
    $lines = New-Object System.Collections.Generic.List[string]
    $lines.Add("reference: $ref")
    try {
        foreach ($fmt in 'json', 'srt') {
            $new = Join-Path $dir "new.$fmt"
            $old = Join-Path $dir "ref.$fmt"
            if ((Invoke-WhisperRun -Exe $FFmpegExe -Ctx $ctx -OutFile $new -ErrFile (Join-Path $dir 'new.err') -Options "format=${fmt}:destination=-") -ne 0) {
                return @{ Status = 'Fail'; Reason = "format=$fmt run of the build under test failed"; Output = ($lines -join "`n") }
            }
            if ((Invoke-WhisperRun -Exe $ref -Ctx $ctx -OutFile $old -ErrFile (Join-Path $dir 'ref.err') -Options "format=${fmt}:destination=-") -ne 0) {
                return @{ Status = 'Fail'; Reason = "format=$fmt run of the reference failed"; Output = ($lines -join "`n") }
            }
            # Two empty files hash the same; that must not count as a pass.
            if ((Get-Item $old).Length -eq 0) {
                return @{ Status = 'Fail'; Reason = "the reference wrote no $fmt"; Output = ($lines -join "`n") }
            }
            # #119: the reference lets a segment run past its window's audio
            # (jfk.wav at the default queue: 2944 ms windows, ends at 3000 ms).
            # This build bounds those ends; everything else must still match
            # byte for byte, so the reference's output is bounded the same way
            # first, from the windows this run logged.
            $bounded = Join-Path $dir "bounded.$fmt"
            $b = Get-WhisperBoundedReference -Src $old -Fmt $fmt -NewErr (Join-Path $dir 'new.err') -RefErr (Join-Path $dir 'ref.err') -Dst $bounded
            if ($b.Reason) {
                return @{ Status = 'Fail'; Reason = "could not bound the reference's $fmt output to its windows: $($b.Reason)"; Output = ($lines -join "`n") }
            }
            $lines.Add($b.Note)
            # FFmpeg 9.1 names the language on every JSON segment line; the
            # reference predates that. The field is checked and taken out, and
            # what is left must still be the reference's bytes.
            $compare = $new
            if ($fmt -eq 'json') {
                $compare = Join-Path $dir 'new-nolang.json'
                $l = Remove-WhisperLanguageField -Src $new -Dst $compare
                if ($l.Reason) {
                    return @{ Status = 'Fail'; Reason = "the language field of the JSON output is not what FFmpeg 9.1 writes: $($l.Reason)"; Output = ($lines -join "`n") }
                }
                $lines.Add($l.Note)
            }
            if (-not (Test-SameBytes $compare $bounded)) {
                return @{ Status = 'Fail'; Reason = "default format=$fmt output differs from the reference beyond the segment ends bounded to their window (#119) and the language field (FFmpeg 9.1)"; Output = ($lines -join "`n") }
            }
            $lines.Add("format=${fmt}: identical to the reference with its segment ends bounded to their window ($((Get-Item $new).Length) bytes)")
        }
        return @{ Status = 'Pass'; Reason = ''; Output = ($lines -join "`n") }
    } finally {
        Remove-Item -Recurse -Force -Path $dir -ErrorAction SilentlyContinue
    }
}
