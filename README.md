# Seeder Improved (v1.0.4)

一个兼容 Bash 3.2+ 的命令行 PT 做种工具，支持自动生成种子文件（目录及单文件）、生成视频缩略图、获取最大视频 `mediainfo`、临时分享上传文件及安全在线自更新等功能。

## 🚀 功能特性

### 核心功能
- **自动生成种子文件** - 支持目录及单个文件做种（单文件不含缩略图时生成标准单文件种子），支持私人/公开种子，默认自动优化分片大小（也可手动指定）
- **视频缩略图生成** - 支持合并缩略图与 4×4 详细缩略图两种模式，内置按模式隔离的 `.pending` 完成度标记机制与单文件隔离缩略图目录
- **最大视频媒体信息** - 自动查找目录中体积最大的视频（或指定单个视频）并输出完整 `mediainfo`
- **文件上传功能** - 支持将缩略图文件夹（自动 `7z` 极限压缩，超 25 MiB 自动分卷）或 `.torrent` 种子文件上传至临时分享服务（使用 96-bit 高熵随机短链，私有种子上传前强制隐私警告与确认）
- **智能进度显示** - 实时显示处理进度和状态信息

### 高级功能
- **多格式支持** - 不区分大小写支持 `mp4`、`avi`、`mkv`、`mov`、`wmv`、`flv`、`webm`、`m4v`、`3gp`、`ts` 等视频格式
- **安全配置缓存管理** - 将常用配置持久化至用户私有缓存目录（`0700`/`0600`），一次性 CLI 调用默认不覆盖缓存，支持 `--no-cache`、`--save-config` 与菜单一键清除重置
- **缩略图排除策略** - 默认不将缩略图目录加入种子（`INCLUDE_THUMBS=n`），支持通过 `--include-thumbs` / `--exclude-thumbs` 非交互控制，并阻止包含未完成（含 `.pending`）的缩略图
- **多动作 CLI 流水线** - 单次命令可组合多个动作参数，按固定流水线顺序依次执行，便于无人值守自动化脚本集成
- **自动依赖检测** - 自动检测系统依赖并按发行版给出安装建议（不会自动调用 `sudo`）
- **版本管理与安全更新** - 支持 `--update` 在线检查更新（遵循 SemVer 语义化版本比较）、`bash -n` 语法校验、原子替换、符号链接目标解析及可选 SHA-256 完整性校验

## 📋 系统要求

### 必需工具
- `mktorrent` - 种子文件生成
- `ffmpeg` - 视频截图与缩略图拼接处理
- `ffprobe` - 视频时长、分辨率等流信息探测（通常随 `ffmpeg` 一并安装）
- `mediainfo` - 视频详细媒体信息获取
- `curl` - 文件上传、在线检查更新与中文字体下载

### 可选工具
- `7z` - 压缩及分卷上传缩略图文件夹时必需（Debian/Ubuntu 由 `p7zip-full` 提供；CentOS/RHEL/Rocky/AlmaLinux/Fedora 需同时安装 `p7zip` 与 `p7zip-plugins`）

### 支持的系统
- Ubuntu / Debian
- CentOS / RHEL / Rocky Linux / AlmaLinux / Fedora
- macOS（兼容系统默认 Bash 3.2+）及其他常见 Linux / 类 Unix 发行版

## 🔧 安装方法

### 1. 下载脚本
直接从官方 GitHub 仓库下载：
```bash
curl -fsSL -o seeder_improved.sh https://raw.githubusercontent.com/Lord2333/seeder_improved/main/seeder_improved.sh
```

#### （可选）校验文件完整性
建议在运行前核对已下载脚本的 SHA-256 校验和，并与发布页或已知可信哈希比对：
```bash
# Linux
sha256sum seeder_improved.sh

# macOS
shasum -a 256 seeder_improved.sh
```
使用 `--update` 在线更新时，也可通过 `SEEDER_TRUSTED_UPDATE_SHA256` 或 `SEEDER_GITHUB_SHA256_URL` 环境变量启用强制 SHA-256 校验（详见下方环境变量说明）。

### 2. 设置执行权限
```bash
chmod +x seeder_improved.sh
```

