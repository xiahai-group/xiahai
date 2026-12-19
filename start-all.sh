#!/usr/bin/env bash
# ==============================================================================
# 匣海（XIAHAI）全项目一键启动脚本（Linux 版）
# 用法：
#   ./start-all.sh              # 自动选择启动方式：tmux > gnome-terminal > 前台并行+日志
#   ./start-all.sh --foreground # 强制前台并行模式（无图形界面/服务器场景；Ctrl+C 停止全部）
#   ./start-all.sh --check      # 环境自检（不启动服务）
# 说明：项目根目录按本脚本所在位置动态推导，整仓可移动到任意路径/机器。
#       各服务 source xiahai-deploy/tab-env.sh 注入环境（PG/建库/密钥/前端产物），配置见 xiahai-deploy/.env。
#       macOS 用 start-all.command，Windows 用 start-all.bat（内部调 start-all.ps1）。
# ==============================================================================

SCRIPT_PATH="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/$(basename "${BASH_SOURCE[0]}")"
ROOT="$(dirname "${SCRIPT_PATH}")"
TMUX_SESSION="xiahai"

# 格式："窗口标题|工作目录|启动命令|监听端口(可选，留空跳过端口占用检查)"
# 注意：启动命令中不可出现 "|"（与字段分隔符冲突，会被截断）。
# 绑定：除 signer-console 仅回环外，其余服务监听 0.0.0.0 供内网 IP 反代（nginx 见 xiahai-deploy/nginx/xiahai.conf）。
SERVICES=(
  "agent-server :10080|${ROOT}/xiahai-agent-server|source ${ROOT}/xiahai-deploy/tab-env.sh && cargo build && DATABASE_URL=\${DATABASE_URL_AGENT} XIAHAI_LISTEN=0.0.0.0:10080 ./target/debug/agent-server serve|10080"
  "vendor-ops :10090|${ROOT}/xiahai-vendor-ops|source ${ROOT}/xiahai-deploy/tab-env.sh && cargo build && DATABASE_URL=\${DATABASE_URL_OPS} PORT=10090 XIAHAI_LISTEN=0.0.0.0:10090 XIAHAI_WEB_DIST=web/dist ./target/debug/vendor-ops serve|10090"
  "vendor-portal :10091|${ROOT}/xiahai-vendor-portal|source ${ROOT}/xiahai-deploy/tab-env.sh && cargo build && DATABASE_URL=\${DATABASE_URL_PORTAL} PORT=10091 XIAHAI_LISTEN=0.0.0.0:10091 XIAHAI_PORTAL_DIST=web/dist ./target/debug/vendor-portal serve|10091"
  "signer-console :10092|${ROOT}/xiahai-offline-signer|source ${ROOT}/xiahai-deploy/tab-env.sh && cargo build && XIAHAI_CONSOLE_ORIGINS=http://127.0.0.1:10090,http://localhost:10090,http://ops.xiahai.work,http://admin.xiahai.work ./target/debug/offline-signer console --keystore xiahai.keystore.json --listen 127.0.0.1:10092 --dist console/dist --ops-url http://127.0.0.1:10090|10092"
  "desktop-app|${ROOT}/xiahai-desktop-app|npm run build && XIAHAI_SERVER_URL=http://127.0.0.1:10080 npm start|"
)

