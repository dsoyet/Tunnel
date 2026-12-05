# Mock only remote transport, registry and the Winget executable; never touch a real install.
$ErrorActionPreference='Stop'
$root=Split-Path -Parent $PSScriptRoot
$testDir=Join-Path $root ('.build\updater-' + [guid]::NewGuid().ToString('N'))
New-Item -ItemType Directory -Path $testDir | Out-Null
$fakeSource=@'
using System;
using System.IO;
class FakeWinget {
    static int Main(string[] args) {
        File.AppendAllText(Path.Combine(AppDomain.CurrentDomain.BaseDirectory,"calls.txt"),args[0]+Environment.NewLine);
        return 0;
    }
}
'@
$fakeSource|Set-Content (Join-Path $testDir 'FakeWinget.cs') -Encoding UTF8
$csc=Join-Path $env:SystemRoot 'Microsoft.NET\Framework64\v4.0.30319\csc.exe'
& $csc /nologo ('/out:'+(Join-Path $testDir 'winget.exe')) (Join-Path $testDir 'FakeWinget.cs')
if($LASTEXITCODE -ne 0) {throw 'Updater fixture failed to compile.'}
$envPath=$env:Path
$env:Path="$testDir;$envPath"
$state=@{Installed=$true;RegistryReads=0;Tamper=$false;BadDigest=$false;TempPaths=@()}
$original=[IO.File]::ReadAllText((Join-Path $root 'dist\Share.OpenAITunnel.yaml'))
$releaseVersion=(Get-Content (Join-Path $root 'dist\release-info.json') -Raw|ConvertFrom-Json).packageVersion
function Invoke-RestMethod {
    param($Uri,$Headers)
    $verifiedText=if($state.Tamper){$original.Replace('InstallerType: inno','InstallerType: exe')}else{$original}
    $bytes=[Text.Encoding]::UTF8.GetBytes($verifiedText)
    $sha=[Security.Cryptography.SHA256]::Create()
    try {$hash=([BitConverter]::ToString($sha.ComputeHash($bytes))).Replace('-','').ToLowerInvariant()} finally {$sha.Dispose()}
    if($state.BadDigest) {$hash='0'*64}
    [pscustomobject]@{draft=$false;prerelease=$false;tag_name="v$releaseVersion";assets=@([pscustomobject]@{name='Share.OpenAITunnel.yaml';digest="sha256:$hash";browser_download_url="https://github.com/dsoyet/Tunnel/releases/download/v$releaseVersion/Share.OpenAITunnel.yaml"})}
}
function Invoke-WebRequest {
    param($Uri,$OutFile)
    $text=$original
    if($state.Tamper) {$text=$text.Replace('InstallerType: inno','InstallerType: exe')}
    [IO.File]::WriteAllText($OutFile,$text,[Text.UTF8Encoding]::new($false))
    $state.TempPaths+=Split-Path $OutFile -Parent
}
function Test-Path {
    param($Path,$LiteralPath)
    if($Path -like 'HKCU:*') {return $state.Installed}
    Microsoft.PowerShell.Management\Test-Path @PSBoundParameters
}
function Get-ItemProperty {
    param($Path)
    $state.RegistryReads++
    [pscustomobject]@{DisplayVersion=$(if($state.Installed -and $state.RegistryReads -eq 1){'0.0.0.1'}else{$releaseVersion})}
}
try {
    & "$root\scripts\Update-OpenAITunnel.ps1" -CheckOnly
    if(Microsoft.PowerShell.Management\Test-Path (Join-Path $testDir 'calls.txt')) {throw 'CheckOnly invoked Winget.'}
    foreach($installed in @($true,$false)) {
        $state.Installed=$installed;$state.RegistryReads=0
        & "$root\scripts\Update-OpenAITunnel.ps1"
    }
    foreach($failure in @('Tamper','BadDigest')) {
        $state.RegistryReads=0;$state[$failure]=$true;$rejected=$false
        try {& "$root\scripts\Update-OpenAITunnel.ps1"} catch {$rejected=$true}
        $state[$failure]=$false
        if(-not $rejected) {throw "Updater accepted $failure fixture."}
    }
    $calls=@(Get-Content (Join-Path $testDir 'calls.txt'))
    if(($calls -join ',') -ne 'validate,upgrade,validate,install') {throw 'Unexpected Winget invocation sequence.'}
    foreach($path in $state.TempPaths) {if(Microsoft.PowerShell.Management\Test-Path -LiteralPath $path){throw 'Updater leaked temporary files.'}}
    'PASS: check-only, Winget upgrade/install delegation, tamper/digest rejection and temporary cleanup (mock transport/registry).'
} finally {$env:Path=$envPath}
