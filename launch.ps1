param([switch]$Configure)
$ErrorActionPreference = 'Stop'
$folder = Join-Path $env:LOCALAPPDATA 'LearningDashboard'
$configPath = Join-Path $folder 'credentials.xml'
if (!(Test-Path -LiteralPath $folder)) { $null = New-Item -ItemType Directory -Path $folder }
if ($Configure -or !(Test-Path -LiteralPath $configPath)) {
    Write-Host 'Learning Dashboard - local AI setup'
    Write-Host 'Enter your OpenAI API key. Press Enter to skip AI setup.'
    $ai = Read-Host 'OpenAI API key' -AsSecureString
    Write-Host 'Optional YouTube Data API key for direct playlist links. Press Enter to skip.'
    $yt = Read-Host 'YouTube API key' -AsSecureString
    @{OpenAI = $ai; YouTube = $yt} | Export-Clixml -LiteralPath $configPath
}
try {
    $status = Invoke-RestMethod -Uri 'http://127.0.0.1:8765/api/status' -Headers @{'X-Learning-Client'='dashboard'} -TimeoutSec 2
    Start-Process 'http://127.0.0.1:8765/'
    return
} catch {}
$argsList = @('-NoProfile','-ExecutionPolicy','Bypass','-File', ('"' + (Join-Path $PSScriptRoot 'server.ps1') + '"'))
Start-Process -FilePath 'powershell.exe' -ArgumentList $argsList -WindowStyle Hidden
