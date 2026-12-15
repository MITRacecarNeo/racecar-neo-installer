# install.ps1 on the machines students arrive with, against a stand-in wsl.exe (wsl_stub.ps1):
# no WSL, the WSL built into older Windows 10, no Ubuntu, and Ubuntu on WSL 1 (what the old
# course text told students to set up). Windows PowerShell 5.1:
#
#   powershell -ExecutionPolicy Bypass -File tests\windows\test_install_ps1.ps1
$ErrorActionPreference = 'Stop'
$here = Split-Path -Parent $MyInvocation.MyCommand.Path
$installer = Join-Path (Split-Path -Parent (Split-Path -Parent $here)) 'install.ps1'
$failed = 0

function Invoke-Case([string]$Name, [hashtable]$State, [scriptblock]$Check) {
    $dir = Join-Path ([IO.Path]::GetTempPath()) ("rc-install-test-" + [guid]::NewGuid().ToString('N').Substring(0, 8))
    $null = New-Item -ItemType Directory -Path $dir
    $base = @{ statusExit = 0; versionExit = 0; installExit = 0; defaultVersion = 1; distros = @() }
    foreach ($k in $State.Keys) { $base[$k] = $State[$k] }
    $base | ConvertTo-Json -Depth 5 | Set-Content -LiteralPath "$dir\state.json"
    $null = New-Item -ItemType File -Path "$dir\calls.log"
    $env:RACECAR_STUB_STATE = "$dir\state.json"
    $env:RACECAR_STUB_LOG = "$dir\calls.log"
    $env:RACECAR_TEST_WSL = Join-Path $here 'wsl_stub.cmd'
    $env:RACECAR_TEST_ELEVATE = '1'
    $env:RACECAR_TEST_RUNONCE_KEY = "HKCU:\Software\RacecarNeoInstallerTest\$(Split-Path -Leaf $dir)"
    $profileBefore = $env:USERPROFILE
    $env:USERPROFILE = $dir   # no simulator there: no shortcut, and nothing of the real profile is touched
    try {
        $out = & powershell.exe -NoProfile -ExecutionPolicy Bypass -File $installer -Curriculum prereq -ShortcutDir "$dir\menu" 2>&1 |
            ForEach-Object { "$_" }
        $rc = $LASTEXITCODE
        $calls = @(Get-Content -LiteralPath "$dir\calls.log")
        $final = Get-Content -LiteralPath "$dir\state.json" -Raw | ConvertFrom-Json
        $runOnce = (Get-ItemProperty -LiteralPath $env:RACECAR_TEST_RUNONCE_KEY -ErrorAction SilentlyContinue).RacecarNeoInstall
        $problems = @(& $Check $rc ($out -join "`n") $calls $final $runOnce | Where-Object { $_ })
    } finally {
        $env:USERPROFILE = $profileBefore
        Remove-Item -LiteralPath $env:RACECAR_TEST_RUNONCE_KEY -Recurse -ErrorAction SilentlyContinue
        Remove-Item -LiteralPath $dir -Recurse -Force -ErrorAction SilentlyContinue
    }
    if ($problems.Count) {
        $script:failed++
        Write-Host "FAIL  $Name" -ForegroundColor Red
        $problems | ForEach-Object { Write-Host "      | $_" }
        Write-Host '      | output:'; $out | Select-Object -Last 15 | ForEach-Object { Write-Host "      |   $_" }
        Write-Host "      | wsl calls: $($calls -join ' / ')"
    } else {
        Write-Host "PASS  $Name"
    }
}

function Expect([bool]$Ok, [string]$Why) { if (-not $Ok) { $Why } }
function Index-Of($Calls, [string]$Pattern) {
    for ($i = 0; $i -lt $Calls.Count; $i++) { if ($Calls[$i] -match $Pattern) { return $i } }
    -1
}

$ubuntu2 = @([pscustomobject]@{ name = 'Ubuntu'; version = 2 })

