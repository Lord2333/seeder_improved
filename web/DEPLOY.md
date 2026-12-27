# Cloudflare Workers + D1 零成本部署指南

[← 返回项目主页 (README.md)](../README.md) · [详细使用文档 (USAGE.md)](../USAGE.md)

本目录（`web/`）为 **SeederImproved `si.j8.pics`** 的一体托管工程，基于 **Cloudflare Workers（Static Assets）+ D1 免费版** 实现同域分流（浏览器展示精简中文引导页，终端 `curl`/`wget` 返回 Bash 3.2+ 轻量引导脚本并原子计次），全程零服务器费用、零第三方统计依赖。

> Cloudflare 免费层额度参考：Workers `100,000` 次请求/天；D1 `5,000,000` 行读/天、`100,000` 行写/天。

---

## 0. 前置条件

- 域名 `j8.pics`（对应子域 `si.j8.pics`）已托管在当前 Cloudflare 账号 DNS 下；
  - 若 Cloudflare DNS 中此前已手动添加过 `si.j8.pics` 的 `A` / `AAAA` / `CNAME` 记录，请先删除，避免与 Worker Custom Domain 冲突。
- 本地已安装 Node.js（建议 `v20+` 或 `v22.12+`），用于一次性初始化 D1 数据库或本地 `wrangler` 部署。

---

## 1. 初始化 Cloudflare D1 免费数据库（一次性）

在仓库的 `web/` 目录下执行：

```bash
cd web

# 1) 登录 Cloudflare 账号（首次执行会打开浏览器授权）
npx wrangler login

# 2) 创建免费 D1 数据库
npx wrangler d1 create seeder-improved-stats
```

命令执行后会输出类似如下配置块，请复制其中的 `database_id`：

```toml
[[d1_databases]]
binding = "DB"
database_name = "seeder-improved-stats"
database_id = "xxxxxxxx-xxxx-xxxx-xxxx-xxxxxxxxxxxx"
```

1. 打开 [`wrangler.toml`](wrangler.toml)，将 `database_id = "REPLACE_WITH_YOUR_D1_DATABASE_ID"` 替换为刚刚拿到的真实 `database_id`。
2. 向远程 D1 执行表结构迁移（对应 [`migrations/0001_init.sql`](migrations/0001_init.sql)）：

```bash
npx wrangler d1 migrations apply seeder-improved-stats --remote
```

3. （可选）确认 `stats` 表与初始计数行已就绪：

```bash
npx wrangler d1 execute seeder-improved-stats --remote --command "SELECT * FROM stats;"
```

预期返回：`key = cli_launches, count = 0`。

> 即使尚未初始化 D1 或 D1 临时故障，`worker.js` 内置全量容错：`bash <(curl -sL si.j8.pics)` 仍返回 `200` 正常启动，`/api/stats` 平滑降级返回 `{"launches": null}` 且前端自动隐藏计数行。

---

## 2. 部署 Worker 与静态引导页（任选方式 A 或 B）

### 方式 A：Cloudflare Workers 连接 GitHub 自动构建（推荐）

1. 将填入真实 `database_id` 的 `web/wrangler.toml` 推送到 GitHub 仓库（或稍后在控制台 Bindings 中绑定）。
2. 登录 **Cloudflare Dashboard** → **Workers & Pages** → **Create** → **Workers** → **Connect to Git**，授权并选择仓库 `Lord2333/seeder_improved`。
3. 填写构建配置：
   - **Project / Worker name**：`seeder-improved-web`（与 `wrangler.toml` 中 `name` 一致）
   - **Root directory**：`web`
   - **Build command**：留空（纯静态 HTML/CSS/JS 与原生 ESM Worker，无需构建步骤）
   - **Deploy command**：`npx wrangler deploy`
4. 点击 **Save and Deploy**，后续 `main` 分支更新 `web/` 将自动部署。

### 方式 B：本地 `npx wrangler` 一键部署

在 `web/` 目录确认 `wrangler.toml` 已填入真实 `database_id` 后直接执行：

```bash
cd web
npx wrangler deploy
```

---

## 3. 检查自定义域名 `si.j8.pics` 绑定

[`wrangler.toml`](wrangler.toml) 已声明自定义域与路由优先规则：

```toml
[assets]
directory = "./public"
binding = "ASSETS"
run_worker_first = ["/", "/sh", "/seeder_improved.sh", "/api/*"]

[[routes]]
pattern = "si.j8.pics"
custom_domain = true
```

- 首次部署后，前往 **Cloudflare Dashboard → Workers & Pages → `seeder-improved-web` → Settings → Domains & Routes**；
- 确认 `si.j8.pics` 状态变为 **Active** 且边缘 SSL 证书签发完成（通常 1–2 分钟）；
- `run_worker_first` 保障 `/`、`/sh`、`/seeder_improved.sh`、`/api/*` 必经 Worker 动态分流，其余静态资源（`styles.css`、`app.js`、`assets/*`）由 Cloudflare 边缘直出。

> 如需在自有域名部署，仅需修改 [`wrangler.toml`](wrangler.toml) 中的 `SHORT_DOMAIN`、`[[routes]].pattern` 及按需调整 `UPSTREAM_RAW_URL`。

---

## 4. 上线后冒烟验收

部署且 `si.j8.pics` 显示 **Active** 后，依次执行以下命令验证分流、缓存与计次准确性：

```bash
# 1) 验证短命令 CLI 入口（返回 #!/usr/bin/env bash 引导脚本，且 D1 计数 +1）
curl -sL si.j8.pics | head -n 10

# 2) 验证 HEAD 探测不计次，且返回 text/x-shellscript 响应头
curl -sI https://si.j8.pics/

# 3) 验证统计接口（返回 {"launches": <数字>}，带 30 秒缓存）
curl -s https://si.j8.pics/api/stats

# 4) 验证主脚本边缘代理（返回 200 与 X-Seeder-Upstream: github，不增加启动计数）
curl -sI https://si.j8.pics/seeder_improved.sh

# 5) 验证端到端临时启动（不落盘、输出版本号并自动清理 /tmp）
bash <(curl -sL si.j8.pics) --version
```

**浏览器验收**：
- 打开 `https://si.j8.pics`，确认品牌 Logo、`preview.png` 终端截图正常显示，浅色/深色主题切换正常，点击「复制」按钮可正确复制 `bash <(curl -sL si.j8.pics)`；
- 多次刷新浏览器页面，确认 `curl -s https://si.j8.pics/api/stats` 的 `launches` 数值**不增加**（仅 CLI 拉取计次）。

> 后续如需更新首页终端预览图，直接替换 [`public/assets/preview.png`](public/assets/preview.png) 并重新部署即可，无需修改 HTML。

---

## 5. 本地开发与单元测试

`web/` 为保持零依赖与最简结构，刻意未放置 `package.json`（Cloudflare Wrangler 原生识别 ESM）。

### 运行 Worker 单元测试（`test/worker.test.mjs`）

```bash
cd web

# Node 22.12+ 直接运行：
node --test test/worker.test.mjs

# Node 18 / 20 需启用模块自动探测标志：
node --experimental-detect-module --test test/worker.test.mjs
```

### 本地启动 Workers 预览服务

```bash
cd web

# 先初始化本地模拟 D1 表结构，再启动本地预览
npx wrangler d1 migrations apply seeder-improved-stats --local
npx wrangler dev
```
