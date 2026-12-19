#!/usr/bin/env zsh

# ==============================================================================
# 匣海（XIAHAI）全项目一键启动脚本（macOS Terminal 单窗口多 Tab 版）
# 用法：
#   1. 在 Finder 中直接双击本文件（start-all.command）
#   2. 或在终端执行：./start-all.command
#   3. 环境自检（不启动服务）：./start-all.command --check
#   4. 按需增删/注释下方 SERVICES 数组中的行即可控制启动范围
# 说明：项目根目录按本脚本所在位置动态推导，整仓可移动到任意路径/机器。
#       共享 PG 由各 Tab source xiahai-deploy/tab-env.sh 时 docker compose 幂等拉起；
#       密钥/存储密钥/同步令牌/前端产物亦由 tab-env.sh 注入。配置见 xiahai-deploy/.env。
#       Linux 用 start-all.sh，Windows 用 start-all.bat（内部调 start-all.ps1）。
# ==============================================================================

SCRIPT_PATH="${0:A}"
ROOT="${SCRIPT_PATH:h}"

# 格式："Tab标题|工作目录|启动命令|监听端口(可选，留空跳过端口占用检查)"
# 注意：启动命令中不可出现 "|"（与字段分隔符冲突，会被截断）；忽略失败用 "; true" 而非 "|| true"。
# 绑定：除 signer-console 仅回环外，其余服务监听 0.0.0.0 供内网 IP 反代（nginx 见 xiahai-deploy/nginx/xiahai.conf）。
SERVICES=(
  "agent-server :10080|${ROOT}/xiahai-agent-server|source ${ROOT}/xiahai-deploy/tab-env.sh && cargo build && DATABASE_URL=\${DATABASE_URL_AGENT} XIAHAI_LISTEN=0.0.0.0:10080 ./target/debug/agent-server serve|10080"
  "vendor-ops :10090|${ROOT}/xiahai-vendor-ops|source ${ROOT}/xiahai-deploy/tab-env.sh && cargo build && DATABASE_URL=\${DATABASE_URL_OPS} PORT=10090 XIAHAI_LISTEN=0.0.0.0:10090 XIAHAI_WEB_DIST=web/dist ./target/debug/vendor-ops serve|10090"
  "vendor-portal :10091|${ROOT}/xiahai-vendor-portal|source ${ROOT}/xiahai-deploy/tab-env.sh && cargo build && DATABASE_URL=\${DATABASE_URL_PORTAL} PORT=10091 XIAHAI_LISTEN=0.0.0.0:10091 XIAHAI_PORTAL_DIST=web/dist ./target/debug/vendor-portal serve|10091"
  "signer-console :10092|${ROOT}/xiahai-offline-signer|source ${ROOT}/xiahai-deploy/tab-env.sh && cargo build && XIAHAI_CONSOLE_ORIGINS=http://127.0.0.1:10090,http://localhost:10090,http://ops.xiahai.work,http://admin.xiahai.work ./target/debug/offline-signer console --keystore xiahai.keystore.json --listen 127.0.0.1:10092 --dist console/dist --ops-url http://127.0.0.1:10090|10092"
  "desktop-app|${ROOT}/xiahai-desktop-app|npm run build && npm start|"
)

# ------------------------------------------------------------------------------
# 兜底补全运行时环境（确保双击/各类 Shell 启动模式下均可找到 cargo / node / docker）
# ------------------------------------------------------------------------------
init_runtime_env() {
  local extra_bin
  for extra_bin in \
    "${HOME}/.cargo/bin" \
    "${HOME}/.local/bin" \
    "/opt/homebrew/bin" \
    "/usr/local/bin"
  do
    if [[ -n "${extra_bin}" && -d "${extra_bin}" && ":${PATH}:" != *":${extra_bin}:"* ]]; then
      export PATH="${extra_bin}:${PATH}"
    fi
  done

  if ! command -v node >/dev/null 2>&1; then
    local nvm_sh
    for nvm_sh in \
      "/opt/homebrew/opt/nvm/nvm.sh" \
      "/usr/local/opt/nvm/nvm.sh" \
      "${HOME}/.nvm/nvm.sh"
    do
      if [[ -s "${nvm_sh}" ]]; then
        export NVM_DIR="${HOME}/.nvm"
        source "${nvm_sh}" >/dev/null 2>&1 || true
        break
      fi
    done
  fi
}