Invoke-Case 'Ubuntu on WSL 1 is converted to WSL 2, then setup runs' @{ distros = @([pscustomobject]@{ name = 'Ubuntu'; version = 1 }) } {
    param($rc, $out, $calls, $final, $runOnce)
    Expect ($rc -eq 0) "exit code $rc, expected 0"
    Expect ((Index-Of $calls '^--set-version Ubuntu 2$') -ge 0) 'no wsl --set-version Ubuntu 2'
    Expect ((Index-Of $calls '^--terminate Ubuntu$') -lt (Index-Of $calls '^--set-version Ubuntu 2$')) 'Ubuntu not stopped before converting'
    Expect ($final.distros[0].version -eq 2) 'Ubuntu is still on WSL 1'
    Expect ((Index-Of $calls 'setup\.sh --yes --os windows --curriculum prereq') -gt (Index-Of $calls '^--set-version')) 'setup.sh did not run after the conversion'
    Expect ($out -match 'Using Ubuntu \(WSL 2\)') 'does not report WSL 2 after converting'
}

Invoke-Case 'Ubuntu already on WSL 2 is left as it is' @{ distros = $ubuntu2 } {
    param($rc, $out, $calls, $final, $runOnce)
    Expect ($rc -eq 0) "exit code $rc, expected 0"
    Expect ((Index-Of $calls '^--set-version') -lt 0) 'converted a WSL 2 distribution'
    Expect ((Index-Of $calls '^--update$') -lt 0) 'updated a current WSL'
}

Invoke-Case 'No Ubuntu: WSL 2 becomes the default before Ubuntu is installed' @{ defaultVersion = 1 } {
    param($rc, $out, $calls, $final, $runOnce)
    Expect ($rc -eq 0) "exit code $rc, expected 0"
    $d = Index-Of $calls '^--set-default-version 2$'; $i = Index-Of $calls '^--install -d Ubuntu-24.04$'
    Expect ($d -ge 0 -and $i -gt $d) 'WSL 2 was not made the default before installing Ubuntu-24.04'
    Expect ($final.distros[0].version -eq 2) 'Ubuntu-24.04 was installed on WSL 1'
}

Invoke-Case 'WSL built into older Windows 10 is updated' @{ versionExit = 1; distros = $ubuntu2 } {
    param($rc, $out, $calls, $final, $runOnce)
    Expect ($rc -eq 0) "exit code $rc, expected 0"
    Expect ((Index-Of $calls '^--update$') -ge 0) 'no wsl --update'
    Expect ($out -match 'administrator rights') 'did not say it needs administrator rights'
    Expect ($out -notmatch 'could not be updated') 'reported a failed update'
}

Invoke-Case 'No WSL: installed with an administrator prompt, and the installer resumes after the restart' @{ statusExit = 1 } {
    param($rc, $out, $calls, $final, $runOnce)
    Expect ($rc -eq 3010) "exit code $rc, expected 3010 (restart needed)"
    Expect ((Index-Of $calls '^--install --no-distribution$') -ge 0) 'no wsl --install --no-distribution'
    Expect ($runOnce -match '-File ".*install\.ps1" -Curriculum prereq') "no RunOnce entry to resume (got '$runOnce')"
    Expect ($out -match 'continues by itself') 'does not say the installer continues after the restart'
}

Invoke-Case 'No WSL and the install fails: stops with the manual command' @{ statusExit = 1; installExit = 5 } {
    param($rc, $out, $calls, $final, $runOnce)
    Expect ($rc -eq 1) "exit code $rc, expected 1"
    Expect ($out -match 'wsl --install --no-distribution') 'does not show the manual command'
    Expect (-not $runOnce) 'registered a resume although WSL was not installed'
}

Write-Host '----'
if ($failed) { Write-Host "$failed case(s) failed"; exit 1 }
Write-Host 'all install.ps1 cases passed'
exit 0
