# 双击 backup-windows.bat 会运行这个文件。把客户资料和文件备份到 backups 文件夹。
$ErrorActionPreference = 'Continue'
Set-Location (Join-Path $PSScriptRoot '../..')
function Stop-With($t) { Write-Host "`n$t" -ForegroundColor Red; if (-not $env:SCOUT_NO_PROMPT) { Read-Host '按 Enter 关闭' }; exit 1 }
$inside = "/tmp/backup-$(Get-Date -Format 'yyyyMMddHHmmss')"
docker compose exec -T worker node --import tsx scripts/backup.ts "--out=$inside"
if ($LASTEXITCODE -ne 0) { Stop-With '备份没有成功。请先双击 start-windows.bat 启动系统，再试一次。' }
New-Item -ItemType Directory -Force backups | Out-Null
docker compose cp "worker:$inside/." backups
if ($LASTEXITCODE -ne 0) { Stop-With '备份没有复制出来。请截图发给 Claude。' }
docker compose exec -T worker rm -rf $inside
Write-Host "`n备份好了，在 backups 文件夹里。里面有客户资料，请不要放在公开的地方。建议再复制一份到 U 盘或云盘。" -ForegroundColor Green
if (-not $env:SCOUT_NO_PROMPT) { Start-Process backups; Read-Host '按 Enter 关闭' }
