#Requires -Version 5.1
[CmdletBinding()]
param(
    [string]$InstallDir = (Join-Path $env:LOCALAPPDATA 'QwenRemote'),
    [string]$ServerUrl = '',
    [string]$ApiKeyFile = '',
    [string]$Workspace = '',
    [int]$Port = 3000,
    [switch]$Autostart,
    [switch]$NoAutostart,
    [switch]$NoDesktop,
    [switch]$NoOpen
)
$ErrorActionPreference = 'Stop'
try { [Console]::OutputEncoding = [Text.Encoding]::UTF8 } catch {}

$ScriptDir = Split-Path -Parent $MyInvocation.MyCommand.Path
$DefaultUrl = 'https://izothop.tail431081.ts.net/qwen-api/v1'
$DefaultModel = 'qwen38-27b-abliterated'
$OpenWebUIVersion = '0.13.0'

Write-Host '============================================================' -ForegroundColor Cyan
Write-Host '  Установка Qwen Remote (Open WebUI + локальные инструменты)' -ForegroundColor Cyan
Write-Host "  Платформа: Windows (PowerShell $($PSVersionTable.PSVersion))" -ForegroundColor Cyan
Write-Host "  Папка установки: $InstallDir" -ForegroundColor Cyan
Write-Host '============================================================' -ForegroundColor Cyan
Write-Host ''

# 1. Server URL
if (-not $ServerUrl) {
    $inp = Read-Host "Адрес сервера модели [$DefaultUrl]"
    $ServerUrl = if ($inp -and $inp.Trim()) { $inp.Trim() } else { $DefaultUrl }
}
$ServerUrl = $ServerUrl.TrimEnd('/')

# 2. API Key (masked or from file)
$apiKey = ''
if ($ApiKeyFile) {
    if (-not (Test-Path -LiteralPath $ApiKeyFile)) { throw "Файл с ключом не найден: $ApiKeyFile" }
    $apiKey = (Get-Content -LiteralPath $ApiKeyFile -Raw -Encoding UTF8).Trim()
} else {
    Write-Host 'Введите API-ключ доступа к iZothop (ввод скрыт; вставка в окне — правый клик или Ctrl+V):'
    $secStr = Read-Host -Prompt 'API-ключ' -AsSecureString
    $bstr = [Runtime.InteropServices.Marshal]::SecureStringToBSTR($secStr)
    try { $apiKey = ([Runtime.InteropServices.Marshal]::PtrToStringAuto($bstr)).Trim() }
    finally { [Runtime.InteropServices.Marshal]::ZeroFreeBSTR($bstr) }
}
if ($apiKey.Length -lt 16) {
    throw 'API-ключ слишком короткий или пустой.'
}

# 3. Workspace folders
$defaultWs = Join-Path $env:USERPROFILE 'Documents'
if (-not $Workspace) {
    $inpWs = Read-Host "Рабочая папка для файлов/кода (несколько через ';') [$defaultWs]"
    $Workspace = if ($inpWs -and $inpWs.Trim()) { $inpWs.Trim() } else { $defaultWs }
}

# 4. Autostart prompt
$doAutostart = $false
if ($Autostart) {
    $doAutostart = $true
} elseif (-not $NoAutostart) {
    $ans = Read-Host 'Запускать Open WebUI автоматически при входе в Windows? [y/N]'
    if ($ans -match '^[YyДд]') { $doAutostart = $true }
}

# 5. Find Python 3.11 or 3.12, or silently install official Python 3.11.9 per-user
function Find-SuitablePython {
    $candidates = @(
        (Join-Path $env:LOCALAPPDATA 'Programs\Python\Python311\python.exe'),
        'C:\Program Files\Python311\python.exe',
        (Join-Path $env:LOCALAPPDATA 'Programs\Python\Python312\python.exe'),
        'C:\Program Files\Python312\python.exe'
    )
    $cmdPy = Get-Command python.exe -ErrorAction SilentlyContinue
    if ($cmdPy -and $cmdPy.Source -notmatch 'WindowsApps') { $candidates += $cmdPy.Source }
    foreach ($c in ($candidates | Select-Object -Unique)) {
        if ($c -and (Test-Path -LiteralPath $c)) {
            try {
                $ver = (& $c -c "import sys; print(f'{sys.version_info.major}.{sys.version_info.minor}')" 2>$null).Trim()
                if ($ver -eq '3.11' -or $ver -eq '3.12') { return $c }
            } catch {}
        }
    }
    return $null
}

