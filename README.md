# 匣海 XIAHAI · 私有化桌面智能体工作区

> 对话即交付：模型与数据完全留在客户内网。本父仓编排 12 个子模块仓库，并承载一键启动、部署编排与设计文档入口。

![Rust](https://img.shields.io/badge/Rust-stable-0f766e) ![Node](https://img.shields.io/badge/Node-%E2%89%A520-0f766e) ![React](https://img.shields.io/badge/React-18-0f766e) ![antd](https://img.shields.io/badge/antd-6.7-0f766e) ![PostgreSQL](https://img.shields.io/badge/PostgreSQL-16-0f766e) ![Electron](https://img.shields.io/badge/Electron-33-0f766e)

匣海把「员工桌面智能体」拆成四个信任区：厂商离线信任根（T1）、厂商在线运营（T1'）、客户内网后台（T2）、员工桌面（T3）。父仓本身不含业务代码——业务在各子仓，父仓负责 **submodule 版本编排**、`deploy/` 启动与部署基础设施、以及跨仓约定。前端共享模块以 `file:` 兄弟路径依赖、Rust 共享 crate 以 Cargo path 依赖，**各仓独立 install、lockfile 在仓内**，单仓即可独立理解与构建其前端部分。

## 工作区架构

```mermaid
flowchart LR
  subgraph T1["T1 · 厂商离线"]
    signer[xiahai-offline-signer<br/>根密钥 / 签发 / 内容签名]
  end
  subgraph T1P["T1' · 厂商在线"]
    content[xiahai-content-repo<br/>包源 + 签名流水线]
    ops[xiahai-vendor-ops<br/>综合后台]
    portal[xiahai-vendor-portal<br/>官网前台]
  end
  subgraph T2["T2 · 客户内网"]
    server[xiahai-agent-server<br/>网关 / IAM / License / 内容]
    adminweb[xiahai-admin-web<br/>客户管理台]
  end
  subgraph T3["T3 · 员工桌面"]
    desktop[xiahai-desktop-app<br/>Electron + Rust 闸门]
  end
  core[xiahai-agent-core<br/>协议唯一源 / 密码学 / napi]
  kit[xiahai-admin-kit<br/>共享 IAM crate]
  ui[xiahai-ui-components<br/>共享前端组件 + protocol]

  content -->|调用签名| signer
  content -->|签名包离线导入| server
  ops <-->|X-Sync-Token 单向同步| portal
  desktop -->|密封信封通道| server
  core -->|napi 安全闸门| desktop
  core -->|Cargo path| server
  kit -->|Cargo path| server
  kit -->|Cargo path| ops
  ui -->|file: 依赖| adminweb
  ui -->|file: 依赖| ops
  adminweb -->|dist 托管| server
```

## 仓库地图

| 仓库 | 信任区 | 职责 | 文档 |
|---|---|---|---|
| [xiahai-agent-core](https://github.com/xiahai-group/xiahai-agent-core) | 跨 T1–T3 | 安全内核：协议唯一源、密码学原语、客户端安全锚点 | [README](https://github.com/xiahai-group/xiahai-agent-core/blob/main/README.md) |
| [xiahai-agent-server](https://github.com/xiahai-group/xiahai-agent-server) | T2 | 客户后台单二进制：网关 / IAM / License / 路由 / 内容 / 审计 + 管理台托管 | [README](https://github.com/xiahai-group/xiahai-agent-server/blob/main/README.md) |
| [xiahai-admin-web](https://github.com/xiahai-group/xiahai-admin-web) | T2 | 客户管理台前端（agent-server 托管 dist） | [README](https://github.com/xiahai-group/xiahai-admin-web/blob/main/README.md) |
| [xiahai-desktop-app](https://github.com/xiahai-group/xiahai-desktop-app) | T3 | 员工桌面：Electron + Rust 闸门 + 引擎适配层 | [README](https://github.com/xiahai-group/xiahai-desktop-app/blob/main/README.md) |
| [xiahai-offline-signer](https://github.com/xiahai-group/xiahai-offline-signer) | T1 | 离线信任边界：根密钥仪式 / License 签发续期扩容 / 内容签名 / 密钥注入 | [README](https://github.com/xiahai-group/xiahai-offline-signer/blob/main/README.md) |
| [xiahai-content-repo](https://github.com/xiahai-group/xiahai-content-repo) | T1' | 内容供应链：能力包 / 知识包源 + 签名流水线 + 版本 manifest | [README](https://github.com/xiahai-group/xiahai-content-repo/blob/main/README.md) |
| [xiahai-vendor-ops](https://github.com/xiahai-group/xiahai-vendor-ops) | T1' | 厂商综合后台（仅内网）：策展 / 签发管理 / 门户运营 / 审计 | [README](https://github.com/xiahai-group/xiahai-vendor-ops/blob/main/README.md) |
| [xiahai-vendor-portal](https://github.com/xiahai-group/xiahai-vendor-portal) | T1' | 厂商官网前台（公网）：介绍 / 文档 / 下载 / 内容目录 / 工单 | [README](https://github.com/xiahai-group/xiahai-vendor-portal/blob/main/README.md) |
| [xiahai-admin-kit](https://github.com/xiahai-group/xiahai-admin-kit) | T1'/T2 | 两后台共享 Rust IAM crate（用户 / 角色 / 菜单 / SSO / 初始化引导） | [README](https://github.com/xiahai-group/xiahai-admin-kit/blob/main/README.md) |
| [xiahai-ui-components](https://github.com/xiahai-group/xiahai-ui-components) | T1'/T2 | 共享前端组件仓 `@xiahai/ui-components` + `packages/protocol` + 图标工具 | [README](https://github.com/xiahai-group/xiahai-ui-components/blob/main/README.md) |
| [xiahai-api-envelope](https://github.com/xiahai-group/xiahai-api-envelope) | 跨 T1'/T2 | 共享 API 信封 / 错误契约 Rust crate | [README](https://github.com/xiahai-group/xiahai-api-envelope/blob/main/README.md) |
| [xiahai-docs-design](https://github.com/xiahai-group/xiahai-docs-design) | — | PRD / 架构设计 / 竞品分析 / 品牌书（唯一需求与设计依据） | [README](https://github.com/xiahai-group/xiahai-docs-design/blob/main/README.md) |
| `deploy/`（父仓目录） | — | 一键启动 start-all.* / tab-env 环境注入 / start-services / compose / nginx | 见目录内脚本 |

## 快速开始

前置：Docker + compose（中间件唯一运行方式）、Rust（cargo 在 `~/.cargo/bin`）、Node ≥ 20、各子模块同级 checkout。

```bash
git clone --recursive git@github.com:xiahai-group/xiahai.git   # 一次拉齐父仓与 12 子模块
cd xiahai
docker compose -f deploy/docker-compose.yml up -d              # 共享 PostgreSQL（等 healthy）
./deploy/start-all.command --check                             # 环境自检，不启动服务
./deploy/start-all.command                                     # macOS 单窗口多 Tab 一键启动
```

Linux 用 `deploy/start-all.sh`（tmux > gnome-terminal > 前台并行），Windows 用 `deploy/start-all.bat`。手动顺序与各仓首跑行为（密钥生成、首个管理员 = 登录页首个邮箱注册）见各仓 README「快速开始」。

## 依赖与构建模型

- **前端**：应用仓以 `file:../xiahai-ui-components` 兄弟路径依赖共享组件与协议包；各仓独立 `npm install`、lockfile 在仓内；组件仓自身也需 install（peers + 类型）供 typecheck。`deploy/tab-env` 在 node_modules 缺失时逐仓自动补装。
- **Rust**：共享 crate 走 Cargo path 依赖（`../xiahai-agent-core`、`../xiahai-admin-kit`、`../xiahai-api-envelope`），需同级 checkout；`clone --recursive` 即满足。
- **协议 P4**：`@xiahai/protocol` 由 agent-core codegen 单目标生成到组件仓 `packages/protocol`，禁止手抄；前端构建前置 `build:protocol` 刷新。
- **托管**：三个网页端 dist 均由对应 Rust 单二进制 ServeDir 托管（相对 base `./`），无独立前端服务器。
- **密钥材料**：dev 密钥库 / dev 三件套 / vendor 静态加密密钥统一存 `~/.xiahai/keys/`（目录 700、文件 600），不入代码工作区、不入 Git；生产真实密钥离线仪式生成、U 盘离线保管，release 经 CI 编译期注入。

## 端口与域名

| 服务 | 端口 | 域名（nginx 反代） |
|---|---|---|
| agent-server（客户后台 + API） | 10081 | console.xiahai.work（别名 agent / admin.xiahai.work 见 nginx 配置） |
| vendor-ops（厂商后台） | 10090 | ops.xiahai.work |
| vendor-portal（官网） | 10091 | www.xiahai.work |
| offline-signer console | 10092（仅回环） | 不暴露 |
| dev web（admin/ops/portal/console） | 10173 / 10190 / 10191 / 10192 | — |
| PostgreSQL（Docker） | 5432（仅 127.0.0.1） | — |

**10080 禁用**：Chromium 与 undici 的受限端口黑名单会拒连，浏览器与 Node fetch 均不可用。vendor 冒烟测试实例用 18090/18091/18092 override 避撞。

## 中间件与数据

中间件一律 Docker、禁止宿主机直装。compose 收口在 `deploy/docker-compose.yml`，只起 PG 实例（固定项目名 `xiahai` / 卷 `xiahai_pgdata`，任意目录启动复用同一数据）；业务库初始化跟项目走：`xiahai_dev` 首启自动建、`xiahai_test_*` 由测试框架按需自建、vendor 两库由各仓 `scripts/ensure-db.mjs` 幂等创建。本地开发凭证见 `deploy/.env.example`（复制为 `.env`，勿提交真实密钥）。

## 日志与审计

服务日志缺省落各仓 `target/logs/`（按天滚动），生产用 `XIAHAI_LOG_DIR` 指到持久目录、`RUST_LOG` 调级别；`XIAHAI_LOG_CONSOLE` 控制控制台输出（服务环境只写文件）。桌面端用 electron-log 落 OS 标准日志目录。业务操作审计在各库 `audit_entries`（append-only，含登录成功/失败）。

## 全局红线

- fail-closed：无缓存、无降级、无回退
- JS 零安全判定：放行 / 令牌 / 加密全在 Rust 内
- 真实密钥永不入 Git；release 缺注入构建失败
- 根私钥永不交付、永不联网（U 盘离线保管）
- 客户端无模型配置面；私有知识永不上行
- 生产 DB 主从；第三方许可白名单（AGPL 禁入）
- 产品运行时与厂商零网络连接（NFR01/NFR04）

## 设计文档

- [PRD v2.1](https://github.com/xiahai-group/xiahai-docs-design/blob/main/desktop-agent-prd.md)
- [架构设计 v1.1](https://github.com/xiahai-group/xiahai-docs-design/blob/main/architecture-design/architecture-design.html)

## 父仓目录结构

```text
.
├── README.md            # 本文件：工作区总览与跨仓约定
├── .gitmodules          # 12 个子模块编排
├── .gitignore
└── deploy/              # 启动与部署基础设施（父仓目录，非子仓）
    ├── start-all.command / start-all.sh / start-all.bat / start-all.ps1
    ├── tab-env.sh / tab-env.ps1      # 各 Tab 幂等环境注入（PG/建库/密钥/前端产物）
    ├── start-services.sh             # 测试环境 start/stop/status
    ├── docker-compose.yml            # 共享 PostgreSQL
    ├── nginx/xiahai.conf             # 三域名反代
    └── .env.example                  # 配置模板（.env 不入 Git）
```