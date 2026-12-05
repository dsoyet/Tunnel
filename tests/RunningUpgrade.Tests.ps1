param([Parameter(Mandatory)][string]$Distribution,[Parameter(Mandatory)][string]$ResultDirectory)
$ErrorActionPreference='Stop'
if([Diagnostics.Process]::GetCurrentProcess().SessionId -eq 0) { return }
function Get-ProfileHash([string]$Path) {
    $sha=[Security.Cryptography.SHA256]::Create()
    try { [Convert]::ToBase64String($sha.ComputeHash([IO.File]::ReadAllBytes($Path))) } finally {$sha.Dispose()}
}
$install=Join-Path $env:LOCALAPPDATA 'Programs\OpenAITunnel'
$manage=Join-Path $install 'runtime\Manage-OpenAITunnel.ps1'
$exe=Join-Path $install 'client\tunnel-client.exe'
$settings=Get-Content (Join-Path $env:LOCALAPPDATA 'OpenAITunnel\settings.json') -Raw -Encoding UTF8|ConvertFrom-Json
if(-not $settings.ProfilePath.StartsWith($ResultDirectory,[StringComparison]::OrdinalIgnoreCase)) {throw 'Running upgrade test requires the disposable test Profile.'}
$profile=$settings.ProfilePath
$listener=[Net.Sockets.TcpListener]::new([Net.IPAddress]::Loopback,0);$listener.Start();$port=$listener.LocalEndpoint.Port;$listener.Stop()
$text=(Get-Content -LiteralPath $profile -Raw -Encoding UTF8) -replace 'url: http://127\.0\.0\.1:\d+/mcp',"url: http://127.0.0.1:$port/mcp"
$text|Set-Content -LiteralPath $profile -Encoding UTF8
$fixtureExe=Join-Path $ResultDirectory 'upgrade-mcp-stub.exe'
Copy-Item -LiteralPath $exe -Destination $fixtureExe -Force
$stub=Start-Process -FilePath $fixtureExe -ArgumentList @('dev','mcp-stub','--listen-addr',"127.0.0.1:$port") -WindowStyle Hidden -PassThru -RedirectStandardOutput (Join-Path $ResultDirectory 'upgrade-stub.stdout.log') -RedirectStandardError (Join-Path $ResultDirectory 'upgrade-stub.stderr.log')
function Wait-Client {
    for($i=0;$i -lt 60;$i++) {
        $clients=@(Get-CimInstance Win32_Process -Filter "Name='tunnel-client.exe'"|Where-Object {$_.ExecutablePath -eq $exe -and $_.CommandLine -match '\srun\s'})
        if($clients.Count -eq 1) {return $clients[0]}
        Start-Sleep -Milliseconds 500
    }
    throw 'Client was not running after upgrade.'
}
try {
    Start-Sleep -Seconds 2
    & $manage -Action Start
    $before=Wait-Client
    $profileHash=Get-ProfileHash $profile
    $info=Get-Content (Join-Path $Distribution 'release-info.json') -Raw|ConvertFrom-Json
    $asset=$info.installers|Where-Object architecture -eq x64
    $installer=Join-Path $Distribution $asset.fileName
    $p=Start-Process -FilePath $installer -ArgumentList @('/VERYSILENT','/SUPPRESSMSGBOXES','/NORESTART',('/LOG="'+(Join-Path $ResultDirectory 'running-upgrade.log')+'"')) -WindowStyle Hidden -Wait -PassThru
    if($p.ExitCode -ne 0) {throw 'Running upgrade failed.'}
    $after=Wait-Client
    if($after.ProcessId -eq $before.ProcessId) {throw 'Upgrade did not replace the running client.'}
    if((Get-ProfileHash $profile) -ne $profileHash) {throw 'Upgrade changed Profile content.'}
    'PASS: running instance stopped, program replaced, client restored, Profile bytes preserved.'|Set-Content (Join-Path $ResultDirectory 'running-upgrade-result.txt')
} catch { $_|Out-String|Set-Content (Join-Path $ResultDirectory 'running-upgrade-failure.txt'); throw }
finally {& $manage -Action Stop;if(-not $stub.HasExited){$stub.Kill()};$stub.Dispose()}
