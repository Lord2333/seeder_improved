# Seeder Improved 使用手册 (v1.0.11)

[← 返回项目主页 (README.md)](README.md) · [短域名引导站部署指南 (web/DEPLOY.md)](web/DEPLOY.md)

本手册为 **Seeder Improved v1.0.11** 的完整工程使用参考，涵盖短域名 `si.j8.pics` 一键临时启动与装完无缝切换本地、智能全局命令安装注册、跨 6 大平台一键安装依赖、FFmpeg 4.4+（含 Ubuntu 22.04 官方源 `4.4.2` 至 8.x）原生兼容、极简服务器无中文字体自动缓存与 ASCII 优雅降级、方案 B 双列三区全直达交互看板（`0-14`）、制种与作图极简实时进度条、PotPlayer 风格静态缩略图与内置矢量 Logo、GIF / WebP 动图制作、3 层防自包含制种、公开种子（BT）自动获取最佳公开 Tracker 与制种后自动显示磁力链接、分卷上传、GitHub Releases 自动发布与默认失败关闭 SHA-256 安全自更新（含短域名回退），以及与 `seeder_improved.sh` 源码 100% 同步的全量 CLI 参数、配置键与环境变量参考。

## 文档目录

- [安装与全局命令](#安装与全局命令)
- [依赖说明](#依赖说明)
- [交互式使用](#交互式使用)
- [静态缩略图与内置 Logo](#静态缩略图与内置-logo)
- [动图制作指南](#动图制作指南)
- [种子生成与防自包含](#种子生成与防自包含)
- [文件上传与在线自更新](#文件上传与在线自更新)
- [命令行完整参考](#命令行完整参考)
- [配置缓存与环境变量](#配置缓存与环境变量)
- [目录结构](#目录结构)
- [安全机制与常见问题](#安全机制与常见问题)

---

## 安装与全局命令

### 1. 短域名一键临时启动（`si.j8.pics`，推荐，方案 A）

浏览器访问 **[https://si.j8.pics](https://si.j8.pics)** 可查看精简中文引导页并一键复制命令；在 Linux / macOS 终端直接运行即可拉起交互主菜单：

```bash
# 1) 即开即用（方案 A：仅在临时沙盒运行，退出后自动清理，不向系统写盘）
bash <(curl -sL si.j8.pics)

# 2) 一键拉取并注册全局 seeder 命令（普通用户默认 ~/.local/bin/seeder 免 sudo；root 自动选用 /usr/local/bin/seeder）
bash <(curl -sL si.j8.pics) --install

# 3) 完整透传参数（含空格路径亦可安全保真）
bash <(curl -sL si.j8.pics) -d "/path/to/my videos" --generate-thumbnails --thumb-mode detailed
```

- **同域分流与专用端点**：
  - `GET https://si.j8.pics/`：根据 `User-Agent` / `Accept` 自动分流——浏览器返回精简中文引导页（不计入启动数），终端 CLI 工具（`curl`/`wget`/`httpie`/`aria2`/`powershell`/`busybox` 等）或携带 `?sh=1` / `?raw=1` 时返回约 55 行 Bash 3.2+ 轻量引导脚本并异步计入 D1 启动次数；`HEAD /` 不计次。
  - `GET https://si.j8.pics/sh`：强制返回轻量引导脚本（适合非标准 UA 或脚本调试，计入启动数）。
  - `GET https://si.j8.pics/seeder_improved.sh`：Cloudflare 边缘缓存（TTL 300s，`X-Seeder-Upstream: github`）代理上游 GitHub Raw 主脚本（不计入启动数）；引导脚本默认优先拉取该镜像，失败或 `bash -n` 校验未通过时自动回退直连 GitHub Raw。
  - `GET https://si.j8.pics/api/stats`：只读统计接口（30s 缓存，返回 `{"launches": <number|null>}`），D1 异常或未绑定时平滑降级且绝不阻断脚本启动。
- **方案 A 零落盘与退出清理**：引导脚本在独立临时目录 `${TMPDIR:-/tmp}/seeder_run.XXXXXX` 中下载并校验主脚本，注册 `EXIT`/`HUP`/`INT`/`TERM` 清理陷阱且不使用 `exec`，并在全部 3 个主脚本启动分支同行注入 `SEEDER_EPHEMERAL_LAUNCH=1`、`SEEDER_LAUNCH_ORIGIN="https://si.j8.pics"` 与 `SEEDER_EPHEMERAL_TMPDIR="$tmp_dir"`；正常会话退出时由陷阱自动删除临时目录，**不擅自向 `~/.local/bin`、`~/.config` 或 `$HOME` 写入任何持久文件**。
- **管道方式兼容（`curl -sL si.j8.pics | bash`）**：引导脚本整体包裹在 `{ ... }` 中防止流式半截执行；若用户采用管道启动（标准输入非 TTY 且未传参数），仅当 `/dev/tty` 可真实打开时自动重绑 `</dev/tty` 以维持交互菜单正常操作，在无头自动化环境中安全跳过避免 `ENXIO` 或卡死。
- **临时启动安装保护与装完无缝 `exec` 切换本地**：在 `在线临时启动` 模式下进入主菜单 `[12]` 时，**直接隐藏不可用的软链选项**（CLI 传 `--install-mode symlink` 亦严格拦截，防止指向退出即毁的 `/tmp/seeder_run.*` 导致断链），仅提供独立复制安装；安装完成后交互询问是否立即切换运行本地 `seeder`（若本机已安装亦提供 `[5] 立即切换运行本地已安装的 seeder`），确认后通过 `SEEDER_CLEANUP_EPHEMERAL_DIR` 安全交接原 `SEEDER_EPHEMERAL_TMPDIR` 供新进程启动初期校验回收、清理临时环境变量并直接 `exec` 切换至本地命令（顶部立即切换为 `[命令模式: seeder]`，退出外层进程同样返回 `0`）；系统级无写权限时输出的手动 `sudo` 命令自动指向短域名来源而非临时路径。
- 如需在自有域名自部署同款 Cloudflare Workers + D1 引导站，请参阅 **[web/DEPLOY.md](web/DEPLOY.md)**。

### 2. 手动下载脚本与完整性校验（备选）

推荐从官方 **GitHub Releases** 下载最新稳定版脚本及其由 GitHub Actions 自动生成的 GNU 格式 `.sha256` 校验文件并核对完整性：

```bash
curl -fsSLO https://github.com/Lord2333/seeder_improved/releases/latest/download/seeder_improved.sh
curl -fsSLO https://github.com/Lord2333/seeder_improved/releases/latest/download/seeder_improved.sh.sha256

# Linux 校验
sha256sum -c seeder_improved.sh.sha256

# macOS 校验
shasum -a 256 -c seeder_improved.sh.sha256

chmod +x seeder_improved.sh
```

如需拉取 `main` 分支最新源码或通过短域名镜像手动下载，也可使用：

```bash
curl -fsSL -o seeder_improved.sh https://raw.githubusercontent.com/Lord2333/seeder_improved/main/seeder_improved.sh
# 或短域名边缘镜像：curl -fsSL -o seeder_improved.sh https://si.j8.pics/seeder_improved.sh
chmod +x seeder_improved.sh
sha256sum seeder_improved.sh   # macOS: shasum -a 256 seeder_improved.sh
```

> 使用 `--update` 在线自更新时，默认已从 GitHub Releases 自动拉取并强制校验 `seeder_improved.sh.sha256`（失败关闭），也可通过 `SEEDER_TRUSTED_UPDATE_SHA256` 固定 64 位哈希或通过 `SEEDER_GITHUB_SHA256_URL` 自定义/禁用远程校验地址（详见 [文件上传与在线自更新](#文件上传与在线自更新) 与 [配置缓存与环境变量](#配置缓存与环境变量)）。

### 3. 注册与卸载全局 `seeder` 命令

`--install` / `--uninstall` 会跳过配置缓存并在依赖检测前执行退出，即使全新环境尚未安装 `ffmpeg` / `mktorrent` 也可先完成命令注册或卸载。

```bash
# 1) 通过短域名一键安装（普通用户默认用户级 ~/.local/bin/seeder 免 sudo；root 自动选系统级 /usr/local/bin/seeder）
bash <(curl -sL si.j8.pics) --install

# 2) 本地脚本默认安装（或使用简写首参 install）
./seeder_improved.sh --install
./seeder_improved.sh install

# 3) 开发模式软链安装（指向本地仓库真实脚本，git pull 后实时生效；在线临时启动模式下已禁用）
./seeder_improved.sh --install --install-mode symlink

# 4) 系统级安装（安装到 /usr/local/bin/seeder；脚本绝不静默调用 sudo，无写权限时会打印手工命令）
sudo bash ./seeder_improved.sh --install --system

# 5) 自定义安装目录或命令名称
./seeder_improved.sh --install --install-dir "$HOME/bin" --install-name myseeder

# 6) 卸载全局命令（默认保留 ~/.config/seeder_improved/ 与 ~/.cache/seeder_improved/ 中的配置与 Logo）
seeder --uninstall
# 如需卸载并清理 XDG 配置与缓存目录（交互确认或配合 -y）：
seeder --uninstall --purge-data
```

### 4. 安装模式、安全保护、`root` 智能默认与 `PATH` 配置

- **`root` 智能默认系统级安装**：当以 `root` 身份运行时，交互菜单 `[12]` 默认将 `[1]` 推荐为系统级复制安装 `/usr/local/bin/seeder`（无需 `sudo` 且天然位于默认 `$PATH`，避免写入往往不在 `root` `$PATH` 内的 `/root/.local/bin`）；CLI 执行 `--install` 且未显式指定 `--user` / `--system` / `--install-scope` / `--install-dir` 也未设置 `XDG_BIN_HOME` 时，同样自动选用系统级 `/usr/local/bin/seeder`（显式参数或 `XDG_BIN_HOME` 始终优先）。
- **复制模式（`copy`，默认）vs 软链模式（`symlink`）**：终端用户推荐使用默认 `copy` 模式（原子写入 `0755` 独立可执行副本，移动或删除原下载文件不影响 `seeder` 运行，且用户级副本可直接执行 `seeder --update` 自更新）；仓库开发者在本地脚本直启时可选 `symlink` 模式（若删除源脚本会产生悬空软链；在 `SEEDER_EPHEMERAL_LAUNCH=1` 在线临时启动模式下交互菜单已隐藏软链选项，CLI 传 `--install-mode symlink` 亦严格拒绝）。
- **双安装状态完整展示与 `$PATH` 优先目标解析**：`detect_install_status` 独立探测用户级与系统级安装状态，两者同时存在时完整显示 `已同时检测到多处安装 -> 用户级(...) | 系统级(...)`，不互相遮蔽；定向更新或在线切换本地时（`resolve_installed_seeder_target`）优先命中当前 `$PATH` 中可执行的真实 `seeder`，其次按在 `$PATH` 内的用户级/系统级及其他真实副本顺序解析。
- **第三方同名防覆写保护**：安装、卸载或无缝切换前均严格校验目标文件的本脚本归属指纹（`#!/bin/bash` + `SCRIPT_APP_ID="seeder_improved"`，兼容旧版 v1.0.4）；若目标路径已存在非本脚本的第三方 `seeder` 文件或软链，脚本将严格拒绝覆盖、删除或切换并返回退出码 `1`。
- **`PATH` 检测与确认后安全幂等写 rc**：若安装目录（如非 `root` 下的 `~/.local/bin`）不在当前 `$PATH` 中，安装完成后会依据 `$SHELL`（`bash` → `~/.bashrc`、`zsh` → `~/.zshrc`、`fish` → `~/.config/fish/config.fish`、其他 → `~/.profile`）打印精确配置命令；**交互模式下**额外展示目标文件与待追加内容并询问用户（默认 `n`），仅经显式输入 `y` 确认后执行幂等追加（若文件已含该目录配置则自动跳过；严格拒绝目录或悬空/非本人属主软链）；**非交互 CLI 模式严格只读**，绝不静默修改 Shell 配置文件。
- **三种启动模式与 XDG 解耦**：支持 **命令模式**（`命令模式: seeder`）、**脚本直启**（`脚本直启`）与 **在线临时启动**（`在线临时启动: si.j8.pics` / `在线临时启动`）。三者均自动解析真实物理脚本路径，且所有配置、缓存、字体均统一存放在 XDG 用户目录中，绝不向脚本所在目录写入任务产物或配置。

### 5. 默认 `$PWD` 规则与 v1.0.4 → v1.0.5+ 迁移兼容

- **默认任务目录统一为 `$PWD`**：无论通过 `seeder` 命令启动还是 `./seeder_improved.sh` 脚本直启，未传 `-d` 或位置参数 `[PATH]` 时均统一以当前工作目录 `$PWD` 为任务根目录，不再自动覆盖为上次缓存目录。
- **旧脚本平滑兼容（`--use-cached-dir`）**：如果历史自动化脚本依赖 v1.0.4“省略 `-d` 时自动读取缓存目录”的行为，只需补充 **`--use-cached-dir`** 标志即可恢复读取 `LAST_SRC_DIR`（并向下兼容读取旧版缓存键 `SRC_DIR`）。
- **位置参数与首参消歧**：支持直接传入单个位置参数 `seeder [PATH]`（等价于 `-d PATH`，与 `-d` 互斥，最多 1 个）。仅当首个参数为裸字面量 `install` 或 `uninstall` 时才作为命令管理子命令解析；若当前目录下恰好存在名为 `install` 或 `uninstall` 的目录或文件，请使用 **`./install`**、绝对路径或 **`-d install`** 即可按任务路径处理。

---

## 依赖说明

采用**三层依赖策略**，静态拼图、动图制作与顶部 Header / 内置矢量 SVG Logo 合成 100% 基于原生 `ffmpeg` + `ffprobe`（**兼容 FFmpeg 4.4+ 至 8.x**，包括 Ubuntu 22.04 LTS 官方软件源内置的 `4.4.2` 及更高版本），**不引入** `ImageMagick` 或 `Python Pillow` 作为强制依赖。

### 1. 三层依赖清单

1. **核心必需工具（启动检测并计入缺失，功能入口强校验）**
   - `ffmpeg`：视频截图、Header/Logo 合成、静态拼图与 GIF / Animated WebP 动图编码（兼容 **FFmpeg 4.4+ 至 8.x**，含 Ubuntu 22.04 官方源 `4.4.2`）
   - `ffprobe`：视频时长、分辨率、DAR、帧率、音视频编码与旋转信息探测（通常随 `ffmpeg` 一并安装；`v1.0.8` 起主视频流探测使用跨版本通用的 `-show_streams` 单次流头解析，全面兼容 `4.4.2` 至 `8.x`，并在探测失败时自动区分并透出 `ffprobe` 选项/版本不兼容诊断信息）
   - `mktorrent`：种子文件生成
2. **常用可选工具（功能级按需校验，未安装不阻塞交互主菜单进入）**
   - `mediainfo`：获取最大视频详细媒体信息时必需
   - `curl`：文件上传、在线检查更新、按需首次下载中文字体及拉取公开 BT Tracker 列表时使用（下载与拉取场景未安装 `curl` 时自动回退 `wget`）
   - `7z`：压缩及分卷上传缩略图文件夹时必需（Debian/Ubuntu 由 `p7zip-full` 提供；CentOS/RHEL/Rocky/AlmaLinux/Fedora 需同时安装 `p7zip` 与 `p7zip-plugins`）
3. **静默增强工具（纳入依赖面板与 `check_dependencies` 状态检测，缺失不告警、优雅降级）**
   - `gifsicle`：GIF 体积超限时辅助执行二次无损/微损压缩优化（`-O3 --lossy=80` / `--lossy=100`）
   - `fc-list`：用于 `libass` 检测系统是否具备中文字体（`fc-list ':lang=zh'`，缺失 `fc-list` 时自动回退扫描常见系统字体目录）以及 `drawtext` 回退渲染与单格时间戳的字体扫描（通常由 `fontconfig` 提供）；若系统无中文字体且本地尚未缓存字体，`check_dependencies` 会给出非阻塞缓存提示
   - `rsvg-convert` / `inkscape` / `magick` / `convert` / `cairosvg`：可选的外部 SVG 光栅化加速器（Tier 1）；未安装时，内置默认 SVG 矢量 Logo 与兼容的纯几何 SVG 自动通过内置纯 POSIX `awk` + FFmpeg `libass` 矢量直渲引擎（Tier 2）零依赖渲染，仅当用户显式传入含 `<text>`/滤镜/渐变等复杂特性的外部 `.svg` 时需要外部工具

### 2. 一键安装依赖（主菜单 `[11]`，跨 6 大平台）

`v1.0.7` 新增跨平台依赖检测与一键安装菜单（主菜单按 **`[11]`** 进入），自动识别操作系统（修复 macOS `darwin` 小写识别）与 6 大包管理器：

- **支持的 6 大平台包管理器**：`apt-get`（Debian / Ubuntu）、`dnf`（Fedora / 新版 RHEL / Rocky / Alma）、`yum`（CentOS / RHEL）、`pacman`（Arch Linux）、`apk`（Alpine Linux）、`brew`（macOS Homebrew）。
- **两档安装与实时刷新**：
  - `1. 只安装必要依赖 (ffmpeg, mktorrent)`
  - `2. 安装全部依赖 (必要 + mediainfo/curl/7z + 增强 gifsicle/fc-list)`
  - `3. 重新检测依赖状态`（自动执行 `hash -r` 刷新 Shell 命令缓存）
- **交互启动温柔引导（绝不静默装包）**：在交互式 TTY 终端启动脚本时若检测到缺少核心依赖，仅提示询问是否立即进入 `[11]` 一键安装依赖菜单，绝不未经同意自动安装软件包。
- **显式提权确认与平台安全红线（唯一门禁 `run_pkg_manager_cmd`）**：
  - 执行前完整打印识别到的系统/包管理器、已安装跳过列表与全部待执行命令；
  - 非 `root` Linux 用户必须显式输入 `y`（默认 `n`）确认后才放行 `sudo` 提权（未确认时门禁硬拦截；系统无 `sudo` 时打印去 `sudo` 的手工命令）；
  - **macOS `brew` 严禁 `sudo`，并明确拒绝以 `root` 身份运行 `brew`**；若未安装 Homebrew，给出官方 `brew.sh` 安装指引。
- **分阶段批装 + 逐单元/候选包回退**：按需刷新软件源索引（`apt-get update`、`apk update`、`pacman -Sy` 仅在同步目录为空时执行），依次按「必要 → 常用可选 → 静默增强」分阶段批量安装；若某阶段批装失败，自动降级为逐单元与平台候选包回退（如 Debian/Ubuntu `p7zip-full` ↔ `7zip`、RHEL/Fedora `p7zip p7zip-plugins` ↔ `7zip`、Alpine `7zip` ↔ `p7zip`），单包失败不影响其余依赖；结束后自动执行 `hash -r` 并按 `[成功安装]` / `[本就已装]` / `[安装失败]` 分类汇总（对 Fedora / RHEL 系 / Alpine 提供 RPM Fusion / EPEL / community 源指引）。

### 3. 支持的系统与手动安装命令

支持 Ubuntu / Debian、CentOS / RHEL / Rocky Linux / AlmaLinux / Fedora、Arch Linux、Alpine Linux、macOS（兼容系统默认 Bash 3.2+）及其他常见 Linux / 类 Unix 发行版。

> 注：`ffprobe` 通常随 `ffmpeg` 一并安装，支持 **FFmpeg 4.4+ 至 8.x**（含 Ubuntu 22.04 官方源 `4.4.2`）；`gifsicle` 与 `fontconfig`（提供 `fc-list`）为可选增强工具，可按需安装。

```bash
# Ubuntu / Debian
sudo apt update
sudo apt install ffmpeg mktorrent mediainfo p7zip-full curl
# （可选增强）GIF 超限二次压缩优化 + 字体扫描
sudo apt install gifsicle fontconfig

# CentOS / RHEL / Rocky Linux / AlmaLinux（需启用 EPEL / RPM Fusion 等软件源）
sudo yum install ffmpeg mktorrent mediainfo p7zip p7zip-plugins curl

# Fedora / 新版 RHEL / Rocky Linux (dnf)
sudo dnf install ffmpeg mktorrent mediainfo p7zip p7zip-plugins curl

# Arch Linux（extra 官方仓库；7zip 提供 7z 命令）
sudo pacman -S ffmpeg mktorrent mediainfo 7zip curl
# （可选增强）
sudo pacman -S gifsicle fontconfig

# Alpine Linux（按需启用 community 仓库）
apk add ffmpeg mktorrent mediainfo 7zip curl
# （可选增强）
apk add gifsicle fontconfig

# macOS (Homebrew)
brew install ffmpeg mktorrent mediainfo p7zip curl
# （可选增强）
brew install gifsicle fontconfig
```

---

## 交互式使用

### 1. 启动方式

进入任意发布目录直接启动，默认以当前工作目录（`$PWD`）作为任务根目录，且种子输出默认跟随该目录：

```bash
cd /path/to/your/release_folder
# 在线临时启动（无需预先安装，退出自动清理）：
bash <(curl -sL si.j8.pics)
# 或使用已注册的全局命令：
seeder
# 或直接运行本地脚本：
/path/to/seeder_improved.sh
```

### 2. 方案 B 双列三区全直达看板（`0-14`）与顶部状态栏

`v1.0.7` 将交互主菜单重构为 56 列等宽 **方案 B 双列三区全直达看板**（零多余二级跳转，高频操作与系统维护全部一级直达）：

- **顶部上下文状态栏（3 行高密度摘要）**：
  - 标题栏：`Seeder Improved v1.0.11  [<启动模式>]`（`命令模式: seeder` / `脚本直启` / `在线临时启动: si.j8.pics`）
  - `目标: <路径> [<目录|单文件>]`：超过 40 字符自动头部省略（`...`）；在根目录 `/` 启动时显示黄色警示并引导按 `[1]` 切换；在 `$HOME` 启动不做全盘递归扫描，秒级渲染。
  - `配置: <种子跟随目录|种子固定目录> | Tracker: <自动|已设|未设>(<PT|BT>)`：明确区分 **`PT`**（私人种子）与 **`BT`**（公开种子）；BT 开启自动公开 Tracker 时显示 `自动(BT)`，并移除了冗余的进度状态字样。
  - `环境: 依赖 [<已就绪|缺核X|缺选Y|缺核X/选Y>] | 命令 [<已安装|冲突|未安装>]`：实时反映依赖与 `seeder` 命令安装状态。
- **双列三区全直达功能列表（`0-14`，右列编号 `.` 严格对齐第 31 列）**：
  - **核心创作与发种**
    - `1. 切换目录 / 选视频`（直达 `choose_dir` 路径切换、历史目录与单视频编号点选）
    - `2. 生成种子文件`（PT/BT 配置、BT 公开种子自动获取最佳公开 Tracker 与自动显示磁力链接、3 层防自包含与 2 行实时进度条）
    - `3. 生成静态缩略图`（合并缩略图 / 4×4 详细缩略图 / 两者都生成 / `0` 取消返回）
    - `4. 制作视频动图`（单段精彩动图 / 单视频 4×4 动图拼图 / 批量 4×4 动图拼图 / 动图默认参数）
    - `5. 获取 MediaInfo`（目录模式自动跳过缩略图目录扫描最大体积视频，单文件模式直接输出该视频）
    - `6. 打包上传文件`（上传 `thumbs` 文件夹含自动压缩分卷及 `gif/` 确认，或上传 `.torrent` 种子文件；菜单循环返回直至选 `0`）
  - **参数与样式配置**
    - `7. 种子与输出参数`（按顺序配置：①先询问是否为 `BT (公开种子)` / `PT (私人种子)`；②若选 BT 则询问是否在制种时自动获取最新 1 条最佳公开 Tracker——选是则立即联网预览并持久化 `AUTO_PUBLIC_TRACKER=1`（保留原 `TRACKER_URL` 不被覆盖且跳过手动输入，后续制种自动拉取最新一条无需再次询问），选否或选 PT 则重置 `AUTO_PUBLIC_TRACKER=0` 并提示手动配置 Tracker 地址［支持输入 `none`/`clear` 清空］；③分片大小指数留空/`auto` 或 `14–30`；④制种/作图实时进度条开关）
    - `8. 拼图与 Logo 样式`（共 3 项：`1.` Logo 路径——留空恢复默认内置 SVG / `builtin` 强制内置 / `none` 永久关闭；`2.` 单格时间戳位置 `bottom-center`/`bottom-right`/`off`；`3.` 静态 4×4 目标画布宽度 `960–4096` 偶数默认 `2048`）
    - `9. 动图默认参数`（默认格式 `gif`/`webp`、体积上限 MB、动图拼图网格 `RxC`、每格时长 `0.5–5.0s`，支持一键恢复出厂默认）
    - `10. 查看 / 重置配置`（二级子菜单：`1. 查看当前完整配置`、`2. 重置配置并清除磁盘缓存`、`0. 返回主菜单`）
  - **依赖与系统维护**
    - `11. 一键安装依赖 [就绪/缺核/缺选]`（跨 6 大平台按「必要 / 全部」一键安装或重新检测）
    - `12. 安装/卸载命令 [已装/冲突/未装]`（`root` 智能默认系统级、非 `root` 确认写 rc、在线临时启动隐藏软链并支持装完无缝 `exec` 切换本地）
    - `13. 检查脚本更新`（默认从 GitHub Releases 下载并自动强制校验 SHA-256，支持短域名镜像回退与临时启动定向更新本机已安装 `seeder`）
    - `14. 版本与系统信息`（查看版本号、启动模式、临时启动来源、真实脚本路径、`seeder` 注册状态、XDG 目录及系统信息）
  - `0. 退出`

### 3. 目录切换（`choose_dir`）快捷指令与视频点选器

在 TTY 终端下自动启用 `read -e`（支持 **Tab 路径补全**），并支持以下单键快捷指令：

| 快捷指令 | 功能 |
|----------|------|
| `.` | 快速切换到当前终端工作目录（`$PWD`） |
| `..` | 快速切换到当前目录的上级目录 |
| `h` | 从最近 5 条历史任务目录中编号选择 |
| `v` | 调用当前目录视频编号点选器锁定单个视频文件（自动跳过 `$THUMBS_DIR`；超过 30 个视频自动支持关键字过滤与分页） |
| `t` | 单独设置固定种子输出目录，或输入 `auto` 切回跟随任务目录 |

> 界面显示细节（`v1.0.8`）：目录设置页中的快捷指令 `.` 采用冒号直列格式 `切换到当前终端目录: <当前路径>`，同页 `当前种子输出: <路径> （跟随任务目录|固定目录）` 及安装/配置菜单中所有路径与后缀括号均以 ASCII 空格清晰隔离，避免带路径语法高亮的 SSH 客户端将末尾括号或状态文字连带着色。

### 4. 制种与作图极简实时进度条与失败明细查看

`v1.0.7` 为全部耗时任务统一接入极简实时进度 UI（覆盖制种、合并缩略图、静态 4×4 详图、模式 3 双生成、单段动图与单视频/批量动图拼图；默认开启，可通过主菜单 `[7]` 或 CLI `--progress` / `--no-progress` 开关）：

- **TTY 原地 2 行实时刷新（零刷屏）**：
  - 第 1 行显示 `<当前文件路径> 正在制种` 或 `<当前文件路径> 正在作图`（按终端实际列宽自动头部省略防折行）；
  - 第 2 行显示总进度条，如 `[############------------]  50% (3/6)`；制种阶段自动隔离 `mktorrent` 原始刷屏输出并实时解析分片百分比；
  - 全程原地回退覆盖刷新，不在终端堆积历史进度行。
- **结束汇总与单键查看失败文件**：
  - 任务结束后自动清除进度条，输出统一汇总：`完成：成功 X 个  失败 Y 个`（成功时同时附带产物路径提示）；
  - 若有失败任务，交互 TTY 下黄色提示 **`完成：成功 X 个  失败 Y 个  按 d 查看失败文件`** 并等待单键按键——按 **`d` / `D`** 展开逐条失败文件路径与原因明细，按**任意其他键**直接返回；
  - **非 TTY / 管道 / `-y` 自动化环境**：严格不输出任何 ANSI 控制序列、不阻塞等待按键，并将失败文件明细直接写入 `stderr`，方便脚本与 CI 采集日志。

---

## 静态缩略图与内置 Logo

支持的视频格式（不区分大小写）：`mp4`、`avi`、`mkv`、`mov`、`wmv`、`flv`、`webm`、`m4v`、`3gp`、`ts`。

### 1. PotPlayer 风格统一顶部 Header

静态 4×4 详图、合并缩略图以及 4×4 动图拼图全部复用统一 `render_header_strip` + `vstack` 渲染管线：

- **独立纯白顶部留白 Header（`#FFFFFF`）与精简核心字段**：采用**深色实心抗锯齿字（`#1A1A1A`）**并加粗标签，第 1 帧视频画面零遮挡，不再渲染音视频解码器行与备注行：
  - **单视频拼图（静态 4×4 详图与动图拼图）**展示 **4 项**精简字段：**文件名**（超长自动折为最多 2 行并尾部 `...` 截断）、**大小**（仅人类可读单位，如 `4.6GB` / `810MB`）、**分辨率**（像素宽高 + 约分 DAR + `fps`）、**时长**（精确 `HH:MM:SS`）；回退英文 ASCII 标签时对应为 `File` / `Size` / `Resolution` / `Duration`。
  - **合并缩略图**展示 **3 项**精简字段：**目录**（超长自动折为最多 2 行并尾部 `...` 截断）、**视频数**、**总大小**（仅人类可读单位，如 `226.4GB`）；回退英文 ASCII 标签时对应为 `Directory` / `Videos` / `Total Size`。
- **紧凑半帧高（`0.50×`）顶部信息栏与可读最小高度下限**：三类拼图统一按单帧高度 `0.50×` 偶数对齐计算顶部白底信息栏高度，并配备可读最小高度下限且**绝不高于当前单帧高度**：静态 4×4 详图下限 `84px`（例如默认 `2048px` 目标宽 / 实际 `2042px` 16:9 下单帧 `280px` → 顶栏 `140px`，`1280px` 16:9 下单帧 `174px` → 顶栏 `88px`，`960px` 触发下限 `84px`）、合并缩略图下限 `108px`（1 列 `180px`、2 列 `136px`、3 列及以上命中下限 `108px`）、动图拼图下限 `84px` 且钳位 `<= cell_h`（体积收敛缩图时缓存键按 `${grid_total_w}x${header_h}` 自动失效并重绘顶栏）；系统根据画布宽高与最终行数（含 1 行/2 行折行标题）自动计算紧凑字号、行高并精确垂直居中排版，右侧 Logo 同步按顶栏高度约 `84%`（且上限不超过 `H - 4`，保留上下安全白边）自适应缩放并垂直居中，`libass` 与 `drawtext` 双引擎输出高度完全一致且零裁切。
- **CJK 感知折行与防重叠**：结合右侧 Logo 占用宽度精确计算文本安全区，超长文件名（或合并图目录名）按全角/半角自动折为最多 2 行并尾部 `...` 截断（折行增加行数时自动微调字号行高维持固定顶栏高度与垂直居中；若缩字号后回退为单行，通过整数二分步进自动寻找不折行的最大合适字号，避免临界宽度文件名出现字号偏小），叠加 `libass` 裁剪边界与 `drawtext` 物理裁切，数学上杜绝文字穿透或覆盖右侧 Logo。
- **二级文字渲染引擎、系统 CJK 字体检测与 XDG 持久字体缓存（`v1.0.10` 强化）**：
  - **Level 1（首选 `libass`）**：检测到 FFmpeg 支持 `ass` 滤镜时优先通过 `.ass` 渲染（自动安全转义 `\`、`{`、`}`），并在组装字段与折行计算**之前**按以下优先级确定中文字体可用性，避免极简 Linux 服务器（如 Ubuntu 22.04）出现 `□□□` 方框（tofu）乱码：
    1. 若用户显式设置了有效且非黑名单的 `SEEDER_FONT_PATH`（支持 `.ttf`/`.otf`/`.ttc`/`.otc`），优先采用该字体；
    2. 否则调用 `system_has_any_cjk_font()` 检测系统是否已有中文字体（存在 `fc-list` 时查询 `fc-list ':lang=zh' file` 并验证可读非空，自动尊重 `FONTCONFIG_FILE`；缺失 `fc-list` 时自动扫描常见 Linux/macOS 字体目录）：系统已具备中文字体时，直接使用 `Sans` 走 fontconfig per-glyph 回退，**零额外下载**；
    3. 系统完全缺少中文字体时，自动复用或原子单次下载持久化字体 `${XDG_CACHE_HOME:-~/.cache}/seeder_improved/fonts/LXGWWenKai-Regular.ttf`（可通过 `SEEDER_FONT_DOWNLOAD_URL` 自定义 HTTPS 下载源或设为空串 `""` 禁用自动下载），再经三级字族名解析（`fc-query --format='%{family[0]}\n'` → 内置 `LXGW WenKai` / `LXGW WenKai Mono` 文件名映射 → `python3` OpenType/TrueType/TTC `name` 表解析），保留原始扩展名拷入隔离沙盒并通过 `:fontsdir=.` 注入 `libass` 渲染清晰中文（若自定义字体字族无法解析且支持 `drawtext`，自动平滑回退至 `drawtext` `fontfile=`）；
    4. 若系统无中文字体且处于离线环境（或禁用了自动下载）且无本地缓存字体，自动优雅降级为英文 ASCII 标签（`File`/`Size`/`Resolution`/`Duration` 或 `Directory`/`Videos`/`Total Size`）并向 `stderr` 输出一次性黄色提示（每次运行仅提示一次，建议安装 `fonts-wqy-zenhei` / `fonts-noto-cjk` 或联网运行一次自动缓存），彻底消除 `□□□` 方框乱码。
  - **Level 2（回退 `drawtext`）**：无 `ass` 滤镜或设置 `SEEDER_DISABLE_ASS=1` 时自动回退至 `drawtext`，严格屏蔽缺失 ASCII 字形的 `*DroidSansFallback*`，按 `SEEDER_FONT_PATH` → 系统完整 CJK+ASCII 字体（含 Noto Sans/Serif CJK、Source Han Sans/Serif、WenQuanYi、Sarasa、LXGW WenKai 及 macOS PingFang/Hiragino Sans GB/STHeiti）→ 持久 XDG 字体缓存 `${XDG_CACHE_HOME:-~/.cache}/seeder_improved/fonts/LXGWWenKai-Regular.ttf` 顺序加载（离线且无完整中文字体时同样优雅降级为英文 ASCII 标签并输出一次性黄色提示），**绝不在 `$THUMBS_DIR` 残留 `.ttf` 等字体文件**。

### 2. 两种静态缩略图模式与目录隔离

- **存放目录**：目录模式存放于 `{源目录}/thumbs/`；单文件模式按完整文件名隔离存放于 `{源文件父目录}/thumbs_{源文件完整文件名}/`，同目录多单文件互不覆盖。
- **合并缩略图（`combined` / `1`）**：为每个时长 `>= 10` 秒的视频截取中间帧自适应网格拼接，顶部统一 Header 显示目录、视频数、总大小（3 项精简字段，总大小仅展示人类可读单位）与右侧 Logo，顶栏采用 `0.50×` 紧凑半帧高偶数对齐并设 `108px` 可读下限且不高于单帧高度（1 列 `180px`、2 列 `136px`、3 列及以上 `108px`），输出 `combined_thumbnails.jpg`。
- **详细 4×4 缩略图（`detailed` / `2`）**：为每个时长 `>= 10` 秒的视频按避首尾公式 `D * i / 17` 抽取 16 帧，配 1px 暗框、白色格距与半透明暗底衬单格时间戳（`--timestamp-pos`，默认 `bottom-center`，可选 `bottom-right` 或 `off`），顶部白底信息栏采用 `0.50×` 紧凑半帧高偶数对齐并设 `84px` 可读下限且不高于单帧高度 `cell_h`（例如默认 `2048px` 目标宽 / 实际 `2042px` 16:9 影片顶栏高 `140px`，`1280px` 16:9 影片顶栏高 `88px`，`960px` 触发下限 `84px`）；默认目标画布总宽 **`2048px`**（可通过 `--thumb-width` 在 `960–4096` 偶数间调整，竖屏内置最大高度保护防止分辨率爆炸；**实际画布宽度按单格偶数像素向下对齐至不超过 `--thumb-width`**，例如默认 `2048px` 在 4 列布局下每格偶对齐为 `500px`，实际产出画布宽 `2042px`，以保障单格偶数像素与 `vstack` 像素级等宽），保留完整源文件名与扩展名输出至 `detailed/{相对路径含扩展名}_4x4_thumb.jpg`。
- **短视频与 `.pending` 门禁隔离**：静态缩略图跳过 `< 10` 秒短视频并清除其 `.pending` 标记；`combined`、`detailed`、`anim_grid` 三类 `.pending` 标记严格隔离，重跑静态缩略图绝不误删已有动图。

### 3. 内置纯矢量 `logo.svg`、零落盘渲染与覆盖优先级

- **零落盘承诺**：`seeder_improved.sh` 直接内嵌官方 `512×512` 纯几何 SVG 矢量源码（无 Base64 位图膨胀）；运行时仅在单次任务的 `mktemp -d` 临时沙盒中渲染透明 32-bit RGBA PNG 并随进程退出自动销毁，**绝不向 `~/.config/seeder_improved/`、`~/.cache/` 或任何用户目录创建或写入持久化 Logo 文件**。
- **Logo 解析优先级**（从高到低）：
  1. `--no-logo`（本次运行强制禁用）
  2. CLI `--logo PATH`（支持 `none` 禁用、`builtin` / `builtin:svg` 强制内置矢量 SVG，或指定自定义图片/SVG 路径）
  3. 环境变量 `SEEDER_LOGO_PATH`（同样支持 `none` / `builtin`）
  4. 持久化配置键 `LOGO_PATH`（`none` 永久关闭 / `builtin:svg` 强制内置 / 自定义路径）
  5. 用户自行放置的 `${XDG_CONFIG_HOME:-~/.config}/seeder_improved/logo.png`（仅只读探测，脚本绝不创建）
  6. **默认启用脚本内置矢量 SVG Logo（`builtin:svg`）**
- **三层渲染策略与优雅降级**：
  - **Tier 1（外部光栅化器优先）**：宿主机已安装 `rsvg-convert` / `inkscape` / `magick` / `convert` / `cairosvg` 时优先在沙盒中光栅化为透明 RGBA PNG；
  - **Tier 2（零依赖内置矢量直渲）**：未安装外部光栅化器时，自动通过纯 POSIX `awk`（兼容 `mawk`/`gawk`/BSD `awk`）将纯几何 SVG（`<rect>`、`<path>` 及椭圆弧 `A`）转为 ASS `\p4` 矢量路径，再由 FFmpeg `libass`（`ass=...:alpha=1` + `geq` 反预乘）直接输出 `512×512` 透明底 32-bit RGBA 抗锯齿 PNG（不受 `SEEDER_DISABLE_ASS=1` Header 文字回退影响；可另设 `SEEDER_DISABLE_ASS_SVG=1` 测试无 `libass` 降级）；
  - **Tier 3（优雅降级）**：外部文件缺失/损坏、外部 `.svg` 含 `<text>`/滤镜/渐变等复杂特性且无外部光栅化器、或裁剪版 FFmpeg 缺少 `libass` 时，输出黄色告警并自动回收右侧空间以全宽渲染文字 Header，绝不中断拼图。
- **自定义覆写 Logo 推荐设计规范**（如需替换默认内置 Logo，可自行放置 `~/.config/seeder_improved/logo.png` 或传 `--logo`）：
  - **推荐格式**：**32-bit RGBA 透明背景 PNG**（无底色块、无冗余大白边），或纯几何 `.svg`；
  - **推荐尺寸**：方形徽标推荐 **`512 × 512 px`**（1:1）；横版图文标识推荐 **`600 × 200 px`** 或 **`640 × 240 px`**（宽高比 `1:1`–`3:1`，外圈透明边距不超过边长 `5%`）；
  - **配色与清晰度**：Header 为纯白 `#FFFFFF` 底色，主体建议使用深色或高饱和品牌色（相对白底对比度 `≥ 4.5:1`），笔画在 `512px` 母版上建议 `≥ 8px`，确保在 `720px` 动图拼图（按顶栏高度约 `84%` 且上限不超过 `H - 4` 自适应，渲染高约 `52–84px`）与 `2048–4096px` 静态详图 / 合并图（按顶栏高度约 `84%` 且上限不超过 `H - 4` 自适应，渲染高约 `91–264px`）下均清晰锐利。

---

## 动图制作指南

### 1. 统一存储路径与隔离门禁（OD-01 / OD-02）

无论选择默认 `gif` 还是 `webp` 格式，动图产物均统一存放在 `$THUMBS_DIR/gif/` 下，天然受制种 `thumbs` 排除保护：

- **单段精彩动图**：`$THUMBS_DIR/gif/clips/{相对路径含扩展名}_{起始标签}_{时长标签}.{gif|webp}`（例如 `thumbs/gif/clips/movie.mp4_00m15s_5s.gif`）
- **4×4 / `RxC` 动图拼图**：`$THUMBS_DIR/gif/grid/{相对路径含扩展名}_{R}x{C}_anim.{gif|webp}`（例如 `thumbs/gif/grid/movie.mp4_4x4_anim.webp`）
- **批量动图拼图完成度门禁**：`$THUMB_MARKER_DIR/anim_grid/`（重跑批量动图拼图仅清理 `gif/grid/` 与 `.pending/anim_grid/`，绝不触碰静态缩略图与 `gif/clips/`）。

### 2. 单段精彩动图（`--generate-gif`）

- 支持 **起点 + 时长（默认 `5s`）** 与 **起点 ~ 终点（`--gif-end`，与 `--gif-duration` 互斥）** 两种模式；时间格式支持纯秒数（含小数）、`MM:SS(.ms)`、`HH:MM:SS(.ms)`。
- **不受静态缩略图 `< 10s` 限制**，短视频同样可正常截取；若终点超过视频总片长会自动截断并提示。
- 出厂默认参数：长边上限 **`480px`**（`--gif-width` 可在 `240–1920` 调整，横竖屏均按长边等比缩放并偶数对齐）、帧率 **`12 fps`**（`--gif-fps` 可在 `4–24` 调整）、体积上限 **`5 MB`**（`--gif-max-mb`，`0` 为不限制）。

### 3. 4×4 与自定义 `RxC` 动图拼图（`--generate-gif-grid`）

- 默认网格 **`4x4`**；通过 `--gif-grid RxC` 可自定义行列，严格约束 `1<=R<=6`、`1<=C<=6` 且 **`2<=R*C<=25`**（因 FFmpeg `xstack` 至少需要 2 路输入，显式拒绝 `1x1` 并提示改用单段动图）。
- 出厂默认参数：目标总宽 **`720px`**（竖屏自动约束网格最大高度 `960px` 且全尺寸严格偶数对齐）、帧率 **`8 fps`**、每格片段时长 **`2.0s`**（`--gif-clip-sec` 可在 `0.5–5.0` 调整）、体积上限 **`5 MB`**。
- **N 路独立快速寻帧**：每格使用输入前 `-ss` 快速定位（无需全片解码）；常规视频按避首尾公式 `t_i = (D - clip_dur) * i / (N + 1)` 采样；超短视频（`1.0s <= D < clip_dur * 2`）自动收缩单格时长并均分降级（仅 `< 1.0s` 或损坏视频报错）。
- **顶部 Header 复用**：默认无缝复用 PotPlayer 风格精简纯白顶部元数据栏（4 项核心字段：文件名 / 大小 / 分辨率 / 时长，大小仅展示人类可读单位）与右侧 Logo，顶栏采用 `0.50×` 紧凑半帧高偶数对齐并设 `84px` 可读下限且钳位 `<= cell_h`（例如 `2×2` 首轮 `100px`、`4×4` 首轮 `84px`，体积收敛缩图至 `cell_h=76/62px` 时自动回落为 `76/62px` 并按 `${grid_total_w}x${header_h}` 缓存键重绘顶栏）；可通过 `--gif-no-header`（仅关闭动图拼图 Header）或 `--no-header`（同时关闭静态与动图 Header）禁用。

### 4. GIF / WebP 编码与 3 轮确定性体积收敛

- **`gif`（默认）**：单命令流内分叉 2-pass `palettegen` + `paletteuse`（`-loop 0` 无限循环）。
- **`webp`（Animated WebP）**：`format=yuv420p` + `libwebp_anim -lossless 0 -compression_level 4 -loop 0 -an`（显式无限循环，需宿主机 FFmpeg 编译支持 `libwebp_anim`）。
- **3 轮体积自动收敛**：当 `--gif-max-mb > 0` 且首轮输出超限时，按确定性阶梯自动执行最多 **3 轮**压缩收敛（GIF 若检测到 `gifsicle` 会辅助执行 `-O3 --lossy=80` / `--lossy=100` 二次优化）；若 3 轮后仍超限则保留体积最小的版本并打印黄色提示。
- **上传精准控制**：`--upload-thumbs` 默认包含顶层 `gif/` 目录（等效 `--upload-include-gif`）；传入 **`--upload-exclude-gif`** 可仅上传静态缩略图并精准排除顶层 `gif/`（绝不误排 `detailed/` 下可能存在的同名 `gif/` 子目录）。

---

## 种子生成与防自包含

### 1. 任务目录优先级与输出策略

- **任务根目录优先级**：`CLI -d/--dir 或单位置参数 [PATH]` > `--use-cached-dir`（`LAST_SRC_DIR`）> 当前工作目录 `$PWD`。
- **种子输出模式（`TORRENT_DIR_MODE`）**：
  - 默认 `follow_src`：目录模式输出至当前任务目录本身，单文件模式输出至该文件的父目录；
  - 传入 `-t / --torrent-dir` 或在 `choose_dir` 按 `t` 指定目录后切换为 `fixed` 固定输出模式；可随时用 `--torrent-dir-auto` 或 `t` → `auto` 切回跟随。

### 2. 3 层防自包含竞争保护（`TORRENT_DIR == SRC_DIR`）

当种子输出目录等于或位于源目录子树内时，脚本自动启用 3 层防护，彻底杜绝种子将自身或临时产物打入包内：

1. **第 1 层（外部临时输出）**：严禁在源目录内创建 `.seeder_out.XXXXXX`，优先移至源目录父目录（要求父目录不为 `/` 且可写），否则自动回退至系统 `mktemp -d`。
2. **第 2 层（硬链接过滤暂存）**：检测到源目录内已存在目标 `*.torrent` 或残留 `.seeder_out.*` 时，通过硬链接过滤暂存源目录（近零磁盘与时间开销），精确排除 `.seeder_out.*`、`.seeder_stage.*` 与目标 `*.torrent`，同时严格尊重 `INCLUDE_THUMBS`（传 `--include-thumbs` 时完整保留 `thumbs/`）。
3. **第 3 层（安全原子发布）**：待 `mktorrent` 完全退出并确认输出非空后，同文件系统直接 `mv -f` 原子提交；跨文件系统先经目标目录隐藏临时文件复制再原子 `mv -f` 替换。

### 3. 特殊目录边界、单文件结构与 `.pending` 拦截

- **特殊目录边界**：根目录 `/` 拒绝作为做种源（交互模式警告不崩溃，CLI 返回 `1`）；`$HOME` 或超大目录进入交互主菜单不做全盘递归扫描；只读目录支持信息查询、`mediainfo` 及指定可写 `-t` 目录制种；符号链接目录内部自动规范化为物理绝对路径。
- **单文件种子结构**：不含缩略图（`INCLUDE_THUMBS=n` 或无缩略图目录）时直接生成标准单文件 `.torrent`；包含缩略图时在临时暂存目录将源文件与 `thumbs/`（若源文件名为 `thumbs` 则自动避让为 `thumbs_dir/`）打包为多文件种子，跨文件系统自动回退软链或复制。
- **私人/公开与未完成门禁**：默认私人种子（`-p`）、默认排除缩略图（`INCLUDE_THUMBS=n`）；若检测到未完成的 `.pending` 标记，制种将拒绝把残缺缩略图打入种子。

### 4. 分片大小与 `mktorrent 1.1` 版本差异

手动设置 `-l / --piece-length / --piece-size` 的校验范围为 **`14–30`** 之间的十进制整数（不含前导零）；**留空或 `-l auto` 为默认自动模式**（根据实际纳入种子的源数据体积——自动排除 `thumbs` / `thumbs_new`——在指数 `18–26` [`256KiB–64MiB`] 间自动优化，目标约 `20,000` 片）。

> [!NOTE]
> **关于 `mktorrent 1.1` 版本差异**：Debian/Ubuntu 等发行版自带的**标准 `mktorrent 1.1`** 实际仅支持分片指数 **`15–28`**（`32KiB–256MiB`）；仅部分**扩展分支版本**支持 **`14–30`**（`16KiB–1GiB`）。在标准 `mktorrent 1.1` 上手动指定 `14`、`29` 或 `30` 时，制种阶段会给出明确版本范围提示。

| 数值 | 分片大小 | 说明 |
|------|----------|------|
| 留空 / `auto`（默认） | 自动（`256KiB–64MiB`，指数 `18–26`） | **默认值**：按源数据体积自动优化，目标约 `20,000` 片 |
| 14 | `16KiB` | 扩展分支最小值（标准 `mktorrent 1.1` 不支持） |
| 15 | `32KiB` | 标准 `mktorrent 1.1` 最小值 |
| 18 | `256KiB` | 较小文件推荐（自动模式下限） |
| 20 | `1MiB` | 常见手动值（中等体积） |
| 22 | `4MiB` | 较大文件推荐 |
| 24 | `16MiB` | 大体积合集推荐 |
| 26 | `64MiB` | 超大体积推荐（自动模式上限） |
| 28 | `256MiB` | 标准 `mktorrent 1.1` 最大值 |
| 29–30 | `512MiB–1GiB` | 扩展分支最大值（标准 `mktorrent 1.1` 不支持） |

### 5. 公开种子（BT）自动获取最佳公开 Tracker 与磁力链接自动显示

`v1.0.11` 起，仅在 **BT 公开种子（`IS_PRIVATE="0"`，如传入 `-P`/`--public` 或在主菜单 `[7]` 设为 BT）** 制种且本地前置校验（源路径可读性、分片指数、`mktorrent` 与输出目录可写性）全部通过后，启用自动最佳公开 Tracker 获取与制种后磁力链接自动显示；**PT 私人种子（`IS_PRIVATE="1"`，默认）绝不询问/拉取公开 Tracker，也绝不显示磁力链接**。

- **交互式 `[7]` 持久化自动获取、S9 / S10 流程与非交互规则**：
  - **持久化自动获取（`AUTO_PUBLIC_TRACKER=1`）**：在主菜单 `[7] 种子与输出参数` 中先选 `BT (公开种子)`，随后可选择开启「制种时自动获取最新一条最佳公开 Tracker」——脚本立即联网预览当前第 1 条（离线时仅黄色提示非致命）并持久化 `AUTO_PUBLIC_TRACKER=1`、保留原 `TRACKER_URL` 且跳过手动输入；后续 BT 制种直接自动拉取最新 1 条最佳公开 Tracker，**无需再次交互询问**（主菜单状态栏显示 `Tracker: 自动(BT)`）。若 CLI 显式指定 `-a/--announce` 或切换为 PT（`-p` / 菜单 `[7]` 切回 PT），持久化的 `AUTO_PUBLIC_TRACKER=1` 会被安全忽略（切回 PT 时自动重置为 `0`）。
  - **S9（未开启 `AUTO_PUBLIC_TRACKER` 且未配置 Tracker）**：交互询问是否自动获取 1 条最佳公开 Tracker（`Y/n`，默认 `y`）；选 `y` 自动拉取并仅作用于本次制种，选 `n` 或遇 EOF（如 `</dev/null`）生成无 Tracker（纯 DHT）公开种子，输入非法则报错取消并返回 `1`。
  - **S10（未开启 `AUTO_PUBLIC_TRACKER` 且已配置或缓存 Tracker）**：
    - **S10a（疑似包含私有 PT Passkey）**：当缓存/配置的 `TRACKER_URL` 命中 `passkey=`、`authkey=`、`torrent_pass=`、`secret=`、`announce_key=`、`credential=` 或 `/passkey/`（不区分大小写）时，输出黄色安全警告并默认引导（`Y/n`，默认 `y`）忽略上述地址临时获取公开 Tracker；若选择 `n`、输入非法或遇 EOF，**严格失败关闭（返回 `1`）**，绝不将疑似私有 Passkey 写入公开种子与磁力链接。
    - **S10b（普通未命中私有特征的已配置 Tracker）**：询问是否临时替换为自动获取的公开 Tracker（`y/N`，默认 `n`）；回车/`n`/EOF 沿用已配置地址，选 `y` 临时替换，非法输入取消返回 `1`。
  - **CLI 与非交互（`-y` / `--yes`）**：传 `--auto-public-tracker` 自动获取公开 Tracker（忽略缓存；与 PT 默认/`-p` 及显式 `-a/--announce` 均前置报错互斥）；显式传入 `-a/--announce` 优先于持久化的 `AUTO_PUBLIC_TRACKER=1`；仅传 `-P -y`（未传 `--auto-public-tracker` 与 `-a`）时，若缓存中 `AUTO_PUBLIC_TRACKER=0` 则不发起意外外网请求（未设 Tracker 生成纯 DHT，缓存命中疑似私有 PT Passkey 则**严格失败关闭返回 `1`**），若缓存已持久化 `AUTO_PUBLIC_TRACKER=1` 则直接拉取最新公开 Tracker。
- **PT Passkey 隔离与配置缓存零污染**：
  - 自动获取的公开 Tracker URL 仅保存在局部变量 `effective_tracker` 中并通过参数透传给 `build_mktorrent_args`，**绝不修改全局 `TRACKER_URL`，也不向 `$XDG_CACHE_HOME/seeder_improved/config.conf` 覆写公开 Tracker 地址**（仅当用户在 `[7]` 主动开启自动获取时才保存布尔开关 `AUTO_PUBLIC_TRACKER=1`，原有 PT 私有 `TRACKER_URL` 配置完整保留）。
  - 生成无 Tracker（纯 DHT）公开种子时显式传空串并彻底省略 `mktorrent` 的 `-a` 参数（绝不回退读取全局 `TRACKER_URL`，也绝不传入畸形的 `-a ""`）。
- **单条严格过滤与 jsDelivr 镜像回退**：
  - 默认通过强制 HTTPS TLS 1.2+（连接超时 8s、总超时 15s，`curl` 优先、`wget` 回退）拉取 `https://raw.githubusercontent.com/ngosang/trackerslist/master/trackers_best.txt`；主源不可达或列表无有效条目时自动回退至 jsDelivr 镜像 `https://cdn.jsdelivr.net/gh/ngosang/trackerslist@master/trackers_best.txt`（通过 `SEEDER_PUBLIC_TRACKER_LIST_URL` 自定义非空主源时自动禁用内置回退，通过 `SEEDER_PUBLIC_TRACKER_FALLBACK_URL=""` 亦可显式禁用回退）。
  - 列表解析器严格剥离首行 UTF-8 BOM、`\r` 与首尾空白，跳过空行、`#` 注释、超长行（`>2048` 字节）、含内部空白或控制字符的行，以及含英文逗号 `,` 的行（防止被 `mktorrent -a` 拆分为多条 Tracker），仅白名单放行 `udp://`、`http://`、`https://` 并校验合法主机/端口（支持 IPv6），**严格只取第 1 条合法 Tracker**。
- **拉取失败降级策略**：
  - **交互模式**：原 Tracker 为空或命中疑似私有 Passkey（禁止回退原私有地址）时，询问是否降级生成无 Tracker（纯 DHT）公开种子或取消制种（默认 `n` 取消）；原 Tracker 为普通公开地址时，提供 `[1=生成无 Tracker（纯 DHT）公开种子 / 2=回退使用原配置 Tracker / 0=取消制种，默认0]`。
  - **CLI `--auto-public-tracker` 或非交互 `-y` + `AUTO_PUBLIC_TRACKER=1` 模式**：默认**严格失败关闭（退出码 `1`）**；附加 `--allow-trackerless-fallback` 或设置 `SEEDER_ALLOW_TRACKERLESS_FALLBACK=1` 时，自动降级为无 Tracker（纯 DHT）公开种子并继续（返回 `0`）。若宿主机老旧版本 `mktorrent` 不支持省略 `-a`，失败诊断会明确提示原因。
- **三级二进制安全磁力链接（Magnet URI）与 `InfoHash` 自动显示 + BEP 27 防线**：
  - 仅在 BT 公开种子原子发布 `.torrent` 成功并清除实时进度条（`progress_ui_clear`）后立即计算，并在 `progress_ui_summary` 汇总内（分隔线与交互暂停前，避免返回主菜单清屏吞掉输出）输出 `Tracker`、40 位小写十六进制 `InfoHash` 与**独立无缩进无 ANSI 转义码的整行** `magnet:?xt=urn:btih:...`（`dn=` 优先取 `info.name.utf-8` 回退 `info.name` 并执行 RFC 3986 编码，`tr=` 合并 `announce` 与 `announce-list` 保序去重；纯 DHT 种子不输出 `&tr=`），便于终端三击复制或 `grep '^magnet:?xt=urn:btih:'` 直接提取。
  - **三级零新增依赖互斥引擎**（二进制安全免疫 `info.pieces` 中的 `\x00` 空字节与非 UTF-8 字节）：
    1. **Tier 1（首选 `python3`）**：仅用 Python 3 标准库（`hashlib` + `memoryview` 零拷贝 + `urllib.parse`）单遍严格解析 Bencode 原始字节切片；
    2. **Tier 2（无 `python3` 时自动回退 `perl`）**：以 `:raw` 纯字节模式解析，优先 **Tier 2a**（`Digest::SHA` 零子进程）；缺少 `Digest::SHA` 时自动走 **Tier 2b**（原始 `info` 字节切片落入安全托管的临时文件，依次交由 `sha1sum` / `shasum -a 1` / `openssl dgst -sha1` 计算 SHA-1 并即时删除临时文件，杜绝管道死锁）；
    3. **Tier 3（优雅跳过）**：环境既无 `python3` 也无可用 `perl`（或 `perl` 缺 `Digest::SHA` 且系统无上述三类 SHA-1 工具）时返回 `127`，输出友好跳过提示，**不阻断制种且退出码保持 `0`**。
  - **BEP 27 `info.private == 1` 纵深守卫**：底层 `extract_torrent_magnet` 独立校验种子 Bencode 字典中的 `info.private == 1`，命中即拒绝输出并返回退出码 `2`（且 Tier 1 返回 `2` 或 `1` 时绝不降级重试 Perl），与上层 `IS_PRIVATE="1"` 隔离形成双重防泄保护。

---

## 文件上传与在线自更新

### 1. 临时上传服务与 25 MiB 自动分卷（`--upload-thumbs`）

- **服务与短链**：默认上传至临时文件分享服务 `https://pb.o1o.zip`（可通过 `SEEDER_UPLOAD_URL` 自定义 HTTPS 端点，强制 HTTPS TLS 1.2+），文件保存时间 **10 分钟**；采用 96-bit 高熵随机十六进制前缀（`<24位随机十六进制>_<安全文件名>`）生成短链。
- **缩略图与动图打包**：分别统计静态缩略图与顶层 `gif/` 动图子目录（含 GIF 与 WebP）的文件数量与体积，自动排除 `.pending` 目录，使用 `7z` 极限压缩；若压缩包超过 **25 MiB**，自动重新打包为 **25 MB**（`25,000,000` 字节）分卷并逐个上传。
- **动图排除控制**：
  - 交互模式下若存在 `gif/` 文件，展示分类统计并询问是否一并打包上传（默认 `y`，超 25 MiB 提示会触发分卷）；
  - CLI 模式下默认包含 `gif/`（等效 `--upload-include-gif`）；传入 **`--upload-exclude-gif`** 时，在统计及首次压缩 / 超 25 MiB 二次分卷压缩两处 `7z` 调用中均精准排除顶层 `gif/` 目录。

### 2. 种子文件上传与 Passkey 隐私防护（`--upload-torrent`）

直接上传单个 `.torrent` 文件（不支持分卷压缩；超过 25 MiB 会警告并确认）。

> [!WARNING]
> **私有种子 Passkey 泄露风险**：私有 PT `.torrent` 种子通常包含个人明文 Passkey。上传 `.torrent` 前脚本会明确提示风险：
> - 交互模式下必须手动输入 `y`/`yes` 确认（默认 `n`）；
> - 非交互模式下，**仅传 `-y` / `--yes` 会被拒绝**，必须显式传入 `--allow-public-upload` 或设置环境变量 `SEEDER_ALLOW_PUBLIC_UPLOAD=1`。

### 3. 安全在线自更新（`--update`）、自动 SHA-256 校验与短域名回退

- **默认 GitHub Releases 更新源与自动失败关闭 SHA-256 校验**：
  - `v1.0.9` 起，默认更新源 `GITHUB_RAW_URL` 指向官方 GitHub Releases 最新稳定产物 `https://github.com/Lord2333/seeder_improved/releases/latest/download/seeder_improved.sh`，并默认自动将 `GITHUB_SHA256_URL` 指向配套校验文件 `https://github.com/Lord2333/seeder_improved/releases/latest/download/seeder_improved.sh.sha256`。
  - 底层 `download_file` 在 `curl` 中强制启用 `--proto '=https' --proto-redir '=https' --tlsv1.2`（`wget` 兼容启用 `--https-only`），确保 GitHub Releases 302 跳转至对象存储（`objects.githubusercontent.com`）全程仅允许 HTTPS 重定向，杜绝协议降级。
  - 官方常规升级时自动下载并比对 `.sha256`（**不再触发「未提供远程 SHA-256」二次确认提示**），且严格执行**失败关闭**策略：远程 `.sha256` 不可达（如 404/网络失败）、格式异常或哈希不匹配时立即拒绝更新，**`-y` / `--yes` 无法绕过校验失败**。
- **自定义源与 SHA-256 覆盖规则**：
  - 当用户自定义 `SEEDER_GITHUB_RAW_URL` 且未设置 `SEEDER_GITHUB_SHA256_URL` 时，脚本自动将默认的 `GITHUB_SHA256_URL` 置空，避免拿自定义脚本误与上游官方 Release `.sha256` 比对产生假错配；
  - 显式设置 `SEEDER_GITHUB_SHA256_URL=""` 可手动关闭远程 `.sha256` 拉取（此时将进入未提供远程 SHA-256 的显式确认流程）；
  - 设置 `SEEDER_TRUSTED_UPDATE_SHA256`（64 位十六进制摘要）具有最高优先级，直接按该固定可信哈希校验而不拉取远程 `.sha256` 文件（同样严格失败关闭）。
- **脚本与校验文件的短域名自动回退规则**：
  - 仅当用户未显式设置 `SEEDER_GITHUB_RAW_URL` 且 `SEEDER_SHORT_DOMAIN_URL` 非空（默认 `https://si.j8.pics`）时，主更新源下载失败才自动回退尝试 `${SEEDER_SHORT_DOMAIN_URL%/}/seeder_improved.sh`；
  - 若上述脚本下载已回退至短域名镜像，且主 `GITHUB_SHA256_URL` 拉取失败、且用户未显式设置 `SEEDER_GITHUB_SHA256_URL`，`verify_remote_checksum` 会继续尝试 `${SEEDER_SHORT_DOMAIN_URL%/}/seeder_improved.sh.sha256` 完成校验；若回退 `.sha256` 同样不可达或哈希不匹配，依旧严格失败关闭并拒绝更新。
  - 显式指定 `SEEDER_GITHUB_RAW_URL` 或设置 `SEEDER_SHORT_DOMAIN_URL=""` 会严格禁用脚本及校验文件的短域名回退；显式设置 `SEEDER_GITHUB_SHA256_URL` 会禁用校验文件的短域名回退。
- **在线临时启动模式下的更新协同**：
  - 若本机尚未安装真实的 `seeder` 命令（第三方同名 `foreign` 程序会被严格忽略，绝不覆写）：清晰提示当前已通过短域名运行最新版本，**绝不覆写 `/tmp` 临时副本**，引导返回主菜单按 `[12]` 安装或启动时附加 `--install`；
  - 若本机已安装真实 `seeder` 命令（优先命中 `$PATH` 中可执行的真实 `seeder`，其次依次匹配在 `$PATH` 内的用户级/系统级及其他真实副本）：提取该已安装目标的版本号与远程版本进行反对称 SemVer 比较，允许定向备份并原子更新本机已安装命令，完成后不重启至 `/tmp` 临时路径。
- **写权限前置校验（`NEW-005`）**：只读目标（如系统级 `/usr/local/bin/seeder` 在普通用户下）或只读所在目录会在创建任何 `.backup.*` 文件之前立即拦截并提示手工执行 `sudo` 更新命令，绝不静默调用 `sudo`，也不残留冗余备份文件。
- **校验与原子替换**：下载后强制执行 `bash -n` 语法校验，解析符号链接真实目标并原子替换；交互更新菜单中的手动下载与更新日志指引同步指向 GitHub Releases 最新页（`releases/latest`）、`.sha256` 校验文件及 `CHANGELOG.md`；本地安装/脚本直启模式下完成后可保留原启动方式重启。
- **维护者自动发布流程（`.github/workflows/release.yml`）**：仓库维护者在同步版本号并推送 `vX.Y.Z` 标签（`push.tags: ['v*']`）或通过 GitHub Actions 手动触发 `workflow_dispatch`（可选填写 `tag`，留空默认解析为 `v<SCRIPT_VERSION>`）后，工作流（仅使用官方 `actions/checkout@v4` 与内置 `gh` CLI，权限最小化为 `contents: write`）会自动执行 `bash -n seeder_improved.sh` 语法检查、校验 `SCRIPT_VERSION` 与标签严格一致、生成并验证 GNU 格式 `seeder_improved.sh.sha256`、从 `CHANGELOG.md` 提取对应版本说明（缺失时回退 `--generate-notes`），并幂等发布或覆盖更新 GitHub Release 产物（`seeder_improved.sh` 与 `seeder_improved.sh.sha256`）且核验资产非空。

---

## 命令行完整参考

### 1. 执行顺序与 7 步固定流水线

1. **信息早退**（不读写缓存、不触发依赖检测）：`-h` / `--help` → `-v` / `--version`
2. **命令管理早退**（跳过缓存、解析安装选项后早于依赖检测退出）：`--install` / `install` 或 `--uninstall` / `uninstall`
3. **7 步常规动作流水线**（单次命令可组合多个动作，按以下固定顺序依次执行，任一步失败立即中止并返回非零退出码）：
   `--update` → `--generate-thumbnails` → `--generate-gif` → `--generate-gif-grid` → `--generate-torrent` → `--upload-thumbs` → `--upload-torrent`
4. **仅传配置参数（无动作标志）**：加载配置后进入交互式主菜单。

### 2. 全量 CLI 参数参考表

> 与 `seeder_improved.sh`（v1.0.11）`parse_arguments` 全部 57 个长选项、9 个短选项、2 个子命令及位置参数 100% 一致。

#### 目录与路径选项

| 参数 | 说明 | 示例 |
|------|------|------|
| `[PATH]` | 单位置参数：设置任务目录或单个视频文件（等价于 `-d PATH`，与 `-d` 互斥；目录名为 `install`/`uninstall` 请用 `./install` 或 `-d install`） | `seeder /path/to/videos` |
| `-d, --dir PATH` | 设置待做种的源目录或单个文件路径（支持 `~` 展开，不支持根目录 `/`；省略时默认当前工作目录 `$PWD`） | `-d /path/to/videos` |
| `--use-cached-dir` | 显式使用缓存中的上次任务目录（`LAST_SRC_DIR`）替代默认 `$PWD` | `--use-cached-dir` |
| `-t, --torrent-dir DIR` | 设置固定的 `.torrent` 种子文件存放目录（支持 `~` 展开；默认跟随当前任务目录） | `-t /path/to/torrents` |
| `--torrent-dir-auto` | 将种子输出重置为跟随当前任务目录（单文件模式跟随其父目录） | `--torrent-dir-auto` |

#### 种子与静态缩略图选项

| 参数 | 说明 | 示例 |
|------|------|------|
| `-a, --announce URL` | 设置 Tracker Announce 地址（与 `--auto-public-tracker` 互斥） | `-a http://tracker.example.com/announce` |
| `-l, --piece-length, --piece-size SIZE\|auto` | 设置分片大小指数（`14–30` 十进制整数，不含前导零；标准 `mktorrent 1.1` 支持 `15–28`，扩展分支支持 `14–30`）或 `auto` 恢复自动优化（默认 `18–26`，目标约 20,000 片） | `-l 20` 或 `-l auto` |
| `-p, --private` | 设置为 PT 私人种子（默认） | `-p` |
| `-P, --public` | 设置为 BT 公开种子（制种支持自动获取最佳公开 Tracker 与制种后自动显示磁力链接） | `-P` |
| `--auto-public-tracker` | BT 公开制种自动获取 1 条最佳公开 Tracker（需配合 `-P`/`--public`，与 `-p`/默认 PT 及 `-a`/`--announce` 均冲突报错；忽略且不修改磁盘缓存中的 `TRACKER_URL`） | `--auto-public-tracker` |
| `--allow-trackerless-fallback` | 配合 `--auto-public-tracker`：公开 Tracker 列表拉取或解析失败时降级生成无 Tracker（纯 DHT）公开种子并继续（替代默认失败关闭退出码 `1`） | `--allow-trackerless-fallback` |
| `--progress` | 开启制种与作图实时进度条（默认） | `--progress` |
| `--no-progress` | 关闭实时进度条 | `--no-progress` |
| `--include-thumbs` | 制种时包含缩略图目录（非交互指定） | `--include-thumbs` |
| `--exclude-thumbs` | 制种时排除缩略图目录（非交互指定） | `--exclude-thumbs` |
| `--thumb-mode MODE` | 非交互指定静态缩略图模式：`combined`、`detailed`、`both`（也支持 `all` 或 `1`/`2`/`3`） | `--thumb-mode detailed` |

#### 拼图样式与 Logo 选项（顶部信息栏采用紧凑半帧高 0.50×，带可读最小高度下限）

| 参数 | 说明 | 示例 |
|------|------|------|
| `--logo PATH` | 指定拼图右侧 Logo 路径（支持 PNG/WebP/JPG/SVG，支持 `~` 展开；传 `builtin` 强制内置矢量 SVG；传 `none` 禁用；未指定时若用户自行放置 `~/.config/seeder_improved/logo.png` 则优先采用，否则默认启用内置矢量 SVG 且零落盘） | `--logo ~/logo.png` |
| `--no-logo` | 本次运行禁用拼图右侧 Logo（含内置矢量 Logo 与用户自定义 Logo） | `--no-logo` |
| `--header-note TEXT` | **`[已弃用]`** 向后兼容保留并忽略，顶部信息栏不再渲染备注行（单视频仅显示文件名/大小/分辨率/时长，合并图仅显示目录/视频数/总大小）；传入时仍校验参数非空且不含换行符，并向 stderr 输出黄色弃用警告，不中断退出码也不写入配置 | *（已弃用，不推荐使用）* |
| `--no-header` | 禁用静态与动图拼图的顶部留白信息栏（仅输出纯网格） | `--no-header` |
| `--timestamp-pos POS` | 设置拼图单格时间戳位置：`bottom-center`（默认）、`bottom-right`、`off` | `--timestamp-pos bottom-right` |
| `--thumb-width PX` | 设置静态 4×4 详图目标画布宽度（`960–4096` 偶数，默认 `2048`；实际画布宽度按单格偶数像素向下对齐至不超过该值，如默认 `2048px` 在 4 列布局下产出 `2042px`） | `--thumb-width 2048` |

#### 动图制作与上传过滤选项

| 参数 | 说明 | 示例 |
|------|------|------|
| `--gif-video PATH` | 指定单段动图或单视频动图拼图的目标视频文件（支持相对当前任务目录或绝对路径） | `--gif-video movie.mp4` |
| `--gif-start TIME` | 单段动图起始时间（纯秒数、`MM:SS(.ms)` 或 `HH:MM:SS(.ms)`，默认 `0`） | `--gif-start 00:15` |
| `--gif-end TIME` | 单段动图结束时间（与 `--gif-duration` 互斥） | `--gif-end 00:20` |
| `--gif-duration SEC` | 单段动图截取时长秒数（默认 `5`，与 `--gif-end` 互斥） | `--gif-duration 6` |
| `--gif-format gif\|webp` | 动图输出格式（默认 `gif`；GIF 与 WebP 均统一存放在 `$THUMBS_DIR/gif/` 下） | `--gif-format webp` |
| `--gif-fps N` | 动图帧率（`4–24` 整数；单段默认 `12`，动图拼图默认 `8`） | `--gif-fps 12` |
| `--gif-width PX` | 宽度像素（`240–1920` 整数；单段动图长边上限默认 `480`，动图拼图目标总宽默认 `720`） | `--gif-width 720` |
| `--gif-max-mb N` | 单张动图目标体积上限 MB（默认 `5`，支持小数如 `4.5`，`0` 为不限制，超限自动最多 3 轮收敛） | `--gif-max-mb 4.5` |
| `--gif-grid RxC` | 动图拼图行列数（默认 `4x4`，约束 `1<=R<=6`、`1<=C<=6` 且 `2<=R*C<=25`，明确拒绝 `1x1`） | `--gif-grid 3x3` |
| `--gif-clip-sec SEC` | 动图拼图每格片段时长（`0.5–5.0` 秒，默认 `2.0`） | `--gif-clip-sec 2.0` |
| `--gif-no-header` | 仅关闭动图拼图的顶部 PotPlayer 元数据栏与 Logo | `--gif-no-header` |
| `--upload-exclude-gif` | `upload_thumbs` 打包上传时精准排除顶层 `gif/` 动图子目录（不误排 `detailed/` 下同名子目录） | `--upload-exclude-gif` |
| `--upload-include-gif` | `upload_thumbs` 打包上传时包含顶层 `gif/` 动图子目录（CLI 模式默认行为） | `--upload-include-gif` |

#### 运行、缓存与流水线动作选项

| 参数 | 说明 | 示例 |
|------|------|------|
| `-y, --yes` | 非交互模式下自动确认常规提示（**不**自动放行 `.torrent` 公开上传，**不**绕过 SHA-256 校验失败，亦**不**放行缓存中疑似含私有 PT Passkey 的地址写入 BT 公开种子） | `-y` |
| `--allow-public-upload` | 允许在非交互模式下将 `.torrent` 上传至公开暂存服务 | `--allow-public-upload` |
| `--no-cache` | 本次运行不读取也不写入配置缓存 | `--no-cache` |
| `--save-config` | 将当前命令行配置写入持久化缓存（默认一次性 CLI 不覆盖缓存；写入失败返回退出码 `1`） | `--save-config` |
| `--generate-thumbnails` | 动作：生成静态视频缩略图（合并 / 4×4 详图） | `--generate-thumbnails` |
| `--generate-gif` | 动作：生成单段精彩动图（配合 `--gif-video` 或 `-d <单个视频>`） | `--generate-gif` |
| `--generate-gif-grid` | 动作：生成 4×4（或自定义 `RxC`）动图拼图（目录模式批量生成，单文件模式生成单个） | `--generate-gif-grid` |
| `--generate-torrent` | 动作：生成 `.torrent` 种子文件 | `--generate-torrent` |
| `--upload-thumbs` | 动作：上传缩略图文件夹（自动 `7z` 极限压缩，超 25 MiB 自动 25 MB 分卷） | `--upload-thumbs` |
| `--upload-torrent` | 动作：上传 `.torrent` 种子文件 | `--upload-torrent` |
| `--update` | 动作：检查 GitHub Releases 最新版本并在线更新（默认自动强制校验 `.sha256`；主源失败时按规则自动回退短域名镜像；临时启动时定向更新本机已安装 `seeder`） | `--update` |

#### 全局命令安装、卸载与信息选项

| 参数 | 说明 | 示例 |
|------|------|------|
| `--install`（或首参 `install`） | 注册全局 `seeder` 命令（跳过缓存、早于依赖检测执行；普通用户默认 `~/.local/bin/seeder`，`root` 未显式指定作用域/目录/`XDG_BIN_HOME` 时自动选用 `/usr/local/bin/seeder`） | `seeder --install` |
| `--uninstall`（或首参 `uninstall`） | 卸载全局 `seeder` 命令（跳过缓存、早于依赖检测执行） | `seeder --uninstall` |
| `--install-scope user\|system` | 设置安装/卸载作用域（默认 `user`；`root` 未显式指定时 `--install` 自动选用 `system`） | `--install-scope system` |
| `--user` | `--install-scope user` 简写 | `--user` |
| `--system` | `--install-scope system` 简写 | `--system` |
| `--install-mode copy\|symlink` | 设置安装方式：`copy` 复制（默认）或 `symlink` 软链（在线临时启动模式下禁止 `symlink`） | `--install-mode symlink` |
| `--install-dir DIR` | 自定义全局命令安装目录（覆盖默认 `~/.local/bin` 或 `/usr/local/bin`） | `--install-dir ~/bin` |
| `--install-name NAME` | 自定义全局命令名称（默认 `seeder`，字母/数字开头，含字母/数字/`._-`，最长 64 字符） | `--install-name pt-seeder` |
| `--purge-data` | 仅配合 `--uninstall` 使用：确认后一并清理 XDG 配置与缓存目录 | `--uninstall --purge-data` |
| `-v, --version` | 显示版本、启动模式、真实脚本路径、`seeder` 注册状态与 XDG 路径（不读写缓存、不阻塞） | `-v` |
| `-h, --help` | 显示完整帮助信息（不读写缓存、不阻塞） | `-h` |

### 3. 多场景命令示例

```bash
# 0. 短域名在线临时启动（不写盘）或直接拉取并安装全局 seeder 命令
bash <(curl -sL si.j8.pics)
bash <(curl -sL si.j8.pics) --install

# 1. 进入发布目录后直接对当前目录 ($PWD) 制种（默认输出至当前目录，内置 3 层防自包含）
cd /path/to/videos
seeder -a http://tracker.example.com/announce --generate-torrent

# 2. 对单个视频文件生成私人种子并显示进度
seeder /path/to/movie.mkv -a http://tracker.example.com/announce --private --progress --generate-torrent

# 3. 制作 BT 公开种子并自动获取 1 条最佳公开 Tracker（制种完成后自动显示 InfoHash 与磁力链接，不污染缓存中的 PT Tracker）
seeder -d /path/to/videos -P --auto-public-tracker --generate-torrent
# 拉取失败时如需自动降级为无 Tracker（纯 DHT）公开种子继续制种：
seeder -d /path/to/videos -P --auto-public-tracker --allow-trackerless-fallback --generate-torrent

# 4. 若目标目录字面名为 install，使用 ./install 或 -d install 消歧
seeder ./install --generate-thumbnails --thumb-mode detailed

# 5. 兼容 v1.0.4 习惯：复用缓存目录并恢复自动分片优化
seeder --use-cached-dir -l auto --generate-torrent

# 6. 生成 PotPlayer 风格静态 4×4 缩略图（紧凑半帧高 0.50× 顶栏 + 内置矢量 Logo + 右下时间戳 + 2048px 目标宽）
seeder /path/to/videos --generate-thumbnails --thumb-mode detailed \
  --logo builtin --timestamp-pos bottom-right --thumb-width 2048

# 7. 制作单段精彩动图（GIF：起点+时长；WebP：起点~终点）
seeder -d /path/to/videos --generate-gif --gif-video movie.mp4 \
  --gif-start 00:15 --gif-duration 5 --gif-format gif --gif-width 480 --gif-fps 12 --gif-max-mb 5
seeder /path/to/movie.mp4 --generate-gif --gif-start 01:02 --gif-end 01:08 --gif-format webp

# 8. 批量制作 4×4（或自定义 3×3）动图拼图
seeder /path/to/videos --generate-gif-grid --gif-grid 4x4 --gif-clip-sec 2.0 --gif-format gif
seeder /path/to/videos --generate-gif-grid --gif-grid 3x3 --gif-format webp --gif-no-header

# 9. 完整一站式流水线（静态图 + 动图拼图 + 排除缩略图制种 + 仅上传静态图排除 gif/）
seeder --no-cache /path/to/videos -a http://tracker.example.com/announce \
  --generate-thumbnails --thumb-mode both \
  --generate-gif-grid --gif-format gif \
  --generate-torrent --exclude-thumbs \
  --upload-thumbs --upload-exclude-gif

# 10. 非交互上传种子文件（必须显式传入 --allow-public-upload 确认 Passkey 风险）
seeder /path/to/videos -t /path/to/torrents --upload-torrent --allow-public-upload

# 11. 在线自更新（默认从 GitHub Releases 下载并自动强制校验 SHA-256；也可显式固定 64 位可信哈希）
seeder --update
SEEDER_TRUSTED_UPDATE_SHA256="<64位十六进制SHA256>" seeder --update
```

---

## 配置缓存与环境变量

### 1. XDG 持久化路径规范

| 资产类型 | 默认路径 | 权限 | 说明 |
|----------|----------|------|------|
| 用户级全局命令（默认） | `${XDG_BIN_HOME:-${HOME}/.local/bin}/seeder` | `0755`（或软链） | 免 `sudo` |
| 系统级全局命令（可选） | `/usr/local/bin/seeder` | `0755`（或软链） | 需写权限或手工 `sudo` |
| 可选用户自定义覆写 Logo | `${XDG_CONFIG_HOME:-${HOME}/.config}/seeder_improved/logo.png` | 用户自管 | **可选**；脚本绝不自动创建或写入，未放置时默认启用内置 SVG 矢量 Logo |
| 配置缓存文件 | `${XDG_CACHE_HOME:-${HOME}/.cache}/seeder_improved/config.conf` | 目录 `0700`，文件 `0600` | 拒绝软链与非当前属主/组可写 |
| 持久中文字体缓存 | `${XDG_CACHE_HOME:-${HOME}/.cache}/seeder_improved/fonts/LXGWWenKai-Regular.ttf` | 目录 `0700` | 无系统中文字体时按需单次下载并持久复用（`libass` `:fontsdir=.` 与 `drawtext` 共用，绝不残留至 `$THUMBS_DIR`） |

### 2. 全部 21 项持久化配置键（`config.conf`）

- 交互式菜单修改配置后自动保存（除非传入 `--no-cache`）；一次性 CLI 运行默认不覆盖缓存，需显式传入 `--save-config`（保存失败返回非零退出码 `1`）；所有配置值均严格拦截换行符注入。
- 向下兼容读取旧版配置键 `SRC_DIR` 并映射至 `LAST_SRC_DIR`；旧版配置缓存中遗留的已弃用键 `HEADER_CUSTOM_TEXT` 在加载时静默忽略，保存时不再写入。

| # | 配置键 | 默认值 | 说明 |
|---|--------|--------|------|
| 1 | `LAST_SRC_DIR` | `""` | 最近一次任务根目录（供 `--use-cached-dir` 与历史切换使用；兼容读取旧键 `SRC_DIR`） |
| 2 | `RECENT_DIR_1` | `""` | 最近历史任务目录 #1（FIFO 去重队列最新项） |
| 3 | `RECENT_DIR_2` | `""` | 最近历史任务目录 #2 |
| 4 | `RECENT_DIR_3` | `""` | 最近历史任务目录 #3 |
| 5 | `RECENT_DIR_4` | `""` | 最近历史任务目录 #4 |
| 6 | `RECENT_DIR_5` | `""` | 最近历史任务目录 #5 |
| 7 | `TORRENT_DIR_MODE` | `follow_src` | 种子输出模式：`follow_src`（跟随任务目录）或 `fixed`（固定目录） |
| 8 | `TORRENT_DIR` | `""` | 仅在 `TORRENT_DIR_MODE=fixed` 时生效的固定种子目录 |
| 9 | `TRACKER_URL` | `""` | Tracker Announce URL |
| 10 | `PIECE_SIZE` | `""`（自动） | 分片大小指数（`14–30` 或留空自动优化） |
| 11 | `IS_PRIVATE` | `1` | 种子类型（`1`=PT 私人种子，`0`=BT 公开种子） |
| 12 | `AUTO_PUBLIC_TRACKER` | `0` | BT 公开种子制种时是否自动获取最新 1 条最佳公开 Tracker（`1`=开启，由 `[7]` 开启并跳过制种重复询问；`0`=关闭；PT 私人模式或显式 `-a` 时忽略） |
| 13 | `SHOW_PROGRESS` | `1` | 是否显示制种与作图实时进度条（`1`=开启，`0`=关闭） |
| 14 | `INCLUDE_THUMBS` | `n` | 制种是否包含缩略图目录（`y`/`n`） |
| 15 | `LOGO_PATH` | `""` | 自定义 Logo 路径（`""`=默认启用内置矢量 SVG，若用户自放 `logo.png` 则优先；`builtin:svg`=强制内置 SVG；`none`=永久关闭） |
| 16 | `TIMESTAMP_POS` | `bottom-center` | 拼图单格时间戳位置（`bottom-center` / `bottom-right` / `off`） |
| 17 | `THUMB_CANVAS_WIDTH` | `2048` | 静态 4×4 详图目标画布宽度（`960–4096` 偶数；实际画布宽度按单格偶数像素向下对齐至不超过该值，如 `2048px` 对应 `2042px`） |
| 18 | `GIF_FORMAT` | `gif` | 动图默认输出格式（`gif` / `webp`） |
| 19 | `GIF_MAX_MB` | `5` | 单张动图默认体积上限 MB（`0` 表示不限制） |
| 20 | `GIF_GRID_SPEC` | `4x4` | 动图拼图默认网格行列（`1<=R,C<=6` 且 `2<=R*C<=25`） |
| 21 | `GIF_CLIP_SEC` | `2.0` | 动图拼图默认每格片段时长（`0.5–5.0` 秒） |

### 3. 全部 21 项环境变量（`SEEDER_*` 与 `XDG_*`）

| # | 环境变量 | 默认值 / 行为 | 说明 |
|---|----------|---------------|------|
| 1 | `SEEDER_GITHUB_RAW_URL` | 官方 GitHub Releases 最新 `seeder_improved.sh` 直链 | 自定义 `--update` 远程脚本下载直链（必须为 `https://`）；**显式设置后将禁用短域名镜像自动回退**，且若未同时设置 `SEEDER_GITHUB_SHA256_URL` 会自动清空默认的上游 `.sha256` 地址 |
| 2 | `SEEDER_GITHUB_REPO_URL` | 官方 GitHub 仓库地址 | 自定义展示的 GitHub 项目地址 |
| 3 | `SEEDER_GITHUB_SHA256_URL` | 官方 GitHub Releases 最新 `seeder_improved.sh.sha256` 直链（未自定义 `SEEDER_GITHUB_RAW_URL` 时自动启用） | 指定远程 `.sha256` 校验文件 HTTPS 地址，非空时严格失败关闭（下载或校验失败即拒绝更新）；自定义 `SEEDER_GITHUB_RAW_URL` 且未设置本变量时自动清空；**显式设为空串 `""` 可手动禁用远程 `.sha256` 拉取**；显式指定自定义地址时会禁用校验文件的短域名回退 |
| 4 | `SEEDER_TRUSTED_UPDATE_SHA256` | 未设置 | 直接固定本地受信任的目标脚本 64 位十六进制 SHA-256 校验值（最高优先级，不依赖远程 `.sha256` 文件，严格失败关闭） |
| 5 | `SEEDER_SHORT_DOMAIN_URL` | `https://si.j8.pics` | 短域名镜像根地址；未自定义 `SEEDER_GITHUB_RAW_URL` 且主源下载失败时自动回退至 `${SEEDER_SHORT_DOMAIN_URL%/}/seeder_improved.sh`（若主 `.sha256` 同时拉取失败且未显式设置 `SEEDER_GITHUB_SHA256_URL`，进一步尝试 `${SEEDER_SHORT_DOMAIN_URL%/}/seeder_improved.sh.sha256`，仍严格失败关闭）；**显式设为空串 `""` 可禁用回退** |
| 6 | `SEEDER_EPHEMERAL_LAUNCH` | `0` | 设为 `1` 时启用在线临时启动模式（由短域名引导脚本自动注入）：显示临时启动徽标、隐藏/禁止 `symlink` 安装、装完支持无缝 `exec` 切换本地、更新时仅定向更新本机已安装 `seeder` 且不覆盖 `/tmp` 副本 |
| 7 | `SEEDER_LAUNCH_ORIGIN` | 未设置 | 仅在 `SEEDER_EPHEMERAL_LAUNCH=1` 时生效，标识临时启动来源地址（如 `https://si.j8.pics`），用于主菜单徽标、版本信息及提权命令提示 |
| 8 | `SEEDER_EPHEMERAL_TMPDIR` | 未设置 | 由短域名引导脚本（`web/src/bootstrap.js`）在全部 3 个启动分支自动透传的临时沙盒目录路径（`${TMPDIR:-/tmp}/seeder_run.XXXXXX`）；在临时启动下安装 `seeder` 并确认无缝 `exec` 切换本地时，交接给新进程经安全校验后立即回收，避免临时目录滞留至会话结束 |
| 9 | `SEEDER_UPLOAD_URL` | `https://pb.o1o.zip` | 自定义临时文件上传服务地址（必须为 `https://`） |
| 10 | `SEEDER_ALLOW_PUBLIC_UPLOAD` | `0` | 设为 `1` 时允许非交互模式上传 `.torrent` 至公开暂存服务（等效 `--allow-public-upload`） |
| 11 | `SEEDER_LOGO_PATH` | 未设置 | 指定拼图右侧 Logo 路径（优先级高于 `config.conf`，低于 `--logo` / `--no-logo`；支持 `builtin` / `none`） |
| 12 | `SEEDER_FONT_PATH` | 未设置 | 手动指定顶部信息栏完整 CJK+ASCII 字体文件路径（支持 `.ttf`/`.otf`/`.ttc`/`.otc`，同时生效于 `libass` `:fontsdir=.` 与 `drawtext` 回退；严格拒绝缺失 ASCII 的 `*DroidSansFallback*`） |
| 13 | `SEEDER_FONT_DOWNLOAD_URL` | `https://github.com/lxgw/LxgwWenKai/releases/download/v1.520/LXGWWenKai-Regular.ttf` | 自定义无系统中文字体时的缓存字体 HTTPS 下载地址（必须为 `https://`，仅在系统无中文字体且 XDG 缓存未命中时按需下载至 `$XDG_CACHE_HOME/seeder_improved/fonts/LXGWWenKai-Regular.ttf`）；**显式设为空串 `""` 可禁用自动下载**（无缓存时优雅降级为英文 ASCII 标签） |
| 14 | `SEEDER_DISABLE_ASS` | `0` | 设为 `1` 时强制跳过 Header **文字**的 `libass` 滤镜并走 Level 2 `drawtext` 回退引擎（不影响内置 SVG 在有 `libass` 时的矢量直渲） |
| 15 | `SEEDER_DISABLE_ASS_SVG` | `0` | 设为 `1` 时强制跳过内置/纯几何 SVG 的 `libass` Tier 2 矢量渲染，便于测试无 `libass` 环境下的 Tier 3 优雅降级 |
| 16 | `XDG_BIN_HOME` | `${HOME}/.local/bin` | 自定义用户级 `--install` 默认命令安装目录（显式设置时优先于 `root` 智能默认系统级规则） |
| 17 | `XDG_CONFIG_HOME` | `${HOME}/.config` | 自定义用户配置根目录（脚本仅只读探测可选自定义覆写 `$XDG_CONFIG_HOME/seeder_improved/logo.png`，绝不自动写入 Logo 文件） |
| 18 | `XDG_CACHE_HOME` | `${HOME}/.cache` | 自定义缓存根目录（配置文件与持久字体分别位于 `$XDG_CACHE_HOME/seeder_improved/config.conf` 与 `fonts/`） |
| 19 | `SEEDER_PUBLIC_TRACKER_LIST_URL` | `https://raw.githubusercontent.com/ngosang/trackerslist/master/trackers_best.txt` | 公开种子（BT）自动获取最佳公开 Tracker 的 HTTPS 列表主源（必须为 `https://`）；**显式设置为自定义非空 HTTPS 地址时自动禁用内置默认镜像回退**（便于本地 HTTPS Mock 测试或自建镜像） |
| 20 | `SEEDER_PUBLIC_TRACKER_FALLBACK_URL` | `https://cdn.jsdelivr.net/gh/ngosang/trackerslist@master/trackers_best.txt` | 主源拉取或解析失败时的 HTTPS 镜像回退地址（仅在未自定义 `SEEDER_PUBLIC_TRACKER_LIST_URL` 时启用）；**显式设为空串 `""` 可禁用回退** |
| 21 | `SEEDER_ALLOW_TRACKERLESS_FALLBACK` | `0` | 设为 `1` 时等效 CLI `--allow-trackerless-fallback`：当 `--auto-public-tracker` 拉取最佳公开 Tracker 失败时，允许降级生成无 Tracker（纯 DHT）公开种子并继续（默认 `0` 为严格失败关闭） |

> 附注：
> - 内部交接与测试辅助变量：`SEEDER_CLEANUP_EPHEMERAL_DIR` 为在线临时启动 `exec` 切换本地时的内部一次性清理交接变量（新进程启动后立即安全校验清理并 `unset`）；`SEEDER_PACMAN_SYNC_DIR` 默认 `/var/lib/pacman/sync`，仅用于判断 Arch `pacman` 是否需先同步索引及测试注入。
> - 短域名 `si.j8.pics` 返回的轻量引导脚本（`web/src/bootstrap.js`）另支持 `SEEDER_BOOTSTRAP_PRIMARY_URL` 与 `SEEDER_BOOTSTRAP_FALLBACK_URL`，可供本地测试或自托管场景覆盖主/备主脚本下载地址。

---

## 目录结构

默认配置下（用户级安装 + `TORRENT_DIR` 跟随当前任务目录），XDG 资产、目录模式与单文件模式的产物结构如下：

```text
~/.local/bin/
└── seeder                                      # 全局命令入口（默认用户级复制安装）

~/.config/seeder_improved/
└── logo.png                                    # （可选，用户自行放置覆盖；脚本绝不自动创建，未放时默认启用内置 SVG 矢量 Logo）

~/.cache/seeder_improved/
├── config.conf                                 # 用户私有配置缓存（0600）
└── fonts/
    └── LXGWWenKai-Regular.ttf                  # 按需单次下载并持久复用的中文字体缓存

{视频目录}/                                     # 目录模式（默认当前目录 $PWD 或 -d / [PATH]）
├── video1.mp4
├── video1.mkv
├── {视频目录}.torrent                          # 生成的种子文件（默认跟随当前目录，3 层防自包含；可用 -t 固定他处）
└── thumbs/                                     # 缩略图与动图根目录（默认不加入种子）
    ├── combined_thumbnails.jpg                 # 合并缩略图（含顶部 Header + 右侧 Logo）
    ├── detailed/                               # 4×4 静态详细缩略图（保留完整文件名+扩展名）
    │   ├── video1.mp4_4x4_thumb.jpg
    │   └── video1.mkv_4x4_thumb.jpg
    └── gif/                                    # 动图统一子目录（GIF 与 WebP 均存放于此）
        ├── clips/                              # 单段精彩动图
        │   ├── video1.mp4_00m15s_5s.gif
        │   └── video1.mkv_01m02s_6s.webp
        └── grid/                               # 4×4（或自定义 RxC）动图拼图
            ├── video1.mp4_4x4_anim.gif
            └── video1.mkv_4x4_anim.webp

{单文件父目录}/                                 # 单文件模式（如 seeder /path/to/movie.mkv）
├── movie.mkv
├── movie.torrent                               # 单文件模式种子（默认跟随源文件父目录）
└── thumbs_movie.mkv/                           # 单文件隔离缩略图与动图目录（同目录多单文件互不覆盖）
    ├── combined_thumbnails.jpg
    ├── detailed/
    │   └── movie.mkv_4x4_thumb.jpg
    └── gif/
        ├── clips/
        │   └── movie.mkv_00m15s_5s.gif
        └── grid/
            └── movie.mkv_4x4_anim.gif
```

---

## 安全机制与常见问题

### 1. 安全机制与重要提醒

1. **Tracker 要求与 PT/BT 隔离**：PT 私人种子（默认）必须设置有效的 Tracker Announce URL；BT 公开种子（`-P`/`--public`）支持制种时自动获取 1 条最佳公开 Tracker 或生成无 Tracker（纯 DHT）公开种子，且单次获取的公开 Tracker 绝不覆盖持久化配置缓存中的 PT `TRACKER_URL`。
2. **私有种子 Passkey 防护**：私有 `.torrent` 含有个人 Passkey，避免在不可信网络传播；非交互上传 `.torrent` 必须显式传入 `--allow-public-upload` 或 `SEEDER_ALLOW_PUBLIC_UPLOAD=1`（仅 `-y` 会被拒绝）；在 BT 公开模式下若缓存中残留疑似含私有 Passkey 的 `TRACKER_URL`，交互模式弹出黄色警示并在拒绝/EOF 时失败关闭，非交互 `-y` 直接失败关闭；PT 私人种子绝不展示磁力链接，且底层内置 BEP 27 `info.private == 1` 二次拒出守卫。
3. **零静默提权**：系统级安装（`--system`）、只读系统副本更新（`sudo seeder --update`）绝不静默调用 `sudo`；主菜单 `[11]` 一键安装依赖通过唯一门禁 `run_pkg_manager_cmd` 强制预览全部命令并经用户显式输入 `y` 确认（默认 `n`）方可提权，且 macOS `brew` 严禁 `sudo` 并拒绝以 `root` 运行。
4. **缓存与沙盒安全**：缓存目录强制 `0700`、缓存文件强制 `0600`，拒绝软链及非当前用户属主/组可写路径；所有临时沙盒、公开 Tracker 列表临时文件、Perl Tier 2b `info` 切片临时文件与内置矢量 Logo 渲染中间文件退出时自动清理，绝不落盘用户系统目录。
5. **网络传输、完整性校验与磁盘空间**：上传、在线自更新、公开 Tracker 列表拉取（含 jsDelivr 回退，连接超时 8s / 总超时 15s）及首次下载字体缓存均强制 HTTPS TLS 1.2+ 且设有超时（`curl` 启用 `--proto '=https' --proto-redir '=https'` 杜绝重定向降级），官方 `--update` 默认启用失败关闭的 GitHub Releases SHA-256 自动校验；临时分享文件仅保存 10 分钟；请确保临时目录具备足够空间存放静态/动态拼图及 `7z` 分卷包。

### 2. 常见问题（FAQ）

1. **安装后输入 `seeder` 提示 `command not found`？**
   非 `root` 用户若 `~/.local/bin` 不在 `$PATH`，在交互菜单 `[12]` 安装完成后可确认自动幂等写入对应 Shell 配置文件（`~/.bashrc` / `~/.zshrc` / `~/.config/fish/config.fish` / `~/.profile`），退出后执行 `source` 或重开终端即可生效；`root` 用户默认推荐直接安装至系统级 `/usr/local/bin/seeder`，开箱即可命中 `$PATH`。
2. **升级到 v1.0.5 后旧脚本不带 `-d` 找不到上次目录？**
   v1.0.5 统一默认以 `$PWD` 为任务根目录；旧自动化脚本只需补充 `--use-cached-dir` 即可恢复读取上次缓存目录（`LAST_SRC_DIR`，兼容旧键 `SRC_DIR`）。
3. **目标目录正好叫 `install` 或 `uninstall` 怎么办？**
   仅裸首参 `install` / `uninstall` 会触发命令管理；使用 `seeder ./install`、绝对路径或 `seeder -d install` 即可正常作为任务路径处理。
4. **生成 WebP 动图提示不支持 `libwebp_anim`？**
   当前宿主机 `ffmpeg` 编译未启用 `libwebp_anim`，请使用默认 `--gif-format gif` 或升级完整版 `ffmpeg`。
5. **手动指定 `-l 14` / `29` / `30` 制种失败？**
   标准 `mktorrent 1.1` 仅支持 `15–28`（`32KiB–256MiB`），请改用 `15–28` 范围内的指数或 `-l auto`。
6. **外部自定义 `.svg` Logo 未显示并出现黄色告警？**
   内置纯几何矢量渲染引擎（Tier 2）支持纯几何 `<rect>` / `<path>` SVG；若自定义 `.svg` 包含 `<text>`、滤镜或渐变等复杂特性，请安装任意 Tier 1 光栅化工具（如 `rsvg-convert`）或先导出为 32-bit RGBA 透明背景 PNG。
7. **依赖工具未安装或 RHEL 系无法打包上传？**
   可在主菜单按 **`[11]` 一键安装依赖**（支持 `apt-get`/`dnf`/`yum`/`pacman`/`apk`/`brew` 按「必要/全部」安装，RHEL/Fedora 自动按 `p7zip p7zip-plugins` → `7zip` 回退）；若手动安装，CentOS / RHEL / Rocky / AlmaLinux / Fedora 请务必同时安装 `p7zip` 与 `p7zip-plugins`。
8. **上传失败如何排查？**
   检查网络连接、是否已安装 `curl` 与 `7z`、传入 `--upload-exclude-gif` 后是否仍有静态图可供打包，以及上传 `.torrent` 时是否已手动确认隐私提示或传入 `--allow-public-upload`。
9. **为什么通过 `bash <(curl -sL si.j8.pics)` 启动时无法使用 `symlink` 软链安装？**
   短域名临时启动会在 `/tmp/seeder_run.*` 创建临时副本并在退出时自动销毁，若创建软链会导致退出后立刻悬空失效；菜单 `[12]` 在临时启动下已直接隐藏软链选项，请使用默认复制模式安装，装完后可直接选择无缝 `exec` 切换运行本地 `seeder`（或执行 `bash <(curl -sL si.j8.pics) --install`）。
10. **如何关闭在线更新的短域名镜像自动回退？**
    在执行 `--update` 时传入 `SEEDER_SHORT_DOMAIN_URL=""`（如 `SEEDER_SHORT_DOMAIN_URL="" seeder --update`），或显式指定 `SEEDER_GITHUB_RAW_URL`，脚本即仅使用指定主源而不会回退。
11. **Ubuntu 22.04（`ffmpeg` / `ffprobe 4.4.2`）支持情况，以及动图拼图报 `ffprobe` 探测错误如何排查？**
    `v1.0.8` 全面兼容 **FFmpeg 4.4+ 至 8.x**（包括 Ubuntu 22.04 LTS 官方软件源内置的 `4.4.2`）：主视频流探测使用跨版本通用的 `ffprobe -show_streams`（单次流头解析，不依赖 FFmpeg 5.0+ 的 `stream_side_data`，亦不会在 4.x 下触发全文件逐包扫描），可正常生成动图拼图并准确解析静态 4×4 详图分辨率与旋转元数据。同时，动图拼图失败明细（交互按 `d` 查看或非交互输出至 `stderr`）会自动区分三类探测结果：
    - 提示 **`ffprobe 探测参数不兼容（请检查 FFmpeg 版本）: ...`**：说明宿主机 `ffprobe` 版本过旧或参数受限，建议升级至 FFmpeg 4.4+；
    - 提示 **`无法读取有效视频流（可能损坏或纯音频）`**（无附加探测错误）：通常为合法的纯音频文件（不含视频流）；
    - 提示 **`无法读取有效视频流（可能损坏或纯音频）: <具体报错>`**：通常为损坏或封装异常的媒体文件，可根据冒号后的 `ffprobe` 诊断信息进一步定位。
12. **极简 Linux 服务器（如 Ubuntu 22.04）未安装中文字体时，顶部信息栏会显示 `□□□` 方框或降级成英文标签？**
    `v1.0.10` 起，`libass` 渲染前会先检测系统是否具备中文字体（优先 `fc-list ':lang=zh'`，无 `fc-list` 时扫描常见字体目录）：
    - **已装有系统中文字体**：直接使用系统字体零下载渲染中文；
    - **无系统中文字体且可联网**：自动单次下载并持久化缓存 `LXGWWenKai-Regular.ttf` 至 `${XDG_CACHE_HOME:-~/.cache}/seeder_improved/fonts/`，随后通过 `libass` `:fontsdir=.` 渲染清晰中文（后续离线也可永久复用，且绝不在 `$THUMBS_DIR` 残留字体文件）；若网络需走镜像可配置 `SEEDER_FONT_DOWNLOAD_URL`；
    - **无系统中文字体且完全离线（或设置 `SEEDER_FONT_DOWNLOAD_URL=""`）**：自动优雅降级为英文 ASCII 标签（`File` / `Size` / `Resolution` / `Duration`）并输出一次性黄色提示，避免渲染 `□□□` 乱码；如需恢复中文显示，可安装系统字体（如 `sudo apt install -y fonts-wqy-zenhei` 或 `fonts-noto-cjk`）、联网运行一次完成字体缓存，或通过 `SEEDER_FONT_PATH=/path/to/font.ttf` 手动指定本地中文字体。
13. **为什么 PT 私人种子制种完成后不自动显示磁力链接（Magnet URI）？**
    出于 PT 站规与账号安全双重考量：
    - 绝大多数私有 PT 站严格禁止通过 DHT / PEX / Magnet 磁力链接分发种子；
    - 私有 PT 种子的 `announce` 内含用户个人敏感 `Passkey`，在终端直接打印携带 `&tr=` 的磁力链接极易在截屏、录屏、远程协作或日志采集中导致 Passkey 泄露与账号封禁；
    - 脚本在 `IS_PRIVATE="1"`（PT 默认模式）下既不会询问/附加公开 Tracker，也不会计算或显示磁力链接，且底层 `extract_torrent_magnet` 额外校验 Bencode `info.private == 1`（BEP 27），命中即返回退出码 `2` 拒绝输出。仅当明确切换为 BT 公开种子（`-P` / `--public` 或主菜单 `[7]` 设为 BT）时才会自动展示 `InfoHash` 与磁力链接。
14. **服务器未安装 `python3` 时，BT 公开种子制种后还能自动生成并显示磁力链接吗？**
    可以。脚本坚持**零新增强制依赖**，磁力链接计算采用三级二进制安全互斥引擎（避免纯 Bash 变量因 `.torrent` `info.pieces` 中的 `\x00` 空字节截断/丢失而算错 InfoHash）：
    - **Tier 1（首选 `python3`）**：仅使用 Python 3 标准库（`hashlib` + `memoryview` + `urllib.parse`）严格解析 Bencode 并计算 `InfoHash` 与 RFC 3986 编码的 Magnet URI；
    - **Tier 2（无 `python3` 自动回退 `perl`）**：以 `:raw` 纯字节模式解析，优先走 **Tier 2a**（内置 `Digest::SHA` 零子进程）；若极简发行版（如部分 RHEL/Rocky/Alma 容器）缺少 `perl-Digest-SHA`，自动切换 **Tier 2b**（将原始 `info` 字节切片写入安全托管的临时文件，依次调用 `sha1sum`、`shasum -a 1` 或 `openssl dgst -sha1` 计算 SHA-1 并即时清理临时文件，结果与 Tier 1 逐字节一致且无管道死锁）；
    - **Tier 3（均不可用时优雅降级）**：当环境同时缺少 `python3` 与可用 `perl`（或 `perl` 缺失 `Digest::SHA` 且系统无 `sha1sum`/`shasum`/`openssl`）时返回 `127`，在制种汇总中输出非阻塞跳过提示，`.torrent` 文件正常生成且退出码仍为 `0`。

---

[← 返回项目主页 (README.md)](README.md)
