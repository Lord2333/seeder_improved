# Seeder Improved 使用手册 (v1.0.5)

[← 返回项目主页 (README.md)](README.md)

本手册为 **Seeder Improved v1.0.5** 的完整工程使用参考，涵盖安装注册、各发行版依赖配置、交互式工作流、PotPlayer 风格静态缩略图与内置矢量 Logo、GIF / WebP 动图制作、3 层防自包含制种、分卷上传、安全自更新，以及与 `seeder_improved.sh` 源码 100% 同步的全量 CLI 参数、配置键与环境变量参考。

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

### 1. 下载脚本与完整性校验

从官方 GitHub 仓库下载主脚本并设置执行权限：

```bash
curl -fsSL -o seeder_improved.sh https://raw.githubusercontent.com/Lord2333/seeder_improved/main/seeder_improved.sh
chmod +x seeder_improved.sh
```

建议在首次运行前核对 SHA-256 校验和，并与发布页或已知可信哈希比对：

```bash
# Linux
sha256sum seeder_improved.sh

# macOS
shasum -a 256 seeder_improved.sh
```

> 使用 `--update` 在线自更新时，可通过 `SEEDER_TRUSTED_UPDATE_SHA256` 或 `SEEDER_GITHUB_SHA256_URL` 启用强制 SHA-256 校验（详见 [文件上传与在线自更新](#文件上传与在线自更新) 与 [配置缓存与环境变量](#配置缓存与环境变量)）。

### 2. 注册与卸载全局 `seeder` 命令

`--install` / `--uninstall` 会跳过配置缓存并在依赖检测前执行退出，即使全新环境尚未安装 `ffmpeg` / `mktorrent` 也可先完成命令注册或卸载。

```bash
# 1) 用户级默认安装（推荐，免 sudo；默认复制模式安装到 ~/.local/bin/seeder）
./seeder_improved.sh --install
# 或使用简写首参：
./seeder_improved.sh install

# 2) 开发模式软链安装（指向当前仓库真实脚本，git pull 后实时生效）
./seeder_improved.sh --install --install-mode symlink

# 3) 系统级安装（安装到 /usr/local/bin/seeder；脚本绝不静默调用 sudo，无写权限时会打印手工命令）
sudo bash ./seeder_improved.sh --install --system

# 4) 自定义安装目录或命令名称
./seeder_improved.sh --install --install-dir "$HOME/bin" --install-name myseeder

# 5) 卸载全局命令（默认保留 ~/.config/seeder_improved/ 与 ~/.cache/seeder_improved/ 中的配置与 Logo）
seeder --uninstall
# 如需卸载并清理 XDG 配置与缓存目录（交互确认或配合 -y）：
seeder --uninstall --purge-data
```

### 3. 安装模式、安全保护与 `PATH` 配置

- **复制模式（`copy`，默认）vs 软链模式（`symlink`）**：终端用户推荐使用默认 `copy` 模式（原子写入 `0755` 独立可执行副本，移动或删除原下载文件不影响 `seeder` 运行，且用户级副本可直接执行 `seeder --update` 自更新）；仓库开发者可选 `symlink` 模式（若删除源脚本会产生悬空软链）。
- **第三方同名防覆写保护**：安装或卸载前会严格校验目标文件的本脚本归属指纹（`#!/bin/bash` + `SCRIPT_APP_ID="seeder_improved"`，兼容旧版 v1.0.4）；若目标路径已存在非本脚本的第三方 `seeder` 文件或软链，脚本将严格拒绝覆盖或删除并返回退出码 `1`。
- **`PATH` 检测与精准指引**：若安装目录（如 `~/.local/bin`）不在当前 `$PATH` 中，安装完成后会依据 `$SHELL`（`bash` → `~/.bashrc`、`zsh` → `~/.zshrc`、`fish` → `fish_add_path`、其他 → `~/.profile`）打印精确配置命令，**绝不静默修改**用户的 Shell 配置文件。
- **双启动模式与 XDG 解耦**：支持通过注册后的 `seeder` 命令启动（`命令启动`）或直接运行 `./seeder_improved.sh`（`脚本直启`）。两者均自动解析真实物理脚本路径，且所有配置、缓存、字体均统一存放在 XDG 用户目录中，绝不向脚本所在目录写入任务产物或配置。

### 4. 默认 `$PWD` 规则与 v1.0.4 → v1.0.5 迁移兼容

- **默认任务目录统一为 `$PWD`**：无论通过 `seeder` 命令启动还是 `./seeder_improved.sh` 脚本直启，未传 `-d` 或位置参数 `[PATH]` 时均统一以当前工作目录 `$PWD` 为任务根目录，不再自动覆盖为上次缓存目录。
- **旧脚本平滑兼容（`--use-cached-dir`）**：如果历史自动化脚本依赖 v1.0.4“省略 `-d` 时自动读取缓存目录”的行为，只需补充 **`--use-cached-dir`** 标志即可恢复读取 `LAST_SRC_DIR`（并向下兼容读取旧版缓存键 `SRC_DIR`）。
- **位置参数与首参消歧**：支持直接传入单个位置参数 `seeder [PATH]`（等价于 `-d PATH`，与 `-d` 互斥，最多 1 个）。仅当首个参数为裸字面量 `install` 或 `uninstall` 时才作为命令管理子命令解析；若当前目录下恰好存在名为 `install` 或 `uninstall` 的目录或文件，请使用 **`./install`**、绝对路径或 **`-d install`** 即可按任务路径处理。

---

## 依赖说明

v1.0.5 采用**三层依赖策略**，静态拼图、动图制作与顶部 Header / 内置矢量 SVG Logo 合成 100% 基于原生 `ffmpeg` + `ffprobe`，**不引入** `ImageMagick` 或 `Python Pillow` 作为强制依赖。

### 1. 三层依赖清单

1. **核心必需工具（启动检测并计入缺失，功能入口强校验）**
   - `ffmpeg`：视频截图、Header/Logo 合成、静态拼图与 GIF / Animated WebP 动图编码
   - `ffprobe`：视频时长、分辨率、DAR、帧率、音视频编码等流信息探测（通常随 `ffmpeg` 一并安装）
   - `mktorrent`：种子文件生成
2. **常用可选工具（功能级按需校验，未安装不阻塞交互主菜单进入）**
   - `mediainfo`：获取最大视频详细媒体信息时必需
   - `curl`：文件上传、在线检查更新与按需首次下载中文字体时必需
   - `7z`：压缩及分卷上传缩略图文件夹时必需（Debian/Ubuntu 由 `p7zip-full` 提供；CentOS/RHEL/Rocky/AlmaLinux/Fedora 需同时安装 `p7zip` 与 `p7zip-plugins`）
3. **静默增强工具（运行时静默探测，缺失不告警、优雅降级）**
   - `gifsicle`：GIF 体积超限时辅助执行二次无损/微损压缩优化（`-O3 --lossy=80` / `--lossy=100`）
   - `fc-list`：`drawtext` 回退渲染及单格时间戳字体探测时自动扫描系统完整字体
   - `rsvg-convert` / `inkscape` / `magick` / `convert` / `cairosvg`：可选的外部 SVG 光栅化加速器（Tier 1）；未安装时，内置默认 SVG 矢量 Logo 与兼容的纯几何 SVG 自动通过内置纯 POSIX `awk` + FFmpeg `libass` 矢量直渲引擎（Tier 2）零依赖渲染，仅当用户显式传入含 `<text>`/滤镜/渐变等复杂特性的外部 `.svg` 时需要外部工具

### 2. 支持的系统与安装命令

支持 Ubuntu / Debian、CentOS / RHEL / Rocky Linux / AlmaLinux / Fedora、Arch Linux、macOS（兼容系统默认 Bash 3.2+）及其他常见 Linux / 类 Unix 发行版。

> 注：`ffprobe` 通常随 `ffmpeg` 一并安装；`gifsicle` 为可选增强工具，可按需安装。

```bash
# Ubuntu / Debian
sudo apt update
sudo apt install ffmpeg mktorrent mediainfo p7zip-full curl
# （可选增强）GIF 超限二次压缩优化
sudo apt install gifsicle

# CentOS / RHEL / Rocky Linux / AlmaLinux（需启用 EPEL / RPM Fusion 等软件源）
sudo yum install ffmpeg mktorrent mediainfo p7zip p7zip-plugins curl

# Fedora / 新版 RHEL / Rocky Linux (dnf)
sudo dnf install ffmpeg mktorrent mediainfo p7zip p7zip-plugins curl

# Arch Linux（extra 官方仓库；7zip 提供 7z 命令）
sudo pacman -S ffmpeg mktorrent mediainfo 7zip curl
# （可选增强）
sudo pacman -S gifsicle

# macOS (Homebrew)
brew install ffmpeg mktorrent mediainfo p7zip curl
# （可选增强）
brew install gifsicle
```

---

## 交互式使用

### 1. 启动方式

进入任意发布目录直接启动，默认以当前工作目录（`$PWD`）作为任务根目录，且种子输出默认跟随该目录：

```bash
cd /path/to/your/release_folder
seeder
# 或直接运行脚本：
/path/to/seeder_improved.sh
```

### 2. 主菜单上下文状态栏与菜单结构

- **主菜单顶部上下文状态栏**：常驻显示当前启动模式（`命令启动` / `脚本直启`）、任务目录与类型（目录 / 单文件）、种子输出路径（跟随 / 固定）、Tracker 摘要与 Logo 生效状态（默认内置矢量 Logo / 自定义覆写 / 已禁用）。若在根目录 `/` 启动会给出友好切换提示而不崩溃；在 `$HOME` 启动不执行全盘递归扫描，秒级渲染。
- **主菜单完整层级**：
  - `1. 基础设置（目录/种子/Logo/动图/安装）`
    - `1. 选择任务目录/种子输出目录`
    - `2. 设置种子相关信息`（Tracker 地址、分片大小指数留空/`auto` 或 `14–30`、私人/公开种子类型 `y`/`yes`/`n`/`no` 回车保持原值）
    - `3. 设置进度显示选项`（开启/关闭详细进度显示，默认开启）
    - `4. 拼图样式与 Logo 设置`（`LOGO_PATH` 留空恢复默认内置 SVG / `builtin` 强制内置 / `none` 永久关闭、自定义顶部附注文字、单格时间戳位置 `bottom-center`/`bottom-right`/`off`、静态 4×4 画布宽 `960–4096` 偶数默认 `2048`）
    - `5. 动图默认参数设置`（默认格式 `gif`/`webp`、体积上限 MB、动图拼图网格 `RxC`、每格时长 `0.5–5.0s`，支持一键恢复 OD-01 出厂默认参数）
    - `6. 安装/卸载 seeder 全局命令`（查看启动模式与注册状态，支持用户级/系统级复制或软链安装及安全卸载）
    - `7. 显示当前设置`（集中展示路径、种子输出模式、Tracker、分片、Logo 生效状态、Header/时间戳/画布宽及动图默认参数）
    - `8. 清除配置缓存`（删除磁盘 `config.conf` 并立即将当前会话全部配置重置为出厂默认值）
  - `2. 生成种子文件`
  - `3. 快捷功能（缩略图/动图/上传/MediaInfo）`
    - `1. 生成静态视频缩略图`（合并缩略图 / 4×4 详细缩略图 / 两者都生成）
    - `2. 制作视频动图（单段精彩动图 / 4×4 动图拼图）`
      - `1. 制作单段精彩动图`
      - `2. 制作 4×4 动图拼图（单个视频）`
      - `3. 批量制作目录 4×4 动图拼图`
      - `4. 动图默认参数设置`
    - `3. 上传文件`（上传缩略图文件夹含自动压缩/分卷及 `gif/` 确认，或上传 `.torrent` 种子文件）
    - `4. 获取体积最大视频的 mediainfo`（目录模式自动跳过缩略图目录扫描最大体积视频，单文件模式直接输出该视频 `mediainfo`）
  - `4. 切换任务目录 / 点选单个视频`（一级直达 `choose_dir` 路径切换与视频编号点选）
  - `5. 检查更新`（检查 GitHub 最新版本并可选在线更新）
  - `6. 显示版本信息`（查看版本号、启动模式、真实脚本路径、`seeder` 注册状态、XDG 目录及系统信息）

### 3. 目录切换（`choose_dir`）快捷指令与视频点选器

在 TTY 终端下自动启用 `read -e`（支持 **Tab 路径补全**），并支持以下单键快捷指令：

| 快捷指令 | 功能 |
|----------|------|
| `.` | 快速切换到当前终端工作目录（`$PWD`） |
| `..` | 快速切换到当前目录的上级目录 |
| `h` | 从最近 5 条历史任务目录中编号选择 |
| `v` | 调用当前目录视频编号点选器锁定单个视频文件（自动跳过 `$THUMBS_DIR`；超过 30 个视频自动支持关键字过滤与分页） |
| `t` | 单独设置固定种子输出目录，或输入 `auto` 切回跟随任务目录 |

---

## 静态缩略图与内置 Logo

支持的视频格式（不区分大小写）：`mp4`、`avi`、`mkv`、`mov`、`wmv`、`flv`、`webm`、`m4v`、`3gp`、`ts`。

### 1. PotPlayer 风格统一顶部 Header

静态 4×4 详图、合并缩略图以及 4×4 动图拼图全部复用统一 `render_header_strip` + `vstack` 渲染管线：

- **独立纯白顶部留白 Header（`#FFFFFF`）**：展示扩展 `ffprobe` 元数据——文件名、文件大小与千分位精确字节数、分辨率 + 约分 DAR + fps、音视频解码器、精确 `HH:MM:SS` 时长，以及可选 `--header-note` 自定义附注行；采用**深色实心抗锯齿字（`#1A1A1A`）**并加粗标签，第 1 帧视频画面零遮挡。
- **CJK 感知折行与防重叠**：结合右侧 Logo 占用宽度精确计算文本安全区，超长文件名与附注按全角/半角自动折为最多 2 行并尾部 `...` 截断，叠加硬裁切边界，数学上杜绝文字穿透或覆盖右侧 Logo。
- **二级文字渲染引擎与 XDG 持久字体缓存**：
  - **Level 1（首选 `libass`）**：检测到 FFmpeg 支持 `ass` 滤镜时优先通过 `.ass` 渲染，利用 fontconfig per-glyph 回退确保中英数字与特殊符号零方框（自动安全转义 `\`、`{`、`}`）；
  - **Level 2（回退 `drawtext`）**：无 `ass` 滤镜或设置 `SEEDER_DISABLE_ASS=1` 时自动回退至 `drawtext`，严格屏蔽缺失 ASCII 字形的 `*DroidSansFallback*`，按 `SEEDER_FONT_PATH` → 系统完整 CJK+ASCII 字体 → 持久 XDG 字体缓存 `${XDG_CACHE_HOME:-~/.cache}/seeder_improved/fonts/LXGWWenKai-Regular.ttf` 顺序加载（离线且无完整中文字体时优雅降级为英文 ASCII 标签），**绝不在 `$THUMBS_DIR` 残留 `.ttf` 字体文件**。

### 2. 两种静态缩略图模式与目录隔离

- **存放目录**：目录模式存放于 `{源目录}/thumbs/`；单文件模式按完整文件名隔离存放于 `{源文件父目录}/thumbs_{源文件完整文件名}/`，同目录多单文件互不覆盖。
- **合并缩略图（`combined` / `1`）**：为每个时长 `>= 10` 秒的视频截取中间帧自适应网格拼接，顶部统一 Header 显示目录/文件名、视频数、总大小、可选附注与右侧 Logo，输出 `combined_thumbnails.jpg`。
- **详细 4×4 缩略图（`detailed` / `2`）**：为每个时长 `>= 10` 秒的视频按避首尾公式 `D * i / 17` 抽取 16 帧，配 1px 暗框、白色格距与半透明暗底衬单格时间戳（`--timestamp-pos`，默认 `bottom-center`，可选 `bottom-right` 或 `off`）；默认目标画布总宽 **`2048px`**（可通过 `--thumb-width` 在 `960–4096` 偶数间调整，竖屏内置最大高度保护防止分辨率爆炸），保留完整源文件名与扩展名输出至 `detailed/{相对路径含扩展名}_4x4_thumb.jpg`。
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
  - **配色与清晰度**：Header 为纯白 `#FFFFFF` 底色，主体建议使用深色或高饱和品牌色（相对白底对比度 `≥ 4.5:1`），笔画在 `512px` 母版上建议 `≥ 8px`，确保在 `720px` 动图拼图（渲染高约 `40–75px`）与 `2048–4096px` 静态详图（渲染高约 `130–240px`）下均清晰锐利。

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
- **顶部 Header 复用**：默认无缝复用 PotPlayer 风格纯白顶部元数据栏与右侧 Logo，可通过 `--gif-no-header`（仅关闭动图拼图 Header）或 `--no-header`（同时关闭静态与动图 Header）禁用。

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

### 3. 安全在线自更新（`--update`）

- 使用严格反对称 SemVer 版本比较检查 GitHub 最新版本；
- **写权限前置校验**：只读目标（如系统级 `/usr/local/bin/seeder` 在普通用户下）会立即提示手工执行 `sudo seeder --update`，绝不静默调用 `sudo` 也不残留 `.backup.*` 备份文件；
- **校验与原子替换**：下载后强制执行 `bash -n` 语法校验，解析符号链接真实目标并原子替换，完成后保留原启动模式（命令/脚本）重启；
- **可选强制 SHA-256 完整性校验**：配置 `SEEDER_TRUSTED_UPDATE_SHA256`（本地 64 位十六进制哈希）或 `SEEDER_GITHUB_SHA256_URL`（远程 `.sha256` HTTPS 地址）后严格失败关闭——下载或校验失败立即中止更新，且 **`-y` / `--yes` 无法绕过校验失败**。

---

## 命令行完整参考

### 1. 执行顺序与 7 步固定流水线

1. **信息早退**（不读写缓存、不触发依赖检测）：`-h` / `--help` → `-v` / `--version`
2. **命令管理早退**（跳过缓存、解析安装选项后早于依赖检测退出）：`--install` / `install` 或 `--uninstall` / `uninstall`
3. **7 步常规动作流水线**（单次命令可组合多个动作，按以下固定顺序依次执行，任一步失败立即中止并返回非零退出码）：
   `--update` → `--generate-thumbnails` → `--generate-gif` → `--generate-gif-grid` → `--generate-torrent` → `--upload-thumbs` → `--upload-torrent`
4. **仅传配置参数（无动作标志）**：加载配置后进入交互式主菜单。

### 2. 全量 CLI 参数参考表

> 与 `seeder_improved.sh`（v1.0.5）`parse_arguments` 全部 55 个长选项、9 个短选项、2 个子命令及位置参数 100% 一致。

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
| `-a, --announce URL` | 设置 Tracker Announce 地址 | `-a http://tracker.example.com/announce` |
| `-l, --piece-length, --piece-size SIZE\|auto` | 设置分片大小指数（`14–30` 十进制整数，不含前导零；标准 `mktorrent 1.1` 支持 `15–28`，扩展分支支持 `14–30`）或 `auto` 恢复自动优化（默认 `18–26`，目标约 20,000 片） | `-l 20` 或 `-l auto` |
| `-p, --private` | 设置为私人种子（默认） | `-p` |
| `-P, --public` | 设置为公开种子 | `-P` |
| `--progress` | 开启进度显示（默认） | `--progress` |
| `--no-progress` | 关闭进度显示 | `--no-progress` |
| `--include-thumbs` | 制种时包含缩略图目录（非交互指定） | `--include-thumbs` |
| `--exclude-thumbs` | 制种时排除缩略图目录（非交互指定） | `--exclude-thumbs` |
| `--thumb-mode MODE` | 非交互指定静态缩略图模式：`combined`、`detailed`、`both`（也支持 `all` 或 `1`/`2`/`3`） | `--thumb-mode detailed` |

#### 拼图样式与 Logo 选项（PotPlayer 风格 Header）

| 参数 | 说明 | 示例 |
|------|------|------|
| `--logo PATH` | 指定拼图右侧 Logo 路径（支持 PNG/WebP/JPG/SVG，支持 `~` 展开；传 `builtin` 强制内置矢量 SVG；传 `none` 禁用；未指定时若用户自行放置 `~/.config/seeder_improved/logo.png` 则优先采用，否则默认启用内置矢量 SVG 且零落盘） | `--logo ~/logo.png` |
| `--no-logo` | 本次运行禁用拼图右侧 Logo（含内置矢量 Logo 与用户自定义 Logo） | `--no-logo` |
| `--header-note TEXT` | 在顶部留白信息栏追加一行自定义文字（单行，不可含换行符） | `--header-note "Demo Group"` |
| `--no-header` | 禁用静态与动图拼图的顶部留白信息栏（仅输出纯网格） | `--no-header` |
| `--timestamp-pos POS` | 设置拼图单格时间戳位置：`bottom-center`（默认）、`bottom-right`、`off` | `--timestamp-pos bottom-right` |
| `--thumb-width PX` | 设置静态 4×4 详图目标画布宽度（`960–4096` 偶数，默认 `2048`） | `--thumb-width 2048` |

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
| `-y, --yes` | 非交互模式下自动确认常规提示（**不**自动放行 `.torrent` 公开上传，也**不**绕过 SHA-256 校验失败） | `-y` |
| `--allow-public-upload` | 允许在非交互模式下将 `.torrent` 上传至公开暂存服务 | `--allow-public-upload` |
| `--no-cache` | 本次运行不读取也不写入配置缓存 | `--no-cache` |
| `--save-config` | 将当前命令行配置写入持久化缓存（默认一次性 CLI 不覆盖缓存；写入失败返回退出码 `1`） | `--save-config` |
| `--generate-thumbnails` | 动作：生成静态视频缩略图（合并 / 4×4 详图） | `--generate-thumbnails` |
| `--generate-gif` | 动作：生成单段精彩动图（配合 `--gif-video` 或 `-d <单个视频>`） | `--generate-gif` |
| `--generate-gif-grid` | 动作：生成 4×4（或自定义 `RxC`）动图拼图（目录模式批量生成，单文件模式生成单个） | `--generate-gif-grid` |
| `--generate-torrent` | 动作：生成 `.torrent` 种子文件 | `--generate-torrent` |
| `--upload-thumbs` | 动作：上传缩略图文件夹（自动 `7z` 极限压缩，超 25 MiB 自动 25 MB 分卷） | `--upload-thumbs` |
| `--upload-torrent` | 动作：上传 `.torrent` 种子文件 | `--upload-torrent` |
| `--update` | 动作：检查 GitHub 最新版本并在线更新 | `--update` |

#### 全局命令安装、卸载与信息选项

| 参数 | 说明 | 示例 |
|------|------|------|
| `--install`（或首参 `install`） | 注册全局 `seeder` 命令（跳过缓存、早于依赖检测执行） | `seeder --install` |
| `--uninstall`（或首参 `uninstall`） | 卸载全局 `seeder` 命令（跳过缓存、早于依赖检测执行） | `seeder --uninstall` |
| `--install-scope user\|system` | 设置安装/卸载作用域（默认 `user`） | `--install-scope system` |
| `--user` | `--install-scope user` 简写 | `--user` |
| `--system` | `--install-scope system` 简写 | `--system` |
| `--install-mode copy\|symlink` | 设置安装方式：`copy` 复制（默认）或 `symlink` 软链 | `--install-mode symlink` |
| `--install-dir DIR` | 自定义全局命令安装目录（覆盖默认 `~/.local/bin` 或 `/usr/local/bin`） | `--install-dir ~/bin` |
| `--install-name NAME` | 自定义全局命令名称（默认 `seeder`，字母/数字开头，含字母/数字/`._-`，最长 64 字符） | `--install-name pt-seeder` |
| `--purge-data` | 仅配合 `--uninstall` 使用：确认后一并清理 XDG 配置与缓存目录 | `--uninstall --purge-data` |
| `-v, --version` | 显示版本、启动模式、真实脚本路径、`seeder` 注册状态与 XDG 路径（不读写缓存、不阻塞） | `-v` |
| `-h, --help` | 显示完整帮助信息（不读写缓存、不阻塞） | `-h` |

### 3. 多场景命令示例

```bash
# 1. 进入发布目录后直接对当前目录 ($PWD) 制种（默认输出至当前目录，内置 3 层防自包含）
cd /path/to/videos
seeder -a http://tracker.example.com/announce --generate-torrent

# 2. 对单个视频文件生成私人种子并显示进度
seeder /path/to/movie.mkv -a http://tracker.example.com/announce --private --progress --generate-torrent

# 3. 若目标目录字面名为 install，使用 ./install 或 -d install 消歧
seeder ./install --generate-thumbnails --thumb-mode detailed

# 4. 兼容 v1.0.4 习惯：复用缓存目录并恢复自动分片优化
seeder --use-cached-dir -l auto --generate-torrent

# 5. 生成 PotPlayer 风格静态 4×4 缩略图（内置矢量 Logo + 自定义文字 + 右下时间戳 + 2048px 宽）
seeder /path/to/videos --generate-thumbnails --thumb-mode detailed \
  --logo builtin --header-note "Released by Demo" \
  --timestamp-pos bottom-right --thumb-width 2048

# 6. 制作单段精彩动图（GIF：起点+时长；WebP：起点~终点）
seeder -d /path/to/videos --generate-gif --gif-video movie.mp4 \
  --gif-start 00:15 --gif-duration 5 --gif-format gif --gif-width 480 --gif-fps 12 --gif-max-mb 5
seeder /path/to/movie.mp4 --generate-gif --gif-start 01:02 --gif-end 01:08 --gif-format webp

# 7. 批量制作 4×4（或自定义 3×3）动图拼图
seeder /path/to/videos --generate-gif-grid --gif-grid 4x4 --gif-clip-sec 2.0 --gif-format gif
seeder /path/to/videos --generate-gif-grid --gif-grid 3x3 --gif-format webp --gif-no-header

# 8. 完整一站式流水线（静态图 + 动图拼图 + 排除缩略图制种 + 仅上传静态图排除 gif/）
seeder --no-cache /path/to/videos -a http://tracker.example.com/announce \
  --generate-thumbnails --thumb-mode both \
  --generate-gif-grid --gif-format gif \
  --generate-torrent --exclude-thumbs \
  --upload-thumbs --upload-exclude-gif

# 9. 非交互上传种子文件（必须显式传入 --allow-public-upload 确认 Passkey 风险）
seeder /path/to/videos -t /path/to/torrents --upload-torrent --allow-public-upload

# 10. 带可信 SHA-256 强制校验的在线自更新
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
| 持久中文字体缓存 | `${XDG_CACHE_HOME:-${HOME}/.cache}/seeder_improved/fonts/LXGWWenKai-Regular.ttf` | 目录 `0700` | 按需单次下载，离线永久复用 |

### 2. 全部 21 项持久化配置键（`config.conf`）

- 交互式菜单修改配置后自动保存（除非传入 `--no-cache`）；一次性 CLI 运行默认不覆盖缓存，需显式传入 `--save-config`（保存失败返回非零退出码 `1`）；所有配置值均严格拦截换行符注入。
- 向下兼容读取旧版配置键 `SRC_DIR` 并映射至 `LAST_SRC_DIR`。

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
| 11 | `IS_PRIVATE` | `1` | 是否私人种子（`1`=私人，`0`=公开） |
| 12 | `SHOW_PROGRESS` | `1` | 是否显示详细进度（`1`=开启，`0`=关闭） |
| 13 | `INCLUDE_THUMBS` | `n` | 制种是否包含缩略图目录（`y`/`n`） |
| 14 | `LOGO_PATH` | `""` | 自定义 Logo 路径（`""`=默认启用内置矢量 SVG，若用户自放 `logo.png` 则优先；`builtin:svg`=强制内置 SVG；`none`=永久关闭） |
| 15 | `HEADER_CUSTOM_TEXT` | `""` | 顶部留白区自定义单行附注文字 |
| 16 | `TIMESTAMP_POS` | `bottom-center` | 拼图单格时间戳位置（`bottom-center` / `bottom-right` / `off`） |
| 17 | `THUMB_CANVAS_WIDTH` | `2048` | 静态 4×4 详图目标画布宽度（`960–4096` 偶数） |
| 18 | `GIF_FORMAT` | `gif` | 动图默认输出格式（`gif` / `webp`） |
| 19 | `GIF_MAX_MB` | `5` | 单张动图默认体积上限 MB（`0` 表示不限制） |
| 20 | `GIF_GRID_SPEC` | `4x4` | 动图拼图默认网格行列（`1<=R,C<=6` 且 `2<=R*C<=25`） |
| 21 | `GIF_CLIP_SEC` | `2.0` | 动图拼图默认每格片段时长（`0.5–5.0` 秒） |

### 3. 全部 13 项环境变量（`SEEDER_*` 与 `XDG_*`）

| # | 环境变量 | 默认值 / 行为 | 说明 |
|---|----------|---------------|------|
| 1 | `SEEDER_GITHUB_RAW_URL` | 官方仓库 `main` 分支直链 | 自定义 `--update` 远程脚本下载直链（必须为 `https://`） |
| 2 | `SEEDER_GITHUB_REPO_URL` | 官方 GitHub 仓库地址 | 自定义展示的 GitHub 项目地址 |
| 3 | `SEEDER_GITHUB_SHA256_URL` | 未设置 | 指定远程 `.sha256` 校验文件 HTTPS 地址；配置后严格失败关闭（下载或校验失败即拒绝更新） |
| 4 | `SEEDER_TRUSTED_UPDATE_SHA256` | 未设置 | 直接指定本地受信任的目标脚本 64 位十六进制 SHA-256 校验值 |
| 5 | `SEEDER_UPLOAD_URL` | `https://pb.o1o.zip` | 自定义临时文件上传服务地址（必须为 `https://`） |
| 6 | `SEEDER_ALLOW_PUBLIC_UPLOAD` | `0` | 设为 `1` 时允许非交互模式上传 `.torrent` 至公开暂存服务（等效 `--allow-public-upload`） |
| 7 | `SEEDER_LOGO_PATH` | 未设置 | 指定拼图右侧 Logo 路径（优先级高于 `config.conf`，低于 `--logo` / `--no-logo`；支持 `builtin` / `none`） |
| 8 | `SEEDER_FONT_PATH` | 未设置 | 高级用户显式指定完整 CJK+ASCII 字体文件（用于 Header 渲染与 `drawtext` 回退） |
| 9 | `SEEDER_DISABLE_ASS` | `0` | 设为 `1` 时强制跳过 Header **文字**的 `libass` 滤镜并走 Level 2 `drawtext` 回退引擎（不影响内置 SVG 在有 `libass` 时的矢量直渲） |
| 10 | `SEEDER_DISABLE_ASS_SVG` | `0` | 设为 `1` 时强制跳过内置/纯几何 SVG 的 `libass` Tier 2 矢量渲染，便于测试无 `libass` 环境下的 Tier 3 优雅降级 |
| 11 | `XDG_BIN_HOME` | `${HOME}/.local/bin` | 自定义用户级 `--install` 默认命令安装目录 |
| 12 | `XDG_CONFIG_HOME` | `${HOME}/.config` | 自定义用户配置根目录（脚本仅只读探测可选自定义覆写 `$XDG_CONFIG_HOME/seeder_improved/logo.png`，绝不自动写入 Logo 文件） |
| 13 | `XDG_CACHE_HOME` | `${HOME}/.cache` | 自定义缓存根目录（配置文件与持久字体分别位于 `$XDG_CACHE_HOME/seeder_improved/config.conf` 与 `fonts/`） |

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

1. **Tracker 地址必填**：必须设置有效的 Tracker Announce URL 才能生成可用种子。
2. **私有种子 Passkey 防护**：私有 `.torrent` 含有个人 Passkey，避免在不可信网络传播；非交互上传必须显式传入 `--allow-public-upload` 或 `SEEDER_ALLOW_PUBLIC_UPLOAD=1`，仅 `-y` 会被拒绝。
3. **零静默提权**：系统级安装（`--system`）或只读系统副本更新（`sudo seeder --update`）绝不静默调用 `sudo`，无写权限时仅打印待审阅的手工命令。
4. **缓存与沙盒安全**：缓存目录强制 `0700`、缓存文件强制 `0600`，拒绝软链及非当前用户属主/组可写路径；所有临时沙盒与内置矢量 Logo 渲染中间文件退出时自动清理，绝不落盘用户系统目录。
5. **网络传输与磁盘空间**：上传、在线自更新及首次下载字体缓存均强制 HTTPS TLS 1.2+ 且设有超时，临时分享文件仅保存 10 分钟；请确保临时目录具备足够空间存放静态/动态拼图及 `7z` 分卷包。

### 2. 常见问题（FAQ）

1. **安装后输入 `seeder` 提示 `command not found`？**
   检查 `~/.local/bin` 是否已加入 `$PATH`，按 `--install` 输出的对应 Shell（`bash` / `zsh` / `fish` / `.profile`）配置命令添加并重载终端即可。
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
   脚本启动会按「核心必需 / 常用可选」分层提示安装命令；CentOS / RHEL / Rocky / AlmaLinux / Fedora 使用 `7z` 打包上传请务必同时安装 `p7zip` 与 `p7zip-plugins`。
8. **上传失败如何排查？**
   检查网络连接、是否已安装 `curl` 与 `7z`、传入 `--upload-exclude-gif` 后是否仍有静态图可供打包，以及上传 `.torrent` 时是否已手动确认隐私提示或传入 `--allow-public-upload`。

---

[← 返回项目主页 (README.md)](README.md)