Write-Host '[1/5] Проверяю Python 3.11/3.12...'
$pythonExe = Find-SuitablePython
if (-not $pythonExe) {
    Write-Host '  Python 3.11 не найден — скачиваю официальный установщик python.org (3.11.9, per-user)...' -ForegroundColor Yellow
    $pyInstaller = Join-Path $env:TEMP 'python-3.11.9-amd64.exe'
    Invoke-WebRequest -Uri 'https://www.python.org/ftp/python/3.11.9/python-3.11.9-amd64.exe' -OutFile $pyInstaller -UseBasicParsing
    Write-Host '  Устанавливаю Python 3.11.9 (тихая установка без прав администратора)...'
    $p = Start-Process -FilePath $pyInstaller -ArgumentList '/quiet','InstallAllUsers=0','PrependPath=1','Include_test=0','Include_pip=1' -Wait -PassThru
    Remove-Item -LiteralPath $pyInstaller -Force -ErrorAction SilentlyContinue
    if ($p.ExitCode -ne 0) { throw "Не удалось установить Python 3.11.9 (код $($p.ExitCode))." }
    $pythonExe = Find-SuitablePython
    if (-not $pythonExe) { throw 'Python 3.11 установлен, но не найден в стандартном пути.' }
}
Write-Host "  Использую Python: $pythonExe"

# 6. Create venv
Write-Host '[2/5] Создаю виртуальное окружение...'
New-Item -ItemType Directory -Path (Join-Path $InstallDir 'config'), (Join-Path $InstallDir 'data'), (Join-Path $InstallDir 'logs'), (Join-Path $InstallDir 'run'), (Join-Path $InstallDir 'scripts'), (Join-Path $InstallDir 'tools') -Force | Out-Null
$venvDir = Join-Path $InstallDir 'venv'
$venvPy  = Join-Path $venvDir 'Scripts\python.exe'
if (-not (Test-Path -LiteralPath $venvPy)) {
    & $pythonExe -m venv $venvDir
    if ($LASTEXITCODE -ne 0) { throw 'Не удалось создать виртуальное окружение.' }
}

# 7. Install open-webui + pypdf
Write-Host "[3/5] Устанавливаю Open WebUI $OpenWebUIVersion (при первой установке займёт 3–6 минут)..."
& $venvPy -m pip install --upgrade pip --quiet
& $venvPy -m pip install "open-webui==$OpenWebUIVersion" pypdf
if ($LASTEXITCODE -ne 0) { throw 'Ошибка установки open-webui через pip.' }

