# ==============================================================================
# 匣海（XIAHAI）全项目一键启动脚本（Windows 版，Windows Terminal 单窗口多 Tab）
# 用法：
#   1. 双击 start-all.bat（内部调用本脚本），或 PowerShell 执行：.\start-all.ps1
#   2. 环境自检（不启动服务）：.\start-all.ps1 -Check
#   3. 按需增删/注释下方 $Services 数组中的条目即可控制启动范围
# 说明：项目根目录按本脚本所在位置动态推导，整仓可移动到任意路径/机器。
#       各 Tab 点源 xiahai-deploy\tab-env.ps1 注入环境（PG/建库/密钥/前端产物），配置见 xiahai-deploy\.env。
#       未安装 Windows Terminal 时退化为每服务一个独立 PowerShell 窗口。
#       macOS 用 start-all.command，Linux 用 start-all.sh。
# ==============================================================================

param(
  [switch]$Check,
  [int]$Prepare = 0
)

$ErrorActionPreference = 'Stop'
$Root = $PSScriptRoot
$ScriptPath = Join-Path $Root 'start-all.ps1'

# Command 在各 Tab 内点源 tab-env.ps1 之后执行（环境变量已注入）
$Services = @(
  @{
    Title = 'agent-server :10080'; Workdir = Join-Path $Root 'xiahai-agent-server'; Port = 10080
    Command = {
      cargo build
      if ($LASTEXITCODE -ne 0) { exit 1 }
      $env:DATABASE_URL = $env:DATABASE_URL_AGENT
      $env:XIAHAI_LISTEN = '0.0.0.0:10080'
      & .\target\debug\agent-server.exe serve
    }
  },
  @{
    Title = 'vendor-ops :10090'; Workdir = Join-Path $Root 'xiahai-vendor-ops'; Port = 10090
    Command = {
      cargo build
      if ($LASTEXITCODE -ne 0) { exit 1 }
      $env:DATABASE_URL = $env:DATABASE_URL_OPS
      $env:PORT = '10090'
      $env:XIAHAI_LISTEN = '0.0.0.0:10090'
      $env:XIAHAI_WEB_DIST = 'web/dist'
      & .\target\debug\vendor-ops.exe serve
    }
  },
  @{
    Title = 'vendor-portal :10091'; Workdir = Join-Path $Root 'xiahai-vendor-portal'; Port = 10091
    Command = {
      cargo build
      if ($LASTEXITCODE -ne 0) { exit 1 }
      $env:DATABASE_URL = $env:DATABASE_URL_PORTAL
      $env:PORT = '10091'
      $env:XIAHAI_LISTEN = '0.0.0.0:10091'
      $env:XIAHAI_PORTAL_DIST = 'web/dist'
      & .\target\debug\vendor-portal.exe serve
    }
  },
  @{
    Title = 'signer-console :10092'; Workdir = Join-Path $Root 'xiahai-offline-signer'; Port = 10092
    Command = {
      cargo build
      if ($LASTEXITCODE -ne 0) { exit 1 }
      $env:XIAHAI_CONSOLE_ORIGINS = 'http://127.0.0.1:10090,http://localhost:10090,http://ops.xiahai.work,http://admin.xiahai.work'
      & .\target\debug\offline-signer.exe console --keystore xiahai.keystore.json --listen 127.0.0.1:10092 --dist console/dist --ops-url http://127.0.0.1:10090
    }
  },
  @{
    Title = 'desktop-app'; Workdir = Join-Path $Root 'xiahai-desktop-app'; Port = 0
    Command = {
      npm run build
      if ($LASTEXITCODE -ne 0) { exit 1 }
      $env:XIAHAI_SERVER_URL = 'http://127.0.0.1:10080'
      npm start
    }
  }
)

function Test-PortBusy([int]$Port) {
  if ($Port -le 0) { return $false }
  return [bool](Get-NetTCPConnection -LocalPort $Port -State Listen -ErrorAction SilentlyContinue)
}

# ------------------------------------------------------------------------------
# -Prepare <序号>：由各 Tab 调用——点源环境、进目录、查端口、执行启动命令
# ------------------------------------------------------------------------------
if ($Prepare -gt 0) {
  if ($Prepare -gt $Services.Count) { Write-Host "[错误] 无效的服务索引: $Prepare" -ForegroundColor Red; exit 1 }
  $svc = $Services[$Prepare - 1]
  $Host.UI.RawUI.WindowTitle = $svc.Title
  . (Join-Path $Root 'xiahai-deploy\tab-env.ps1')
  Set-Location $svc.Workdir
  Write-Host '============================================================'
  Write-Host " 服务: $($svc.Title)"
  Write-Host " 目录: $($svc.Workdir)"
  Write-Host '============================================================'
  if (Test-PortBusy $svc.Port) {
    Write-Host "[跳过] 端口 $($svc.Port) 已被占用，当前终端已停留在 $($svc.Workdir)。" -ForegroundColor Yellow
    exit 0
  }
  & $svc.Command
  Write-Host ''
  Write-Host "[已退出] $($svc.Title) 进程结束 (退出码: $LASTEXITCODE)，当前目录: $(Get-Location)" -ForegroundColor Yellow
  exit 0
}

