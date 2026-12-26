#!/usr/bin/env bash
set -euo pipefail

export PATH="$HOME/.cargo/bin:$PATH"
ROOT="$(cd "$(dirname "$0")/.." && pwd)"

echo "=== 1. Cargo test across workspace repos ==="
for repo in \
  xiahai-core \
  xiahai-host-api \
  xiahai-agent-core \
  xiahai-mcp-forge \
  xiahai-kb \
  xiahai-model-gw
do
  echo ">>> Testing $repo"
  cargo test --manifest-path "$ROOT/$repo/Cargo.toml" --workspace
done

echo "=== 2. Cargo check product repos ==="
for repo in \
  xiahai-agent-server \
  xiahai-offline-signer \
  xiahai-vendor-ops
do
  echo ">>> Checking $repo"
  cargo check --manifest-path "$ROOT/$repo/Cargo.toml" --tests
done

echo "=== 3. ZeroDB dependency guard (dataplane crates must not depend on DB/Redis/Kafka crates) ==="
check_zerodb() {
  local manifest="$1"
  local pkg="$2"
  local tree_out
  tree_out="$(cargo tree --manifest-path "$manifest" -p "$pkg")"
  if echo "$tree_out" | grep -qiE '\b(sqlx|tokio-postgres|postgres|rusqlite|sqlite|redis|rdkafka|diesel|sea-orm)\b'; then
    echo "ERROR: $pkg depends on forbidden DB/cache/MQ crate!" >&2
    echo "$tree_out" >&2
    exit 1
  fi
  echo "ZeroDB check passed: $pkg has zero DB/cache/MQ dependencies."
}

check_zerodb "$ROOT/xiahai-host-api/Cargo.toml" "dataplane-kit"
check_zerodb "$ROOT/xiahai-mcp-forge/Cargo.toml" "forge-dataplane"
check_zerodb "$ROOT/xiahai-model-gw/Cargo.toml" "model-dataplane"
