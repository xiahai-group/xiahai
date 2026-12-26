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

echo "=== 3. ZeroDB dependency guard (forge-dataplane must not depend on DB crates) ==="
TREE_OUT="$(cargo tree --manifest-path "$ROOT/xiahai-mcp-forge/Cargo.toml" -p forge-dataplane)"
if echo "$TREE_OUT" | grep -qiE '\b(sqlx|tokio-postgres|postgres|rusqlite|sqlite|redis|diesel|sea-orm)\b'; then
  echo "ERROR: forge-dataplane depends on forbidden DB crate!" >&2
  echo "$TREE_OUT" >&2
  exit 1
fi
echo "ZeroDB check passed: forge-dataplane has zero database dependencies."
