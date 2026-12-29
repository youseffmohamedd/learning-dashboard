param([switch]$Configure)
$ErrorActionPreference = 'Stop'
if ($Configure) {
    $folder = Join-Path $env:LOCALAPPDATA 'LearningDashboard'
    if (!(Test-Path -LiteralPath $folder)) { $null = New-Item -ItemType Directory -Path $folder }
    Write-Host 'Groq free tier setup. Create a key at https://console.groq.com/keys'
    $key = Read-Host 'Groq API key (Enter to cancel)' -AsSecureString
    if ($key -and $key.Length -gt 0) { $key | Export-Clixml -LiteralPath (Join-Path $folder 'groq.xml') }
    return
}
try {
    $status = Invoke-RestMethod -Uri 'http://127.0.0.1:8765/api/status' -Headers @{'X-Learning-Client'='dashboard'} -TimeoutSec 2
    Start-Process 'http://127.0.0.1:8765/'
    return
} catch {}
$argsList = @('-NoProfile','-ExecutionPolicy','Bypass','-File', ('"' + (Join-Path $PSScriptRoot 'server.ps1') + '"'))
Start-Process -FilePath 'powershell.exe' -ArgumentList $argsList -WindowStyle Hidden
