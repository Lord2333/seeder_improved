<p align="center">
  <img src="assets/logo-full.png" alt="SeederImproved" width="460">
</p>

<p align="center">
  <strong>兼容 Bash 3.2+ 的命令行 PT 做种与媒体预览工具（v1.0.11）</strong><br>
  短域名 <code>si.j8.pics</code> 一行即开即用，集成智能制种、PotPlayer 风格缩略图、单段与 4×4 动图（GIF / WebP）、一键装依赖与极简实时进度条
</p>

<p align="center">
  <a href="https://si.j8.pics">在线引导页 (si.j8.pics)</a> ·
  <a href="#快速开始">快速开始</a> ·
  <a href="#核心特性">核心特性</a> ·
  <a href="USAGE.md">详细使用文档 (USAGE.md)</a> ·
  <a href="CHANGELOG.md">更新日志 (CHANGELOG.md)</a>
</p>

---

## 核心特性

- **短域名即开即用与方案 B 双列三区全直达看板（`0-14`）**：浏览器访问 [https://si.j8.pics](https://si.j8.pics) 展示精简中文引导页；终端执行 `bash <(curl -sL si.j8.pics)` 临时沙盒启动、退出自动清理不写盘；主菜单重构为 56 列双列三区直达看板（核心创作 / 参数样式 / 依赖维护），直达 `[11] 一键安装依赖` 与 `[12] 安装/卸载命令`。
- **智能制种、3 层防自包含与极简实时进度条**：支持目录/单文件做种、PT/BT 种子与自动分片优化（默认目标约 20,000 片），内置 **3 层防自包含竞争保护** 与 `.pending` 拦截；制种与作图全程提供 **2 行原地实时进度条**（不刷屏），结束汇总 `完成：成功 X 个  失败 Y 个`（有失败可按 `d` 查看明细，非 TTY 零 ANSI 不阻塞）。
- **公开种子（BT）自动最佳 Tracker 与磁力链接自动显示**：仅在 BT 公开模式（`-P`/`--public`）下交互询问或按 `--auto-public-tracker` 从 `ngosang/trackerslist`（`trackers_best.txt`，支持 jsDelivr 镜像回退）严格获取 **1 条**最佳公开 Tracker，全程隔离 PT Passkey 且不污染全局 `TRACKER_URL` 与持久化缓存（支持无 Tracker 纯 DHT 降级）；公开制种完成后通过 **3 级二进制安全 Bencode 引擎**（`python3` → `perl` → 优雅降级，零新增强制依赖，内置 BEP 27 私有种子纵深守卫）自动在汇总中独立整行展示 40 位 `InfoHash` 与 RFC 3986 编码 `Magnet URI`。
- **跨 6 大平台一键安装依赖（显式提权确认）**：主菜单 `[11]` 支持 `apt-get` / `dnf` / `yum` / `pacman` / `apk` / `brew`，提供「只安装必要 / 安装全部」两档、分阶段批装与逐包回退；执行前完整预览命令，非 `root` 需显式确认方可 `sudo`（macOS `brew` 严禁 `sudo` 与 `root`），装完自动 `hash -r` 刷新。
- **PotPlayer 风格顶部留白 + 内置矢量 SVG Logo 零落盘**：纯白独立元数据栏配深色抗锯齿字与紧凑半帧高（`0.50×` 单帧高，带可读下限），精简展示核心字段（单视频 4 项 / 合并图 3 项）；脚本内嵌纯几何 SVG 矢量 Logo，仅在临时沙盒渲染并随退出销毁，支持 `--logo` 覆写或 `--no-logo` 关闭。
- **单段精彩动图与 4×4 动图拼图（GIF / Animated WebP）**：支持自定义时段单段截取及多宫格（默认 `4x4`，支持 `2<=R*C<=25`）动图拼图，采用 N 路独立 `-ss` 快速寻帧与 3 轮确定性体积自动收敛，统一收纳至 `$THUMBS_DIR/gif/{clips,grid}/`。
- **智能命令安装、无缝切换本地与 MediaInfo / 分卷上传**：`root` 智能默认系统级 `/usr/local/bin/seeder`，普通用户默认免 `sudo` 安装 `~/.local/bin/seeder`（缺 `PATH` 经确认安全写 rc），在线临时启动装完可一键无缝 `exec` 切换本地并自动回收 `/tmp` 沙盒；支持 7 步 CLI 流水线、25 MiB 自动分卷上传、Passkey 防护、GitHub Releases 默认 SHA-256 自动校验更新与短域名镜像回退，严格兼容 Bash 3.2+（Linux / macOS）。

## 快速开始

### 一行短命令即开即用（推荐）

访问引导页 **[https://si.j8.pics](https://si.j8.pics)**，或在任意终端直接运行：

```bash
# 1. 在线临时启动交互式主菜单（即开即用不写盘，退出自动清理临时目录；菜单内按 [11] 装依赖、[12] 装命令并可无缝切换本地）
bash <(curl -sL si.j8.pics)

# 2. 直接拉取并注册全局 seeder 命令（普通用户默认 ~/.local/bin/seeder，root 自动选用 /usr/local/bin/seeder）
bash <(curl -sL si.j8.pics) --install
```

> 若暂不安装，也可在发布目录直接执行 `bash <(curl -sL si.j8.pics)` 处理当前目录（`$PWD`）；已注册 `seeder` 后，在任意目录输入 `seeder` 即可启动（如提示 `command not found`，请按安装提示将 `~/.local/bin` 加入 `$PATH`）。

### 手动下载单文件与 SHA-256 校验（备选）

推荐从官方 **GitHub Releases** 下载最新稳定版脚本与配套 `.sha256` 校验文件：

```bash
curl -fsSLO https://github.com/Lord2333/seeder_improved/releases/latest/download/seeder_improved.sh
curl -fsSLO https://github.com/Lord2333/seeder_improved/releases/latest/download/seeder_improved.sh.sha256
sha256sum -c seeder_improved.sh.sha256   # macOS 请使用: shasum -a 256 -c seeder_improved.sh.sha256
chmod +x seeder_improved.sh
./seeder_improved.sh --install          # 注册全局 seeder 命令，或直接 ./seeder_improved.sh 运行
```

> 如需获取 `main` 分支最新提交或使用边缘镜像，也可从 `https://raw.githubusercontent.com/Lord2333/seeder_improved/main/seeder_improved.sh` 或 `https://si.j8.pics/seeder_improved.sh` 手动下载。

### 常用命令示例

```bash
# 对当前目录 ($PWD) 快速制种（种子默认输出到当前目录，内置 3 层防自包含）
seeder -a http://tracker.example.com/announce --generate-torrent

# 制作 BT 公开种子：自动获取 1 条最佳公开 Tracker，制种后自动显示 InfoHash 与磁力链接
seeder -P --auto-public-tracker --generate-torrent

# 生成 PotPlayer 风格 4×4 静态缩略图（紧凑半帧高 0.50× 顶栏，默认自带内置矢量 SVG Logo）
seeder /path/to/videos --generate-thumbnails --thumb-mode detailed

# 制作单段精彩动图（GIF）与 4×4 动图拼图（Animated WebP）
seeder /path/to/movie.mkv --generate-gif --gif-start 00:15 --gif-duration 5 --gif-format gif
seeder /path/to/videos --generate-gif-grid --gif-grid 4x4 --gif-format webp

# 一站式自动化流水线（静态图 + 动图拼图 + 排除缩略图制种 + 仅上传静态图）
seeder --no-cache /path/to/videos -a http://tracker.example.com/announce \
  --generate-thumbnails --thumb-mode both \
  --generate-gif-grid --generate-torrent --exclude-thumbs \
  --upload-thumbs --upload-exclude-gif

# 检查 GitHub Releases 最新版本并在线更新（默认自动强制校验 SHA-256，主源失败按规则回退 si.j8.pics 镜像）
seeder --update
```

## 依赖说明

采用三层按需依赖策略，可选工具缺失不阻塞交互主菜单进入，且主菜单 `[11]` 支持跨 6 大平台（`apt-get` / `dnf` / `yum` / `pacman` / `apk` / `brew`）一键安装：

- **核心必需**：`ffmpeg`、`ffprobe`（通常随 `ffmpeg` 提供；全面兼容 **FFmpeg 4.4+ 至 8.x**，含 Ubuntu 22.04 官方源 `ffmpeg`/`ffprobe 4.4.2`）、`mktorrent`
- **常用可选**：`mediainfo`（媒体信息）、`curl`（上传 / 在线更新 / 首次字体缓存 / 公开 Tracker 自动获取）、`7z`（缩略图压缩与分卷上传）
- **静默增强**：`python3` / `perl`（公开 BT 制种后二进制安全磁力链接计算，均缺失时优雅跳过不阻断制种）、`gifsicle`（GIF 超限二次压缩）、`fc-list`（中文字体检测与字体扫描）、`rsvg-convert` / `inkscape` / `magick` / `cairosvg`（复杂外部 SVG 光栅化）

一键安装流程与各系统（Debian/Ubuntu、CentOS/RHEL/Fedora、Arch Linux、Alpine、macOS）手动命令请参阅 **[USAGE.md · 依赖说明](USAGE.md#依赖说明)**。

## 详细文档指引

完整参数说明、配置项、自部署指南与排错手册已整理至 **[USAGE.md](USAGE.md)** 与 **[web/DEPLOY.md](web/DEPLOY.md)**：

| 主题 | 文档章节 |
|------|----------|
| 短域名临时启动、智能安装卸载、无缝切换本地与 `PATH` 自动配置 | [安装与全局命令](USAGE.md#安装与全局命令) |
| 三层依赖、跨 6 平台一键安装与各发行版手动命令 | [依赖说明](USAGE.md#依赖说明) |
| 方案 B 双列三区全直达看板（`0-14`）、极简实时进度条与目录/视频点选 | [交互式使用](USAGE.md#交互式使用) |
| PotPlayer 顶部留白 Header、内置 SVG 零落盘渲染与自定义 Logo 规范 | [静态缩略图与内置 Logo](USAGE.md#静态缩略图与内置-logo) |
| 单段动图、4×4 / `RxC` 动图拼图、GIF/WebP 切换与 3 轮体积收敛 | [动图制作指南](USAGE.md#动图制作指南) |
| 3 层防自包含、单文件种子结构、BT 公开自动 Tracker / 磁力链接显示与 `mktorrent 1.1` 分片范围 | [种子生成与防自包含](USAGE.md#种子生成与防自包含) |
| 25 MiB 自动分卷上传、Passkey 防护、GitHub Releases SHA-256 自动校验自更新与自动发布 | [文件上传与在线自更新](USAGE.md#文件上传与在线自更新) |
| 7 步执行流水线、全量 CLI 参数表与多场景命令示例 | [命令行完整参考](USAGE.md#命令行完整参考) |
| XDG 目录规范、全部 21 项持久化配置键与全部 21 项环境变量 | [配置缓存与环境变量](USAGE.md#配置缓存与环境变量) |
| Cloudflare Workers + D1 短域名引导站零成本部署指南 | [web/DEPLOY.md](web/DEPLOY.md) |
| 产物目录结构、安全机制与常见问题（FAQ） | [目录结构](USAGE.md#目录结构) · [安全机制与常见问题](USAGE.md#安全机制与常见问题) |

## 更新日志

- **v1.0.11**（2027-01-01）：新增 BT 公开种子（`-P`/`--public`）自动获取最佳公开 Tracker 与制种后自动显示磁力链接能力；公开制种时交互询问或通过 `--auto-public-tracker` 从 `ngosang/trackerslist`（`trackers_best.txt`，支持 jsDelivr 镜像回退）严格过滤并仅取 **1 条**合法 `udp`/`http`/`https` Tracker（拒绝逗号多条注入），全程保存在局部变量绝不污染全局 `TRACKER_URL` 与 `config.conf`；严守 PT 私人种子隔离红线（PT 模式绝不询问/拉取公开 Tracker 且绝不显示磁力链接，CLI 冲突前置拦截，公开模式下检测到缓存疑似含私有 Passkey 时告警/失败关闭）；新增 `--allow-trackerless-fallback` 与 3 项公开 Tracker 环境变量（`SEEDER_PUBLIC_TRACKER_LIST_URL`、`SEEDER_PUBLIC_TRACKER_FALLBACK_URL`、`SEEDER_ALLOW_TRACKERLESS_FALLBACK`，总计 21 项）；公开制种完成后在汇总页（防清屏）独立整行输出 40 位小写 `InfoHash` 与 RFC 3986 编码 `Magnet URI`，采用 `python3` → `perl`（`Digest::SHA` 或临时文件 + `sha1sum`/`shasum`/`openssl`）→ 优雅降级 3 级二进制安全 Bencode 引擎（免疫 `\x00` 字节、零新增强制依赖，内置 BEP 27 `info.private == 1` 纵深守卫）；同时扩展 `download_file` 可选超时参数并在菜单 `[7]` 支持输入 `none`/`clear` 清空 Tracker。
- **v1.0.10**（2027-01-01）：修复 Ubuntu 22.04 等无系统中文字体的极简 Linux 服务器上 `libass` 顶部信息栏中文标签显示 `□□□` 方框（tofu）问题；渲染前新增中文字体检测（优先 `fc-list ':lang=zh'`，缺失 `fc-list` 时扫描常见字体目录），系统已有中文字体时零下载直出，缺失时自动缓存并复用 `~/.cache/seeder_improved/fonts/LXGWWenKai-Regular.ttf`（保留扩展名通过 `:fontsdir=.` 注入 `libass`，支持 `fc-query` → 内置文件名映射 → `python3` OpenType/TrueType/TTC 三级字族解析，绝不在 `$THUMBS_DIR` 残留字体），无系统字体且离线时自动优雅降级为英文 ASCII 标签并输出一次性黄色提示；新增 `SEEDER_FONT_DOWNLOAD_URL` 环境变量（支持自定义 HTTPS 字体地址或设 `""` 禁用自动下载）与依赖检查非阻塞中文字体提示。
- **v1.0.9**（2027-01-01）：新增 GitHub Actions 自动发布流水线（`.github/workflows/release.yml`），推送 `v*` 标签或手动触发自动校验语法与 `SCRIPT_VERSION`、生成 `seeder_improved.sh.sha256` 并发布 GitHub Release；`--update` 默认更新源切换为 GitHub Releases 最新产物并自动启用失败关闭的 SHA-256 完整性校验（官方升级不再触发「未提供远程 SHA-256」二次确认），底层 `curl` 强制 `--proto-redir '=https'` 防止重定向降级，支持自定义 `SEEDER_GITHUB_RAW_URL` 自动清空上游 `.sha256`、显式 `SEEDER_GITHUB_SHA256_URL=""` 禁用远程拉取及短域名 `.sha256` 回退校验。
- **v1.0.8**（2027-01-01）：修复 FFmpeg 4.x（如 Ubuntu 22.04 官方源 `ffmpeg`/`ffprobe 4.4.2`）下 `get_video_info()` 主视频流探测不兼容问题，改用全版本通用的 `-show_streams` 单次探测（兼容 FFmpeg 4.4+ 至 8.x），彻底解决动图拼图误报视频损坏与静态 4×4 详图分辨率退化为 `Unknown`；新增 `ffprobe` 选项/版本不兼容错误透出诊断，精准区分环境不兼容、纯音频与损坏文件；优化目录设置页及同类路径展示行（路径与括号/状态标点清晰隔离），消除 SSH 终端路径高亮连带着色。
- **v1.0.7**（2027-01-01）：交互主菜单重构为方案 B 56 列双列三区全直达看板（`0-14`，顶部状态栏精简为 `Tracker: 已设/未设(PT/BT)` 并展示环境徽标）；新增跨 6 大平台（`apt-get`/`dnf`/`yum`/`pacman`/`apk`/`brew`）一键安装依赖（必要/全部两档、显式提权确认与逐包回退）；升级全局命令安装体验（`root` 智能默认系统级、非 `root` 缺 `PATH` 确认写 rc、双安装清晰呈现、在线临时启动装完支持无缝 `exec` 切换本地并自动回收 `/tmp` 沙盒）；新增制种与作图 2 行原地实时进度条与结束汇总 `成功 X 个  失败 Y 个`（有失败按 `d` 查看明细，非 TTY 零 ANSI 不阻塞）。
- **v1.0.6**（2026-12-28）：新增 `si.j8.pics` 短域名双入口与 Cloudflare Workers + D1 零成本中文引导站（`web/`）；支持 `bash <(curl -sL si.j8.pics)` 方案 A 在线临时启动（退出自动清理 `/tmp` 零写盘，兼容 `curl | bash`）；主菜单一级提升 `5. 安装/卸载 seeder 命令`、`6. 检查更新`、`7. 显示版本信息`；新增临时启动防 `/tmp` 断链软链拦截、已安装 `seeder` 定向更新与默认 GitHub Raw 失败自动回退 `si.j8.pics/seeder_improved.sh` 镜像。
- **v1.0.5**（2026-12-24）：新增 `--install` / `--uninstall` 全局 `seeder` 命令注册与双启动模式；默认任务目录统一为 `$PWD` 并实现种子 3 层防自包含；全新 PotPlayer 风格纯白顶部 Header（紧凑半帧高 `0.50×`）与脚本内嵌纯矢量 SVG Logo（零落盘）；新增单段动图与 4×4 动图拼图（GIF / WebP、3 轮体积收敛）及三层依赖与 XDG 解耦。
- **v1.0.4**（2026-12-24）：全面修复 60 项安全、健壮性与文档审计缺陷，强化缓存权限（`0700`/`0600`）、私有种子上传确认与原子更新保护。
- **v1.0.3**（2026-09-09）：完善单文件与递归扫描、`thumbs` 缩略图与 `.pending` 校验、配置缓存、自动分片、旧版 `mktorrent` 兼容及安全在线自更新框架。

完整版本变更记录与缺陷修复明细请参阅 **[CHANGELOG.md](CHANGELOG.md)**。

## 许可证与支持

本项目基于 **[MIT License](LICENSE)** 开源。问题反馈或功能建议欢迎前往 [GitHub Issues](https://github.com/Lord2333/seeder_improved/issues) 提交，或直接发起 Pull Request。

---

![访客计数](https://count.getloli.com/@:seeder_improved?name=%3Aseeder_improved&theme=gelbooru&padding=7&offset=0&align=center&scale=1&pixelated=1&darkmode=auto)
