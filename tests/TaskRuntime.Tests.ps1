# Run only inside Smoke.ps1's disposable installation. All endpoints are loopback.
param([Parameter(Mandatory)][string]$Manage, [Parameter(Mandatory)][string]$ResultDirectory)
$ErrorActionPreference = 'Stop'
if ([Diagnostics.Process]::GetCurrentProcess().SessionId -eq 0) {
    'SKIP: runner has no interactive session; live task execution requires desktop acceptance.' | Set-Content (Join-Path $ResultDirectory 'runtime-result.txt')
    return
}
$profileDirectory = Join-Path $ResultDirectory '离线 runtime'
New-Item -ItemType Directory -Force -Path $profileDirectory | Out-Null
$profile = Join-Path $profileDirectory 'profile.yaml'
$expectedExe = Join-Path (Split-Path (Split-Path $Manage -Parent) -Parent) 'client\tunnel-client.exe'
$listener=[Net.Sockets.TcpListener]::new([Net.IPAddress]::Loopback,0)
$listener.Start(); $port=$listener.LocalEndpoint.Port; $listener.Stop()
$stub=Start-Process -FilePath $expectedExe -ArgumentList @('dev','mcp-stub','--listen-addr',"127.0.0.1:$port") -WindowStyle Hidden -PassThru -RedirectStandardOutput (Join-Path $ResultDirectory 'mcp-stub.stdout.log') -RedirectStandardError (Join-Path $ResultDirectory 'mcp-stub.stderr.log')
Start-Sleep -Seconds 2
@'
config_version: 1
control_plane:
  base_url: http://127.0.0.1:1
  tunnel_id: tunnel_0123456789abcdef0123456789abcdef
  api_key: synthetic-test-key-not-a-credential
mcp:
  server_urls:
    - channel: main
      url: http://127.0.0.1:__PORT__/mcp
health:
  listen_addr: 127.0.0.1:0
admin_ui:
  open_browser: false
'@.Replace('__PORT__',[string]$port) | Set-Content -LiteralPath $profile -Encoding UTF8
function Get-ManagedProcesses {
    @(Get-CimInstance Win32_Process -Filter "Name='tunnel-client.exe'" | Where-Object { $_.ExecutablePath -eq $expectedExe -and $_.CommandLine -match '\srun\s' })
}
function Wait-Instance([int]$Seconds = 30) {
    $deadline = [DateTime]::UtcNow.AddSeconds($Seconds)
    do {
        $instances = @(Get-ManagedProcesses)
        if ($instances.Count -eq 1) { return $instances[0] }
        if ($instances.Count -gt 1) { throw 'Duplicate managed clients.' }
        Start-Sleep -Milliseconds 500
    } while ([DateTime]::UtcNow -lt $deadline)
    throw 'Managed task did not start the official client.'
}
try {
    & $Manage -Action Stop
    & $Manage -Action SetProfile -ProfilePath $profile
    & $Manage -Action Start
    $first = Wait-Instance
    & $Manage -Action Start
    Start-Sleep -Seconds 2
    if (@(Get-ManagedProcesses).Count -ne 1) { throw 'Duplicate suppression failed.' }
    & $Manage -Action Restart
    $second = Wait-Instance
    if ($second.ProcessId -eq $first.ProcessId) { throw 'Restart did not replace the managed instance.' }
    Stop-Process -Id $second.ProcessId -Force
    $third = Wait-Instance 100
    if ($third.ProcessId -eq $second.ProcessId) { throw 'Failed process was not replaced.' }
    & $Manage -Action Stop
    for ($i=0; $i -lt 35; $i++) { Start-Sleep -Seconds 2 }
    if (@(Get-ManagedProcesses).Count) { throw 'Client restarted after manual Stop.' }
    'PASS: official client runs offline in interactive task; duplicate suppression; Restart; failure retry; no retry after Stop. No OpenAI credentials used.' | Set-Content (Join-Path $ResultDirectory 'runtime-result.txt')
} finally { & $Manage -Action Stop; if (-not $stub.HasExited) { $stub.Kill() }; $stub.Dispose() }