### 3. 安装依赖
> 注：`ffprobe` 通常随 `ffmpeg` 软件包一并安装，无需单独安装。

```bash
# Ubuntu / Debian
sudo apt update
sudo apt install ffmpeg mediainfo mktorrent p7zip-full curl

# CentOS / RHEL / Rocky Linux / AlmaLinux（需启用 EPEL / RPM Fusion 等包含 ffmpeg 与 mktorrent 的软件源）
sudo yum install ffmpeg mediainfo mktorrent p7zip p7zip-plugins curl

# Fedora / 新版 RHEL / Rocky Linux (dnf)
sudo dnf install ffmpeg mediainfo mktorrent p7zip p7zip-plugins curl

# macOS (Homebrew)
brew install ffmpeg mediainfo mktorrent p7zip curl
```

## 📖 使用方法

### 交互式使用

1. **启动脚本**
```bash
./seeder_improved.sh
```

2. **主菜单选项**
   - `1. 基础设置` - 选择待做种文件或目录 / 种子存放目录、设置 Tracker / 分片大小 / 种子类型、进度显示选项、查看当前设置、清除临时配置缓存
   - `2. 生成种子文件` - 生成 `.torrent` 文件
   - `3. 快捷功能`
     - `1. 生成视频缩略图` - 生成合并缩略图和/或详细缩略图
     - `2. 上传文件` - 上传缩略图文件夹（自动压缩/分卷）或上传 `.torrent` 种子文件
     - `3. 获取体积最大视频的mediainfo` - 输出目录内最大视频（或指定单视频）的 `mediainfo`
   - `4. 检查更新` - 检查 GitHub 最新版本并可选在线更新
   - `5. 显示版本信息` - 查看脚本版本、解析后的真实脚本路径及系统信息

### 命令行使用

> **注意**：
> - 仅传入 `-d`、`-a` 等配置参数而未指定任何动作参数时，脚本会进入交互式主菜单。如需直接生成种子，请务必附加 `--generate-torrent`。
> - 可以在单条命令中同时指定多个动作参数，脚本会按固定流水线顺序依次执行：`--update` → `--generate-thumbnails` → `--generate-torrent` → `--upload-thumbs` → `--upload-torrent`（任一步骤失败立即中止并返回非零退出码）。

#### 基本用法
```bash
# 设置源目录和 Tracker，并直接生成种子文件
./seeder_improved.sh -d /path/to/videos -a http://tracker.example.com/announce --generate-torrent

# 为单个文件生成私人种子，并显示进度
./seeder_improved.sh --dir /path/to/movie.mkv --announce http://tracker.example.com/announce --private --progress --generate-torrent

# 组合流水线：先非交互生成合并缩略图，再排除缩略图直接制种（不污染缓存）
./seeder_improved.sh --no-cache -d /path/to/videos -a http://tracker.example.com/announce \
  --generate-thumbnails --thumb-mode combined --generate-torrent --exclude-thumbs

# 使用已缓存的源路径仅生成种子文件（并将分片大小恢复为自动优化）
./seeder_improved.sh -l auto --generate-torrent

# 仅生成详细缩略图（非交互）
./seeder_improved.sh -d /path/to/videos --generate-thumbnails --thumb-mode detailed

# 仅上传缩略图文件夹
./seeder_improved.sh -d /path/to/videos --upload-thumbs

# 非交互上传种子文件（必须显式传入 --allow-public-upload 确认 Passkey 风险）
./seeder_improved.sh -d /path/to/videos -t /path/to/torrents --upload-torrent --allow-public-upload

# 检查 GitHub 最新版本并在线更新
./seeder_improved.sh --update
```

