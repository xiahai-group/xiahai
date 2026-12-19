#!/usr/bin/env bash
# 供 start-all.command（macOS/zsh）与 start-all.sh（Linux/bash）各 Tab source：
# 注入运行环境（PG/建库/密钥/存储密钥/前端产物），不启动服务。
# 幂等：重复 source 安全。配置取 deploy/.env（缺省回退 .env.example）。
# 根目录按本文件所在位置动态推导（本文件位于 deploy/ 下），整仓可移动到任意路径/机器。
# 关键步骤失败立即 return 1（fail-closed），调用方 && 链随之中止。

if [ -n "${ZSH_VERSION:-}" ]; then
  _tab_env_file="${(%):-%x}"   # zsh：当前被 source 的文件路径
else
  _tab_env_file="${BASH_SOURCE[0]}"
fi
ROOT="$(cd "$(dirname "${_tab_env_file}")/.." && pwd)"
unset _tab_env_file

# 运行时兜底（cargo / node / docker）：仅追加真实存在的目录
for _bin in "${HOME}/.cargo/bin" "${HOME}/.local/bin" /opt/homebrew/bin /usr/local/bin; do
  if [ -d "${_bin}" ]; then
    case ":${PATH}:" in *":${_bin}:"*) ;; *) PATH="${_bin}:${PATH}" ;; esac
  fi
done
export PATH
unset _bin
if ! command -v node >/dev/null 2>&1; then
  for _nvm_sh in /opt/homebrew/opt/nvm/nvm.sh /usr/local/opt/nvm/nvm.sh "${HOME}/.nvm/nvm.sh"; do
    if [ -s "${_nvm_sh}" ]; then
      export NVM_DIR="${HOME}/.nvm"
      # shellcheck disable=SC1090
      . "${_nvm_sh}" >/dev/null 2>&1 || true
      break
    fi
  done
  unset _nvm_sh
fi

ENV_FILE="${ROOT}/deploy/.env"
[ -f "${ENV_FILE}" ] || ENV_FILE="${ROOT}/deploy/.env.example"
set -a; . "${ENV_FILE}"; set +a

# 共享 PG + 幂等建库
docker compose -f "${ROOT}/deploy/docker-compose.yml" up -d || { echo "[tab-env] docker compose 拉起 PG 失败" >&2; return 1; }
DATABASE_URL="${DATABASE_URL_OPS}" node "${ROOT}/xiahai-vendor-ops/scripts/ensure-db.mjs" || { echo "[tab-env] vendor-ops 建库失败" >&2; return 1; }
DATABASE_URL="${DATABASE_URL_PORTAL}" node "${ROOT}/xiahai-vendor-portal/scripts/ensure-db.mjs" || { echo "[tab-env] vendor-portal 建库失败" >&2; return 1; }

# 离线签发工具（注入编译期密钥 + 导出公钥需要它）
if [ ! -x "${ROOT}/xiahai-offline-signer/target/debug/offline-signer" ]; then
  (cd "${ROOT}/xiahai-offline-signer" && cargo build) || { echo "[tab-env] offline-signer 构建失败" >&2; return 1; }
fi
export XIAHAI_KEYSTORE_PASSPHRASE
# 密钥库缺省在用户主目录隐藏目录（密钥材料不入代码工作区）；KEYSTORE_PATH 可填绝对路径（生产仪式库）或仓内相对路径（旧布局兼容）
case "${KEYSTORE_PATH:-}" in
  "") _tab_env_keystore="${HOME}/.xiahai/keys/xiahai.keystore.json" ;;
  /*) _tab_env_keystore="${KEYSTORE_PATH}" ;;
  *) _tab_env_keystore="${ROOT}/${KEYSTORE_PATH}" ;;
esac
_tab_env_inject="$("${ROOT}/xiahai-offline-signer/target/debug/offline-signer" inject-env --keystore "${_tab_env_keystore}")" \
  || { echo "[tab-env] 密钥注入失败（检查 KEYSTORE_PATH / XIAHAI_KEYSTORE_PASSPHRASE）" >&2; return 1; }
eval "${_tab_env_inject}"
unset _tab_env_inject
XIAHAI_CONTENT_PUBKEY="$("${ROOT}/xiahai-offline-signer/target/debug/offline-signer" pubkeys --keystore "${_tab_env_keystore}" | sed -n 's/^content_pub=//p')"
XIAHAI_ROOT_PUBKEY="$("${ROOT}/xiahai-offline-signer/target/debug/offline-signer" pubkeys --keystore "${_tab_env_keystore}" | sed -n 's/^root_pub=//p')"
export XIAHAI_CONTENT_PUBKEY XIAHAI_ROOT_PUBKEY
unset _tab_env_keystore

# 静态加密密钥：留空则生成并持久化复用（~/.xiahai/keys/，不入代码工作区）
if [ -z "${XIAHAI_OPS_STORAGE_KEY:-}" ]; then
  [ -f "${HOME}/.xiahai/keys/vendor-ops.dev-storage-key" ] || node "${ROOT}/xiahai-vendor-ops/scripts/gen-dev-storage-key.mjs" || { echo "[tab-env] ops 存储密钥生成失败" >&2; return 1; }
  XIAHAI_OPS_STORAGE_KEY="$(cat "${HOME}/.xiahai/keys/vendor-ops.dev-storage-key")"
fi
if [ -z "${XIAHAI_PORTAL_STORAGE_KEY:-}" ]; then
  [ -f "${HOME}/.xiahai/keys/vendor-portal.dev-storage-key" ] || node "${ROOT}/xiahai-vendor-portal/scripts/gen-dev-key.mjs" || { echo "[tab-env] portal 存储密钥生成失败" >&2; return 1; }
  XIAHAI_PORTAL_STORAGE_KEY="$(cat "${HOME}/.xiahai/keys/vendor-portal.dev-storage-key")"
fi
export XIAHAI_OPS_STORAGE_KEY XIAHAI_PORTAL_STORAGE_KEY XIAHAI_SYNC_TOKEN XIAHAI_PORTAL_URL

# 各前端仓自治依赖（file: 兄弟路径依赖组件仓）：node_modules 缺失则逐仓 install
for _fe in xiahai-admin-web xiahai-vendor-ops/web xiahai-vendor-portal/web xiahai-offline-signer/console; do
  [ -d "${ROOT}/${_fe}/node_modules" ] || (cd "${ROOT}/${_fe}" && npm install) || { echo "[tab-env] ${_fe} npm install 失败" >&2; return 1; }
done

# 前端产物缺失则补建
[ -d "${ROOT}/xiahai-admin-web/dist" ] || (cd "${ROOT}/xiahai-admin-web" && npm run build) || { echo "[tab-env] admin-web 构建失败" >&2; return 1; }
[ -d "${ROOT}/xiahai-vendor-ops/web/dist" ] || (cd "${ROOT}/xiahai-vendor-ops/web" && npm run build) || { echo "[tab-env] vendor-ops 前端构建失败" >&2; return 1; }
[ -d "${ROOT}/xiahai-vendor-portal/web/dist" ] || (cd "${ROOT}/xiahai-vendor-portal/web" && npm run build) || { echo "[tab-env] vendor-portal 前端构建失败" >&2; return 1; }
[ -d "${ROOT}/xiahai-offline-signer/console/dist" ] || (cd "${ROOT}/xiahai-offline-signer/console" && npm run build) || { echo "[tab-env] signer console 构建失败" >&2; return 1; }