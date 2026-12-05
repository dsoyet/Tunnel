# Downloads official portable binaries for manifest validation; does not register App Installer.
[CmdletBinding()]
param([string]$Directory = (Join-Path $PSScriptRoot '..\tools\winget'), [switch]$Register)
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
if ($Register) {
    $dependencyAsset=@($release.assets|Where-Object name -eq 'DesktopAppInstaller_Dependencies.zip')
    if($dependencyAsset.Count -ne 1 -or $dependencyAsset[0].digest -notmatch '^sha256:([a-fA-F0-9]{64})$'){throw 'Official Winget dependency digest missing.'}
    $dependencyHash=$Matches[1]
    $dependencyZip=Join-Path $Directory 'dependencies.zip'
    Invoke-WebRequest $dependencyAsset[0].browser_download_url -OutFile $dependencyZip
    if((Get-FileHash $dependencyZip -Algorithm SHA256).Hash -ne $dependencyHash){throw 'Winget dependency digest mismatch.'}
    $dependencies=Join-Path $Directory 'dependencies'
    Expand-Archive $dependencyZip -DestinationPath $dependencies -Force
    $bundle=Join-Path $Directory 'AppInstaller.msixbundle';Copy-Item $archive $bundle -Force
    $helper=Join-Path $Directory 'Register-AppInstaller.ps1'
    @'
param([string]$Bundle,[string]$Dependencies)
$ErrorActionPreference='Stop'
Import-Module "$env:SystemRoot\System32\WindowsPowerShell\v1.0\Modules\Appx\Appx.psd1"
$packages=@(Get-ChildItem (Join-Path $Dependencies 'x64') -Filter '*.appx' -File | Select-Object -ExpandProperty FullName)
Add-AppxPackage -Path $Bundle -DependencyPath $packages -ForceApplicationShutdown
$alias=Join-Path $env:LOCALAPPDATA 'Microsoft\WindowsApps\winget.exe'
if(-not(Test-Path -LiteralPath $alias)){throw 'Winget application execution alias was not registered.'}
$alias
'@ | Set-Content -LiteralPath $helper -Encoding UTF8
    $registered=& "$env:SystemRoot\System32\WindowsPowerShell\v1.0\powershell.exe" -NoProfile -NonInteractive -ExecutionPolicy Bypass -File $helper -Bundle $bundle -Dependencies $dependencies
    if($LASTEXITCODE -ne 0){throw 'App Installer registration failed.'}
    return $registered
}
Join-Path $Directory 'x64\winget.exe'