#### 命令行参数
| 参数 | 说明 | 示例 |
|------|------|------|
| `-d, --dir PATH` | 设置待做种的源目录或单个文件路径（支持 `~` 展开，不支持根目录 `/`） | `-d /path/to/videos` 或 `-d /path/to/movie.mkv` |
| `-t, --torrent-dir DIR` | 设置 `.torrent` 种子文件存放目录（默认：脚本所在目录，支持 `~` 展开） | `-t /path/to/torrents` |
| `-a, --announce URL` | 设置 Tracker 地址 | `-a http://tracker.example.com/announce` |
| `-l, --piece-length, --piece-size SIZE\|auto` | 设置分片大小指数（`14–30` 十进制整数，不含前导零）或 `auto` 恢复自动优化（默认自动：目标约 20,000 片，范围 `256KiB–64MiB`） | `-l 20`（`1MiB`）或 `-l auto` |
| `-p, --private` | 设置为私人种子（默认） | `-p` |
| `-P, --public` | 设置为公开种子 | `-P` |
| `--progress` | 开启进度显示（默认） | `--progress` |
| `--no-progress` | 关闭进度显示 | `--no-progress` |
| `--include-thumbs` | 制种时包含缩略图目录（非交互指定） | `--include-thumbs` |
| `--exclude-thumbs` | 制种时排除缩略图目录（非交互指定） | `--exclude-thumbs` |
| `--thumb-mode MODE` | 非交互指定缩略图模式：`combined`、`detailed`、`both`（也支持 `all` 或 `1`/`2`/`3`） | `--thumb-mode detailed` |
| `-y, --yes` | 非交互模式下自动确认常规提示（**不**自动放行 `.torrent` 公开上传，也**不**绕过 SHA-256 校验失败） | `-y` |
| `--allow-public-upload` | 允许在非交互模式下将 `.torrent` 上传至公开暂存服务 | `--allow-public-upload` |
| `--no-cache` | 本次运行不读取也不写入配置缓存 | `--no-cache` |
| `--save-config` | 将当前命令行配置写入持久化缓存（默认一次性 CLI 运行不覆盖缓存） | `--save-config` |
| `--generate-torrent` | 生成种子文件（可与其他动作标志组合按流水线依次执行） | `--generate-torrent` |
| `--generate-thumbnails` | 生成视频缩略图 | `--generate-thumbnails` |
| `--upload-thumbs` | 上传缩略图文件夹（自动压缩，超过 25 MiB 分卷） | `--upload-thumbs` |
| `--upload-torrent` | 上传 `.torrent` 种子文件 | `--upload-torrent` |
| `--update` | 检查 GitHub 最新版本并在线更新 | `--update` |
| `-v, --version` | 显示版本信息（不读写缓存、不阻塞） | `-v` |
| `-h, --help` | 显示帮助信息（不读写缓存、不阻塞） | `-h` |

## 🎯 功能详解

### 1. 种子文件生成

**支持的参数与行为：**
- **源路径（`-d`）**：支持目录或单个文件（自动规范化 `.`/`..`、尾部斜杠及符号链接）。
- **单文件种子结构**：
  - 当不包含缩略图（`INCLUDE_THUMBS=n` 或无缩略图目录）时，直接对单个文件制种，生成标准的单文件 `.torrent`。
  - 当包含缩略图（`INCLUDE_THUMBS=y` 且存在该文件的隔离缩略图目录）时，在临时暂存目录中将源文件与 `thumbs/`（若源文件名为 `thumbs` 则使用 `thumbs_dir/`）打包为多文件种子；若硬链接跨文件系统失败会自动回退至符号链接或复制。
- **Tracker 地址（必需）**：PT 站点或公开 Tracker 的 Announce URL。
- **分片大小（可选，默认自动）**：留空或 `-l auto` 时根据实际纳入种子的源数据体积（排除 `thumbs` / `thumbs_new`）自动在指数 `18–26`（`256KiB–64MiB`）间选择，目标约 `20,000` 片；手动指定支持 `14–30` 十进制整数（不允许前导零）。
- **私人/公开种子**：默认为私人种子（`-p`）。
- **缩略图包含策略（`INCLUDE_THUMBS`）**：默认不将缩略图目录加入种子（`n`）。若检测到缩略图目录存在，交互模式下会询问确认，CLI 模式可通过 `--include-thumbs` / `--exclude-thumbs` 指定；若存在未完成的 `.pending` 标记将拒绝把残缺缩略图加入种子。
- **原子写入与进度显示**：`.torrent` 先写入目标目录内的临时文件，成功后再原子移动覆盖，避免失败时破坏旧种子文件。

