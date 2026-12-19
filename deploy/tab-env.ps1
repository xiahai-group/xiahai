# 供 start-all.ps1 各 Tab 点源（dot-source）：注入运行环境（PG/建库/密钥/存储密钥/前端产物），不启动服务。
# 幂等：重复点源安全。配置取 deploy\.env（缺省回退 .env.example）。
# 根目录按本文件所在位置动态推导（本文件位于 deploy\ 下），整仓可移动到任意路径/机器。
# 关键步骤失败立即 throw（fail-closed），调用方随之中止。

$Root = Split-Path -Parent $PSScriptRoot

# 运行时兜底（cargo）：仅追加真实存在的目录
$CargoBin = Join-Path $env:USERPROFILE '.cargo\bin'
if ((Test-Path $CargoBin) -and (($env:Path -split ';') -notcontains $CargoBin)) {
  $env:Path = "$CargoBin;$env:Path"
}

$EnvFile = Join-Path $Root 'deploy\.env'
if (-not (Test-Path $EnvFile)) { $EnvFile = Join-Path $Root 'deploy\.env.example' }
Get-Content $EnvFile | ForEach-Object {
  $line = $_.Trim()
  if ($line -eq '' -or $line.StartsWith('#')) { return }
  $eq = $line.IndexOf('=')
  if ($eq -lt 1) { return }
  $name = $line.Substring(0, $eq).Trim()
  $val = ($line.Substring($eq + 1) -replace '\s+#.*$', '').Trim()
  Set-Item -Path "Env:$name" -Value $val
}

function Assert-LastExit([string]$Step) {
  if ($LASTEXITCODE -ne 0) { throw "[tab-env] $Step 失败（退出码 $LASTEXITCODE）" }
}

# 共享 PG + 幂等建库
docker compose -f (Join-Path $Root 'deploy\docker-compose.yml') up -d
Assert-LastExit 'docker compose 拉起 PG'
$env:DATABASE_URL = $env:DATABASE_URL_OPS
node (Join-Path $Root 'xiahai-vendor-ops\scripts\ensure-db.mjs')
Assert-LastExit 'vendor-ops 建库'
$env:DATABASE_URL = $env:DATABASE_URL_PORTAL
node (Join-Path $Root 'xiahai-vendor-portal\scripts\ensure-db.mjs')
Assert-LastExit 'vendor-portal 建库'

# 离线签发工具（注入编译期密钥 + 导出公钥需要它）
$Signer = Join-Path $Root 'xiahai-offline-signer\target\debug\offline-signer.exe'
if (-not (Test-Path $Signer)) {
  Push-Location (Join-Path $Root 'xiahai-offline-signer')
  try { cargo build; Assert-LastExit 'offline-signer 构建' } finally { Pop-Location }
}
# 密钥库缺省在用户主目录隐藏目录（密钥材料不入代码工作区）；KEYSTORE_PATH 可填绝对路径或仓内相对路径（旧布局兼容）
$Keystore = if ([string]::IsNullOrEmpty($env:KEYSTORE_PATH)) { Join-Path $env:USERPROFILE '.xiahai\keys\xiahai.keystore.json' }
  elseif ([System.IO.Path]::IsPathRooted($env:KEYSTORE_PATH)) { $env:KEYSTORE_PATH }
  else { Join-Path $Root $env:KEYSTORE_PATH }
$injectLines = & $Signer inject-env --keystore $Keystore
Assert-LastExit '密钥注入（检查 KEYSTORE_PATH / XIAHAI_KEYSTORE_PASSPHRASE）'
foreach ($line in $injectLines) {
  if ($line -match '^export\s+(\w+)=(.+)$') { Set-Item -Path "Env:$($Matches[1])" -Value $Matches[2] }
}
$pubLines = & $Signer pubkeys --keystore $Keystore
Assert-LastExit '导出公钥'
foreach ($line in $pubLines) {
  if ($line -match '^content_pub=(.+)$') { $env:XIAHAI_CONTENT_PUBKEY = $Matches[1] }
  if ($line -match '^root_pub=(.+)$') { $env:XIAHAI_ROOT_PUBKEY = $Matches[1] }
}

# 静态加密密钥：留空则生成并持久化复用
if ([string]::IsNullOrEmpty($env:XIAHAI_OPS_STORAGE_KEY)) {
  $keyFile = Join-Path $env:USERPROFILE '.xiahai\keys\vendor-ops.dev-storage-key'
  if (-not (Test-Path $keyFile)) {
    node (Join-Path $Root 'xiahai-vendor-ops\scripts\gen-dev-storage-key.mjs')
    Assert-LastExit 'ops 存储密钥生成'
  }
  $env:XIAHAI_OPS_STORAGE_KEY = (Get-Content $keyFile -Raw).Trim()
}
if ([string]::IsNullOrEmpty($env:XIAHAI_PORTAL_STORAGE_KEY)) {
  $keyFile = Join-Path $env:USERPROFILE '.xiahai\keys\vendor-portal.dev-storage-key'
  if (-not (Test-Path $keyFile)) {
    node (Join-Path $Root 'xiahai-vendor-portal\scripts\gen-dev-key.mjs')
    Assert-LastExit 'portal 存储密钥生成'
  }
  $env:XIAHAI_PORTAL_STORAGE_KEY = (Get-Content $keyFile -Raw).Trim()
}

# 各前端仓自治依赖（file: 兄弟路径依赖组件仓）：node_modules 缺失则逐仓 install
foreach ($fe in @('xiahai-admin-web', 'xiahai-vendor-ops\web', 'xiahai-vendor-portal\web', 'xiahai-offline-signer\console')) {
  if (-not (Test-Path (Join-Path $Root "$fe\node_modules"))) {
    Push-Location (Join-Path $Root $fe)
    try { npm install; Assert-LastExit "$fe npm install" } finally { Pop-Location }
  }
}

# 前端产物缺失则补建
$Frontends = @(
  @{ Dir = 'xiahai-admin-web';              Dist = 'xiahai-admin-web\dist' },
  @{ Dir = 'xiahai-vendor-ops\web';         Dist = 'xiahai-vendor-ops\web\dist' },
  @{ Dir = 'xiahai-vendor-portal\web';      Dist = 'xiahai-vendor-portal\web\dist' },
  @{ Dir = 'xiahai-offline-signer\console'; Dist = 'xiahai-offline-signer\console\dist' }
)
foreach ($f in $Frontends) {
  if (-not (Test-Path (Join-Path $Root $f.Dist))) {
    Push-Location (Join-Path $Root $f.Dir)
    try { npm run build; Assert-LastExit "$($f.Dir) 前端构建" } finally { Pop-Location }
  }
}