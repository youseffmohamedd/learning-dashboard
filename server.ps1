param([int]$Port = 8765)
$ErrorActionPreference = 'Stop'
$configPath = Join-Path $env:LOCALAPPDATA 'LearningDashboard\credentials.xml'
$config = if (Test-Path -LiteralPath $configPath) { Import-Clixml -LiteralPath $configPath } else { @{} }
function Get-SecretText($secret) {
    if ($secret -isnot [System.Security.SecureString]) { return '' }
    return (New-Object System.Net.NetworkCredential('', $secret)).Password
}
$youtube = Get-SecretText $config.YouTube
$configStamp = if (Test-Path -LiteralPath $configPath) { (Get-Item -LiteralPath $configPath).LastWriteTimeUtc.Ticks } else { 0 }
$listener = New-Object System.Net.HttpListener
$listener.Prefixes.Add("http://127.0.0.1:$Port/")
$listener.Start()
Start-Process "http://127.0.0.1:$Port/"
function Send-Response($context, [int]$status, [string]$type, [string]$body) {
    $bytes = [System.Text.Encoding]::UTF8.GetBytes($body)
    $context.Response.StatusCode = $status
    $context.Response.ContentType = $type
    $context.Response.Headers.Add('X-Content-Type-Options', 'nosniff')
    $context.Response.Headers.Add('Cache-Control', 'no-store')
    $context.Response.Headers.Add('X-Frame-Options', 'DENY')
    $context.Response.ContentLength64 = $bytes.Length
    $context.Response.OutputStream.Write($bytes, 0, $bytes.Length)
    $context.Response.Close()
}
$lastRequests = New-Object 'System.Collections.Generic.Queue[datetime]'
function Test-LocalModel {
    try {
        $tags = Invoke-RestMethod -Uri 'http://127.0.0.1:11434/api/tags' -TimeoutSec 3
        return [bool]($tags.models | Where-Object { $_.name -eq 'qwen3:4b' -and !$_.remote_model } | Select-Object -First 1)
    } catch { return $false }
}
try {
    while ($listener.IsListening) {
        $context = $listener.GetContext()
        try {
            $stamp = if (Test-Path -LiteralPath $configPath) { (Get-Item -LiteralPath $configPath).LastWriteTimeUtc.Ticks } else { 0 }
            if ($stamp -ne $configStamp) {
                $config = if ($stamp) { Import-Clixml -LiteralPath $configPath } else { @{} }
                $youtube = Get-SecretText $config.YouTube
                $configStamp = $stamp
            }
            $req = $context.Request
            $origin = $req.Headers['Origin']
            if ($req.UserHostName -ne "127.0.0.1:$Port" -or ($origin -and $origin -ne "http://127.0.0.1:$Port")) {
                Send-Response $context 403 'text/plain' 'Forbidden'; continue
            }
            $path = $req.Url.AbsolutePath
            if ($req.HttpMethod -eq 'GET' -and $path -eq '/') {
                $html = [System.IO.File]::ReadAllText((Join-Path $PSScriptRoot 'index.html'))
                Send-Response $context 200 'text/html; charset=utf-8' $html; continue
            }
            if ($req.Headers['X-Learning-Client'] -ne 'dashboard') {
                Send-Response $context 403 'text/plain' 'Forbidden'; continue
            }
            if ($req.HttpMethod -eq 'GET' -and $path -eq '/api/status') {
                $body = @{ready = (Test-LocalModel); provider = 'ollama'; youtube = [bool]$youtube} | ConvertTo-Json -Compress
                Send-Response $context 200 'application/json' $body; continue
            }
            if ($req.HttpMethod -ne 'POST' -or $req.ContentLength64 -lt 1 -or $req.ContentLength64 -gt 200000 -or $req.ContentType -notlike 'application/json*') {
                Send-Response $context 400 'application/json' '{"error":"Invalid request"}'; continue
            }
            $reader = New-Object System.IO.StreamReader($req.InputStream, [System.Text.Encoding]::UTF8)
            $data = $reader.ReadToEnd() | ConvertFrom-Json
            if ($path -eq '/api/ai') {
                if (!(Test-LocalModel)) { Send-Response $context 503 'application/json' '{"error":"local_model_missing"}'; continue }
                while ($lastRequests.Count -gt 0 -and $lastRequests.Peek() -lt (Get-Date).AddMinutes(-1)) { $null = $lastRequests.Dequeue() }
                if ($lastRequests.Count -ge 12) { Send-Response $context 429 'application/json' '{"error":"Rate limit"}'; continue }
                if (!$data.messages -or $data.messages.Count -gt 60) { Send-Response $context 400 'application/json' '{"error":"Invalid messages"}'; continue }
                $messages = @()
                foreach ($m in $data.messages) {
                    if ($m.role -notin @('system','user','assistant') -or $m.content -isnot [string] -or $m.content.Length -gt 50000) { throw 'Invalid message' }
                    $messages += @{role = $m.role; content = $m.content}
                }
                $payload = @{model = 'qwen3:4b'; messages = $messages; stream = $false; think = $false; options = @{num_ctx = 16384; num_predict = $(if ($data.json) { 12000 } else { 2500 })}}
                if ($data.json) { $payload.format = 'json' }
                $lastRequests.Enqueue((Get-Date))
                $json = $payload | ConvertTo-Json -Depth 12 -Compress
                $result = Invoke-RestMethod -Uri 'http://127.0.0.1:11434/api/chat' -Method Post -ContentType 'application/json; charset=utf-8' -Body ([System.Text.Encoding]::UTF8.GetBytes($json)) -TimeoutSec 600
                $answer = @{choices = @(@{message = @{content = $result.message.content}; finish_reason = $(if ($result.done_reason -eq 'length') { 'length' } else { 'stop' })})} | ConvertTo-Json -Depth 8 -Compress
                Send-Response $context 200 'application/json; charset=utf-8' $answer; continue
            }
            if ($path -eq '/api/playlists' -and $youtube) {
                if ($data.q -isnot [string] -or $data.q.Length -gt 300 -or $data.lang -notin @('ar','en')) { throw 'Invalid query' }
                $q = [Uri]::EscapeDataString($data.q)
                $url = "https://www.googleapis.com/youtube/v3/search?part=snippet&type=playlist&maxResults=3&relevanceLanguage=$($data.lang)&q=$q&key=$youtube"
                $result = Invoke-RestMethod -Uri $url -TimeoutSec 30
                $first = $result.items | Where-Object { $_.id.playlistId } | Select-Object -First 1
                $answer = if ($first) { @{id = $first.id.playlistId; title = $first.snippet.title} } else { @{} }
                Send-Response $context 200 'application/json; charset=utf-8' ($answer | ConvertTo-Json -Compress); continue
            }
            Send-Response $context 404 'application/json' '{"error":"Unavailable"}'
        } catch {
            $code = 'request_failed'
            $status = 502
            try {
                if ($_.Exception.Response) { $status = [int]$_.Exception.Response.StatusCode }
                $detail = $_.ErrorDetails.Message | ConvertFrom-Json -ErrorAction Stop
                if ($detail.error.code -in @('credit_balance_exhausted','insufficient_quota','invalid_api_key','rate_limit_exceeded','model_not_found')) {
                    $code = $detail.error.code
                } elseif ($status -eq 401) { $code = 'invalid_api_key' }
                elseif ($status -eq 429) { $code = 'rate_limit_exceeded' }
            } catch {}
            try { Send-Response $context $status 'application/json; charset=utf-8' (@{error=$code} | ConvertTo-Json -Compress) } catch {}
        }
    }
} finally { $listener.Stop(); $listener.Close() }
