# The upscale check on Windows: the same function as tests/lib/upscale.sh, run
# THROUGH that file under Git Bash, the way tests/lib/stemsplit.ps1 runs the
# stemsplit gates.
#
#   Test-UpscaleSuite   the released ffmpeg-upscale tag's own tests against the
#                       binary under test, on the CPU
#
# Why delegation and not a PowerShell port: the suite is a bash script with a
# Python checker, and it runs ffmpeg from a work directory with bare file
# names (the colon of a Windows drive letter ends an option in a filtergraph).
# Once Git Bash and Python are on the machine, the one implementation runs
# here too. windows-latest has both; a contributor's machine with Git for
# Windows has Git Bash. Without it the check skips with a reason, never a
# silent pass.
#
# Inputs: UPSCALE_ASSETS_DIR (the directory tests/lib/upscale-assets.sh
# filled), or an upscale-assets\ directory next to the binary under test.
#
# Returns run_custom_test's hashtable: Status Pass/Skip/Fail, Reason, Output.
# Works on Windows PowerShell 5.1 and pwsh 7.

function Get-UpscaleGitBash {
    $candidates = @()
    if ($env:ProgramFiles) { $candidates += (Join-Path $env:ProgramFiles 'Git\bin\bash.exe') }
    if (${env:ProgramFiles(x86)}) { $candidates += (Join-Path ${env:ProgramFiles(x86)} 'Git\bin\bash.exe') }
    $git = Get-Command git -ErrorAction SilentlyContinue
    if ($git) {
        $root = Split-Path -Parent (Split-Path -Parent $git.Source)
        $candidates += (Join-Path $root 'bin\bash.exe')
    }
    foreach ($c in $candidates) {
        if (Test-Path $c) { return (Resolve-Path $c).Path }
    }
    return $null
}

# Runs test_upscale_suite of tests/lib/upscale.sh under Git Bash and maps its
# exit-code protocol (0 pass, 2 skip, else fail) onto the hashtable.
function Test-UpscaleSuite {
    param([string]$FFmpegExe, [string]$Platform)

    $bash = Get-UpscaleGitBash
    if (-not $bash) {
        return @{ Status = 'Skip'; Reason = 'Git Bash is needed to run the upscale suite (it is bash with a Python checker) and was not found'; Output = '' }
    }
    if (-not (Test-Path $FFmpegExe)) {
        return @{ Status = 'Fail'; Reason = "no ffmpeg at $FFmpegExe"; Output = '' }
    }
    $here = Split-Path -Parent $PSCommandPath
    $lib = ($here -replace '\\', '/')
    $exe = ((Resolve-Path $FFmpegExe).Path -replace '\\', '/')
    $assets = $env:UPSCALE_ASSETS_DIR
    if (-not $assets) {
        $next = Join-Path (Split-Path -Parent (Resolve-Path $FFmpegExe).Path) 'upscale-assets'
        if (Test-Path $next) { $assets = $next }
    }
    if (-not $assets -or -not (Test-Path $assets)) {
        return @{ Status = 'Skip'; Reason = 'no upscale assets in this environment (run tests/lib/upscale-assets.sh <dir> and set UPSCALE_ASSETS_DIR=<dir>; an upscale-assets directory next to the binary is found without it)'; Output = '' }
    }
    $assets = ((Resolve-Path $assets).Path -replace '\\', '/')

    $script = "source '$lib/upscale.sh' && " +
              "FFMPEG='$exe' Platform='$Platform' UPSCALE_ASSETS_DIR='$assets' test_upscale_suite"

    # Through System.Diagnostics.Process, so stderr merges as plain text on
    # Windows PowerShell 5.1 too (its native-stderr handling under
    # $ErrorActionPreference = 'Stop' would abort on the first line).
    $psi = New-Object System.Diagnostics.ProcessStartInfo
    $psi.FileName = $bash
    $psi.Arguments = '-c ' + '"' + ($script -replace '"', '\"') + '"'
    $psi.UseShellExecute = $false
    $psi.RedirectStandardInput = $true
    $psi.RedirectStandardOutput = $true
    $psi.RedirectStandardError = $true
    $p = [System.Diagnostics.Process]::Start($psi)
    $p.StandardInput.Close()
    $errTask = $p.StandardError.ReadToEndAsync()
    $out = $p.StandardOutput.ReadToEnd()
    $p.WaitForExit()
    $all = ($out + $errTask.Result).TrimEnd()
    $code = $p.ExitCode

    switch ($code) {
        0 { return @{ Status = 'Pass'; Reason = ''; Output = $all } }
        2 {
            $reason = ($all -split "`r?`n" | Where-Object { $_ -match '^SKIP: ' } | Select-Object -First 1) -replace '^SKIP: ', ''
            if (-not $reason) { $reason = 'skipped' }
            return @{ Status = 'Skip'; Reason = $reason; Output = $all }
        }
        default {
            $reason = ($all -split "`r?`n" | Where-Object { $_ -match '^FAIL: ' } | Select-Object -Last 1) -replace '^FAIL: ', ''
            if (-not $reason) { $reason = "exit $code" }
            return @{ Status = 'Fail'; Reason = $reason; Output = $all }
        }
    }
}
