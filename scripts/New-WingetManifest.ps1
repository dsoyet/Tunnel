[CmdletBinding()]
param([Parameter(Mandatory)][string]$ReleaseInfo, [Parameter(Mandatory)][string]$OutputPath, [ValidateSet('x64','arm64')][string]$Architecture = 'x64')
. "$PSScriptRoot\Common.ps1"
$info = Get-Content -LiteralPath $ReleaseInfo -Raw | ConvertFrom-Json
if ($info.packageVersion -notmatch '^\d+\.\d+\.\d+\.\d+$') { throw 'Invalid manifest version.' }
$lines = @(
    '# yaml-language-server: $schema=https://aka.ms/winget-manifest.singleton.1.28.0.schema.json',
    'PackageIdentifier: Share.OpenAITunnel',
    "PackageVersion: $($info.packageVersion)",
    'PackageLocale: en-US',
    'Publisher: Share',
    'PackageName: OpenAI Tunnel',
    'License: MPL-2.0',
    'ShortDescription: Current-user Windows installer for the official OpenAI Tunnel Client.',
    'PackageUrl: https://github.com/dsoyet/Tunnel',
    'InstallerType: inno',
    'Scope: user',
    "MinimumOSVersion: 10.0.22000.0",
    'UpgradeBehavior: install',
    "ProductCode: '{9E6E70AC-7F05-4D3B-9614-6A21406D3E10}_is1'",
    'InstallerSwitches:',
    '  Silent: /VERYSILENT /SUPPRESSMSGBOXES /NORESTART /SP-',
    '  SilentWithProgress: /SILENT /SUPPRESSMSGBOXES /NORESTART /SP-',
    'AppsAndFeaturesEntries:',
    '  - DisplayName: OpenAI Tunnel',
    '    Publisher: Share',
    "    DisplayVersion: $($info.packageVersion)",
    "    ProductCode: '{9E6E70AC-7F05-4D3B-9614-6A21406D3E10}_is1'",
    'Installers:'
)
$assets = @($info.installers | Where-Object architecture -eq $Architecture)
if ($assets.Count -ne 1) { throw "Expected exactly one installer for singleton manifest: $Architecture" }
foreach ($asset in $assets) {
    if ($asset.url -notmatch '^https://github\.com/dsoyet/Tunnel/releases/download/v[0-9.]+/OpenAITunnel-[0-9.]+-(x64|arm64)-setup\.exe$' -or $asset.sha256 -notmatch '^[a-fA-F0-9]{64}$' -or $asset.architecture -notin @('x64','arm64')) { throw 'Invalid installer metadata.' }
    $lines += "  - Architecture: $($asset.architecture)", "    InstallerUrl: $($asset.url)", "    InstallerSha256: $($asset.sha256.ToUpperInvariant())"
}
$lines += 'ManifestType: singleton', 'ManifestVersion: 1.28.0'
$lines | Set-Content -LiteralPath $OutputPath -Encoding UTF8
