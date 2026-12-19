# 匣海（XIAHAI）Workspace

私有化桌面智能体工作区：**对话即交付**，模型与数据完全留在客户内网。本目录是**父仓 + git submodule 多仓工作区**（父仓 `git@github.com:xiahai-group/xiahai.git`）。共享前端模块 `@xiahai/ui-components`、`@xiahai/protocol` 收口在组件仓 `xiahai-ui-components/`，各应用仓以 **file: 兄弟路径依赖**（Maven 本地模块式），**各仓独立 install、lockfile 在仓内**。每个模块目录以 `xiahai-` 前缀命名、各自独立成仓（`git@github.com:xiahai-group/xiahai-<模块>.git`），**每个代码仓自带独立 README**（模块组成 / 技术栈 / 启动 / 管理）：

```bash
git clone --recursive git@github.com:xiahai-group/xiahai.git   # 一次拉齐父仓与全部子模块
npm --prefix xiahai-admin-web install                          # 各前端仓独立 install（deploy/tab-env 缺失时自动补）
```

| 仓库 | 角色 | 信任区 | 文档 |
|---|---|---|---|
| `xiahai-agent-core/` | 安全内核：协议唯一源 + 密码学原语 + 客户端安全锚点 | 跨 T1–T3 | [README](https://github.com/xiahai-group/xiahai-agent-core/blob/main/README.md) |
| `xiahai-agent-server/` | 客户后台：网关/身份/License/路由/内容/审计/更新 + 管理台托管 | T2 | [README](https://github.com/xiahai-group/xiahai-agent-server/blob/main/README.md) |
| `xiahai-admin-web/` | 客户管理台前端（agent-server 托管） | T2 | [README](https://github.com/xiahai-group/xiahai-admin-web/blob/main/README.md) |
| `xiahai-desktop-app/` | 员工桌面客户端（Electron + Rust 闸门 + 引擎适配层） | T3 | [README](https://github.com/xiahai-group/xiahai-desktop-app/blob/main/README.md) |
| `xiahai-offline-signer/` | 厂商离线信任边界：根密钥仪式 / License 签发重签扩容 / 内容签名 / 密钥注入 CLI | T1 | [README](https://github.com/xiahai-group/xiahai-offline-signer/blob/main/README.md) |
| `xiahai-content-repo/` | 内容供应链：能力包/知识包源 + 签名流水线 + 版本 manifest | T1' | [README](https://github.com/xiahai-group/xiahai-content-repo/blob/main/README.md) |
| `xiahai-vendor-ops/` | 厂商综合后台（仅内网）：内容策展 / License 签发管理 / 门户运营 / 审计，RBAC 多角色 | T1' | [README](https://github.com/xiahai-group/xiahai-vendor-ops/blob/main/README.md) |
| `xiahai-vendor-portal/` | 厂商官网前台（公网）：介绍 / 文档 / 下载 / 一级内容目录 / 工单 / 商务（无管理端） | T1' | [README](https://github.com/xiahai-group/xiahai-vendor-portal/blob/main/README.md) |
| `xiahai-admin-kit/` | 两后台共享 Rust IAM crate（path 依赖接 agent-server / vendor-ops） | T1'/T2 | 见仓内源码 |
| `xiahai-ui-components/` | 共享前端组件仓 `@xiahai/ui-components`（唯一源，非应用端；含 `packages/protocol` codegen 产物与 gen:favicons 三端图标工具） | T1'/T2 | 见仓内 index.ts |
| `xiahai-api-envelope/` | 共享 API 信封 Rust crate（各后台 path 依赖） | 跨 T1'/T2 | 见仓内源码 |
| `deploy/` | **父仓目录（非子仓）**：一键启动 start-all.* / tab-env 环境注入 / start-services / docker-compose / nginx / .env.example | — | 见目录内脚本 |
| `xiahai-docs-design/` | PRD / 架构设计 / 竞品分析 / 品牌 | — | [PRD](https://github.com/xiahai-group/xiahai-docs-design/blob/main/desktop-agent-prd.md) · [架构设计](https://github.com/xiahai-group/xiahai-docs-design/blob/main/architecture-design/architecture-design.html) |

仓间关系：`xiahai-agent-core` 为唯一安全内核源 —— agent-server 以 Rust 路径依赖复用其 crate；desktop-app 加载其 napi 产物；协议 TS 包由其 codegen 生成到组件仓 `xiahai-ui-components/packages/protocol`（`@xiahai/protocol`，P4 禁止手抄）。**各子模块需同级 checkout**（路径依赖 `../xiahai-agent-core`；父仓 `git clone --recursive` 或 `git submodule update --init` 即满足）。厂商侧：`xiahai-offline-signer` 复用 license-core 类型签发（T2 验签字节级一致）；`xiahai-content-repo` 流水线调用 offline-signer 签名，产物即 agent-server 内容导入请求体；`xiahai-vendor-ops` 策展发布签名包供客户管理员下载后离线导入。**产品运行时与厂商零网络连接**（NFR01/NFR04）。

## 共享中间件（Docker 统一管理 · deploy 目录）

中间件/数据库一律 Docker，禁止宿主机直装二进制服务。本工作区唯一中间件为 PostgreSQL，**compose 收口在 `deploy/docker-compose.yml`**（纯本地开发基础设施，随父仓管理），只负责起 PG 实例；**业务库初始化跟项目走**：`xiahai_dev` 由 compose `POSTGRES_DB` 首启自动建，`xiahai_test_*` 由 agent-server 测试框架按需自建，vendor 两库由各仓 `scripts/ensure-db.mjs` 幂等创建。固定项目名 `xiahai` / 物理卷名 `xiahai_pgdata`，从任意目录启动都复用同一容器与数据：

```bash
docker compose -f deploy/docker-compose.yml up -d   # 在父仓根执行；任意目录用 -f <根>/deploy/docker-compose.yml
docker compose ps             # 等 healthy
docker compose logs -f postgres
docker compose down           # 停止（数据在持久卷 xiahai_pgdata 保留）
docker exec -it xiahai-postgres psql -U xiahai -d xiahai_dev
```

| 项 | 值（仅本地开发） |
|---|---|
| 地址 | 127.0.0.1:5432（不对外） |
| 用户/口令 | xiahai / xiahai_dev_pw |
| 连接串 | `postgres://xiahai:xiahai_dev_pw@127.0.0.1:5432/xiahai_dev` |

单仓独立部署时的数据库启动方式见 [agent-server README](https://github.com/xiahai-group/xiahai-agent-server/blob/main/README.md)。

## 环境依赖

- Docker + compose（中间件唯一运行方式）
- Rust：cargo 在 `~/.cargo/bin`（PATH 默认不含）
- Node.js ≥ 20（前端构建 / codegen / 冒烟脚本）

## 启动顺序（详见各仓 README）

一键启动入口在 `deploy/`：macOS 双击 `start-all.command`、Linux `start-all.sh`、Windows `start-all.bat`（环境自检 `--check`）。手动顺序：

0. 各前端仓独立 `npm install`（lockfile 在仓内；deploy/tab-env 缺失时自动补）
1. `docker compose -f deploy/docker-compose.yml up -d`（中间件）
2. `xiahai-agent-core`：`npm run build:napi`（desktop 需要时）
3. `xiahai-agent-server`：生密钥 → 带密钥编译 → serve（:10081；首个管理员=登录页邮箱注册）
4. `xiahai-admin-web`：`npm run build`（dist 由后台托管）或 `npm run dev`（:10173）
5. `xiahai-desktop-app`：`npm run build && npm start`（可选）
6. 厂商侧（可选，两入口）：`xiahai-offline-signer` 密钥仪式（根私钥 U 盘离线保管）→ `xiahai-content-repo` `npm run release` 出签名包 → `xiahai-vendor-ops` 综合后台（:10090，首个管理员=登录页邮箱注册；License 签发走"请求单导出→离线签名→回导验签存档"）/ `xiahai-vendor-portal` 官网前台（:10091，gen-dev-key）；两侧 `XIAHAI_SYNC_TOKEN` 同值，发布即单向同步目录到官网，工单/线索由后台拉取处理。两后台统一 IAM（xiahai-admin-kit / xiahai-ui-components 共享）：钉钉/企微/飞书扫码登录在「系统设置→登录渠道」界面配置，角色/权限/菜单数据化

端口约定（2026-12-14）：服务统一五位数 10xxx＝agent 10081 / ops 10090 / portal 10091 / signer console 10092；dev web＝10173/10190/10191/10192。**10080 禁用**（Chromium/undici 受限端口黑名单，浏览器与 Node fetch 拒连）；PG 5432（Docker 标准中间件）与 ollama 11434（第三方）除外；vendor smoke 测试实例用 18090/18091/18092 override 避撞。

运行日志：四服务控制台 + 按天滚动文件，本地缺省落各仓 `target/logs/`（随 cargo clean 清空；生产用 `XIAHAI_LOG_DIR` 指到持久目录，`RUST_LOG` 调级别，缺省 info）。控制台输出随终端自动开关（`XIAHAI_LOG_CONSOLE` 1 强开/0 强关）：本地 Terminal 调试可见，服务环境（重定向/nohup/systemd/容器）只写文件。桌面端用 electron-log 落 OS 标准日志目录（macOS `~/Library/Logs/匣海 XIAHAI/main.log`，按大小轮转，打包态只写文件）。业务操作审计在各库 audit_entries（append-only，含登录成功/失败）。

## 全局红线（详见架构设计 §1）

fail-closed 无缓存/降级/回退 · JS 零安全判定 · 真实密钥永不入 Git（release 缺注入构建失败）· 根私钥永不交付/联网 · 客户端无模型配置面 · 私有知识永不上行 · 生产 DB 主从 · 第三方许可白名单（AGPL 禁入）。