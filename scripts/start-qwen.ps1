#Requires -Version 5.1
[CmdletBinding()]
param(
    [string]$InstallDir = (Join-Path $env:LOCALAPPDATA 'QwenRemote'),
    [switch]$NoBrowser
)
$ErrorActionPreference = 'Stop'
try { [Console]::OutputEncoding = [Text.Encoding]::UTF8 } catch {}

$cfgPath = Join-Path $InstallDir 'config\settings.json'
$secPath = Join-Path $InstallDir 'config\secrets.json'
$exe     = Join-Path $InstallDir 'venv\Scripts\open-webui.exe'
$pidFile = Join-Path $InstallDir 'run\open-webui.pid'
$logDir  = Join-Path $InstallDir 'logs'
$dataDir = Join-Path $InstallDir 'data'

if (-not (Test-Path -LiteralPath $cfgPath) -or -not (Test-Path -LiteralPath $secPath) -or -not (Test-Path -LiteralPath $exe)) {
    throw "QwenRemote не установлен в '$InstallDir'. Сначала запустите install.cmd."
}

New-Item -ItemType Directory -Path (Join-Path $InstallDir 'run'), $logDir, $dataDir -Force | Out-Null

$cfg = Get-Content -LiteralPath $cfgPath -Raw -Encoding UTF8 | ConvertFrom-Json
$sec = Get-Content -LiteralPath $secPath -Raw -Encoding UTF8 | ConvertFrom-Json
$port = if ($cfg.port) { [int]$cfg.port } else { 3000 }
$model = if ($cfg.default_model) { [string]$cfg.default_model } else { 'qwen38-27b-abliterated' }
$url = "http://127.0.0.1:$port"

# Already running?
if (Test-Path -LiteralPath $pidFile) {
    $oldPid = (Get-Content -LiteralPath $pidFile -Raw -ErrorAction SilentlyContinue).Trim()
    if ($oldPid -match '^\d+$' -and (Get-Process -Id ([int]$oldPid) -ErrorAction SilentlyContinue)) {
        Write-Host "Qwen Remote уже запущен (PID $oldPid): $url" -ForegroundColor Green
        if (-not $NoBrowser) { Start-Process $url }
        exit 0
    }
}

$envMap = @{
    DATA_DIR                      = $dataDir
    QWEN_REMOTE_CONFIG            = $cfgPath
    WEBUI_AUTH                    = 'false'
    ENABLE_OLLAMA_API             = 'false'
    ENABLE_OPENAI_API             = 'true'
    OPENAI_API_BASE_URL           = [string]$cfg.server_url
    OPENAI_API_BASE_URLS          = [string]$cfg.server_url
    OPENAI_API_KEY                = [string]$sec.api_key
    OPENAI_API_KEYS               = [string]$sec.api_key
    WEBUI_URL                     = $url
    DEFAULT_MODELS                = $model
    DEFAULT_MODEL_PARAMS          = '{"function_calling":"native","chat_template_kwargs":{"enable_thinking":false}}'
    ENABLE_PERSISTENT_CONFIG      = 'false'
    ENABLE_VERSION_UPDATE_CHECK   = 'false'
    DO_NOT_TRACK                  = 'true'
    SCARF_NO_ANALYTICS            = 'true'
    ANONYMIZED_TELEMETRY          = 'false'
    PYTHONUTF8                    = '1'
}

$prev = @{}
foreach ($k in $envMap.Keys) {
    $prev[$k] = [Environment]::GetEnvironmentVariable($k, 'Process')
    [Environment]::SetEnvironmentVariable($k, $envMap[$k], 'Process')
}

$stamp = Get-Date -Format 'yyyyMMdd-HHmmss'
$outLog = Join-Path $logDir "open-webui-$stamp.out.log"
$errLog = Join-Path $logDir "open-webui-$stamp.err.log"

try {
    Write-Host "Запускаю Open WebUI на $url ..." -ForegroundColor Cyan
    $proc = Start-Process -FilePath $exe -ArgumentList @('serve', '--host', '127.0.0.1', '--port', "$port") -WorkingDirectory $dataDir -WindowStyle Hidden -PassThru -RedirectStandardOutput $outLog -RedirectStandardError $errLog
    Set-Content -LiteralPath $pidFile -Value "$($proc.Id)" -Encoding ASCII
} finally {
    foreach ($k in $prev.Keys) {
        [Environment]::SetEnvironmentVariable($k, $prev[$k], 'Process')
    }
}

$ready = $false
for ($i = 0; $i -lt 90; $i++) {
    if ($proc.HasExited) {
        Write-Host "Ошибка: Open WebUI завершился при запуске. Лог: $errLog" -ForegroundColor Red
        if (Test-Path -LiteralPath $errLog) { Get-Content -LiteralPath $errLog -Tail 30 }
        exit 1
    }
    try {
        $h = Invoke-RestMethod -Uri "$url/health" -TimeoutSec 2 -UseBasicParsing
        if ($h.status) { $ready = $true; break }
    } catch {}
    Start-Sleep -Seconds 2
}

if (-not $ready) {
    throw "Open WebUI не ответил на $url/health за 180 сек. Смотрите логи в $logDir."
}

Write-Host "Готово! Чат доступен по адресу: $url" -ForegroundColor Green
if (-not $NoBrowser) { Start-Process $url }
