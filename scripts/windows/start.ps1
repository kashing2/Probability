# 双击 "start-windows.bat" 会运行这个文件。可以重复运行：已有的资料和设置不会被覆盖。
$ErrorActionPreference = 'Continue'
Set-Location (Join-Path $PSScriptRoot '../..')
function Say($t) { Write-Host "`n$t" -ForegroundColor Magenta }
function Stop-With($t) { Write-Host "`n$t" -ForegroundColor Red; if (-not $env:SCOUT_TEST) { Read-Host '按 Enter 关闭' }; exit 1 }
function Docker-Ready { docker info *> $null; return $LASTEXITCODE -eq 0 }

Say '1/4 检查 Docker'
if (-not (Get-Command docker -ErrorAction SilentlyContinue)) {
  Start-Process 'https://www.docker.com/products/docker-desktop/'
  Stop-With '还没安装 Docker Desktop。已打开下载页：安装后重新开机，再双击启动文件。'
}
if (-not (Docker-Ready)) {
  $app = "$env:ProgramFiles\Docker\Docker\Docker Desktop.exe"
  if (Test-Path $app) { Start-Process $app }
  Write-Host '正在等待 Docker 启动，最多 3 分钟。'
  for ($i = 0; $i -lt 36 -and -not (Docker-Ready); $i++) { Start-Sleep 5 }
  if (-not (Docker-Ready)) { Stop-With 'Docker 没有启动。请打开 Docker Desktop，等它显示 Running，再双击启动文件。' }
}

Say '2/4 设置'
if (Test-Path .env) { Write-Host '沿用原来的设置（.env 文件）。' }
else {
  function Ask($t) {
    $s = Read-Host $t -AsSecureString
    return [Runtime.InteropServices.Marshal]::PtrToStringBSTR([Runtime.InteropServices.Marshal]::SecureStringToBSTR($s)).Trim()
  }
  Write-Host '密钥只保存在这台电脑的 .env 文件里。没有就直接按 Enter，以后可以再加。'
  $gemini = if ($env:SCOUT_TEST) { '' } else { Ask 'Gemini 密钥' }
  $tavily = if ($env:SCOUT_TEST) { '' } else { Ask 'Tavily 密钥（免费，用来确认商家有没有网站）' }
  $password = -join ((1..32) | ForEach-Object { '{0:x}' -f (Get-Random -Maximum 16) })
  $lines = @("POSTGRES_PASSWORD=$password", 'APP_URL=http://localhost:3000')
  if ($gemini) { $lines += 'AI_PROVIDER=gemini', "AI_API_KEY=$gemini" }
  if ($tavily) { $lines += "TAVILY_API_KEY=$tavily" }
  # No byte order mark: Docker would read it as part of the first name.
  [IO.File]::WriteAllLines((Join-Path (Get-Location) '.env'), $lines)
  Write-Host '设置已保存。'
}

Say '3/4 启动系统（第一次要下载和安装，可能需要 10 到 20 分钟）'
docker compose up -d --build
if ($LASTEXITCODE -ne 0) { Stop-With '启动失败。请把上面的红色文字截图发给 Claude。' }
$up = $false
for ($i = 0; $i -lt 60 -and -not $up; $i++) {
  try { $up = (Invoke-WebRequest 'http://localhost:3000/login' -UseBasicParsing -TimeoutSec 5).StatusCode -eq 200 } catch { Start-Sleep 2 }
}
if (-not $up) { Stop-With '系统没有回应。请截图发给 Claude。' }

Say '4/4 商家资料和地图'
$loaded = docker compose exec -T db psql -U scout -d scout -tAc "select count(*) from dataset_syncs where status = 'succeeded'"
if ("$loaded".Trim() -eq '0') {
  Write-Host '第一次使用，正在下载马来西亚的公开商家资料，约几分钟。'
  docker compose exec -T worker node --import tsx scripts/sync-overture.ts
  if ($LASTEXITCODE -ne 0) { Write-Host '资料没有下载完成。系统可以先用，以后在"设置 → 数据来源和 AI"按"马上更新"。' -ForegroundColor Yellow }
}

Say '好了。系统在 http://localhost:3000 ，第一次请先建立账号。'
Write-Host '资料保存在这台电脑。关机后要再用，双击同一个启动文件。'
if (-not $env:SCOUT_TEST) { Start-Process 'http://localhost:3000'; Read-Host '按 Enter 关闭这个窗口（系统会继续运行）' }
