# Credential-free native process ownership and bounded-log tests; no installation.
$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
$testDir = Join-Path $root ('.build\job-tests-' + [guid]::NewGuid().ToString('N'))
New-Item -ItemType Directory -Path $testDir | Out-Null
$source = @'
using System;
using System.Diagnostics;
using System.IO;
using System.Threading;
class Fixture {
    static void Main(string[] args) {
        string home=AppDomain.CurrentDomain.BaseDirectory;
        if(args.Length>0 && args[0]=="child") { File.WriteAllText(Path.Combine(home,"child.pid"),Process.GetCurrentProcess().Id.ToString()); Thread.Sleep(60000); return; }
        File.WriteAllText(Path.Combine(home,"parent.pid"),Process.GetCurrentProcess().Id.ToString());
        Process.Start(new ProcessStartInfo { FileName=Process.GetCurrentProcess().MainModule.FileName, Arguments="child", UseShellExecute=false, CreateNoWindow=true });
        string block=new string('X',8192);
        for(int i=0;i<3000;i++) Console.WriteLine(block);
        Thread.Sleep(60000);
    }
}
'@
$source | Set-Content (Join-Path $testDir 'Fixture.cs') -Encoding UTF8
$csc = Join-Path $env:SystemRoot 'Microsoft.NET\Framework64\v4.0.30319\csc.exe'
& $csc /nologo ('/out:' + (Join-Path $testDir 'fixture.exe')) (Join-Path $testDir 'Fixture.cs')
if ($LASTEXITCODE -ne 0) { throw 'Fixture compile failed.' }
Add-Type -Path (Join-Path $root 'runtime\JobRunner.cs')
$stop = New-Object Threading.EventWaitHandle($false,[Threading.EventResetMode]::ManualReset)
# .NET timer avoids a PowerShell callback on a thread without a runspace.
Add-Type @'
using System;
using System.Threading;
public static class TestStopTimer {
    public static Timer Start(EventWaitHandle signal) { return new Timer(delegate(object state) { signal.Set(); },null,7000,Timeout.Infinite); }
}
'@
$timer = [TestStopTimer]::Start($stop)
try {
    $log = Join-Path $testDir 'tunnel.log'
    $code = [TunnelJob]::Run((Join-Path $testDir 'fixture.exe'),(Join-Path $testDir '测试 profile.yaml'),$log,$stop)
    if ($code -ne 0) { throw 'Stop did not exit successfully.' }
    foreach ($name in @('parent','child')) {
        $processId = [int](Get-Content (Join-Path $testDir "$name.pid"))
        if (Get-Process -Id $processId -ErrorAction SilentlyContinue) { throw "$name survived managed Stop." }
    }
    $logs = @(Get-ChildItem -LiteralPath $testDir -Filter 'tunnel.log*')
    if ($logs.Count -ne 4 -or ($logs | Where-Object Length -gt (5MB)).Count) { throw 'Log rotation limit failed.' }
    Write-Output 'PASS: suspended job assignment, managed parent/child cleanup, Chinese/space path, bounded 4 x 5 MiB logs.'
} finally { $timer.Dispose(); $stop.Dispose() }
