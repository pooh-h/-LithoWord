# 把网页版岩语打包成一个双击就能跑的 LithoWord.exe
#   用法（在项目根目录）： powershell -ExecutionPolicy Bypass -File tools\build_exe.ps1
#   产物：.tmp\dist\LithoWord.exe  和  .tmp\pkg\LithoWord\（exe + data\dict.sqlite + 使用说明.txt）
#
# 注意：本机是 32 位 Python，打出来的 exe 在 64 位 Windows 上照样能跑（32 位进程）。

$ErrorActionPreference = "Stop"
$root = Split-Path -Parent $PSScriptRoot          # 项目根
Set-Location $root

$py = "python"
$exe = Join-Path $root ".tmp\dist\LithoWord.exe"
$icon = Join-Path $root "assets\app.ico"

if (Test-Path $exe) { Remove-Item $exe -Force }

# 项目路径里有空格和中文，Start-Process 的数组参数不会自动加引号，
# 所以这里手工拼一条「每段都带引号」的命令行，并且 --add-data/--distpath 全用绝对路径。
$argLine = @(
  '-m PyInstaller --noconfirm --clean --onefile --noconsole --name LithoWord'
  ('--icon "' + $icon + '"')
  ('--add-data "' + $root + '\index.html;."')
  ('--add-data "' + $root + '\assets;assets"')
  ('--distpath "' + $root + '\.tmp\dist"')
  ('--workpath "' + $root + '\.tmp\work"')
  ('--specpath "' + $root + '\.tmp"')
  ('"' + $root + '\tools\desktop_agent.py"')
) -join ' '

Write-Host "构建中…（第一次大约 1-3 分钟）"
$p = Start-Process -FilePath $py -ArgumentList $argLine -NoNewWindow -PassThru `
       -RedirectStandardOutput ".tmp\build.log" -RedirectStandardError ".tmp\build.err"

# 每 5 秒看一眼 exe 有没有出来，不做长时间盲等
for ($i = 0; $i -lt 90; $i++) {
  Start-Sleep -Seconds 5
  if (Test-Path $exe) {
    $sz = (Get-Item $exe).Length
    if ($sz -gt 1000000 -and $p.HasExited) { break }
  }
  if ($p.HasExited -and -not (Test-Path $exe)) { break }
}

if (-not (Test-Path $exe)) {
  Write-Host "构建失败，看 .tmp\build.err 末尾：" -ForegroundColor Red
  Get-Content ".tmp\build.err" -Tail 20
  exit 1
}

Write-Host ("exe 好了：" + $exe + "  " + (Get-Item $exe).Length + " 字节")

# 组装交付目录：exe + 离线词典 + 使用说明
$pkg = Join-Path $root ".tmp\pkg\LithoWord"
New-Item -ItemType Directory -Force -Path (Join-Path $pkg "data") | Out-Null
Copy-Item $exe (Join-Path $pkg "LithoWord.exe") -Force
if (Test-Path (Join-Path $root "data\dict.sqlite")) {
  Copy-Item (Join-Path $root "data\dict.sqlite") (Join-Path $pkg "data\dict.sqlite") -Force
} else {
  Write-Host "提醒：data\dict.sqlite 不存在，包里就没有离线词典（网页里点「建立离线词典」可重建）" -ForegroundColor Yellow
}
if (Test-Path (Join-Path $root "使用说明.txt")) {
  Copy-Item (Join-Path $root "使用说明.txt") (Join-Path $pkg "使用说明.txt") -Force
}
# 别把个人数据打进包里
Remove-Item (Join-Path $pkg "data\store.json"), (Join-Path $pkg "data\agent.log"), (Join-Path $pkg "data\agent.pid") -Force -ErrorAction SilentlyContinue
Remove-Item (Join-Path $pkg "data\cache") -Recurse -Force -ErrorAction SilentlyContinue

Write-Host ("交付目录：" + $pkg)
Get-ChildItem $pkg -Recurse -File | ForEach-Object { "  " + $_.FullName.Replace($pkg, "") + "  " + $_.Length }
