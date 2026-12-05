# Derived task registration approach: Bill Stewart's SyncthingLogonTask.js (MPL-2.0).
[CmdletBinding()]
param(
    [ValidateSet('Start','Stop','Restart','Status','EnableAutostart','DisableAutostart','ViewLogs','SetProfile','Run','BeforeUpgrade','AfterUpgrade','Uninstall','AddPath')]
    [string]$Action = 'Status',
    [string]$ProfilePath
)
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
$install = Split-Path -Parent $PSScriptRoot
$data = Join-Path $env:LOCALAPPDATA 'OpenAITunnel'
$settingsPath = Join-Path $data 'settings.json'
$sid = [Security.Principal.WindowsIdentity]::GetCurrent().User.Value
$eventName = "Local\OpenAITunnel.Stop.$sid"
$mutexName = "Local\OpenAITunnel.Run.$sid"
$marker = "OpenAI Tunnel installer: $install"
$taskName = 'OpenAI Tunnel'
$exe = Join-Path $install 'client\tunnel-client.exe'
New-Item -ItemType Directory -Force -Path $data | Out-Null
$settings = @{ ProfilePath = ''; Autostart = $false; AddedPathEntries = @() }
if (Test-Path -LiteralPath $settingsPath) {
    $saved = Get-Content -LiteralPath $settingsPath -Raw -Encoding UTF8 | ConvertFrom-Json
    foreach ($p in $saved.PSObject.Properties) { $settings[$p.Name] = $p.Value }
}
function Save-Settings { $settings | ConvertTo-Json | Set-Content -LiteralPath $settingsPath -Encoding UTF8 }
function Set-RuntimeState([string]$State, [int]$ExitCode = 0) {
    @{ State=$State; ExitCode=$ExitCode; UpdatedUtc=[DateTime]::UtcNow.ToString('o'); SessionId=[Diagnostics.Process]::GetCurrentProcess().SessionId } |
        ConvertTo-Json | Set-Content -LiteralPath (Join-Path $data 'runtime-state.json') -Encoding UTF8
}
function Get-TaskFolder {
    $service = New-Object -ComObject Schedule.Service
    $service.Connect()
    $service.GetFolder('\')
}
function Get-OwnedTask {
    $folder = Get-TaskFolder
    try { $task = $folder.GetTask($taskName) } catch {
        if (($_.Exception.HResult -band 0xffff) -eq 2) { return $null }
        throw
    }
    if ($task.Definition.RegistrationInfo.Description -ne $marker) { throw 'Task name belongs to a different installation. No changes made.' }
    $task
}
function Register-OwnedTask {
    $existing = Get-OwnedTask
    $service = New-Object -ComObject Schedule.Service
    $service.Connect()
    $definition = $service.NewTask(0)
    $definition.RegistrationInfo.Description = $marker
    $definition.Principal.UserId = $sid
    $definition.Principal.LogonType = 3 # InteractiveToken; never Session 0
    $definition.Principal.RunLevel = 0
    $s = $definition.Settings
    $s.DisallowStartIfOnBatteries = $false
    $s.StopIfGoingOnBatteries = $false
    $s.ExecutionTimeLimit = 'PT0S'
    $s.RestartInterval = 'PT1M'
    $s.RestartCount = 999
    $s.MultipleInstances = 2 # IgnoreNew
    $s.AllowDemandStart = $true
    $s.StartWhenAvailable = $true
    if ($settings.Autostart) {
        $trigger = $definition.Triggers.Create(9)
        $trigger.UserId = $sid
        $trigger.Delay = 'PT15S'
    }
    $a = $definition.Actions.Create(0)
    $a.Path = Join-Path $env:SystemRoot 'System32\wscript.exe'
    $a.Arguments = '//B //Nologo "' + (Join-Path $PSScriptRoot 'HiddenRunner.vbs') + '"'
    $a.WorkingDirectory = $install
    $service.GetFolder('\').RegisterTaskDefinition($taskName,$definition,6,$sid,$null,3) | Out-Null
}
function Test-Running {
    $task = Get-OwnedTask
    $task -and $task.GetInstances(0).Count -gt 0
}
function Stop-Owned {
    $task = Get-OwnedTask
    if (-not $task) { return }
    # Disable first to cancel queued failure retries, including an already failed instance.
    $task.Enabled = $false
    $event = New-Object Threading.EventWaitHandle($false,[Threading.EventResetMode]::ManualReset,$eventName)
    try {
        $event.Set() | Out-Null
        for ($i=0; $i -lt 80 -and $task.GetInstances(0).Count -gt 0; $i++) { Start-Sleep -Milliseconds 250 }
        if ($task.GetInstances(0).Count -gt 0) {
            $task.Stop(0)
            for ($i=0; $i -lt 40 -and $task.GetInstances(0).Count -gt 0; $i++) { Start-Sleep -Milliseconds 250 }
        }
        if ($task.GetInstances(0).Count -gt 0) { throw 'The managed task did not stop. Retry after resolving the task error.' }
    } finally { $event.Dispose(); $task.Enabled = $true }
}
function Start-Owned {
    if (-not $settings.ProfilePath -or -not (Test-Path -LiteralPath $settings.ProfilePath -PathType Leaf)) { throw 'Configure an existing Profile first using SetProfile -ProfilePath.' }
    $task = Get-OwnedTask
    if (-not $task) { Register-OwnedTask; $task = Get-OwnedTask }
    $task.Enabled = $true
    if ($task.GetInstances(0).Count -eq 0) { $task.Run($null) | Out-Null }
}
function Change-Path([bool]$Add) {
    $value = [Environment]::GetEnvironmentVariable('Path','User')
    $parts = @($value -split ';' | Where-Object { $_ })
    if ($Add) {
        foreach ($entry in @($install,(Join-Path $install 'client'))) {
            if (-not @($parts | Where-Object { $_.TrimEnd('\') -ieq $entry.TrimEnd('\') }).Count) {
                $parts += $entry
                $settings.AddedPathEntries = @($settings.AddedPathEntries) + $entry
            }
        }
    } else {
        foreach ($entry in @($settings.AddedPathEntries)) {
            $parts = @($parts | Where-Object { $_.TrimEnd('\') -ine $entry.TrimEnd('\') })
        }
        $settings.AddedPathEntries = @()
    }
    [Environment]::SetEnvironmentVariable('Path',($parts -join ';'),'User')
    Save-Settings
}
switch ($Action) {
    'SetProfile' {
        if (Test-Running) { throw 'Stop the managed instance before changing Profile.' }
        $resolved = (Resolve-Path -LiteralPath $ProfilePath).ProviderPath
        if ($resolved.Contains('"') -or -not (Test-Path -LiteralPath $resolved -PathType Leaf)) { throw 'Invalid Profile path.' }
        $settings.ProfilePath = $resolved; Save-Settings
        Write-Output 'Profile path saved. Profile contents were not copied.'
    }
    'Start' { Start-Owned; Write-Output 'Start requested. Use Status and ViewLogs to confirm readiness.' }
    'Stop' { Stop-Owned; Write-Output 'Stopped; pending failure retries cancelled. Start or next enabled logon can run again.' }
    'Restart' { Stop-Owned; Start-Owned }
    'Status' {
        $task = Get-OwnedTask
        $runtimeState = Join-Path $data 'runtime-state.json'
        $runtime = if (Test-Path -LiteralPath $runtimeState) { Get-Content -LiteralPath $runtimeState -Raw -Encoding UTF8 | ConvertFrom-Json } else { $null }
        [pscustomobject]@{ InstalledVersion = (Get-Content (Join-Path $install 'release-info.json') -Raw -Encoding UTF8 | ConvertFrom-Json).packageVersion; Running = [bool](Test-Running); Autostart = [bool]$settings.Autostart; ProfileConfigured = [bool]$settings.ProfilePath; LastTaskResult = $(if ($task) { $task.LastTaskResult } else { $null }); RuntimeState = $(if ($runtime) { $runtime.State } else { 'NotStarted' }) }
    }
    'EnableAutostart' { $settings.Autostart = $true; Register-OwnedTask; Save-Settings }
    'DisableAutostart' { $settings.Autostart = $false; Register-OwnedTask; Save-Settings }
    'ViewLogs' { $log = Join-Path $data 'tunnel.log'; if (Test-Path -LiteralPath $log) { Get-Content -LiteralPath $log -Encoding UTF8 -Tail 100 -Wait } else { Write-Output 'No runtime logs yet.' } }
    'AddPath' { Change-Path $true }
    'BeforeUpgrade' {
        $state = @{ Running = [bool](Test-Running) }
        $pending = Join-Path $data 'upgrade-state.json'
        if (-not (Test-Path -LiteralPath $pending)) { $state | ConvertTo-Json | Set-Content -LiteralPath $pending -Encoding UTF8 }
        Stop-Owned
    }
    'AfterUpgrade' {
        Change-Path $true
        Register-OwnedTask
        $pending = Join-Path $data 'upgrade-state.json'
        if (Test-Path -LiteralPath $pending) {
            $state = Get-Content -LiteralPath $pending -Raw -Encoding UTF8 | ConvertFrom-Json
            if ($state.Running) { Start-Owned }
            Remove-Item -LiteralPath $pending
        }
    }
    'Uninstall' { Stop-Owned; $task = Get-OwnedTask; if ($task) { (Get-TaskFolder).DeleteTask($taskName,0) }; Change-Path $false }
    'Run' {
        $mutex = New-Object Threading.Mutex($false,$mutexName)
        $locked = $false
        try {
            try { $locked = $mutex.WaitOne(0) } catch [Threading.AbandonedMutexException] { $locked = $true }
            if (-not $locked) { exit 0 }
            Set-RuntimeState 'ValidatingProfile'
            if (-not $settings.ProfilePath -or -not (Test-Path -LiteralPath $settings.ProfilePath -PathType Leaf)) { Set-RuntimeState 'NoProfile'; exit 0 }
            # Task starts with user environment. Refresh persisted user variables for newly configured keys.
            foreach ($entry in [Environment]::GetEnvironmentVariables('User').GetEnumerator()) {
                $value = [string]$entry.Value
                if ($entry.Key -ieq 'Path') {
                    $value = [Environment]::GetEnvironmentVariable('Path','Machine') + ';' + $value
                    $value = [Environment]::ExpandEnvironmentVariables($value)
                }
                [Environment]::SetEnvironmentVariable($entry.Key,$value,'Process')
            }
            foreach ($name in @('TUNNEL_CLIENT_CONFIG','TUNNEL_CLIENT_PROFILE','TUNNEL_CLIENT_PROFILE_FILE')) { [Environment]::SetEnvironmentVariable($name,$null,'Process') }
            $event = New-Object Threading.EventWaitHandle($false,[Threading.EventResetMode]::ManualReset,$eventName)
            try {
                $event.Reset() | Out-Null
                Add-Type -Path (Join-Path $PSScriptRoot 'JobRunner.cs')
                while ($true) {
                # Doctor also probes network endpoints. Only configuration failures block startup;
                # transient network/readiness failures must not prevent the client's own recovery.
                $report = [TunnelJob]::Diagnose($exe,$settings.ProfilePath) | ConvertFrom-Json
                foreach ($required in @('config_source','profile_load','tunnel_id','control_plane_api_key')) {
                    if (-not @($report.checks | Where-Object { $_.id -eq $required -and $_.status -eq 'PASS' }).Count) { Set-RuntimeState "InvalidProfile:$required"; exit 0 }
                }
                if (@($report.checks | Where-Object { $_.id -eq 'config_validation' -and $_.status -eq 'FAIL' }).Count) { Set-RuntimeState 'InvalidProfile:config_validation'; exit 0 }
                Set-RuntimeState 'Running'
                $code = [TunnelJob]::Run($exe,$settings.ProfilePath,(Join-Path $data 'tunnel.log'),$event)
                Set-RuntimeState 'Exited' $code
                if ($code -eq 0 -or $event.WaitOne(0)) { exit 0 }
                # Scheduler retries can differ for demand-started tasks. Keep child retry
                # within this task's lifetime; a manual Stop interrupts the delay immediately.
                Set-RuntimeState 'RetryScheduled' $code
                for ($retrySecond=0; $retrySecond -lt 60; $retrySecond++) {
                    if ($event.WaitOne(1000)) { Set-RuntimeState 'Stopped'; exit 0 }
                }
                }
            } finally { $event.Dispose() }
        } catch { Set-RuntimeState 'HostFailure' $_.Exception.HResult; exit 1 }
        finally { if ($locked) { $mutex.ReleaseMutex() }; $mutex.Dispose() }
    }
}
