[CmdletBinding()]
param([string]$Version, [string]$OutputDirectory = (Join-Path $PSScriptRoot '..\.build\upstream'))
. "$PSScriptRoot\Common.ps1"
$release = Get-UpstreamRelease $Version
New-Item -ItemType Directory -Force -Path $OutputDirectory | Out-Null
$records = @()
foreach ($item in (Get-WindowsAssets $release)) {
    $archive = Join-Path $OutputDirectory $item.Asset.name
    $hash = Save-VerifiedAsset $item.Asset $archive
    $destination = Join-Path $OutputDirectory "$($release.tag_name)-$($item.Architecture)"
    if (Test-Path -LiteralPath $destination) { throw "Staging already exists: $destination. Use a clean output directory." }
    Expand-Archive -LiteralPath $archive -DestinationPath $destination
    $executables = @(Get-ChildItem -LiteralPath $destination -Filter tunnel-client.exe -Recurse)
    if ($executables.Count -ne 1) { throw 'Expected exactly one full client executable.' }
    # Keep the complete archive layout, including companion binaries and licenses.
    $root = $executables[0].DirectoryName
    if ($root -ne $destination -and @(Get-ChildItem -LiteralPath $destination).Count -ne 1) { throw 'Unrecognized package layout; review required to avoid dropping package files.' }
    if (-not (Test-Path -LiteralPath (Join-Path $root 'LICENSE')) -or -not (Test-Path -LiteralPath (Join-Path $root 'NOTICE'))) { throw 'Official license/notice missing from archive.' }
    $records += [pscustomobject]@{ architecture = $item.Architecture; upstreamVersion = $release.tag_name; sourceUrl = $item.Asset.browser_download_url; sha256 = $hash; verification = 'GitHub Release Asset Digest (SHA256), HTTPS API'; payloadDirectory = $root }
}
$records
