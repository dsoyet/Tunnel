[CmdletBinding()]
param([Parameter(Mandatory)][string]$Distribution)
$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest
$info = Get-Content (Join-Path $Distribution 'release-info.json') -Raw | ConvertFrom-Json
$x64 = $info.installers | Where-Object architecture -eq x64
$installer = (Resolve-Path (Join-Path $Distribution $x64.fileName)).ProviderPath
$result = New-Item -ItemType Directory -Force ./test-results
$destination = Join-Path $env:LOCALAPPDATA 'Programs\OpenAITunnel'
$key = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Uninstall\{9E6E70AC-7F05-4D3B-9614-6A21406D3E10}_is1'
if (Test-Path $key) { throw 'Smoke tests require a disposable Windows account with no existing OpenAI Tunnel installation.' }
function Install([string]$Log) {
    $p = Start-Process $installer -ArgumentList @('/VERYSILENT','/SUPPRESSMSGBOXES','/NORESTART',('/LOG="' + (Join-Path $result.FullName $Log) + '"')) -WindowStyle Hidden -Wait -PassThru
    if ($p.ExitCode -ne 0) { throw "Installer failed: $($p.ExitCode)" }
    if ((Get-ItemProperty $key).DisplayVersion -ne $info.packageVersion) { throw 'Incorrect Installed Apps version.' }
}
try {
    Install 'install.log'
    $manage = Join-Path $destination 'runtime\Manage-OpenAITunnel.ps1'
    $profile = Join-Path $result.FullName '测试 profile.yaml'
    '# deliberately unconfigured; contains no credentials' | Set-Content -LiteralPath $profile
    & $manage -Action SetProfile -ProfilePath $profile
    & $manage -Action EnableAutostart
    $service = New-Object -ComObject Schedule.Service; $service.Connect()
    $task = $service.GetFolder('\').GetTask('OpenAI Tunnel')
    if ($task.Definition.Principal.LogonType -ne 3 -or $task.Definition.Principal.RunLevel -ne 0) { throw 'Task is not least-privilege interactive.' }
    if ($task.Definition.Settings.DisallowStartIfOnBatteries -or $task.Definition.Settings.StopIfGoingOnBatteries) { throw 'Battery settings incorrect.' }
    Install 'upgrade.log'
    $saved = Get-Content (Join-Path $env:LOCALAPPDATA 'OpenAITunnel\settings.json') -Raw | ConvertFrom-Json
    if ($saved.ProfilePath -ne $profile -or -not $saved.Autostart) { throw 'Upgrade lost user settings.' }
    & $manage -Action DisableAutostart
    & $manage -Action Start
    Start-Sleep -Seconds 5
    & $manage -Action Stop
    & $manage -Action Status | ConvertTo-Json | Set-Content (Join-Path $result.FullName 'status.json')
    & "$PSScriptRoot\TaskRuntime.Tests.ps1" -Manage $manage -ResultDirectory $result.FullName
    & "$PSScriptRoot\RunningUpgrade.Tests.ps1" -Distribution (Resolve-Path $Distribution).Path -ResultDirectory $result.FullName
    $uninstaller = Join-Path $destination 'unins000.exe'
    $p = Start-Process $uninstaller -ArgumentList @('/VERYSILENT','/SUPPRESSMSGBOXES','/NORESTART',('/LOG="' + (Join-Path $result.FullName 'uninstall.log') + '"')) -WindowStyle Hidden -Wait -PassThru
    if ($p.ExitCode -ne 0) { throw 'Uninstaller failed.' }
    for ($i=0;$i -lt 40 -and (Test-Path $key);$i++) { Start-Sleep -Milliseconds 250 }
    if (Test-Path $key) { throw 'Uninstall registration remained.' }
    if (-not (Test-Path -LiteralPath $profile)) { throw 'User Profile was deleted.' }
    try { $null = $service.GetFolder('\').GetTask('OpenAI Tunnel'); throw 'Managed task remained.' } catch { if ($_.Exception.Message -eq 'Managed task remained.') { throw } }
    'PASS: silent current-user install, version, task settings, overwrite upgrade, settings preservation, invalid-profile start, stop, uninstall.' | Set-Content (Join-Path $result.FullName 'result.txt')
} catch { $_ | Out-String | Set-Content (Join-Path $result.FullName 'failure.txt'); throw }
