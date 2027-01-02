# Installs or updates KODE SCOUT in the user's folder and starts it:
#   irm <address of this file> | iex
& {
  $ErrorActionPreference = 'Stop'
  $ProgressPreference = 'SilentlyContinue'
  [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
  $target = Join-Path $HOME 'KODE-SCOUT'
  $temp = Join-Path ([IO.Path]::GetTempPath()) "scout-$PID"
  try {
    if ((Test-Path $target) -and (Get-ChildItem $target -Force) -and -not (Test-Path (Join-Path $target 'scripts/windows/start.ps1'))) { throw "$target 里有别的文件，请先改名。" }
    Write-Host '正在下载 KODE SCOUT' -ForegroundColor Magenta
    New-Item -ItemType Directory -Force $temp, $target | Out-Null
    Invoke-WebRequest 'https://github.com/kashing2/Probability/archive/refs/heads/claude/quirky-maxwell-ntfapz.zip' -OutFile "$temp/scout.zip" -UseBasicParsing
    Expand-Archive "$temp/scout.zip" "$temp/x" -Force
    # A file that a new version no longer has must not stay behind. Settings (.env) and backups are not touched.
    foreach ($d in 'src', 'db', 'scripts') { if (Test-Path "$target/$d") { Remove-Item "$target/$d" -Recurse -Force } }
    Get-ChildItem (Get-ChildItem "$temp/x" -Directory)[0].FullName -Force | Copy-Item -Destination $target -Recurse -Force
  } catch { Write-Host "没有安装成功：$($_.Exception.Message)" -ForegroundColor Red; return }
  finally { if (Test-Path $temp) { Remove-Item $temp -Recurse -Force } }
  Write-Host "已放在 $target"
  try {
    $link = (New-Object -ComObject WScript.Shell).CreateShortcut((Join-Path ([Environment]::GetFolderPath('Desktop')) 'KODE SCOUT.lnk'))
    $link.TargetPath = Join-Path $target 'start-windows.bat'
    $link.WorkingDirectory = $target
    $link.Save()
    Write-Host '桌面已有 KODE SCOUT 图标。'
  } catch { Write-Host "没有建立桌面图标。以后请双击 $target 里的 start-windows.bat。" -ForegroundColor Yellow }
  & (Get-Process -Id $PID).Path -NoProfile -ExecutionPolicy Bypass -File (Join-Path $target 'scripts/windows/start.ps1')
}
