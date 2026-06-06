<# 
.SYNOPSIS
Replace the Clash for Windows bundled core with mihomo.

.EXAMPLE
powershell -ExecutionPolicy Bypass -File .\Install-CFW-Mihomo.ps1

.EXAMPLE
powershell -ExecutionPolicy Bypass -File .\Install-CFW-Mihomo.ps1 -InstallPath "C:\Program Files\Clash for Windows" -ForceStop
#>
[CmdletBinding()]
param(
    [string]$InstallPath,

    [ValidateSet("amd64", "arm64")]
    [string]$Arch = "amd64",

    [switch]$ForceStop,

    [switch]$NoCompatibleBuild,

    [switch]$CreateConfigLink,

    [switch]$KeepRandomControllerPort
)

$ErrorActionPreference = "Stop"
$ProgressPreference = "SilentlyContinue"

function Write-Step {
    param([string]$Message)
    Write-Host "[cfw-mihomo] $Message"
}

function Resolve-CoreTarget {
    param([string]$Root, [string]$Arch)

    $normalized = [System.IO.Path]::GetFullPath($Root)
    $possibleExe = Join-Path $normalized "clash-win64.exe"
    if (Test-Path $possibleExe) {
        return $possibleExe
    }

    $archDir = if ($Arch -eq "arm64") { "arm64" } else { "x64" }
    $candidate = Join-Path $normalized "resources\static\files\win\$archDir\clash-win64.exe"
    if (Test-Path $candidate) {
        return $candidate
    }

    $recursive = Get-ChildItem -LiteralPath $normalized -Filter "clash-win64.exe" -Recurse -ErrorAction SilentlyContinue |
        Where-Object { $_.FullName -match "\\resources\\static\\files\\win\\" } |
        Select-Object -First 1

    if ($recursive) {
        return $recursive.FullName
    }

    return $null
}

function Find-CoreTarget {
    param([string]$InstallPath, [string]$Arch)

    $roots = @()
    if ($InstallPath) {
        $roots += $InstallPath
    }

    $runningRoots = Get-CimInstance Win32_Process -Filter "name='Clash for Windows.exe'" -ErrorAction SilentlyContinue |
        Where-Object { $_.ExecutablePath } |
        ForEach-Object { Split-Path -Parent $_.ExecutablePath }

    $roots += $runningRoots

    $driveRoots = Get-PSDrive -PSProvider FileSystem -ErrorAction SilentlyContinue |
        Where-Object { $_.Root } |
        ForEach-Object { Join-Path $_.Root "Clash for Windows" }

    $roots += $driveRoots

    $roots += @(
        "C:\Program Files\Clash for Windows",
        "C:\Program Files (x86)\Clash for Windows",
        (Join-Path $env:LOCALAPPDATA "Programs\Clash for Windows")
    )

    foreach ($root in $roots | Where-Object { $_ } | Select-Object -Unique) {
        if (-not (Test-Path $root)) {
            continue
        }

        $target = Resolve-CoreTarget -Root $root -Arch $Arch
        if ($target) {
            return $target
        }
    }

    throw "Could not find clash-win64.exe. Pass -InstallPath with either the Clash for Windows install folder or the core folder."
}

function Stop-CfwProcesses {
    param([switch]$ForceStop)

    $names = @("Clash for Windows", "clash-win64")
    $running = Get-Process -ErrorAction SilentlyContinue |
        Where-Object { $names -contains $_.ProcessName }

    if (-not $running) {
        return
    }

    if (-not $ForceStop) {
        $list = ($running | Select-Object -ExpandProperty ProcessName -Unique) -join ", "
        throw "Clash for Windows/core is still running ($list). Exit it from the tray, or rerun with -ForceStop."
    }

    $running | Stop-Process -Force
    Start-Sleep -Seconds 1
}

function Get-MihomoAsset {
    param([string]$Arch, [switch]$NoCompatibleBuild)

    $release = Invoke-RestMethod -Uri "https://api.github.com/repos/MetaCubeX/mihomo/releases/latest"

    if ($Arch -eq "amd64" -and -not $NoCompatibleBuild) {
        $asset = $release.assets |
            Where-Object { $_.name -match "^mihomo-windows-amd64-compatible-.*\.zip$" } |
            Select-Object -First 1
        if ($asset) {
            return @{ Release = $release; Asset = $asset }
        }
    }

    $pattern = if ($Arch -eq "arm64") {
        "^mihomo-windows-arm64-.*\.zip$"
    } else {
        "^mihomo-windows-amd64-v\d+(\.\d+)*\.zip$"
    }

    $asset = $release.assets |
        Where-Object { $_.name -match $pattern } |
        Select-Object -First 1

    if (-not $asset) {
        throw "Could not find a mihomo Windows $Arch release asset in $($release.tag_name)."
    }

    return @{ Release = $release; Asset = $asset }
}

