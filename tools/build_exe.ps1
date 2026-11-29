# 把网页版岩语打包成双击就能跑的 LithoWord.exe
#   用法（在项目根目录）： powershell -ExecutionPolicy Bypass -File tools\build_exe.ps1
#   产物：.tmp\pkg\LithoWord\  ← 这个文件夹整个压缩就是交付包
#
# 默认打「文件夹版」(--onedir)：启动时不用往 %TEMP% 解压，最不容易被杀毒或
# 「无法创建临时文件」这类问题挡住。加 -OneFile 可打单文件版做对比。
#
# 注意：本机是 32 位 Python，打出来的 exe 在 64 位 Windows 上照样能跑。

param([switch]$OneFile)

$ErrorActionPreference = "Stop"
$root = Split-Path -Parent $PSScriptRoot          # 项目根
Set-Location $root

$mode = if ($OneFile) { "--onefile" } else { "--onedir" }
$exe = if ($OneFile) { Join-Path $root ".tmp\dist\LithoWord.exe" }
       else { Join-Path $root ".tmp\dist\LithoWord\LithoWord.exe" }
$icon = Join-Path $root "assets\app.ico"

function Reset-Dir($p) {
  if ([IO.Directory]::Exists($p)) { [IO.Directory]::Delete($p, $true) }
  [IO.Directory]::CreateDirectory($p) | Out-Null
}

if (Test-Path (Join-Path $root ".tmp\dist")) { Reset-Dir (Join-Path $root ".tmp\dist") }

# 项目路径里有空格和中文，Start-Process 的数组参数不会自动加引号，
# 所以这里手工拼一条「每段都带引号」的命令行，并且 --add-data/--distpath 全用绝对路径。
$argLine = @(
  ('-m PyInstaller --noconfirm --clean ' + $mode + ' --noconsole --name LithoWord')
  ('--icon "' + $icon + '"')
  ('--add-data "' + $root + '\index.html;."')
  ('--add-data "' + $root + '\assets;assets"')
  ('--distpath "' + $root + '\.tmp\dist"')
  ('--workpath "' + $root + '\.tmp\work"')
  ('--specpath "' + $root + '\.tmp"')
  ('"' + $root + '\tools\desktop_agent.py"')
) -join ' '

Write-Host ("构建中（" + $mode + "）…第一次大约 1-3 分钟")
$p = Start-Process -FilePath "python" -ArgumentList $argLine -NoNewWindow -PassThru `
       -RedirectStandardOutput ".tmp\build.log" -RedirectStandardError ".tmp\build.err"

for ($i = 0; $i -lt 90; $i++) {
  Start-Sleep -Seconds 5
  if ((Test-Path $exe) -and $p.HasExited) { break }
  if ($p.HasExited -and -not (Test-Path $exe)) { break }
}

if (-not (Test-Path $exe)) {
  Write-Host "构建失败，看 .tmp\build.err 末尾：" -ForegroundColor Red
  Get-Content ".tmp\build.err" -Tail 20
  exit 1
}
Write-Host ("exe 好了：" + $exe + "  " + (Get-Item $exe).Length + " 字节")

# 组装交付目录：exe（+_internal） + 离线词典 + 使用说明
$pkg = Join-Path $root ".tmp\pkg\LithoWord"
Reset-Dir (Join-Path $root ".tmp\pkg")
New-Item -ItemType Directory -Force -Path $pkg, (Join-Path $pkg "data") | Out-Null

if ($OneFile) {
  Copy-Item $exe (Join-Path $pkg "LithoWord.exe") -Force
} else {
  Copy-Item (Join-Path (Split-Path $exe) "*") $pkg -Recurse -Force
}

if (Test-Path (Join-Path $root "data\dict.sqlite")) {
  Copy-Item (Join-Path $root "data\dict.sqlite") (Join-Path $pkg "data\dict.sqlite") -Force
} else {
  Write-Host "提醒：data\dict.sqlite 不存在，包里就没有离线词典（网页里点「建立离线词典」可重建）" -ForegroundColor Yellow
}
if (Test-Path (Join-Path $root "使用说明.txt")) {
  Copy-Item (Join-Path $root "使用说明.txt") (Join-Path $pkg "使用说明.txt") -Force
}
# 别把个人数据打进包里
foreach ($f in @("data\store.json", "data\agent.log", "data\agent.pid")) {
  $fp = Join-Path $pkg $f
  if ([IO.File]::Exists($fp)) { [IO.File]::Delete($fp) }
}
$cache = Join-Path $pkg "data\cache"
if ([IO.Directory]::Exists($cache)) { [IO.Directory]::Delete($cache, $true) }

$size = (Get-ChildItem $pkg -Recurse -File | Measure-Object -Property Length -Sum).Sum
Write-Host ("交付目录：" + $pkg + "  共 " + [math]::Round($size / 1MB, 1) + " MB")
