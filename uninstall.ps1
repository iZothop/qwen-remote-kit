#Requires -Version 5.1
[CmdletBinding()]
param(
    [string]$InstallDir = (Join-Path $env:LOCALAPPDATA 'QwenRemote')
)
$ErrorActionPreference = 'Continue'
try { [Console]::OutputEncoding = [Text.Encoding]::UTF8 } catch {}

Write-Host "Удаление Qwen Remote из: $InstallDir"
$stopScript = Join-Path $InstallDir 'scripts\stop-qwen.ps1'
if (Test-Path -LiteralPath $stopScript) { & $stopScript -InstallDir $InstallDir }

$desktop = [Environment]::GetFolderPath('Desktop')
$startup = [Environment]::GetFolderPath('Startup')
Remove-Item -LiteralPath (Join-Path $desktop 'Qwen — запустить.lnk') -Force -ErrorAction SilentlyContinue
Remove-Item -LiteralPath (Join-Path $desktop 'Qwen — остановить.lnk') -Force -ErrorAction SilentlyContinue
Remove-Item -LiteralPath (Join-Path $startup 'Qwen Remote.lnk') -Force -ErrorAction SilentlyContinue
Write-Host 'Ярлыки и автозапуск удалены.'

$ans = Read-Host "Удалить также историю чатов и настройки ($InstallDir)? [y/N]"
if ($ans -match '^[YyДд]') {
    Remove-Item -LiteralPath $InstallDir -Recurse -Force -ErrorAction SilentlyContinue
    Write-Host "Папка $InstallDir полностью удалена." -ForegroundColor Green
} else {
    foreach ($sub in 'venv','scripts','tools','run') {
        Remove-Item -LiteralPath (Join-Path $InstallDir $sub) -Recurse -Force -ErrorAction SilentlyContinue
    }
    Write-Host "Программа удалена; история чатов и конфиги сохранены в $InstallDir." -ForegroundColor Green
}
