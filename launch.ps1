param([switch]$Configure)
$ErrorActionPreference = 'Stop'
try {
    $status = Invoke-RestMethod -Uri 'http://127.0.0.1:8765/api/status' -Headers @{'X-Learning-Client'='dashboard'} -TimeoutSec 2
    Start-Process 'http://127.0.0.1:8765/'
    return
} catch {}
$argsList = @('-NoProfile','-ExecutionPolicy','Bypass','-File', ('"' + (Join-Path $PSScriptRoot 'server.ps1') + '"'))
Start-Process -FilePath 'powershell.exe' -ArgumentList $argsList -WindowStyle Hidden
