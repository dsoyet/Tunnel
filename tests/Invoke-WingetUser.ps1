param([Parameter(Mandatory)][string]$Configuration)
$config=Get-Content -LiteralPath $Configuration -Raw -Encoding UTF8|ConvertFrom-Json
$code=1
try {
    $commandArguments=@($config.arguments)
    & $config.executable @commandArguments *> $config.output
    $code=$LASTEXITCODE
} catch {$_|Out-String|Add-Content -LiteralPath $config.output}
finally {
    $identity=[Security.Principal.WindowsIdentity]::GetCurrent()
    $admin=([Security.Principal.WindowsPrincipal]$identity).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
    @{exitCode=$code;elevated=$admin;sessionId=[Diagnostics.Process]::GetCurrentProcess().SessionId}|ConvertTo-Json|Set-Content -LiteralPath $config.result -Encoding UTF8
}
exit $code