# ------------------------------------------------------------------------------
# -Check：环境自检（不启动服务）
# ------------------------------------------------------------------------------
if ($Check) {
  $hasError = $false
  Write-Host '=== 运行时工具检查 ==='
  foreach ($tool in 'cargo', 'node', 'npm', 'docker') {
    $cmd = Get-Command $tool -ErrorAction SilentlyContinue
    if ($cmd) { Write-Host ("  [OK]   {0,-10} -> {1}" -f $tool, $cmd.Source) }
    else { Write-Host ("  [MISS] {0,-10} 未找到" -f $tool); $hasError = $true }
  }
  $wt = Get-Command wt -ErrorAction SilentlyContinue
  if ($wt) { Write-Host ("  [OK]   {0,-10} -> {1}（单窗口多 Tab）" -f 'wt', $wt.Source) }
  else { Write-Host '  [--]   wt         未安装 Windows Terminal（将使用独立窗口模式）' }

  Write-Host ''
  Write-Host '=== 环境注入脚本检查 ==='
  if (Test-Path (Join-Path $Root 'xiahai-deploy\tab-env.ps1')) { Write-Host '  [OK]   xiahai-deploy\tab-env.ps1' }
  else { Write-Host '  [MISS] xiahai-deploy\tab-env.ps1 不存在'; $hasError = $true }

  Write-Host ''
  Write-Host "=== 服务目录检查 ($($Services.Count) 个) ==="
  $i = 1
  foreach ($svc in $Services) {
    if (Test-Path $svc.Workdir) {
      $portState = if (Test-PortBusy $svc.Port) { '已占用' } else { '空闲' }
      Write-Host ("  [OK]   [{0,2}] {1,-20} ({2}) -> {3}" -f $i, $svc.Title, $portState, $svc.Workdir)
    } else {
      Write-Host ("  [MISS] [{0,2}] {1,-20} 目录不存在 -> {2}" -f $i, $svc.Title, $svc.Workdir)
      $hasError = $true
    }
    $i++
  }
  if ($hasError) { exit 1 } else { exit 0 }
}

# ------------------------------------------------------------------------------
# 默认：预热共享环境后，把各服务分发到 Windows Terminal 同一窗口的多个 Tab
# ------------------------------------------------------------------------------
if (-not (Test-Path (Join-Path $Root 'xiahai-deploy\tab-env.ps1'))) {
  Write-Host "[错误] 缺少 $Root\xiahai-deploy\tab-env.ps1，无法注入运行环境。" -ForegroundColor Red
  exit 1
}

# 先串行预热一次共享环境（PG/建库/密钥/前端产物），避免各 Tab 并发点源时
# 同时补建同一份前端 dist / 密钥文件产生竞态；之后各 Tab 的点源均为幂等快路径。
Write-Host '正在准备共享环境（PG/密钥/前端产物，首次较慢）...'
. (Join-Path $Root 'xiahai-deploy\tab-env.ps1')

$psExe = if (Get-Command pwsh -ErrorAction SilentlyContinue) { 'pwsh' } else { 'powershell' }
$useWt = [bool](Get-Command wt -ErrorAction SilentlyContinue)
if (-not $useWt) {
  Write-Host '未检测到 Windows Terminal（wt），将以每服务一个独立窗口启动；安装 Windows Terminal 可获单窗口多 Tab 体验。' -ForegroundColor Yellow
}

Write-Host "正在启动 $($Services.Count) 个服务..."
$i = 1
foreach ($svc in $Services) {
  if (-not (Test-Path $svc.Workdir)) {
    Write-Host "[跳过] $($svc.Title): 目录不存在 $($svc.Workdir)" -ForegroundColor Yellow
    $i++
    continue
  }
  if (Test-PortBusy $svc.Port) {
    Write-Host "[跳过] $($svc.Title): 端口 $($svc.Port) 已被占用" -ForegroundColor Yellow
    $i++
    continue
  }
  $psArgs = @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-NoExit', '-File', $ScriptPath, '-Prepare', "$i")
  if ($useWt) {
    & wt -w 0 nt --title $svc.Title --startingDirectory $svc.Workdir $psExe @psArgs
    Start-Sleep -Milliseconds 300
  } else {
    Start-Process -FilePath $psExe -ArgumentList $psArgs -WorkingDirectory $svc.Workdir
  }
  Write-Host ("  [分发] [{0,2}] {1,-22} -> {2}" -f $i, $svc.Title, $svc.Workdir)
  $i++
}
Write-Host ''
Write-Host '全部服务已分发；各 Tab 内完成环境注入后自动启动，退出后保留 Shell 便于手动重启。'