**生成的文件：**
- 种子文件名：目录模式为 `{目录名}.torrent`，单文件模式为 `{文件名主干}.torrent`（隐藏文件如 `.movie` 保留完整文件名 `.movie.torrent`）。
- 默认存放位置：**脚本所在目录**（除非通过 `-t / --torrent-dir` 或基础设置指定其他目录）。

### 2. 视频缩略图生成

**缩略图存放目录：**
- **目录模式**：`{源目录}/thumbs/`
- **单文件模式**（按完整文件名隔离，连续处理同目录下多个单文件互不覆盖）：`{源文件父目录}/thumbs_{源文件完整文件名}/`（例如 `/videos/movie.mkv` 对应 `/videos/thumbs_movie.mkv/`）

**两种模式：**

#### 合并缩略图模式（`combined` / `1`）
- 为每个时长 `>= 10` 秒的视频截取中间帧并自适应网格拼接为一张大图
- 顶部信息栏显示视频数量与源目录/文件名（如 `视频数: N | 目录: ...`）
- 输出文件：目录模式为 `thumbs/combined_thumbnails.jpg`，单文件模式为 `thumbs_{源文件完整文件名}/combined_thumbnails.jpg`

#### 详细缩略图模式（`detailed` / `2`）
- 为每个时长 `>= 10` 秒的视频抽取 16 帧并拼接为 4×4 网格图
- 顶部信息栏显示单视频信息（文件名、文件大小、分辨率、时长）
- 每个视频按相对子目录结构输出独立的详细缩略图，并保留源视频完整文件名与扩展名以避免同名不同容器格式冲突
- 输出路径：目录模式为 `thumbs/detailed/{相对路径含扩展名}_4x4_thumb.jpg`（例如 `thumbs/detailed/video1.mp4_4x4_thumb.jpg`、`thumbs/detailed/video1.mkv_4x4_thumb.jpg`），单文件模式为 `thumbs_{源文件完整文件名}/detailed/{源文件完整文件名}_4x4_thumb.jpg`

**短视频与完成度标记（`.pending`）：**
- 合并模式与详细模式统一采用 `< 10` 秒短视频阈值：短于 10 秒的视频会被主动跳过并自动移除其 `.pending` 标记，不会阻塞后续制种或上传；无法读取或转码失败的视频会保留 `.pending` 标记。
- 切换模式时仅清理当前所选模式的旧产物与 `.pending/<模式>`，不会误删另一模式尚未解决的失败标记；当全部完成且无残留标记时，`.pending/` 目录会被完整删除。

**支持的视频格式（不区分大小写）：**
`mp4`, `avi`, `mkv`, `mov`, `wmv`, `flv`, `webm`, `m4v`, `3gp`, `ts`

### 3. 获取最大视频 `mediainfo`

在交互式菜单进入 `3. 快捷功能 -> 3. 获取体积最大视频的mediainfo`：
- 当源路径为目录时，自动扫描目录内所有受支持的视频文件（排除缩略图目录），选择体积最大的视频并输出完整 `mediainfo`。
- 当源路径为单个视频文件时，直接输出该文件的 `mediainfo`。

### 4. 文件上传功能

**上传服务与安全机制：**
- 默认上传至临时文件分享服务 `https://pb.o1o.zip`（可通过 `SEEDER_UPLOAD_URL` 自定义 HTTPS 端点），文件保存时间：**10 分钟**。
- 使用 96-bit 高熵随机十六进制前缀（`<24位随机十六进制>_<安全文件名>`）生成分享短链，替代可枚举时间戳。

**上传内容与分卷说明：**
- **缩略图文件夹（`--upload-thumbs`）**：使用 `7z` 极限压缩打包后上传（自动排除 `.pending`）；若压缩包超过 **25 MiB**，自动重新打包为 **25 MB**（`25,000,000` 字节）分卷并按序逐个上传。
- **种子文件（`--upload-torrent`）**：直接上传单个 `.torrent` 文件（**不支持分卷压缩**；若文件超过 25 MiB 仅提示警告并确认是否继续，可用 `-y` 自动确认该体积警告）。
  > ⚠️ **隐私安全警告**：私有 PT `.torrent` 种子通常包含明文 Passkey。脚本在上传 `.torrent` 前会明确提示 Passkey 泄露与账号风控风险：
  > - 交互模式下必须手动输入 `y`/`yes` 确认（默认 `n`）；
  > - 非交互模式下，仅传 `-y/--yes` 会被**拒绝**，必须显式传入 `--allow-public-upload` 或设置环境变量 `SEEDER_ALLOW_PUBLIC_UPLOAD=1`。