# 8. Copy scripts and tools
Copy-Item -LiteralPath (Join-Path $ScriptDir 'scripts\start-qwen.ps1') -Destination (Join-Path $InstallDir 'scripts\start-qwen.ps1') -Force
Copy-Item -LiteralPath (Join-Path $ScriptDir 'scripts\stop-qwen.ps1') -Destination (Join-Path $InstallDir 'scripts\stop-qwen.ps1') -Force
Copy-Item -LiteralPath (Join-Path $ScriptDir 'scripts\configure-webui.py') -Destination (Join-Path $InstallDir 'scripts\configure-webui.py') -Force
Copy-Item -Path (Join-Path $ScriptDir 'tools\*.py') -Destination (Join-Path $InstallDir 'tools\') -Force

# 9. Write settings.json and secrets.json (ACL restricted to current user)
$roots = @($Workspace -split ';' | ForEach-Object { $_.Trim() } | Where-Object { $_ })
if ($roots.Count -eq 0) { $roots = @($defaultWs) }
$settingsObj = [ordered]@{
    server_url      = $ServerUrl
    port            = $Port
    default_model   = $DefaultModel
    workspace_roots = $roots
}
$cfgPath = Join-Path $InstallDir 'config\settings.json'
$secPath = Join-Path $InstallDir 'config\secrets.json'
$utf8NoBom = New-Object Text.UTF8Encoding($false)
[IO.File]::WriteAllText($cfgPath, ($settingsObj | ConvertTo-Json -Depth 4), $utf8NoBom)
[IO.File]::WriteAllText($secPath, (@{ api_key = $apiKey } | ConvertTo-Json -Depth 2), $utf8NoBom)
$apiKey = $null
icacls $secPath /inheritance:r /grant:r "$($env:USERNAME):(R,W)" "*S-1-5-18:(F)" "*S-1-5-32-544:(F)" | Out-Null

# 10. Start Open WebUI and configure tools + default model
Write-Host '[4/5] Запускаю Open WebUI и подключаю инструменты...'
& (Join-Path $InstallDir 'scripts\start-qwen.ps1') -InstallDir $InstallDir -NoBrowser
& $venvPy (Join-Path $InstallDir 'scripts\configure-webui.py') --base-url "http://127.0.0.1:$Port" --tools-dir (Join-Path $InstallDir 'tools') --model-id $DefaultModel
if ($LASTEXITCODE -ne 0) { throw 'Не удалось настроить инструменты в Open WebUI.' }

# 11. Desktop shortcuts & optional Startup shortcut
Write-Host '[5/5] Создаю ярлыки...'
function New-Shortcut($lnkPath, $target, $argsStr, $workDir, $desc) {
    $ws = New-Object -ComObject WScript.Shell
    $sc = $ws.CreateShortcut($lnkPath)
    $sc.TargetPath = $target
    $sc.Arguments = $argsStr
    $sc.WorkingDirectory = $workDir
    $sc.Description = $desc
    $sc.WindowStyle = 7
    $sc.Save()
}

$psExe = "$env:SystemRoot\System32\WindowsPowerShell\v1.0\powershell.exe"
if (-not $NoDesktop) {
    $desktop = [Environment]::GetFolderPath('Desktop')
    New-Shortcut (Join-Path $desktop 'Qwen — запустить.lnk') $psExe ('-NoLogo -NoProfile -ExecutionPolicy Bypass -File "' + $InstallDir + 'scriptsstart-qwen.ps1" -InstallDir "' + $InstallDir + '"') $InstallDir 'Запустить локальный чат Qwen 27B'
    New-Shortcut (Join-Path $desktop 'Qwen — остановить.lnk') $psExe ('-NoLogo -NoProfile -ExecutionPolicy Bypass -File "' + $InstallDir + 'scriptsstop-qwen.ps1" -InstallDir "' + $InstallDir + '"') $InstallDir 'Остановить локальный чат Qwen 27B'
    Write-Host '  Ярлыки на Рабочем столе созданы.'
}
if ($doAutostart) {
    $startup = [Environment]::GetFolderPath('Startup')
    New-Shortcut (Join-Path $startup 'Qwen Remote.lnk') $psExe ('-NoLogo -NoProfile -ExecutionPolicy Bypass -File "' + $InstallDir + 'scriptsstart-qwen.ps1" -InstallDir "' + $InstallDir + '" -NoBrowser') $InstallDir 'Автозапуск Qwen Remote'
    Write-Host '  Автозапуск при входе в Windows включён.'
}

Write-Host ''
Write-Host '============================================================' -ForegroundColor Green
Write-Host '  Установка завершена!' -ForegroundColor Green
Write-Host "  Чат открыт на: http://127.0.0.1:$Port" -ForegroundColor Green
Write-Host "  Настройки:     $cfgPath" -ForegroundColor Green
Write-Host '============================================================' -ForegroundColor Green
if (-not $NoOpen) { Start-Process "http://127.0.0.1:$Port" }