# ------------------------------------------------------------------------------
# 在当前交互式 Tab Shell 中通过 source 调用：检查目录/端口、注入环境与历史记录
# 返回 0 表示可以继续执行后面的启动命令；返回 1 表示跳过启动（Shell 保留在当前目录）
# ------------------------------------------------------------------------------
prepare_tab_env() {
  emulate -L zsh
  setopt nounset

  local idx="${1:-0}"
  if (( idx < 1 || idx > ${#SERVICES[@]} )); then
    echo "\033[31m[错误] 无效的服务索引: ${idx}\033[0m"
    return 1
  fi

  local entry="${SERVICES[$idx]}"
  local -a parts
  parts=("${(@s:|:)entry}")
  local title="${parts[1]}"
  local workdir="${parts[2]}"
  local cmd="${parts[3]}"
  local port="${parts[4]:-}"

  init_runtime_env

  printf '\033]1;%s\007\033]2;%s\007' "${title}" "${title}"

  echo "============================================================"
  echo " 服务: ${title}"
  echo " 目录: ${workdir}"
  echo " 命令: ${cmd}"
  echo "============================================================"

  if [[ ! -d "${workdir}" ]]; then
    echo "\033[31m[错误] 目录不存在: ${workdir}\033[0m"
    return 1
  fi

  cd "${workdir}" || return 1

  if [[ -o interactive ]]; then
    print -s "${cmd}" 2>/dev/null || true
  fi

  if [[ -n "${port}" ]] && command -v lsof >/dev/null 2>&1; then
    local existing_pid
    existing_pid="$(lsof -tiTCP:"${port}" -sTCP:LISTEN 2>/dev/null | head -n 1 || true)"
    if [[ -n "${existing_pid}" ]]; then
      echo "\033[33m[跳过] 端口 ${port} 已被占用 (PID: ${existing_pid})，当前终端已停留在 ${workdir}。\033[0m"
      return 1
    fi
  fi

  return 0
}

# ------------------------------------------------------------------------------
# 仅在复用双击打开的首个 Tab 时运行：确保 cd 到项目目录，Ctrl+C 后保留在项目目录下
# ------------------------------------------------------------------------------
run_tab1_in_place() {
  local idx="$1"
  local entry="${SERVICES[$idx]}"
  local -a parts
  parts=("${(@s:|:)entry}")
  local title="${parts[1]}"
  local workdir="${parts[2]}"
  local cmd="${parts[3]}"

  if [[ -d "${workdir}" ]]; then
    cd "${workdir}" || true
  fi

  if prepare_tab_env "${idx}"; then
    local interrupted=0
    trap 'interrupted=1' INT
    eval "${cmd}"
    local exit_code=$?
    trap - INT

    echo ""
    if (( interrupted )); then
      echo "\033[33m[已中断] ${title} 已停止，当前终端目录: $(pwd)\033[0m"
    else
      echo "\033[33m[已退出] ${title} 进程结束 (退出码: ${exit_code})，当前终端目录: $(pwd)\033[0m"
    fi
    echo "提示：如需手动重启，可直接执行：${cmd}"
  fi

  exec zsh -l
}

# ------------------------------------------------------------------------------
# 主控入口：在单个 Terminal 窗口中创建所有 Tab，逐个 cd 到对应目录并启动服务
# ------------------------------------------------------------------------------
launch_all() {
  emulate -L zsh
  setopt nounset

  local total="${#SERVICES[@]}"
  if (( total == 0 )); then
    echo "未配置任何服务。"
    exit 0
  fi

  local my_tty
  my_tty="$(tty 2>/dev/null || true)"

  if [[ ! -f "${ROOT}/xiahai-deploy/tab-env.sh" ]]; then
    echo "\033[31m[错误] 缺少 ${ROOT}/xiahai-deploy/tab-env.sh，无法注入运行环境。\033[0m"
    exit 1
  fi

  # 先串行预热一次共享环境（PG/建库/密钥/前端产物），避免各 Tab 并发 source 时
  # 同时补建同一份前端 dist / 密钥文件产生竞态；之后各 Tab 的 source 均为幂等快路径。
  init_runtime_env
  echo "正在准备共享环境（PG/密钥/前端产物，首次较慢）..."
  if ! ( source "${ROOT}/xiahai-deploy/tab-env.sh" ); then
    echo "\033[31m[失败] 共享环境准备未完成，已中止启动（详见上方输出）。\033[0m"
    exit 1
  fi

  echo "正在准备在同一个 Terminal 窗口中启动 ${total} 个服务..."

  local osascript_output
  osascript_output="$(
    /usr/bin/osascript - "${SCRIPT_PATH}" "${my_tty}" "${SERVICES[@]}" <<'APPLESCRIPT' 2>&1
on splitEntry(rawEntry)
    set oldDelims to AppleScript's text item delimiters
    set AppleScript's text item delimiters to "|"
    set entryParts to text items of rawEntry
    set AppleScript's text item delimiters to oldDelims
    return entryParts
end splitEntry

on findNewWinId(beforeIds, currentIds)
    repeat with i from 1 to count of currentIds
        set wid to item i of currentIds
        if beforeIds does not contain wid then
            return wid
        end if
    end repeat
    return missing value
end findNewWinId

on run argv
    set scriptPath to item 1 of argv
    set myTty to item 2 of argv
    set serviceItems to items 3 thru -1 of argv
    set totalCount to count of serviceItems

    set wasRunning to (application "Terminal" is running)

    tell application "Terminal"
        activate

        set curWinId to missing value
        set originTab to missing value
        set reuseCurrentTab to false
        if myTty is not "" and myTty is not "not a tty" then
            set allWins to every window
            repeat with wIdx from 1 to count of allWins
                set w to item wIdx of allWins
                set allTabs to every tab of w
                repeat with tIdx from 1 to count of allTabs
                    set t to item tIdx of allTabs
                    try
                        if (tty of t) is myTty then
                            set curWinId to id of w
                            set originTab to t
                            set reuseCurrentTab to true
                            exit repeat
                        end if
                    end try
                end repeat
                if curWinId is not missing value then exit repeat
            end repeat
        end if

        if curWinId is missing value then
            if not wasRunning then
                delay 0.4
                if (count of windows) > 0 and not (busy of tab 1 of front window) then
                    set curWinId to id of front window
                end if
            end if

            if curWinId is missing value then
                set beforeInitIds to id of every window
                do script ""
                delay 0.35
                set newInitId to my findNewWinId(beforeInitIds, id of every window)
                if newInitId is not missing value then
                    set curWinId to newInitId
                else
                    set curWinId to id of front window
                end if
            end if
            set originTab to tab 1 of window id curWinId
            set reuseCurrentTab to false
        end if

        set originWinId to curWinId
        set firstParts to my splitEntry(item 1 of serviceItems)
        set firstTitle to item 1 of firstParts
        try
            set title displays custom title of originTab to true
            set custom title of originTab to firstTitle
        end try

        set startIdx to 1
        if reuseCurrentTab then
            set startIdx to 2
        end if

        repeat with idx from startIdx to totalCount
            set entryParts to my splitEntry(item idx of serviceItems)
            set tabTitle to item 1 of entryParts
            set workdir to item 2 of entryParts
            set serviceCmd to item 3 of entryParts

            set needNewTab to (reuseCurrentTab or idx > 1)
            if needNewTab then
                set beforeWinIds to id of every window
                set prevTabCount to count of tabs of window id curWinId

                set index of window id curWinId to 1
                activate
                delay 0.05
                tell application "System Events"
                    tell process "Terminal"
                        keystroke "t" using command down
                    end tell
                end tell

                set targetTab to missing value
                repeat 50 times
                    set newWinId to my findNewWinId(beforeWinIds, id of every window)
                    if newWinId is not missing value then
                        set curWinId to newWinId
                        set targetTab to tab 1 of window id curWinId
                        exit repeat
                    end if
                    if (count of tabs of window id curWinId) > prevTabCount then
                        set targetTab to selected tab of window id curWinId
                        exit repeat
                    end if
                    delay 0.1
                end repeat

                if targetTab is missing value then
                    error "等待新建 Terminal Tab 超时 (" & tabTitle & ")"
                end if

                repeat 30 times
                    try
                        if (count of processes of targetTab) > 0 then exit repeat
                    end try
                    delay 0.1
                end repeat
                delay 0.2
            else
                set targetTab to originTab
            end if

            try
                set title displays custom title of targetTab to true
                set custom title of targetTab to tabTitle
            end try

            set tabCmd to "cd " & quoted form of workdir & " && source " & quoted form of scriptPath & " --prepare " & (idx as text) & " && " & serviceCmd
            do script tabCmd in targetTab
            delay 0.15
        end repeat

        try
            set index of window id originWinId to 1
            set selected tab of window id originWinId to originTab
        end try

        if reuseCurrentTab then
            return "REUSE_TAB1"
        else
            return "NEW_WINDOW"
        end if
    end tell
end run
APPLESCRIPT
  )"
  local osa_status=$?

  if (( osa_status != 0 )); then
    echo ""
    echo "\033[31m[启动失败] 无法在 Terminal 单窗口内自动新建 Tab 页。\033[0m"
    echo "原因详情: ${osascript_output}"
    echo ""
    if [[ "${osascript_output}" == *"1002"* || "${osascript_output}" == *"not allowed"* || "${osascript_output}" == *"不允许"* || "${osascript_output}" == *"assistive"* ]]; then
      echo "\033[33m请在 macOS「系统设置 -> 隐私与安全性 -> 辅助功能」中，勾选允许「终端 (Terminal)」控制您的电脑，然后再重新运行本脚本。\033[0m"
    fi
    if [[ -n "${my_tty}" && "${my_tty}" != "not a tty" ]]; then
      exec zsh -l
    fi
    exit 1
  fi

  echo ""
  echo "全部服务已分发到同一 Terminal 窗口的 ${total} 个 Tab 页："
  local i=1
  for entry in "${SERVICES[@]}"; do
    local -a parts
    parts=("${(@s:|:)entry}")
    printf "  [%2d] %-22s -> %s\n" "${i}" "${parts[1]}" "${parts[2]}"
    (( i++ ))
  done
  echo ""

  if [[ "${osascript_output}" == *"REUSE_TAB1"* ]]; then
    sleep 1
    run_tab1_in_place 1
  else
    echo "已新建统一 Terminal 窗口，所有 Tab 均已进入对应目录并启动。"
  fi
}

check_env() {
  emulate -L zsh
  setopt nounset

  init_runtime_env
  local has_error=0

  echo "=== 运行时工具检查 ==="
  local tool
  for tool in cargo node npm docker lsof osascript; do
    if command -v "${tool}" >/dev/null 2>&1; then
      printf "  [OK]   %-10s -> %s\n" "${tool}" "$(command -v "${tool}")"
    else
      printf "  [MISS] %-10s 未找到\n" "${tool}"
      has_error=1
    fi
  done

  echo ""
  echo "=== 环境注入脚本检查 ==="
  if [[ -f "${ROOT}/xiahai-deploy/tab-env.sh" ]]; then
    echo "  [OK]   xiahai-deploy/tab-env.sh"
  else
    echo "  [MISS] xiahai-deploy/tab-env.sh 不存在"
    has_error=1
  fi

  echo ""
  echo "=== 服务目录检查 (${#SERVICES[@]} 个) ==="
  local i=1
  local entry
  for entry in "${SERVICES[@]}"; do
    local -a parts
    parts=("${(@s:|:)entry}")
    local title="${parts[1]}"
    local workdir="${parts[2]}"
    local port="${parts[4]:-}"
    if [[ -d "${workdir}" ]]; then
      local port_state="空闲"
      if [[ -n "${port}" ]] && command -v lsof >/dev/null 2>&1 && lsof -tiTCP:"${port}" -sTCP:LISTEN >/dev/null 2>&1; then
        port_state="已占用"
      fi
      printf "  [OK]   [%2d] %-20s (%s) -> %s\n" "${i}" "${title}" "${port_state}" "${workdir}"
    else
      printf "  [MISS] [%2d] %-20s 目录不存在 -> %s\n" "${i}" "${title}" "${workdir}"
      has_error=1
    fi
    (( i++ ))
  done

  return "${has_error}"
}

if [[ "${1:-}" == "--prepare" ]]; then
  prepare_tab_env "${2:-0}"
elif [[ "${1:-}" == "--check" ]]; then
  check_env
else
  launch_all
fi