[CmdletBinding()]
param([string]$Directory = (Join-Path $PSScriptRoot '..\tools'))
. "$PSScriptRoot\Common.ps1"
$config = Get-Content "$PSScriptRoot\..\packaging.json" -Raw | ConvertFrom-Json
New-Item -ItemType Directory -Force -Path $Directory | Out-Null
$Directory = (Resolve-Path -LiteralPath $Directory).ProviderPath
$tag = 'is-' + $config.innoVersion.Replace('.','_')
$release = Get-GitHubJson "https://api.github.com/repos/jrsoftware/issrc/releases/tags/$tag"
$assets = @($release.assets | Where-Object name -eq "innosetup-$($config.innoVersion).exe")
if ($assets.Count -ne 1) { throw 'Pinned Inno Setup asset missing.' }
$asset = $assets[0]
$setup = Join-Path $Directory $asset.name
Invoke-WebRequest -Uri $asset.browser_download_url -OutFile $setup
if ($asset.digest -and $asset.digest -match '^sha256:([a-fA-F0-9]{64})$') {
    if ((Get-FileHash $setup -Algorithm SHA256).Hash -ne $Matches[1]) { throw 'Compiler digest mismatch.' }
} else {
    $signature = Get-AuthenticodeSignature -LiteralPath $setup
    if ($signature.Status -ne 'Valid' -or $signature.SignerCertificate.Subject -notmatch 'Jordan Russell') { throw 'Compiler signature verification failed.' }
}
$destination = Join-Path $Directory 'inno'
$process = Start-Process -FilePath $setup -ArgumentList @('/VERYSILENT','/SUPPRESSMSGBOXES','/NORESTART','/CURRENTUSER','/NOICONS',('/DIR="' + $destination + '"')) -WindowStyle Hidden -Wait -PassThru
if ($process.ExitCode -ne 0) { throw "Compiler setup failed: $($process.ExitCode)" }
Join-Path $destination 'ISCC.exe'