### 5. 配置缓存与环境变量

#### 配置缓存
- 默认缓存路径：`${XDG_CACHE_HOME:-${HOME}/.cache}/seeder_improved/config.conf`（目录权限 `0700`、文件权限 `0600`，拒绝符号链接、非当前用户属主或组/其他用户可写的路径）。
- 缓存保存 7 项常用配置：`SRC_DIR`、`TORRENT_DIR`、`TRACKER_URL`、`PIECE_SIZE`、`IS_PRIVATE`、`SHOW_PROGRESS`、`INCLUDE_THUMBS`。
- 读写策略：
  - 交互式菜单修改配置后自动保存缓存（除非传入 `--no-cache`）；
  - 一次性命令行执行默认**不会**覆盖磁盘缓存，如需持久化本次 CLI 配置请附加 `--save-config`；
  - 传入 `--no-cache` 时完全跳过缓存读取与写入；`-h`/`--help` 与 `-v`/`--version` 亦不触碰缓存。
- 清除与重置：在交互式菜单中选择 `1. 基础设置 -> 5. 清除临时配置缓存`，会同时删除磁盘缓存文件并将当前会话所有内存配置重置为默认值。

#### 环境变量（`SEEDER_*` 与 `XDG_CACHE_HOME`）

| 环境变量 | 说明 |
|----------|------|
| `SEEDER_GITHUB_RAW_URL` | 自定义 `--update` 远程脚本下载直链（必须为 `https://`，默认指向官方仓库 `main` 分支） |
| `SEEDER_GITHUB_REPO_URL` | 自定义展示的 GitHub 仓库地址 |
| `SEEDER_GITHUB_SHA256_URL` | 指定远程 `.sha256` 校验文件 HTTPS 地址；配置后**严格失败关闭**（下载或校验失败即拒绝更新） |
| `SEEDER_TRUSTED_UPDATE_SHA256` | 直接指定本地受信任的目标脚本 64 位十六进制 SHA-256 校验值 |
| `SEEDER_UPLOAD_URL` | 自定义临时文件上传服务地址（必须为 `https://`，默认 `https://pb.o1o.zip`） |
| `SEEDER_ALLOW_PUBLIC_UPLOAD` | 设为 `1` 时允许非交互模式上传 `.torrent` 至公开暂存服务（等效于 `--allow-public-upload`） |
| `XDG_CACHE_HOME` | 自定义缓存根目录（默认 `${HOME}/.cache`，配置文件位于 `$XDG_CACHE_HOME/seeder_improved/config.conf`） |

## 📁 目录结构

默认情况下（未通过 `-t` 修改种子输出目录），目录模式与单文件模式的产物结构如下：

```
seeder_improved/                        # 脚本所在目录（默认种子存放目录）
├── seeder_improved.sh                  # 主脚本文件
├── README.md                           # 说明文档
├── {视频目录}.torrent                  # 目录模式生成的种子文件（默认在此，可用 -t 自定义）
└── movie.torrent                       # 单文件模式生成的种子文件（默认在此，可用 -t 自定义）

{视频目录}/                             # 目录模式：-d /path/to/{视频目录}
├── video1.mp4
├── video1.mkv
└── thumbs/                             # 缩略图目录（默认不加入种子）
    ├── combined_thumbnails.jpg         # 合并缩略图
    └── detailed/                       # 详细缩略图目录（保留完整文件名+扩展名）
        ├── video1.mp4_4x4_thumb.jpg
        └── video1.mkv_4x4_thumb.jpg

{单文件父目录}/                         # 单文件模式：-d /path/to/movie.mkv
├── movie.mkv
└── thumbs_movie.mkv/                   # 单文件隔离缩略图目录（不与同目录其他单文件冲突）
    ├── combined_thumbnails.jpg
    └── detailed/
        └── movie.mkv_4x4_thumb.jpg
```