# ------------------------------------------------------------------------------
# 兜底补全运行时环境（cargo / node / docker）：仅追加真实存在的目录
# ------------------------------------------------------------------------------
init_runtime_env() {
  local extra_bin
  for extra_bin in "${HOME}/.cargo/bin" "${HOME}/.local/bin" "${HOME}/.nvm/versions/node"/*/bin; do
    if [ -d "${extra_bin}" ]; then
      case ":${PATH}:" in *":${extra_bin}:"*) ;; *) PATH="${extra_bin}:${PATH}" ;; esac
    fi
  done
  export PATH
  if ! command -v node >/dev/null 2>&1 && [ -s "${HOME}/.nvm/nvm.sh" ]; then
    export NVM_DIR="${HOME}/.nvm"
    # shellcheck disable=SC1091
    . "${HOME}/.nvm/nvm.sh" >/dev/null 2>&1 || true
  fi
}

# 端口占用检查：lsof > ss > bash /dev/tcp 探测，均不可用时跳过检查
port_busy() {
  local port="$1"
  if command -v lsof >/dev/null 2>&1; then
    lsof -tiTCP:"${port}" -sTCP:LISTEN >/dev/null 2>&1
  elif command -v ss >/dev/null 2>&1; then
    ss -ltn 2>/dev/null | awk '{print $4}' | grep -Eq "[:.]${port}\$"
  else
    (exec 3<>"/dev/tcp/127.0.0.1/${port}") 2>/dev/null
  fi
}

split_entry() {
  IFS='|' read -r TITLE WORKDIR CMD PORT <<< "$1"
}

# 预热共享环境：串行一次，避免多窗口并发补建前端 dist / 密钥文件产生竞态
prewarm_env() {
  if [ ! -f "${ROOT}/xiahai-deploy/tab-env.sh" ]; then
    echo "[错误] 缺少 ${ROOT}/xiahai-deploy/tab-env.sh，无法注入运行环境。" >&2
    exit 1
  fi
  init_runtime_env
  echo "正在准备共享环境（PG/密钥/前端产物，首次较慢）..."
  if ! ( source "${ROOT}/xiahai-deploy/tab-env.sh" ); then
    echo "[失败] 共享环境准备未完成，已中止启动（详见上方输出）。" >&2
    exit 1
  fi
}

# 单服务完整命令：cd + source 环境 + 启动；退出后保留交互 Shell 便于手动重启
service_runner() {
  local inner
  inner="$(printf 'cd %q && source %q && %s' "${WORKDIR}" "${ROOT}/xiahai-deploy/tab-env.sh" "${CMD}")"
  printf '%s; ec=$?; echo; echo "[已退出] %s (退出码: $ec)，当前目录: $PWD"; exec bash -i' "${inner}" "${TITLE}"
}

launch_tmux() {
  if tmux has-session -t "${TMUX_SESSION}" 2>/dev/null; then
    echo "tmux 会话 ${TMUX_SESSION} 已存在：tmux attach -t ${TMUX_SESSION} 查看；如需重来请先自行结束该会话。"
    exit 1
  fi
  local i=0 entry
  for entry in "${SERVICES[@]}"; do
    split_entry "${entry}"
    i=$((i + 1))
    if [ ! -d "${WORKDIR}" ]; then
      echo "[跳过] ${TITLE}: 目录不存在 ${WORKDIR}"
      continue
    fi
    if [ -n "${PORT}" ] && port_busy "${PORT}"; then
      echo "[跳过] ${TITLE}: 端口 ${PORT} 已被占用"
      continue
    fi
    local runner
    runner="$(service_runner)"
    if ! tmux has-session -t "${TMUX_SESSION}" 2>/dev/null; then
      tmux new-session -d -s "${TMUX_SESSION}" -n "${TITLE}" "bash -c $(printf '%q' "${runner}")"
    else
      tmux new-window -t "${TMUX_SESSION}" -n "${TITLE}" "bash -c $(printf '%q' "${runner}")"
    fi
  done
  if ! tmux has-session -t "${TMUX_SESSION}" 2>/dev/null; then
    echo "没有可启动的服务。"
    exit 1
  fi
  echo "全部服务已在 tmux 会话 ${TMUX_SESSION} 中启动（每服务一个 window，Ctrl+B N 切换）。"
  if [ -n "${TMUX:-}" ]; then
    tmux switch-client -t "${TMUX_SESSION}"
  else
    tmux attach-session -t "${TMUX_SESSION}"
  fi
}

launch_gnome_terminal() {
  local -a args=()
  local entry first=1
  for entry in "${SERVICES[@]}"; do
    split_entry "${entry}"
    if [ ! -d "${WORKDIR}" ]; then
      echo "[跳过] ${TITLE}: 目录不存在 ${WORKDIR}"
      continue
    fi
    if [ -n "${PORT}" ] && port_busy "${PORT}"; then
      echo "[跳过] ${TITLE}: 端口 ${PORT} 已被占用"
      continue
    fi
    if (( first )); then
      args+=(--window)
      first=0
    fi
    args+=(--tab --title="${TITLE}" -- bash -c "$(service_runner)")
  done
  if (( ${#args[@]} == 0 )); then
    echo "没有可启动的服务。"
    exit 1
  fi
  gnome-terminal "${args[@]}"
  echo "全部服务已分发到同一 gnome-terminal 窗口的各 Tab。"
}

launch_foreground() {
  # 开启 job control：每个后台任务独立进程组，停止时按组杀，避免只杀子壳而孤儿化服务进程
  set -m
  local -a pids=()
  local entry name
  for entry in "${SERVICES[@]}"; do
    split_entry "${entry}"
    if [ ! -d "${WORKDIR}" ]; then
      echo "[跳过] ${TITLE}: 目录不存在 ${WORKDIR}"
      continue
    fi
    if [ -n "${PORT}" ] && port_busy "${PORT}"; then
      echo "[跳过] ${TITLE}: 端口 ${PORT} 已被占用"
      continue
    fi
    name="${TITLE%% *}"
    # stdout/stderr 捕获（含 cargo build 输出/panic）：Rust 服务随编译产物落 target/logs（cargo clean 即清），
    # 其余（desktop-app）落 xiahai-deploy/logs；服务自身的按天滚动日志同样在 target/logs
    local log_dir="${ROOT}/xiahai-deploy/logs"
    if [ -f "${WORKDIR}/Cargo.toml" ]; then
      log_dir="${WORKDIR}/target/logs"
    fi
    mkdir -p "${log_dir}"
    (
      cd "${WORKDIR}" && source "${ROOT}/xiahai-deploy/tab-env.sh" && eval "${CMD}"
    ) >"${log_dir}/${name}-stdout.log" 2>&1 &
    pids+=("$!")
    echo "  [启动] ${TITLE} -> 日志 ${log_dir}/${name}-stdout.log"
  done
  if (( ${#pids[@]} == 0 )); then
    echo "没有可启动的服务。"
    exit 1
  fi
  stop_all() {
    echo ""
    echo "正在停止全部服务..."
    local p
    for p in "${pids[@]}"; do
      kill -- "-${p}" 2>/dev/null
    done
    wait 2>/dev/null
    exit 0
  }
  trap stop_all INT TERM
  echo "前台并行模式：Ctrl+C 停止全部服务；日志见各服务 target/logs/（desktop-app 见 xiahai-deploy/logs/ 与 userData/logs）。"
  wait
}

check_env() {
  init_runtime_env
  local has_error=0 tool
  echo "=== 运行时工具检查 ==="
  for tool in cargo node npm docker; do
    if command -v "${tool}" >/dev/null 2>&1; then
      printf "  [OK]   %-10s -> %s\n" "${tool}" "$(command -v "${tool}")"
    else
      printf "  [MISS] %-10s 未找到\n" "${tool}"
      has_error=1
    fi
  done
  for tool in tmux gnome-terminal; do
    if command -v "${tool}" >/dev/null 2>&1; then
      printf "  [OK]   %-10s -> %s（可选，用于多窗口启动）\n" "${tool}" "$(command -v "${tool}")"
    else
      printf "  [--]   %-10s 未安装（可选；缺省走前台并行+日志模式）\n" "${tool}"
    fi
  done

  echo ""
  echo "=== 环境注入脚本检查 ==="
  if [ -f "${ROOT}/xiahai-deploy/tab-env.sh" ]; then
    echo "  [OK]   xiahai-deploy/tab-env.sh"
  else
    echo "  [MISS] xiahai-deploy/tab-env.sh 不存在"
    has_error=1
  fi

  echo ""
  echo "=== 服务目录检查 (${#SERVICES[@]} 个) ==="
  local i=1 entry port_state
  for entry in "${SERVICES[@]}"; do
    split_entry "${entry}"
    if [ -d "${WORKDIR}" ]; then
      port_state="空闲"
      if [ -n "${PORT}" ] && port_busy "${PORT}"; then
        port_state="已占用"
      fi
      printf "  [OK]   [%2d] %-20s (%s) -> %s\n" "${i}" "${TITLE}" "${port_state}" "${WORKDIR}"
    else
      printf "  [MISS] [%2d] %-20s 目录不存在 -> %s\n" "${i}" "${TITLE}" "${WORKDIR}"
      has_error=1
    fi
    i=$((i + 1))
  done
  return "${has_error}"
}

case "${1:-}" in
  --check)
    check_env
    ;;
  --foreground)
    prewarm_env
    launch_foreground
    ;;
  "")
    prewarm_env
    if command -v tmux >/dev/null 2>&1; then
      launch_tmux
    elif command -v gnome-terminal >/dev/null 2>&1 && [ -n "${DISPLAY:-}${WAYLAND_DISPLAY:-}" ]; then
      launch_gnome_terminal
    else
      launch_foreground
    fi
    ;;
  *)
    echo "用法: $0 [--check | --foreground]"
    exit 1
    ;;
esac