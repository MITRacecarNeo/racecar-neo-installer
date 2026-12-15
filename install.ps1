<#
.SYNOPSIS
    Installs RACECAR Neo on Windows: WSL 2 and Ubuntu, the RACECAR software inside Ubuntu,
    and a Start-menu shortcut for RacecarSim.

.DESCRIPTION
    Run it once in PowerShell (an administrator is needed only if WSL itself is missing):

        powershell -ExecutionPolicy Bypass -File install.ps1 -Curriculum prereq

    Every step checks first and skips what is already done, so running it again is safe.
    -WhatIf prints every step without changing anything. Nothing is sent anywhere except the
    downloads (GitHub, Ubuntu packages, Python packages).

.PARAMETER Curriculum
    The labs your course uses: oneshot, outreach, prereq or mites (your course's setup page names it).

.PARAMETER Python
    Python version for racecar-venv, for example 3.12. Default: the installer's default.

.PARAMETER Distro
    The WSL distribution to use. Default: an installed Ubuntu (Ubuntu, Ubuntu-24.04, Ubuntu-22.04),
    otherwise Ubuntu-24.04 is installed.

.PARAMETER InstallerUrl
    Where to clone racecar-neo-installer from (inside Ubuntu).

.PARAMETER Ref
    Branch or tag of the installer to check out. Default: the repository's default branch.

.PARAMETER ShortcutDir
    Folder for the RacecarSim shortcut. Default: your Start menu.
#>
[CmdletBinding(SupportsShouldProcess = $true)]
param(
    [Parameter(Mandatory = $true)]
    [ValidateSet('oneshot', 'outreach', 'prereq', 'mites')]
    [string]$Curriculum,

    [ValidatePattern('^(3\.\d{1,2})?$')]
    [string]$Python = '',

    [string]$Distro = '',

    [string]$InstallerUrl = 'https://github.com/MITRacecarNeo/racecar-neo-installer.git',

    [string]$Ref = '',

    [string]$ShortcutDir = [Environment]::GetFolderPath('Programs')
)

$ErrorActionPreference = 'Stop'
$env:WSL_UTF8 = '1'   # wsl.exe prints UTF-8 instead of UTF-16 (newer WSL); NULs are stripped too
$script:Step = 0
# tests/test_install_ps1.ps1 replaces wsl.exe and the administrator prompt with stand-ins.
$script:WslExe = if ($env:RACECAR_TEST_WSL) { $env:RACECAR_TEST_WSL } else { 'wsl.exe' }

function Write-Step([string]$Text) {
    $script:Step++
    Write-Host ''
    Write-Host ("[{0}] {1}" -f $script:Step, $Text) -ForegroundColor Cyan
}

function Stop-Install([string]$Text) {
    Write-Host ''
    Write-Host $Text -ForegroundColor Red
    exit 1
}

# Runs wsl.exe and returns its output as text lines (without the UTF-16 NULs of older WSL).
function Invoke-Wsl {
    $ErrorActionPreference = 'Continue'   # Windows PowerShell turns native stderr into errors
    $out = & $script:WslExe @args 2>&1
    $script:WslExit = $LASTEXITCODE
    @($out | ForEach-Object { "$_" -replace "`0", '' } | Where-Object { $_ -ne '' })
}

# Runs one wsl.exe command with administrator rights: directly when this PowerShell already has
# them, otherwise through the Windows "allow this app to make changes" prompt. Returns the exit
# code, or -1 when the prompt was declined.
function Invoke-WslAsAdmin([string]$What, [string[]]$WslArgs) {
    if ($isAdmin -and -not $env:RACECAR_TEST_ELEVATE) {
        & $script:WslExe @WslArgs
        return $LASTEXITCODE
    }
    Write-Host "$What needs administrator rights: Windows will ask you to allow it." -ForegroundColor Yellow
    $command = "& '$($script:WslExe)' $($WslArgs -join ' '); exit `$LASTEXITCODE"
    if ($env:RACECAR_TEST_ELEVATE) {
        & powershell.exe -NoProfile -ExecutionPolicy Bypass -Command $command
        return $LASTEXITCODE
    }
    try {
        $p = Start-Process powershell.exe -Verb RunAs -Wait -PassThru `
            -ArgumentList @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-Command', $command)
        return $p.ExitCode
    } catch {
        return -1
    }
}

# After the restart that installing WSL needs, Windows runs this script again once, with the
# same options, when the student logs in (HKCU RunOnce: no administrator rights, nothing left
# behind). Returns $false when the script has no file to run again (for example, piped in).
function Register-ResumeAfterRestart {
    if (-not $PSCommandPath) { return $false }
    $line = "powershell.exe -NoExit -ExecutionPolicy Bypass -File `"$PSCommandPath`" -Curriculum $Curriculum"
    foreach ($p in @(@('Python', $Python), @('Distro', $Distro), @('InstallerUrl', $InstallerUrl), @('Ref', $Ref))) {
        if ($p[1]) { $line += " -$($p[0]) `"$($p[1])`"" }
    }
    $key = if ($env:RACECAR_TEST_RUNONCE_KEY) { $env:RACECAR_TEST_RUNONCE_KEY } else {
        'HKCU:\Software\Microsoft\Windows\CurrentVersion\RunOnce' }
    if (-not (Test-Path -LiteralPath $key)) { $null = New-Item -Path $key -Force }
    Set-ItemProperty -LiteralPath $key -Name 'RacecarNeoInstall' -Value $line
    return $true
}

# Runs a command in the distro with its output shown on screen; stops on failure.
function Invoke-InDistro([string]$What, [string[]]$Command, [switch]$AsRoot) {
    $wslArgs = @('-d', $Distro)
    if ($AsRoot) { $wslArgs += @('-u', 'root') }
    $wslArgs += @('--cd', '~', '--exec') + $Command
    if (-not $PSCmdlet.ShouldProcess("${Distro}: $($Command -join ' ')", $What)) { return }
    & $script:WslExe @wslArgs
    if ($LASTEXITCODE -ne 0) { Stop-Install "$What failed (exit code $LASTEXITCODE). Scroll up for the error." }
}

$isAdmin = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole(
    [Security.Principal.WindowsBuiltInRole]::Administrator)

# 1. Windows version and virtualization ----------------------------------------------------------
Write-Step 'Checking Windows and virtualization'
$build = [Environment]::OSVersion.Version.Build
if ($build -lt 19041) {
    Stop-Install "This Windows (build $build) is too old for WSL 2. Install the Windows updates (Windows 10 version 2004 or newer, or Windows 11), then run this script again."
}
$hypervisor, $firmware = & {
    $WhatIfPreference = $false   # loading the CIM module is not a change
    (Get-CimInstance Win32_ComputerSystem).HypervisorPresent
    (Get-CimInstance Win32_Processor | Select-Object -First 1).VirtualizationFirmwareEnabled
}
if ($hypervisor -or $firmware) {
    Write-Host "Windows build $build; virtualization is on."
} else {
    Write-Host 'Virtualization looks switched off. WSL 2 needs it: restart into the BIOS/UEFI settings' -ForegroundColor Yellow
    Write-Host 'and turn on Intel VT-x / AMD-V (SVM), then run this script again if WSL fails below.' -ForegroundColor Yellow
}

# 2. WSL ---------------------------------------------------------------------------------------
Write-Step 'Checking the Windows Subsystem for Linux (WSL)'
$null = Invoke-Wsl --status
if ($script:WslExit -ne 0) {
    $cmd = 'wsl --install --no-distribution'
    if (-not $PSCmdlet.ShouldProcess('Windows', $cmd)) {
        Write-Host 'WhatIf: stopping here, because the next steps need WSL.'
        exit 0
    }
    $rc = Invoke-WslAsAdmin 'Installing WSL' @('--install', '--no-distribution')
    if ($rc -ne 0) {
        Stop-Install ("Installing WSL did not finish (exit code $rc). Open PowerShell as administrator " +
            "(right-click Start, then 'Terminal (Admin)' or 'Windows PowerShell (Admin)') and run:`n`n    $cmd`n`n" +
            "Restart Windows when it finishes, then run this script again (as yourself, not as administrator).")
    }
    Write-Host ''
    if (Register-ResumeAfterRestart) {
        Write-Host 'WSL was installed. Restart Windows now; after you log in, this installer continues by itself.' -ForegroundColor Yellow
    } else {
        Write-Host 'WSL was installed. Restart Windows now, then run this script again (as yourself, not as administrator).' -ForegroundColor Yellow
    }
    exit 3010
}
# The WSL built into older Windows 10 has no "wsl --version" and no WSLg, so camera windows
# (cv2.imshow) cannot open. "wsl --update" replaces it with the current WSL from Microsoft.
$null = Invoke-Wsl --version
if ($script:WslExit -ne 0) {
    if ($PSCmdlet.ShouldProcess('Windows', 'wsl --update')) {
        Write-Host 'This is the WSL built into Windows; updating it to the current WSL (needed for camera windows).'
        $rc = Invoke-WslAsAdmin 'Updating WSL' @('--update')
        $null = Invoke-Wsl --version
        if ($rc -ne 0 -or $script:WslExit -ne 0) {
            Write-Host 'WSL could not be updated. Everything else works, but camera windows may not open.' -ForegroundColor Yellow
            Write-Host 'To fix that later, run  wsl --update  in PowerShell as administrator.' -ForegroundColor Yellow
        }
    }
}
Write-Host 'WSL is installed.'

# 3. Ubuntu ------------------------------------------------------------------------------------
Write-Step 'Checking for an Ubuntu distribution'
$installed = Invoke-Wsl -l -q | ForEach-Object { $_.Trim() }
if (-not $Distro) {
    $Distro = @('Ubuntu', 'Ubuntu-24.04', 'Ubuntu-22.04') | Where-Object { $installed -contains $_ } | Select-Object -First 1
    if (-not $Distro) { $Distro = 'Ubuntu-24.04' }
}
if ($installed -notcontains $Distro) {
    if ($Distro -notlike 'Ubuntu*') { Stop-Install "There is no WSL distribution named '$Distro' (wsl -l -v lists them)." }
    Write-Host "$Distro is not installed. Ubuntu will ask you for a new user name and password:" -ForegroundColor Yellow
    Write-Host 'choose them (they are only for Ubuntu), then type  exit  to come back here.' -ForegroundColor Yellow
    if ($PSCmdlet.ShouldProcess('Windows', "wsl --install -d $Distro")) {
        # A computer once set to WSL 1 would otherwise install Ubuntu on WSL 1.
        $null = Invoke-Wsl --set-default-version 2
        & $script:WslExe --install -d $Distro
        if ($LASTEXITCODE -ne 0) { Stop-Install "Installing $Distro failed (exit code $LASTEXITCODE)." }
    } else {
        Write-Host 'WhatIf: stopping here, because the next steps need the distribution.'
        exit 0
    }
}
$version = Invoke-Wsl -l -v | Where-Object { $_ -match "^\*?\s*$([regex]::Escape($Distro))\s" } |
    ForEach-Object { ($_ -split '\s+')[-1] } | Select-Object -First 1
if ($version -eq '1') {
    # Older course text said to switch to WSL 1. RACECAR Neo needs WSL 2: the simulator relay and
    # camera windows (WSLg) exist only there. Converting keeps every file in Ubuntu.
    if ($PSCmdlet.ShouldProcess($Distro, 'wsl --set-version 2')) {
        Write-Host "$Distro runs on WSL 1; RACECAR Neo needs WSL 2. Converting it now: your files are kept," -ForegroundColor Yellow
        Write-Host 'and this can take several minutes. Ubuntu windows that are open will close.' -ForegroundColor Yellow
        $null = Invoke-Wsl --terminate $Distro
        $null = Invoke-Wsl --set-default-version 2
        & $script:WslExe --set-version $Distro 2
        if ($LASTEXITCODE -ne 0) {
            Stop-Install ("Converting $Distro to WSL 2 failed (exit code $LASTEXITCODE). WSL 2 needs virtualization " +
                "(see step 1). When it is on, run in PowerShell:`n`n    wsl --set-version $Distro 2`n`nthen run this script again.")
        }
        $version = '2'
    }
}
$user = (Invoke-Wsl -d $Distro --exec id -un | Select-Object -Last 1)
if ($user -eq 'root') {
    Write-Host "$Distro logs in as root. RACECAR Neo will be installed for root; to use your own user, create it" -ForegroundColor Yellow
    Write-Host 'in Ubuntu (sudo adduser <name>) and make it the default user first.' -ForegroundColor Yellow
}
$linuxHome = (Invoke-Wsl -d $Distro --cd '~' --exec pwd | Select-Object -Last 1)
Write-Host "Using $Distro (WSL $version), user '$user', home $linuxHome."

# 4. The installer inside Ubuntu ---------------------------------------------------------------
Write-Step 'Getting racecar-neo-installer inside Ubuntu'
$scripts = "$linuxHome/racecar-neo-installer/racecar-student/scripts"
$null = Invoke-Wsl -d $Distro --exec test -f "$scripts/setup.sh"
if ($script:WslExit -eq 0) {
    Write-Host "Already there: ~/racecar-neo-installer (kept as it is)."
} else {
    Invoke-InDistro 'Install git' -AsRoot @('sh', '-c',
        'command -v git >/dev/null || { apt-get update -q && DEBIAN_FRONTEND=noninteractive apt-get install -y -q git ca-certificates; }')
    $clone = @('git', 'clone')
    if ($Ref) { $clone += @('--branch', $Ref) }
    Invoke-InDistro 'Clone the installer' ($clone + @($InstallerUrl, 'racecar-neo-installer'))
}

# 5. System packages (as root, so setup.sh needs no sudo password) -----------------------------
Write-Step 'Installing the Ubuntu packages RACECAR Neo needs'
Invoke-InDistro 'Install system packages' -AsRoot @('bash', "$scripts/setup.sh", '--system-deps')

# 6. setup.sh ------------------------------------------------------------------------------------
Write-Step 'Running setup.sh in Ubuntu (simulator, library, labs, Python)'
# The Windows profile reaches setup.sh through WSLENV, so paths with spaces need no quoting.
$env:RACECAR_WIN_PROFILE = $env:USERPROFILE
if ($env:WSLENV -notmatch '(^|:)RACECAR_WIN_PROFILE(/|:|$)') {
    $env:WSLENV = (@($env:WSLENV, 'RACECAR_WIN_PROFILE/u') | Where-Object { $_ }) -join ':'
}
$setup = @('bash', "$scripts/setup.sh", '--yes', '--os', 'windows', '--curriculum', $Curriculum)
if ($Python) { $setup += @('--python', $Python) }
Invoke-InDistro 'setup.sh' $setup

# 7. Start-menu shortcut -----------------------------------------------------------------------
Write-Step 'Creating the RacecarSim shortcut'
$simDir = Join-Path $env:USERPROFILE 'RacecarNeo-Simulator'
$exe = $null
if (Test-Path -LiteralPath $simDir -PathType Container) {
    # RacecarNeo-Simulator\RacecarSim_Windows_v<version>\RacecarSim.exe
    $exe = Get-ChildItem -LiteralPath $simDir -Directory -Filter 'RacecarSim_Windows_*' |
        ForEach-Object { Join-Path $_.FullName 'RacecarSim.exe' } |
        Where-Object { Test-Path -LiteralPath $_ -PathType Leaf } |
        Select-Object -First 1 | ForEach-Object { Get-Item -LiteralPath $_ }
}
$lnk = Join-Path $ShortcutDir 'RacecarSim.lnk'
$shell = New-Object -ComObject WScript.Shell
if (-not $exe) {
    Write-Host "RacecarSim.exe is not in $env:USERPROFILE\RacecarNeo-Simulator yet; no shortcut was made." -ForegroundColor Yellow
} elseif ((Test-Path -LiteralPath $lnk) -and $shell.CreateShortcut($lnk).TargetPath -eq $exe.FullName) {
    Write-Host "Shortcut already there: $lnk"
} elseif ($PSCmdlet.ShouldProcess($lnk, "Create a shortcut to $($exe.FullName)")) {
    $null = New-Item -ItemType Directory -Force -Path $ShortcutDir
    $link = $shell.CreateShortcut($lnk)
    $link.TargetPath = $exe.FullName
    $link.WorkingDirectory = $exe.DirectoryName
    $link.Description = 'RACECAR Neo simulator'
    $link.Save()
    Write-Host "Shortcut: $lnk"
}

Write-Host ''
if ($WhatIfPreference) {
    Write-Host 'Dry run (-WhatIf): nothing was changed. Run again without -WhatIf to install.' -ForegroundColor Yellow
    exit 0
}
Write-Host 'RACECAR Neo is installed.' -ForegroundColor Green
Write-Host "Start RacecarSim from the Start menu, then open Ubuntu ($Distro) and run:  racecar cd  and  racecar sim demo.py"
Write-Host 'If something does not work, run  racecar doctor  in Ubuntu and share its output with your instructor.'
