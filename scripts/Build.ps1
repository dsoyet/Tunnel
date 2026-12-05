[CmdletBinding()]
param([string]$Version, [int]$Revision = 0, [string]$Iscc, [string]$OutputDirectory = (Join-Path $PSScriptRoot '..\dist'))
. "$PSScriptRoot\Common.ps1"
$root = Split-Path -Parent $PSScriptRoot
$config = Get-Content (Join-Path $root 'packaging.json') -Raw | ConvertFrom-Json
if (-not $Revision) { $Revision = $config.revision }
$release = Get-UpstreamRelease $Version
$packageVersion = Get-PackageVersion $release.tag_name $Revision
if (-not $Iscc) { $command = Get-Command ISCC.exe -ErrorAction SilentlyContinue; if ($command) { $Iscc = $command.Source } }
if (-not $Iscc) { throw "Supply -Iscc pointing to Inno Setup $($config.innoVersion) ISCC.exe." }
$Iscc = (Resolve-Path -LiteralPath $Iscc).ProviderPath
# Tunnel.iss asserts the compiler's own preprocessor Ver. Official compiler PE versions are 0.0.0.0.
New-Item -ItemType Directory -Force -Path $OutputDirectory | Out-Null
$OutputDirectory = (Resolve-Path -LiteralPath $OutputDirectory).ProviderPath
$staging = Join-Path $root ('.build\' + [guid]::NewGuid().ToString('N'))
$sources = @(& "$PSScriptRoot\Get-Upstream.ps1" -Version $release.tag_name -OutputDirectory $staging)
$info = [ordered]@{ schemaVersion = 1; packageVersion = $packageVersion; upstreamVersion = $release.tag_name; packagingRevision = $Revision; repository = $config.repository; tag = "v$packageVersion"; installers = @(); sources = @() }
foreach ($source in $sources) {
    $info.sources += @{ architecture = $source.architecture; upstreamVersion = $source.upstreamVersion; sourceUrl = $source.sourceUrl; sha256 = $source.sha256; verification = $source.verification }
}
$metadata = Join-Path $staging 'release-info.json'
$sources | ConvertTo-Json -Depth 6 | Set-Content (Join-Path $root '.build\last-build.json') -Encoding UTF8
$info | ConvertTo-Json -Depth 10 | Set-Content -LiteralPath $metadata -Encoding UTF8
foreach ($source in $sources) {
    & $Iscc "/DPackageVersion=$packageVersion" "/DTargetArch=$($source.architecture)" "/DPayloadDir=$($source.payloadDirectory)" "/DMetadataFile=$metadata" "/O$OutputDirectory" (Join-Path $root 'Tunnel.iss')
    if ($LASTEXITCODE -ne 0) { throw "Inno Setup failed: $LASTEXITCODE" }
    $name = "OpenAITunnel-$packageVersion-$($source.architecture)-setup.exe"
    $file = Join-Path $OutputDirectory $name
    if ([version](Get-Item -LiteralPath $file).VersionInfo.ProductVersion -ne [version]$packageVersion) { throw 'Installer version does not match package version.' }
    $info.installers += @{ architecture = $source.architecture; fileName = $name; url = "https://github.com/$($config.repository)/releases/download/v$packageVersion/$name"; sha256 = (Get-FileHash -LiteralPath $file -Algorithm SHA256).Hash.ToLowerInvariant() }
}
$releaseInfo = Join-Path $OutputDirectory 'release-info.json'
$info | ConvertTo-Json -Depth 10 | Set-Content -LiteralPath $releaseInfo -Encoding UTF8
& "$PSScriptRoot\New-WingetManifest.ps1" -ReleaseInfo $releaseInfo -OutputPath (Join-Path $OutputDirectory 'Share.OpenAITunnel.yaml')
if (@($info.installers | Where-Object architecture -eq 'arm64').Count) {
    & "$PSScriptRoot\New-WingetManifest.ps1" -ReleaseInfo $releaseInfo -Architecture arm64 -OutputPath (Join-Path $OutputDirectory 'Share.OpenAITunnel.arm64.yaml')
}
$info.installers | ForEach-Object { "$($_.sha256)  $($_.fileName)" } | Set-Content (Join-Path $OutputDirectory 'SHA256SUMS.txt') -Encoding ascii
$info.sources | ConvertTo-Json -Depth 5 | Set-Content (Join-Path $OutputDirectory 'upstream-sources.json') -Encoding UTF8
Write-Output "Built OpenAI Tunnel $packageVersion from $($release.tag_name): $OutputDirectory"
