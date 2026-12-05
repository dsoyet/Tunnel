' Task Scheduler tracks this synchronous hidden host and its exit code.
Option Explicit
Dim shell, fso, script, command, result
Set shell = CreateObject("WScript.Shell")
Set fso = CreateObject("Scripting.FileSystemObject")
script = fso.BuildPath(fso.GetParentFolderName(WScript.ScriptFullName), "Manage-OpenAITunnel.ps1")
command = """" & shell.ExpandEnvironmentStrings("%SystemRoot%") & "\System32\WindowsPowerShell\v1.0\powershell.exe"" -NoLogo -NoProfile -NonInteractive -ExecutionPolicy Bypass -File """ & script & """ -Action Run"
result = shell.Run(command, 0, True)
WScript.Quit result
