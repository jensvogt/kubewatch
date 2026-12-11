<#
.SYNOPSIS
    Installs a Qt 6 desktop kit for Windows from the official Qt online repository.

.DESCRIPTION
    From Qt 6.12 on, the Windows packages sit in one folder per compiler
    (qtsdkrepository/windows_x86/desktop/qt6_6121/qt6_6121_msvc2022_64/), which aqtinstall 3.3
    does not read. This script reads that folder's Updates.xml, downloads the archives of the kit's
    main package (qtbase, qtsvg, qtdeclarative, qttools, ... - not the documentation), checks each
    against the SHA-1 published next to it, and extracts them the way aqtinstall would:
    <OutputDir>\<Version>\<msvc2022_64>.

.EXAMPLE
    .\install-qt-windows.ps1 -Version 6.12.1 -Arch win64_msvc2022_64 -OutputDir C:\Qt
#>
param(
    [Parameter(Mandatory = $true)][string]$Version,
    [string]$Arch = "win64_msvc2022_64",
    [Parameter(Mandatory = $true)][string]$OutputDir,
    [string]$BaseUrl = "https://download.qt.io/online/qtsdkrepository/windows_x86/desktop"
)

$ErrorActionPreference = "Stop"
$ProgressPreference = "SilentlyContinue"

$compact = $Version -replace '\.', ''          # 6.12.1 -> 6121
$kit = $Arch -replace '^win64_', ''             # win64_msvc2022_64 -> msvc2022_64
$repo = "$BaseUrl/qt6_$compact/qt6_${compact}_$kit"
$package = "qt.qt6.$compact.$Arch"
$kitDir = Join-Path (Join-Path $OutputDir $Version) $kit
# Archives of the main package not needed to build and deploy an application.
$skip = @('qtdoc')

$work = Join-Path ([System.IO.Path]::GetTempPath()) "qt-$compact-$kit"
New-Item -ItemType Directory -Force -Path $work | Out-Null

function Get-Url([string]$url, [string]$file) {
    & curl.exe --fail --location --silent --show-error --retry 5 --retry-delay 5 --output $file $url
    if ($LASTEXITCODE -ne 0) { throw "Download failed ($LASTEXITCODE): $url" }
}

# The first hexadecimal word of a .sha1/.sha256 file ("<hash>" or "<hash>  <file>").
function Read-Hash([string]$file) {
    $text = (Get-Content -Raw $file).Trim()
    return ($text -split '\s+')[0].ToLowerInvariant()
}

Write-Host "Qt $Version ($Arch) from $repo"
$updates = Join-Path $work "Updates.xml"
Get-Url "$repo/Updates.xml" $updates
Get-Url "$repo/Updates.xml.sha256" "$updates.sha256"
$actual = (Get-FileHash -Algorithm SHA256 $updates).Hash.ToLowerInvariant()
if ($actual -ne (Read-Hash "$updates.sha256")) { throw "Checksum mismatch for Updates.xml" }

[xml]$xml = Get-Content -Raw $updates
$entry = $xml.Updates.PackageUpdate | Where-Object { $_.Name -eq $package } | Select-Object -First 1
if (-not $entry) { throw "Package $package is not in $repo/Updates.xml" }
$archives = $entry.DownloadableArchives -split ',' | ForEach-Object { $_.Trim() } | Where-Object {
    $name = $_
    $_ -and -not ($skip | Where-Object { $name.StartsWith("$_-") })
}
if (-not $archives) { throw "Package $package lists no archives" }

$sevenZip = Get-Command 7z -ErrorAction SilentlyContinue
New-Item -ItemType Directory -Force -Path $kitDir | Out-Null
foreach ($archive in $archives) {
    $remote = "$repo/$package/$($entry.Version)$archive"
    $local = Join-Path $work $archive
    Write-Host "  $archive"
    Get-Url $remote $local
    Get-Url "$remote.sha1" "$local.sha1"
    $sha1 = (Get-FileHash -Algorithm SHA1 $local).Hash.ToLowerInvariant()
    if ($sha1 -ne (Read-Hash "$local.sha1")) { throw "Checksum mismatch for $archive" }

    # The archives hold the kit's own tree (bin\, lib\, ...), so they go straight into the kit dir.
    if ($sevenZip) {
        & $sevenZip.Source x -y -bso0 -bsp0 "-o$kitDir" $local
    } else {
        & tar.exe -xf $local -C $kitDir
    }
    if ($LASTEXITCODE -ne 0) { throw "Extracting $archive failed ($LASTEXITCODE)" }
    Remove-Item $local, "$local.sha1"
}

if (-not (Test-Path (Join-Path $kitDir "lib\cmake\Qt6\Qt6Config.cmake"))) {
    throw "Qt6Config.cmake not found under $kitDir - the archives' layout is not the expected one"
}
Write-Host "Qt $Version installed to $kitDir"
