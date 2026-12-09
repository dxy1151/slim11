<#
03-debloat-postinstall.ps1 -- remove bundled apps and the Edge browser from an
*installed* Windows 11, after Setup has finished.

Why post-install: stripping these from install.wim offline is what we tried
first, and Windows Setup refused to install the result ("Windows 11 安装失败")
even when only the registry records were touched. Doing it on a live system
sidesteps whatever Setup depends on, and it is reversible (reinstall the app).

Keeps WebView2: Program Files (x86)\Microsoft\EdgeWebView and
System32\Microsoft-Edge-WebView are untouched, so game launchers, the Xbox app
and anything else hosting WebView2 keep working. No anti-cheat depends on Edge.

Run as Administrator. Add -WhatIf to preview.

  powershell -ExecutionPolicy Bypass -File 03-debloat-postinstall.ps1
  powershell -ExecutionPolicy Bypass -File 03-debloat-postinstall.ps1 -KeepEdge
#>
[CmdletBinding(SupportsShouldProcess = $true)]
param(
    [switch]$KeepEdge,
    [switch]$KeepXbox,
    [string[]]$ExtraApps = @()
)

$ErrorActionPreference = 'Continue'
function Step($m) { Write-Host "==> $m" -ForegroundColor Cyan }
function Ok($m)   { Write-Host "    $m" -ForegroundColor Green }
function Warn($m) { Write-Host "    $m" -ForegroundColor Yellow }

# ---------------------------------------------------------------- bundled apps
# Names are matched as substrings against the package family name.
$apps = @(
    'Microsoft.MicrosoftOfficeHub', 'Clipchamp', 'SolitaireCollection',
    'WindowsFeedbackHub', 'ZuneMusic', 'ZuneVideo', 'GetHelp', 'MSTeams',
    'BingWeather', 'BingNews', 'BingSearch', 'YourPhone', 'CrossDevice',
    'Todos', 'StickyNotes', 'PowerAutomate', 'DevHome', 'OutlookForWindows',
    'QuickAssist', 'Alarms', 'SoundRecorder', 'People', 'SkypeApp',
    'Copilot', 'WebExperience', 'MicrosoftFamily',
    'Microsoft.Paint', 'Microsoft.WindowsCamera'
) + $ExtraApps
if (-not $KeepXbox) {
    $apps += @('GamingApp', 'Xbox.TCUI', 'XboxIdentityProvider',
               'XboxSpeechToTextOverlay', 'XboxGamingOverlay')
}

Step 'removing provisioned app packages (so they do not come back per-user)'
foreach ($p in $apps) {
    Get-AppxProvisionedPackage -Online |
        Where-Object { $_.DisplayName -like "*$p*" } |
        ForEach-Object {
            if ($PSCmdlet.ShouldProcess($_.DisplayName, 'Remove-AppxProvisionedPackage')) {
                try { Remove-AppxProvisionedPackage -Online -PackageName $_.PackageName -ErrorAction Stop | Out-Null; Ok "provisioned: $($_.DisplayName)" }
                catch { Warn "provisioned skip: $($_.DisplayName)" }
            }
        }
}

Step 'removing installed app packages for all users'
foreach ($p in $apps) {
    Get-AppxPackage -AllUsers -Name "*$p*" -ErrorAction SilentlyContinue | ForEach-Object {
        if ($PSCmdlet.ShouldProcess($_.Name, 'Remove-AppxPackage')) {
            try { Remove-AppxPackage -Package $_.PackageFullName -AllUsers -ErrorAction Stop; Ok "removed: $($_.Name)" }
            catch { Warn "skip: $($_.Name)" }
        }
    }
}

# ---------------------------------------------------------------- Edge browser
if (-not $KeepEdge) {
    Step 'removing the Edge browser (WebView2 is kept)'

    foreach ($svc in 'edgeupdate', 'edgeupdatem', 'MicrosoftEdgeElevationService') {
        $s = Get-Service -Name $svc -ErrorAction SilentlyContinue
        if ($s) {
            if ($PSCmdlet.ShouldProcess($svc, 'stop/disable service')) {
                Stop-Service $svc -Force -ErrorAction SilentlyContinue
                Set-Service $svc -StartupType Disabled -ErrorAction SilentlyContinue
                Ok "service stopped: $svc"
            }
        }
    }

    Get-ScheduledTask -TaskName '*Edge*' -ErrorAction SilentlyContinue | ForEach-Object {
        if ($PSCmdlet.ShouldProcess($_.TaskName, 'Disable-ScheduledTask')) {
            Disable-ScheduledTask -TaskName $_.TaskName -ErrorAction SilentlyContinue | Out-Null
            Ok "task disabled: $($_.TaskName)"
        }
    }

    $paths = @(
        "$env:ProgramFiles(x86)\Microsoft\Edge",
        "$env:ProgramFiles(x86)\Microsoft\EdgeCore",
        "$env:ProgramFiles(x86)\Microsoft\EdgeUpdate",
        "$env:ProgramData\Microsoft\EdgeUpdate",
        "$env:ProgramData\Microsoft\Edge",
        "$env:ProgramData\Microsoft\Windows\Start Menu\Programs\Microsoft Edge.lnk"
    )
    foreach ($path in $paths) {
        if (Test-Path $path) {
            if ($PSCmdlet.ShouldProcess($path, 'Remove-Item -Recurse')) {
                try { Remove-Item $path -Recurse -Force -ErrorAction Stop; Ok "deleted: $path" }
                catch { Warn "could not delete (in use?): $path" }
            }
        }
    }

    $keys = @(
        'HKLM:\SOFTWARE\Microsoft\Edge',
        'HKLM:\SOFTWARE\WOW6432Node\Microsoft\Edge',
        'HKLM:\SOFTWARE\Microsoft\EdgeUpdate',
        'HKLM:\SOFTWARE\WOW6432Node\Microsoft\EdgeUpdate',
        'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\Microsoft Edge',
        'HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall\Microsoft Edge'
    )
    foreach ($k in $keys) {
        if (Test-Path $k) {
            if ($PSCmdlet.ShouldProcess($k, 'Remove-Item registry')) {
                Remove-Item $k -Recurse -Force -ErrorAction SilentlyContinue
                Ok "registry removed: $k"
            }
        }
    }

    # keep WebView2 untouched on purpose
    if (Test-Path "$env:ProgramFiles(x86)\Microsoft\EdgeWebView") {
        Ok 'WebView2 runtime kept: EdgeWebView'
    } else {
        Warn 'EdgeWebView not found -- check that WebView2 is still installed'
    }
}

Step 'done'
Write-Host 'Reboot to finish. Reinstall any app you still want from the Store.' -ForegroundColor Cyan
