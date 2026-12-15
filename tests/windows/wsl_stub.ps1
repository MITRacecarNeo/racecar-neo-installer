# Stand-in for wsl.exe in tests/test_install_ps1.ps1. The machine it pretends to be is a JSON
# file named by RACECAR_STUB_STATE; every call is appended to RACECAR_STUB_LOG.
$ErrorActionPreference = 'Stop'
$statePath = $env:RACECAR_STUB_STATE
$s = Get-Content -LiteralPath $statePath -Raw | ConvertFrom-Json
Add-Content -LiteralPath $env:RACECAR_STUB_LOG -Value ($args -join ' ')

function Save { $s | ConvertTo-Json -Depth 5 | Set-Content -LiteralPath $statePath }
function Find-Distro([string]$Name) { @($s.distros | Where-Object { $_.name -eq $Name }) | Select-Object -First 1 }

$a = @($args)
switch -Regex ($a -join ' ') {
    '^--status$' { exit $s.statusExit }
    '^--version$' { if ($s.versionExit -eq 0) { 'WSL version: 2.6.1.0' }; exit $s.versionExit }
    '^--update$' { $s.versionExit = 0; Save; exit 0 }
    '^--install --no-distribution$' { exit $s.installExit }
    '^--set-default-version 2$' { $s.defaultVersion = 2; Save; exit 0 }
    '^--install -d (\S+)$' {
        $s.distros = @($s.distros) + @([pscustomobject]@{ name = $a[2]; version = $s.defaultVersion }); Save; exit 0
    }
    '^--terminate ' { exit 0 }
    '^--set-version (\S+) 2$' { (Find-Distro $a[1]).version = 2; Save; exit 0 }
    '^-l -q$' { $s.distros | ForEach-Object { $_.name }; exit 0 }
    '^-l -v$' {
        '  NAME                   STATE           VERSION'
        $s.distros | ForEach-Object { "* {0,-22} Stopped         {1}" -f $_.name, $_.version }
        exit 0
    }
    '--exec id -un$' { 'student'; exit 0 }
    '--exec pwd$' { '/home/student'; exit 0 }
    '--exec test -f ' { exit 0 }
    '--exec bash ' { exit 0 }
    default { Write-Error "wsl stub: unexpected call: $($a -join ' ')"; exit 99 }
}
