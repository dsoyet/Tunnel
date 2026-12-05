# Downloads official portable binaries for manifest validation; does not register App Installer.
[CmdletBinding()]
param([string]$Directory = (Join-Path $PSScriptRoot '..\tools\winget'))
. "$PSScriptRoot\Common.ps1"
New-Item -ItemType Directory -Path $Directory -Force | Out-Null
$Directory = (Resolve-Path -LiteralPath $Directory).ProviderPath
$release = Get-GitHubJson 'https://api.github.com/repos/microsoft/winget-cli/releases/latest'
$assets = @($release.assets | Where-Object name -like '*.msixbundle')
if ($assets.Count -ne 1) { throw 'Official Winget bundle missing.' }
$asset = $assets[0]
if ($asset.digest -notmatch '^sha256:([a-fA-F0-9]{64})$') { throw 'Winget bundle lacks official digest.' }
$hash = $Matches[1]
$archive = Join-Path $Directory 'bundle.zip'
Invoke-WebRequest $asset.browser_download_url -OutFile $archive
if ((Get-FileHash $archive -Algorithm SHA256).Hash -ne $hash) { throw 'Winget digest mismatch.' }
Expand-Archive $archive -DestinationPath (Join-Path $Directory 'bundle') -Force
$msix = @(Get-ChildItem (Join-Path $Directory 'bundle') -Filter '*x64*.msix' | Where-Object Name -notlike '*scale*')
if ($msix.Count -ne 1) { throw 'Ambiguous Winget x64 package.' }
$zip = Join-Path $Directory 'x64.zip'; Copy-Item $msix[0].FullName $zip
Expand-Archive $zip -DestinationPath (Join-Path $Directory 'x64') -Force
Join-Path $Directory 'x64\winget.exe'
