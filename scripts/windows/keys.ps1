# 保存或更换密钥。双击 keys-windows.bat 会运行这个文件；第一次启动时也会用到。
param([switch]$FromStart)
Set-Location (Join-Path $PSScriptRoot '../..')
if (-not (Test-Path .env)) { Write-Host '请先双击 start-windows.bat。' -ForegroundColor Red; Read-Host '按 Enter 关闭'; exit 1 }
[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12

function Ask($name) {
  while ($true) {
    $s = Read-Host "$name（在这里按鼠标右键粘贴，不会显示出来，再按 Enter；跳过就直接按 Enter）" -AsSecureString
    # Some consoles turn Ctrl+V into a control character instead of pasting.
    $raw = [Runtime.InteropServices.Marshal]::PtrToStringBSTR([Runtime.InteropServices.Marshal]::SecureStringToBSTR($s))
    $key = $raw -replace '[^\x21-\x7e]', ''
    if (-not $raw) { return '' }
    if ($key.Length -ge 20) { return $key }
    Write-Host '没有贴上完整的密钥，请再试一次。' -ForegroundColor Yellow
  }
}
function Save($values) {
  $file = Join-Path (Get-Location) '.env'
  $kept = @([IO.File]::ReadAllLines($file) | Where-Object { -not $values.Contains(($_ -split '=', 2)[0]) })
  [IO.File]::WriteAllLines($file, [string[]]($kept + @($values.Keys | ForEach-Object { "$_=$($values[$_])" })))
}

Write-Host '密钥只保存在这台电脑的 .env 文件里。'
while ($true) {
  $gemini = Ask 'Gemini 密钥'
  if (-not $gemini) { break }
  try {
    Invoke-WebRequest 'https://generativelanguage.googleapis.com/v1beta/openai/models' -Headers @{ Authorization = "Bearer $gemini" } -UseBasicParsing -TimeoutSec 20 | Out-Null
    Write-Host 'Gemini 密钥可以用。' -ForegroundColor Green
  } catch {
    if ($_.Exception.Response -and [int]$_.Exception.Response.StatusCode -in 400, 401, 403) { Write-Host 'Google 不接受这个密钥，请再贴一次。' -ForegroundColor Yellow; continue }
    Write-Host '现在无法验证密钥，先保存。' -ForegroundColor Yellow
  }
  Save ([ordered]@{ AI_PROVIDER = 'gemini'; AI_API_KEY = $gemini })
  break
}
$tavily = Ask 'Tavily 密钥，tavily.com 免费注册'
if ($tavily) { Save ([ordered]@{ TAVILY_API_KEY = $tavily }) }
Write-Host '设置已保存。'
if (-not $FromStart) { docker compose up -d; Read-Host '按 Enter 关闭' }