function Install-MihomoCore {
    param([string]$TargetExe, [string]$Arch, [switch]$NoCompatibleBuild)

    $assetInfo = Get-MihomoAsset -Arch $Arch -NoCompatibleBuild:$NoCompatibleBuild
    $release = $assetInfo.Release
    $asset = $assetInfo.Asset

    Write-Step "Latest mihomo release: $($release.tag_name)"
    Write-Step "Downloading $($asset.name)"

    $tempRoot = Join-Path ([System.IO.Path]::GetTempPath()) ("cfw-mihomo-" + [guid]::NewGuid().ToString("N"))
    New-Item -ItemType Directory -Path $tempRoot | Out-Null

    try {
        $zipPath = Join-Path $tempRoot $asset.name
        Invoke-WebRequest -Uri $asset.browser_download_url -OutFile $zipPath

        $extractPath = Join-Path $tempRoot "extract"
        Expand-Archive -LiteralPath $zipPath -DestinationPath $extractPath

        $mihomoExe = Get-ChildItem -LiteralPath $extractPath -Filter "*.exe" -Recurse |
            Where-Object { $_.Name -match "^mihomo.*\.exe$" } |
            Select-Object -First 1

        if (-not $mihomoExe) {
            throw "Downloaded archive did not contain a mihomo .exe file."
        }

        $timestamp = Get-Date -Format "yyyyMMdd-HHmmss"
        $backupPath = "$TargetExe.bak-$timestamp"
        Copy-Item -LiteralPath $TargetExe -Destination $backupPath

        $signPath = "$TargetExe.sign"
        if (Test-Path $signPath) {
            Move-Item -LiteralPath $signPath -Destination "$signPath.bak-$timestamp"
        }

        Copy-Item -LiteralPath $mihomoExe.FullName -Destination $TargetExe -Force

        Write-Step "Replaced: $TargetExe"
        Write-Step "Backup:   $backupPath"
    }
    finally {
        Remove-Item -LiteralPath $tempRoot -Recurse -Force -ErrorAction SilentlyContinue
    }
}

function Ensure-ConfigLink {
    $clashConfig = Join-Path $env:USERPROFILE ".config\clash"
    $mihomoConfig = Join-Path $env:USERPROFILE ".config\mihomo"

    if (Test-Path $mihomoConfig) {
        Write-Step "Config path already exists: $mihomoConfig"
        return
    }

    if (-not (Test-Path $clashConfig)) {
        New-Item -ItemType Directory -Path $clashConfig -Force | Out-Null
    }

    cmd /c mklink /d "$mihomoConfig" "$clashConfig" | Out-Null
    Write-Step "Linked $mihomoConfig -> $clashConfig"
}

function Set-CfwMihomoControllerCompatibility {
    param([switch]$KeepRandomControllerPort)

    if ($KeepRandomControllerPort) {
        return
    }

    $clashDir = Join-Path $env:USERPROFILE ".config\clash"
    $mihomoDir = Join-Path $env:USERPROFILE ".config\mihomo"
    $settingsPath = Join-Path $clashDir "cfw-settings.yaml"
    $clashConfigPath = Join-Path $clashDir "config.yaml"
    $mihomoConfigPath = Join-Path $mihomoDir "config.yaml"
    $timestamp = Get-Date -Format "yyyyMMdd-HHmmss"

    New-Item -ItemType Directory -Force -Path $clashDir | Out-Null
    New-Item -ItemType Directory -Force -Path $mihomoDir | Out-Null

    if (Test-Path $settingsPath) {
        Copy-Item -LiteralPath $settingsPath -Destination "$settingsPath.bak-$timestamp"
        $settings = Get-Content -LiteralPath $settingsPath -Raw
        if ($settings -match "(?m)^randomControllerPort:") {
            $settings = $settings -replace "(?m)^randomControllerPort:.*$", "randomControllerPort: false"
        } else {
            $settings = "randomControllerPort: false`r`n$settings"
        }
        Set-Content -LiteralPath $settingsPath -Value $settings -NoNewline
        Write-Step "Set CFW randomControllerPort to false for old UI compatibility."
    }

    if (-not (Test-Path $clashConfigPath)) {
        @"
mixed-port: 7890
allow-lan: true
external-controller: 127.0.0.1:9090
secret: ""
ipv6: true
log-level: info
mode: rule
"@ | Set-Content -LiteralPath $clashConfigPath -Encoding UTF8
    }

    if (Test-Path $clashConfigPath) {
        Copy-Item -LiteralPath $clashConfigPath -Destination "$clashConfigPath.bak-$timestamp"
        $config = Get-Content -LiteralPath $clashConfigPath -Raw
        if ($config -match "(?m)^external-controller:") {
            $config = $config -replace "(?m)^external-controller:.*$", "external-controller: 127.0.0.1:9090"
        } else {
            $config = "external-controller: 127.0.0.1:9090`r`n$config"
        }

        if ($config -match "(?m)^secret:") {
            $config = $config -replace "(?m)^secret:.*$", 'secret: ""'
        } else {
            $config = $config.TrimEnd() + "`r`n" + 'secret: ""' + "`r`n"
        }
        Set-Content -LiteralPath $clashConfigPath -Value $config -NoNewline -Encoding UTF8
        Write-Step "Set Clash config controller to 127.0.0.1:9090 with empty secret."
    }

    if (Test-Path $mihomoConfigPath) {
        Copy-Item -LiteralPath $mihomoConfigPath -Destination "$mihomoConfigPath.bak-$timestamp"
    }
    Copy-Item -LiteralPath $clashConfigPath -Destination $mihomoConfigPath -Force
    Write-Step "Synced controller config to mihomo path: $mihomoConfigPath"
}

$targetExe = Find-CoreTarget -InstallPath $InstallPath -Arch $Arch
Write-Step "Core target: $targetExe"

Stop-CfwProcesses -ForceStop:$ForceStop

Install-MihomoCore -TargetExe $targetExe -Arch $Arch -NoCompatibleBuild:$NoCompatibleBuild

if ($CreateConfigLink) {
    Ensure-ConfigLink
}

Set-CfwMihomoControllerCompatibility -KeepRandomControllerPort:$KeepRandomControllerPort

Write-Step "Done. Restart Clash for Windows and check the core version/logs for Mihomo or Meta."