## 🔧 配置说明

### 基础设置
1. **选择待做种文件或目录 / 种子存放目录**
   - 待做种源路径：支持视频目录或单个文件（支持 `~` 展开并校验路径有效性）
   - 种子存放目录：生成的 `.torrent` 文件保存位置（默认脚本所在目录）
2. **设置种子相关信息**
   - Tracker 地址：PT 站点的 Tracker URL
   - 分片大小指数：影响种子体积与校验效率（留空或输入 `auto` 自动优化；手动输入 `14–30` 十进制整数）
   - 种子类型：私人种子（推荐，默认）或公开种子（接受 `y`/`yes`/`n`/`no`，回车保持当前值）
3. **设置进度显示选项**
   - 开启：显示详细生成进度（默认）
   - 关闭：静默模式，适合自动化脚本（接受 `y`/`yes`/`n`/`no`，回车保持当前值）
4. **显示当前设置**：查看当前生效源路径、源类型（目录 / 单个文件 / 不存在）、缩略图目录、Tracker、分片设置、缩略图包含策略等
5. **清除临时配置缓存**：删除缓存文件并立即将当前会话配置恢复为默认值

### 分片大小说明

手动设置 `-l / --piece-length / --piece-size` 的有效范围为 **`14–30`** 之间的十进制整数（不含前导零）；**留空（或 `-l auto`）为默认自动模式**。

| 数值 | 分片大小 | 说明 |
|------|----------|------|
| 留空 / `auto`（默认） | 自动（`256KiB–64MiB`，指数 `18–26`） | **默认值**：根据源数据体积自动优化，目标约 `20,000` 片 |
| 14 | `16KiB` | 手动最小值（极小文件） |
| 18 | `256KiB` | 较小文件推荐（自动模式下限） |
| 20 | `1MiB` | 常见手动值（中等体积） |
| 22 | `4MiB` | 较大文件推荐 |
| 24 | `16MiB` | 大体积合集推荐 |
| 26 | `64MiB` | 超大体积推荐（自动模式上限） |
| 30 | `1GiB` | 手动最大值 |

## 🚨 注意事项

### 重要提醒
1. **Tracker 地址**：必须设置正确的 Tracker 地址才能生成有效种子
2. **私有种子隐私安全**：私有 `.torrent` 文件包含个人 Passkey，避免在不可信网络或公共分享服务中随意传播；非交互上传需显式使用 `--allow-public-upload`
3. **文件权限**：确保脚本具备源路径读取权限以及种子输出目录的写入权限
4. **网络连接**：上传文件、在线检查更新及下载中文字体需要网络连接（均强制 HTTPS TLS 1.2+ 且设有超时），临时分享文件仅保存 10 分钟
5. **磁盘空间**：生成缩略图及压缩打包需要足够的临时磁盘空间

### 常见问题
1. **依赖工具未安装**：脚本启动会自动检测依赖并按发行版提示安装命令（RHEL/CentOS/Rocky/AlmaLinux/Fedora 请务必同时安装 `p7zip` 与 `p7zip-plugins`）
2. **视频格式不支持**：检查文件扩展名是否在支持列表内（不区分大小写）
3. **上传失败**：检查网络连接、是否安装 `curl` / `7z`、单文件是否超过 25 MiB 限制，以及上传 `.torrent` 时是否已确认隐私提示或传入 `--allow-public-upload`
4. **权限错误**：确保脚本已执行 `chmod +x` 且目标目录具备读写权限；如通过符号链接安装，自更新会自动解析至真实脚本所在目录执行原子替换

## 📞 技术支持

- **GitHub项目**：https://github.com/Lord2333/seeder_improved
- **问题反馈**：请在GitHub Issues中提交问题
- **功能建议**：欢迎提交Pull Request

## 📄 许可证

本项目采用MIT许可证，详见LICENSE文件。

---

**感谢使用 Seeder Improved！** 🎉

![访客计数](https://count.getloli.com/@:seeder_improved?name=%3Aseeder_improved&theme=gelbooru&padding=7&offset=0&align=center&scale=1&pixelated=1&darkmode=auto)
