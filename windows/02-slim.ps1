# 02-slim.ps1 -- remove a conservative, documented set of components from a
# mounted Windows image, then export a new install.wim.
#
# Scope is deliberately narrow: provisioned Appx packages from an allow list,
# plus wallpapers. Everything security- or anti-cheat-related is on a hard block
# list that aborts the run if the allow list ever overlaps it.
#
# Dry run by default. Use -Apply to actually modify.
# ASCII only on purpose (PowerShell 5.1 + ANSI code page).
#
# Usage:
#   .\02-slim.ps1 -ImagePath D:\mount                     # dry run
#   .\02-slim.ps1 -ImagePath D:\mount -Apply -OutWim D:\install-slim.wim
#   .\02-slim.ps1 -Wim D:\sources\install.wim -Mount D:\mount -Apply -OutWim D:\slim.wim

param(
    [string]$ImagePath = '',
    [string]$Wim = '',
    [string]$Mount = '',
    [string]$OutWim = '',
    [int]$Index = 1,
    [switch]$Apply,
    [switch]$KeepWallpapers
)

$ErrorActionPreference = 'Stop'

function Need-Admin {
    $id = [Security.Principal.WindowsIdentity]::GetCurrent()
    $p = New-Object Security.Principal.WindowsPrincipal($id)
    if (-not $p.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) {
        throw 'Administrator PowerShell required.'
    }
}

# --- allow list: safe to remove, matched against DisplayName ---------------
$SafeAppx = @(
    'Clipchamp',
    'BingWeather',
    'BingNews',
    'SolitaireCollection',
    'ZuneMusic',
    'ZuneVideo',
    'WindowsFeedbackHub',
    'GetHelp',
    'Getstarted',
    'WindowsMaps',
    'People',
    'SkypeApp',
    'Teams',
    'OneDriveSync',
    'Copilot',
    'WindowsCommunicationsApps',
    'MicrosoftOfficeHub',
    'Xbox.TCUI',
    'XboxGamingOverlay',
    'XboxIdentityProvider',
    'XboxSpeechToTextOverlay',
    'GamingApp',
    'Todos',
    'StickyNotes',
    'PowerAutomate',
    'DevHome',
    'OutlookForWindows',
    'QuickAssist',
    'Alarms',
    'SoundRecorder',
    'YourPhone',
    'CrossDevice',
    'BingSearch',
    'WebExperience'
)

# --- hard block list: must never be removed -------------------------------
# These either back the shell, provide security, or are required by games with
# anti-cheat. If anything here matches, we abort instead of guessing.
$NeverRemove = @(
    'Windows.Search',
    'StartMenuExperienceHost',
    'ShellExperienceHost',
    'GamingServices',
    'SecHealthUI',
    'SenseClient',
    'SecureBoot',
    'DeviceGuard',
    'Security-Center',
    'WindowsAppRuntime',
    'VCLibs',
    'UI.Xaml',
    'DesktopAppInstaller',
    'StorePurchaseApp',
    'WindowsStore',
    'Notepad',
    'Paint',
    'Calculator',
    'Photos',
    'Camera',
    'ScreenSketch',
    'Terminal'
)

Need-Admin

if (-not $ImagePath -and $Wim) {
    if (-not $Mount) { throw 'Give -Mount together with -Wim.' }
    New-Item -ItemType Directory -Force -Path $Mount | Out-Null
    Write-Host "Mounting $Wim [$Index] -> $Mount"
    Mount-WindowsImage -ImagePath $Wim -Index $Index -Path $Mount | Out-Null
    $ImagePath = $Mount
    $script:Mounted = $true
}
if (-not $ImagePath) { throw 'Usage: .\02-slim.ps1 -ImagePath <mounted image>' }
if (-not (Test-Path -LiteralPath $ImagePath)) { throw "Path not found: $ImagePath" }

try {
    $prov = Get-AppxProvisionedPackage -Path $ImagePath
    $hit = @()
    foreach ($p in $prov) {
        foreach ($pat in $SafeAppx) {
            if ($p.DisplayName -match [regex]::Escape($pat)) { $hit += $p; break }
        }
    }

    Write-Host ''
    Write-Host '== matched for removal'
    if ($hit.Count -gt 0) {
        $hit | Select-Object DisplayName, PackageName |
            Format-Table -AutoSize -Wrap | Out-String -Width 200 | Write-Host
    } else {
        Write-Host '   nothing matched.'
    }

    # --- safety interlock --------------------------------------------------
    $risky = @()
    foreach ($p in $hit) {
        foreach ($pat in $NeverRemove) {
            if ($p.DisplayName -match [regex]::Escape($pat)) { $risky += $p.DisplayName; break }
        }
    }
    if ($risky.Count -gt 0) {
        throw ('BLOCKED: allow list overlaps hard block list -> ' + ($risky -join ', '))
    }

    if (-not $Apply) {
        Write-Host ''
        Write-Host 'Dry run complete. Nothing changed. Re-run with -Apply and -OutWim to commit.'
        return
    }

    Write-Host ''
    Write-Host '== removing Appx'
    foreach ($p in $hit) {
        Write-Host ('   - ' + $p.DisplayName)
        Remove-AppxProvisionedPackage -Path $ImagePath -PackageName $p.PackageName | Out-Null
    }

    if (-not $KeepWallpapers) {
        Write-Host '== removing wallpapers'
        Remove-Item (Join-Path $ImagePath 'Windows\Web\Wallpaper\*') -Recurse -Force -ErrorAction SilentlyContinue
        Remove-Item (Join-Path $ImagePath 'Windows\Web\Screen\*')    -Recurse -Force -ErrorAction SilentlyContinue
    }

    if (-not $OutWim) {
        Write-Host 'No -OutWim given; leaving the mounted image modified.'
        Write-Host 'Export it yourself with Export-WindowsImage, or unmount with -Save.'
        return
    }

    Write-Host ('== exporting -> ' + $OutWim)
    $outDir = Split-Path -Parent $OutWim
    if ($outDir -and -not (Test-Path -LiteralPath $outDir)) {
        New-Item -ItemType Directory -Force -Path $outDir | Out-Null
    }
    Export-WindowsImage -SourceImagePath (Join-Path $ImagePath '..\install.wim') `
        -SourceIndex $Index -DestinationImagePath $OutWim -CompressionType Max -ErrorAction SilentlyContinue
    if (-not (Test-Path -LiteralPath $OutWim)) {
        Write-Warning 'Export-WindowsImage needs the source WIM path; use wimlib-imagex on Linux instead:'
        Write-Warning ('  wimlib-imagex capture <mountdir> ' + $OutWim + ' slim --compress=LZX')
    } else {
        Write-Host ('   done: {0:N2} GB' -f ((Get-Item $OutWim).Length / 1GB))
    }
}
finally {
    if ($script:Mounted) {
        Dismount-WindowsImage -Path $ImagePath -Discard -ErrorAction SilentlyContinue | Out-Null
        Write-Host 'Image dismounted (changes discarded).'
    }
}
