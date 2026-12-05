[CmdletBinding()]
param([switch]$CheckOnly)
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
function Get-DownloadSha256([string]$Path) {
    $stream=[IO.File]::OpenRead($Path); $sha=[Security.Cryptography.SHA256]::Create()
    try { ([BitConverter]::ToString($sha.ComputeHash($stream))).Replace('-','') }
    finally { $stream.Dispose(); $sha.Dispose() }
}
$base = 'https://api.github.com/repos/dsoyet/Tunnel/releases/latest'
$headers = @{ 'User-Agent' = 'OpenAITunnel-Updater'; Accept = 'application/vnd.github+json' }
$release = Invoke-RestMethod -Uri $base -Headers $headers
if ($release.draft -or $release.prerelease -or $release.tag_name -notmatch '^v(\d+\.\d+\.\d+\.\d+)$') { throw 'Invalid stable installer release.' }
$version = $Matches[1]
$key = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Uninstall\{9E6E70AC-7F05-4D3B-9614-6A21406D3E10}_is1'
$installed = if (Test-Path $key) { (Get-ItemProperty $key).DisplayVersion } else { $null }
if ($installed -and [version]$installed -ge [version]$version) { Write-Output "Already current: $installed"; return }
Write-Output "Installed: $installed; available: $version"
if ($CheckOnly) { return }
$winget = Get-Command winget.exe -ErrorAction Stop
$architecture = if ($env:PROCESSOR_ARCHITECTURE -eq 'ARM64' -or $env:PROCESSOR_ARCHITEW6432 -eq 'ARM64') { 'arm64' } else { 'x64' }
$manifestName = if ($architecture -eq 'arm64') { 'Share.OpenAITunnel.arm64.yaml' } else { 'Share.OpenAITunnel.yaml' }
$asset = @($release.assets | Where-Object name -eq $manifestName)
if ($asset.Count -ne 1 -or $asset[0].digest -notmatch '^sha256:([a-fA-F0-9]{64})$') { throw 'Manifest lacks trusted GitHub digest.' }
$digest = $Matches[1]
$prefix = "https://github.com/dsoyet/Tunnel/releases/download/v$version/"
if ($asset[0].browser_download_url -cne ($prefix + $manifestName)) { throw 'Manifest origin mismatch.' }
$temp = Join-Path ([IO.Path]::GetTempPath()) ('OpenAITunnel-' + [guid]::NewGuid().ToString('N'))
New-Item -ItemType Directory -Path $temp | Out-Null
try {
    $manifest = Join-Path $temp 'Share.OpenAITunnel.yaml'
    Invoke-WebRequest -Uri $asset[0].browser_download_url -OutFile $manifest
    if ((Get-DownloadSha256 $manifest) -ne $digest) { throw 'Manifest digest mismatch.' }
    $text = Get-Content -LiteralPath $manifest -Raw
    # Fail closed: only accept the exact canonical manifest emitted by this installer project.
    # Restrict all installer URLs, architecture/hash pairs, identity, version and switches.
    $required = @('PackageIdentifier: Share.OpenAITunnel',"PackageVersion: $version",'Publisher: Share','PackageName: OpenAI Tunnel','InstallerType: inno','Scope: user',"ProductCode: '{9E6E70AC-7F05-4D3B-9614-6A21406D3E10}_is1'")
    foreach ($line in $required) { if (-not ($text -split '\r?\n' -ccontains $line)) { throw "Unexpected manifest field: $line" } }
    $urls = [regex]::Matches($text,'(?m)^\s+InstallerUrl: (\S+)\r?$')
    if ($urls.Count -ne 1) { throw 'Unexpected singleton installer count.' }
    foreach ($url in $urls) {
        $expected = '^' + [regex]::Escape($prefix + "OpenAITunnel-$version-") + '(x64|arm64)-setup\.exe$'
        if ($url.Groups[1].Value -cnotmatch $expected) { throw 'Unexpected installer origin/version.' }
    }
    # Compare the entire downloaded file to a locally generated allowlisted canonical shape.
    $entries = [regex]::Matches($text,'(?m)^  - Architecture: (x64|arm64)\r?\n    InstallerUrl: (\S+)\r?\n    InstallerSha256: ([A-F0-9]{64})\r?$')
    if ($entries.Count -ne $urls.Count) { throw 'Malformed installer block.' }
    $canonical = @(
        '# yaml-language-server: $schema=https://aka.ms/winget-manifest.singleton.1.28.0.schema.json',
        'PackageIdentifier: Share.OpenAITunnel', "PackageVersion: $version", 'PackageLocale: en-US',
        'Publisher: Share', 'PackageName: OpenAI Tunnel', 'License: MPL-2.0',
        'ShortDescription: Current-user Windows installer for the official OpenAI Tunnel Client.',
        'PackageUrl: https://github.com/dsoyet/Tunnel', 'InstallerType: inno', 'Scope: user',
        'MinimumOSVersion: 10.0.22000.0', 'UpgradeBehavior: install',
        "ProductCode: '{9E6E70AC-7F05-4D3B-9614-6A21406D3E10}_is1'", 'InstallerSwitches:',
        '  Silent: /VERYSILENT /SUPPRESSMSGBOXES /NORESTART /SP-',
        '  SilentWithProgress: /SILENT /SUPPRESSMSGBOXES /NORESTART /SP-',
        'AppsAndFeaturesEntries:', '  - DisplayName: OpenAI Tunnel', '    Publisher: Share',
        "    DisplayVersion: $version", "    ProductCode: '{9E6E70AC-7F05-4D3B-9614-6A21406D3E10}_is1'", 'Installers:'
    )
    $architectures = @()
    foreach ($entry in $entries) {
        $entryArch = $entry.Groups[1].Value
        if ($entryArch -ne $architecture -or $entryArch -in $architectures) { throw 'Unexpected architecture.' }
        $architectures += $entryArch
        $canonical += "  - Architecture: $entryArch", "    InstallerUrl: $($entry.Groups[2].Value)", "    InstallerSha256: $($entry.Groups[3].Value)"
    }
    $canonical += 'ManifestType: singleton', 'ManifestVersion: 1.28.0'
    if ($text.Replace("`r",'').TrimEnd("`n") -cne ($canonical -join "`n")) { throw 'Manifest differs from the supported canonical format; update this script before proceeding.' }
    $allowedTail = "ManifestType: singleton`nManifestVersion: 1.28.0"
    if (-not $text.Replace("`r",'').TrimEnd().EndsWith($allowedTail)) { throw 'Invalid manifest type/schema.' }
    & $winget.Source validate --manifest $manifest --disable-interactivity
    if ($LASTEXITCODE -ne 0) { throw 'winget validate failed. Update App Installer if necessary.' }
    $verb = if ($installed) { 'upgrade' } else { 'install' }
    & $winget.Source $verb --manifest $manifest --scope user --silent --accept-package-agreements --accept-source-agreements --disable-interactivity
    if ($LASTEXITCODE -ne 0) { throw "winget $verb failed (exit $LASTEXITCODE). Local manifests may require administrator-enabled LocalManifestFiles policy; run winget settings --enable LocalManifestFiles once in an elevated terminal." }
    $after = (Get-ItemProperty $key).DisplayVersion
    if ([version]$after -ne [version]$version) { throw 'Installed version did not match requested release.' }
    Write-Output "OpenAI Tunnel updated to $after via winget."
} finally { Remove-Item -LiteralPath $temp -Recurse -Force }
