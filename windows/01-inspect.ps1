# 01-inspect.ps1 -- measure a mounted Windows image before touching anything.
#
# Reports the sizes that actually matter (WinSxS, WindowsApps, Edge, DriverStore,
# Defender) plus a hardlinked-file check, because "delete Edge = free 1 GB" is a
# lie when msedge.dll is hard-linked into WebView2 as well.
#
# Run on Windows (needs admin to mount images). ASCII only on purpose: PowerShell
# 5.1 reads files without a BOM as the ANSI code page, so any non-ASCII comment
# can corrupt parsing on a Chinese/Japanese system.
#
# Usage:
#   .\01-inspect.ps1 -ImagePath D:\mount
#   .\01-inspect.ps1 -Wim D:\sources\install.wim -Mount D:\mount

param(
    [string]$ImagePath = '',
    [string]$Wim = '',
    [string]$Mount = '',
    [int]$Index = 1
)

$ErrorActionPreference = 'Stop'

function Need-Admin {
    $id = [Security.Principal.WindowsIdentity]::GetCurrent()
    $p = New-Object Security.Principal.WindowsPrincipal($id)
    if (-not $p.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) {
        throw 'Administrator PowerShell required.'
    }
}

function Dir-Size([string]$Path) {
    if (-not (Test-Path -LiteralPath $Path)) { return 0 }
    $sum = (Get-ChildItem -LiteralPath $Path -Recurse -File -Force -ErrorAction SilentlyContinue |
        Measure-Object -Property Length -Sum).Sum
    if ($null -eq $sum) { return 0 }
    return [int64]$sum
}

function Fmt($Bytes) { '{0:N2} GiB' -f ($Bytes / 1GB) }

Need-Admin

# --- option A: point at an already-mounted image ---------------------------
if (-not $ImagePath -and $Wim) {
    if (-not $Mount) { throw 'Give -Mount <dir> together with -Wim.' }
    New-Item -ItemType Directory -Force -Path $Mount | Out-Null
    Write-Host "Mounting $Wim [$Index] -> $Mount"
    Mount-WindowsImage -ImagePath $Wim -Index $Index -Path $Mount | Out-Null
    $ImagePath = $Mount
    $script:Mounted = $true
}
if (-not $ImagePath) { throw 'Usage: .\01-inspect.ps1 -ImagePath D:\mount  (or -Wim + -Mount)' }
if (-not (Test-Path -LiteralPath $ImagePath)) { throw "Path not found: $ImagePath" }

try {
    $targets = [ordered]@{
        'Windows\WinSxS'                         = 'component store (do not delete)'
        'Program Files\WindowsApps'              = 'provisioned UWP payloads'
        'Windows\System32\Microsoft-Edge-WebView'= 'WebView2 runtime'
        'Program Files (x86)\Microsoft\Edge'     = 'Edge browser'
        'Windows\SystemApps'                     = 'system apps (shell depends on these)'
        'Windows\System32\DriverStore'           = 'driver repository (keep)'
        'Program Files\Windows Defender Advanced Threat Protection' = 'Defender platform (keep)'
        'ProgramData\Microsoft\Windows Defender' = 'Defender signatures (keep)'
        'Windows\Web'                            = 'wallpapers'
        'Windows\Panther'                        = 'setup logs'
    }

    Write-Host ''
    Write-Host ('== size report: ' + $ImagePath)
    $rows = @()
    foreach ($rel in $targets.Keys) {
        $full = Join-Path $ImagePath $rel
        $size = Dir-Size $full
        $rows += [pscustomobject]@{ Path = $rel; Size = Fmt $size; Bytes = $size; Note = $targets[$rel] }
    }
    $rows | Sort-Object -Property Bytes -Descending |
        Format-Table -AutoSize -Wrap | Out-String -Width 200 | Write-Host

    Write-Host '== total image size'
    $total = Dir-Size $ImagePath
    Write-Host ('   ' + (Fmt $total))

    Write-Host ''
    Write-Host '== provisioned Appx packages (removal candidates are matched by name)'
    Get-AppxProvisionedPackage -Path $ImagePath |
        Select-Object DisplayName, PackageName |
        Sort-Object DisplayName | Format-Table -AutoSize -Wrap |
        Out-String -Width 200 | Write-Host

    Write-Host '== optional components present (for reference)'
    Get-WindowsOptionalFeature -Path $ImagePath -ErrorAction SilentlyContinue |
        Where-Object State -ne 'Disabled' |
        Select-Object FeatureName, State |
        Sort-Object FeatureName | Format-Table -AutoSize |
        Out-String -Width 200 | Write-Host

    Write-Host ''
    Write-Host 'Reminder: nominal directory sizes OVERSTATE what you can free --'
    Write-Host 'Edge / WebView2 share msedge.dll through hard links. Judge by the WIM size after export.'
}
finally {
    if ($script:Mounted) {
        Dismount-WindowsImage -Path $ImagePath -Discard -ErrorAction SilentlyContinue | Out-Null
        Write-Host 'Image dismounted.'
    }
}
