# Disposable CI account only. Uses a loopback source to test unpublished build artifacts.
[CmdletBinding()]
param([Parameter(Mandatory)][string]$Distribution,[Parameter(Mandatory)][string]$Iscc,[switch]$EnableLocalManifests)
$ErrorActionPreference='Stop'
$root=Split-Path -Parent $PSScriptRoot
$key='HKCU:\Software\Microsoft\Windows\CurrentVersion\Uninstall\{9E6E70AC-7F05-4D3B-9614-6A21406D3E10}_is1'
if(Test-Path $key) { throw 'Winget tests require an uninstalled, disposable account.' }
$winget=(Get-Command winget.exe -ErrorAction Stop).Source
if($EnableLocalManifests) {
    & $winget settings --enable LocalManifestFiles
    if($LASTEXITCODE -ne 0) { throw 'Cannot enable local manifests in disposable CI runner.' }
}
$info=Get-Content (Join-Path $Distribution 'release-info.json') -Raw | ConvertFrom-Json
$version=[version]$info.packageVersion
$baseline="$($version.Major).$($version.Minor).$($version.Build).0"
$payload=@(Get-Content (Join-Path $root '.build\last-build.json') -Raw | ConvertFrom-Json) | Where-Object architecture -eq x64
$testDir=Join-Path $root ('.build\winget-' + [guid]::NewGuid().ToString('N'))
New-Item -ItemType Directory -Path $testDir | Out-Null
$metadata=Join-Path $testDir 'release-info.json'
@{packageVersion=$baseline} | ConvertTo-Json | Set-Content $metadata -Encoding UTF8
& $Iscc /Q "/DPackageVersion=$baseline" /DTargetArch=x64 "/DPayloadDir=$($payload.payloadDirectory)" "/DMetadataFile=$metadata" "/O$testDir" (Join-Path $root 'Tunnel.iss')
if($LASTEXITCODE -ne 0) { throw 'Baseline installer compilation failed.' }
$latest=$info.installers | Where-Object architecture -eq x64
Copy-Item (Join-Path $Distribution $latest.fileName) $testDir
$listener=[Net.Sockets.TcpListener]::new([Net.IPAddress]::Loopback,0);$listener.Start();$port=$listener.LocalEndpoint.Port;$listener.Stop()
$server=Start-Job -ArgumentList $testDir,$port -ScriptBlock {
    param($Directory,$Port)
    $http=[Net.HttpListener]::new();$http.Prefixes.Add("http://127.0.0.1:$Port/");$http.Start()
    try { while($http.IsListening) {
        $request=$http.GetContextAsync()
        while(-not $request.Wait(250)) { }
        $context=$request.GetAwaiter().GetResult()
        $name=[IO.Path]::GetFileName($context.Request.Url.AbsolutePath)
        $file=Join-Path $Directory $name
        if(-not $name -or -not (Test-Path -LiteralPath $file -PathType Leaf)) { $context.Response.StatusCode=404;$context.Response.Close();continue }
        $stream=[IO.File]::OpenRead($file)
        try {$context.Response.ContentLength64=$stream.Length;$stream.CopyTo($context.Response.OutputStream)} finally {$stream.Dispose();$context.Response.Close()}
    }} finally {$http.Stop();$http.Close()}
}
$export=(& $winget settings export --disable-interactivity) -join "`n" | ConvertFrom-Json
$settingsFile=$export.userSettingsFile
$settingsExisted=[IO.File]::Exists($settingsFile)
$settingsBackup=if($settingsExisted){[IO.File]::ReadAllBytes($settingsFile)}else{$null}
try {
    # Delivery Optimization runs as a service and may stall on loopback. Use the
    # documented WinINet downloader only for this disposable test; restore afterwards.
    $wingetSettings=if($settingsExisted){Get-Content $settingsFile -Raw|ConvertFrom-Json -AsHashtable}else{@{}}
    $wingetSettings.network=@{downloader='wininet'}
    New-Item -ItemType Directory -Force (Split-Path $settingsFile -Parent)|Out-Null
    $wingetSettings|ConvertTo-Json -Depth 20|Set-Content -LiteralPath $settingsFile -Encoding UTF8
    $baselineName="OpenAITunnel-$baseline-x64-setup.exe"
    $baselineInfo=@{packageVersion=$baseline;installers=@(@{architecture='x64';url="https://github.com/dsoyet/Tunnel/releases/download/v$baseline/$baselineName";sha256=(Get-FileHash (Join-Path $testDir $baselineName)).Hash})}
    $baselineJson=Join-Path $testDir 'baseline.json';$baselineInfo|ConvertTo-Json -Depth 5|Set-Content $baselineJson
    foreach($item in @(@{Info=$baselineJson;Name='baseline.yaml';Version=$baseline;Verb='install'},@{Info=(Join-Path $Distribution 'release-info.json');Name='upgrade.yaml';Version=$info.packageVersion;Verb='upgrade'})) {
        $manifest=Join-Path $testDir $item.Name
        & "$root\scripts\New-WingetManifest.ps1" -ReleaseInfo $item.Info -OutputPath $manifest
        $text=(Get-Content $manifest -Raw) -replace 'https://github\.com/dsoyet/Tunnel/releases/download/v[0-9.]+/',"http://127.0.0.1:$port/"
        $text|Set-Content $manifest -Encoding UTF8
        Start-Sleep -Seconds 2
        $installerLog=Join-Path $root ("test-results\winget-$($item.Verb)-installer.log")
        & $winget $item.Verb --manifest $manifest --scope user --silent --log $installerLog --disable-interactivity --accept-package-agreements --accept-source-agreements
        if($LASTEXITCODE -ne 0) {throw "Winget $($item.Verb) failed: $LASTEXITCODE"}
        if((Get-ItemProperty $key).DisplayVersion -ne $item.Version) {throw 'Winget installed wrong version.'}
    }
    & $winget list OpenAI --disable-interactivity --accept-source-agreements
    if($LASTEXITCODE -ne 0) {throw 'Winget did not recognize Installed Apps entry.'}
    & $winget uninstall --name 'OpenAI Tunnel' --exact --silent --disable-interactivity
    if($LASTEXITCODE -ne 0 -or (Test-Path $key)) {throw 'Winget uninstall failed.'}
    New-Item -ItemType Directory -Force (Join-Path $root 'test-results') | Out-Null
    'PASS: Winget local manifest install, genuine four-component version upgrade, list and exact-name uninstall via loopback artifacts.' | Set-Content (Join-Path $root 'test-results\winget-result.txt')
} finally {
    Stop-Job $server; Remove-Job $server -Force
    if($settingsExisted){[IO.File]::WriteAllBytes($settingsFile,$settingsBackup)}elseif([IO.File]::Exists($settingsFile)){Remove-Item -LiteralPath $settingsFile}
}
