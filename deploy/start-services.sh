#!/usr/bin/env bash
# 匣海测试环境服务启动/停止：客户后台(agent-server) / 厂商后台(vendor-ops) / 产品门户(vendor-portal)
# 用法：deploy/start-services.sh start|stop|status
# 配置：复制 deploy/.env.example 为 deploy/.env 后修改。nginx 见 deploy/nginx/xiahai.conf。
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"
export PATH="$HOME/.cargo/bin:$PATH"

ENV_FILE="$ROOT/deploy/.env"
[ -f "$ENV_FILE" ] || ENV_FILE="$ROOT/deploy/.env.example"
set -a; . "$ENV_FILE"; set +a

# 密钥库缺省在用户主目录隐藏目录（密钥材料不入代码工作区）；KEYSTORE_PATH 可填绝对路径或仓内相对路径（旧布局兼容）
case "${KEYSTORE_PATH:-}" in
  "") KEYSTORE="$HOME/.xiahai/keys/xiahai.keystore.json" ;;
  /*) KEYSTORE="$KEYSTORE_PATH" ;;
  *) KEYSTORE="$ROOT/$KEYSTORE_PATH" ;;
esac

LOG_DIR="$ROOT/deploy/logs"; mkdir -p "$LOG_DIR"
BIND_ADDR="${BIND_ADDR:-0.0.0.0}"
AGENT_PORT="${AGENT_PORT:-10081}"; OPS_PORT="${OPS_PORT:-10090}"; PORTAL_PORT="${PORTAL_PORT:-10091}"

start() {
  # 1) 共享 PG + 幂等建库
  docker compose -f deploy/docker-compose.yml up -d
  DATABASE_URL="$DATABASE_URL_OPS" node xiahai-vendor-ops/scripts/ensure-db.mjs
  DATABASE_URL="$DATABASE_URL_PORTAL" node xiahai-vendor-portal/scripts/ensure-db.mjs

  # 2) 密钥：从离线密钥库注入编译期密钥 + 导出公钥（dev 口令见 .env）
  export XIAHAI_KEYSTORE_PASSPHRASE
  eval "$(xiahai-offline-signer/target/debug/offline-signer inject-env --keystore "$KEYSTORE")"
  XIAHAI_CONTENT_PUBKEY="$(xiahai-offline-signer/target/debug/offline-signer pubkeys --keystore "$KEYSTORE" | sed -n 's/^content_pub=//p')"
  XIAHAI_ROOT_PUBKEY="$(xiahai-offline-signer/target/debug/offline-signer pubkeys --keystore "$KEYSTORE" | sed -n 's/^root_pub=//p')"
  export XIAHAI_CONTENT_PUBKEY XIAHAI_ROOT_PUBKEY

  # 3) 静态加密密钥：留空则生成并持久化复用（~/.xiahai/keys/，不入代码工作区）
  if [ -z "${XIAHAI_OPS_STORAGE_KEY:-}" ]; then
    [ -f "$HOME/.xiahai/keys/vendor-ops.dev-storage-key" ] || node xiahai-vendor-ops/scripts/gen-dev-storage-key.mjs
    XIAHAI_OPS_STORAGE_KEY="$(cat "$HOME/.xiahai/keys/vendor-ops.dev-storage-key")"
  fi
  if [ -z "${XIAHAI_PORTAL_STORAGE_KEY:-}" ]; then
    [ -f "$HOME/.xiahai/keys/vendor-portal.dev-storage-key" ] || node xiahai-vendor-portal/scripts/gen-dev-key.mjs
    XIAHAI_PORTAL_STORAGE_KEY="$(cat "$HOME/.xiahai/keys/vendor-portal.dev-storage-key")"
  fi
  export XIAHAI_OPS_STORAGE_KEY XIAHAI_PORTAL_STORAGE_KEY XIAHAI_SYNC_TOKEN

  # 4) 构建（各前端仓依赖缺失则逐仓 install；dist 缺失则补建）
  for fe in xiahai-admin-web xiahai-vendor-ops/web xiahai-vendor-portal/web; do
    [ -d "$fe/node_modules" ] || (cd "$fe" && npm install)
  done
  [ -d xiahai-admin-web/dist ] || (cd xiahai-admin-web && npm run build)
  [ -d xiahai-vendor-ops/web/dist ] || (cd xiahai-vendor-ops/web && npm run build)
  [ -d xiahai-vendor-portal/web/dist ] || (cd xiahai-vendor-portal/web && npm run build)
  (cd xiahai-agent-server && cargo build)
  (cd xiahai-vendor-ops && cargo build)
  (cd xiahai-vendor-portal && cargo build)

  # 5) 厂商后台初始管理员（已存在则忽略）
  (cd xiahai-vendor-ops && DATABASE_URL="$DATABASE_URL_OPS" XIAHAI_INIT_ADMIN_PASSWORD="$OPS_ADMIN_PASSWORD" \
    ./target/debug/vendor-ops init-admin --username "$OPS_ADMIN_USER" --roles admin) || true

  # 6) 启动三服务（XIAHAI_LISTEN 覆盖绑定地址）
  (cd xiahai-agent-server && DATABASE_URL="$DATABASE_URL_AGENT" XIAHAI_LISTEN="$BIND_ADDR:$AGENT_PORT" \
    nohup ./target/debug/agent-server serve >"$LOG_DIR/agent.log" 2>&1 & echo $! >"$LOG_DIR/agent.pid")
  (cd xiahai-vendor-ops && DATABASE_URL="$DATABASE_URL_OPS" PORT="$OPS_PORT" XIAHAI_LISTEN="$BIND_ADDR:$OPS_PORT" \
    XIAHAI_PORTAL_URL="$XIAHAI_PORTAL_URL" XIAHAI_WEB_DIST=web/dist \
    nohup ./target/debug/vendor-ops serve >"$LOG_DIR/ops.log" 2>&1 & echo $! >"$LOG_DIR/ops.pid")
  (cd xiahai-vendor-portal && DATABASE_URL="$DATABASE_URL_PORTAL" PORT="$PORTAL_PORT" XIAHAI_LISTEN="$BIND_ADDR:$PORTAL_PORT" \
    XIAHAI_PORTAL_DIST=web/dist \
    nohup ./target/debug/vendor-portal serve >"$LOG_DIR/portal.log" 2>&1 & echo $! >"$LOG_DIR/portal.pid")

  echo "已启动：客户后台 :$AGENT_PORT / 厂商后台 :$OPS_PORT / 产品门户 :$PORTAL_PORT（日志 deploy/logs/）"
}

stop() {
  for n in agent ops portal; do
    if [ -f "$LOG_DIR/$n.pid" ]; then kill "$(cat "$LOG_DIR/$n.pid")" 2>/dev/null || true; rm -f "$LOG_DIR/$n.pid"; fi
  done
  echo "已停止三服务"
}

status() {
  for n in agent ops portal; do
    if [ -f "$LOG_DIR/$n.pid" ] && kill -0 "$(cat "$LOG_DIR/$n.pid")" 2>/dev/null; then echo "$n: running"; else echo "$n: stopped"; fi
  done
}

case "${1:-start}" in
  start) start ;;
  stop) stop ;;
  status) status ;;
  *) echo "用法: $0 start|stop|status"; exit 1 ;;
esac