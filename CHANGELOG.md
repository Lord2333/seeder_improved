# 更新日志 (Changelog)

[← 返回项目主页 (README.md)](README.md) · [详细使用文档 (USAGE.md)](USAGE.md)

本项目的所有重要变更都将记录在此文件中。

本变更日志遵循 [Keep a Changelog](https://keepachangelog.com/zh-CN/1.1.0/) 规范，版本号遵循 [语义化版本（SemVer）](https://semver.org/lang/zh-CN/)。

---

## [1.0.5] - 2026-12-24

### 新增

- **单段精彩动图与 4×4 / `RxC` 动图拼图（GIF / Animated WebP）**（详见 [USAGE.md · 动图制作指南](USAGE.md#动图制作指南)）
  - 新增纯 FFmpeg 单段动图制作（`--generate-gif`，支持起点+时长默认 `5s` 与起点~终点 `--gif-end` 两种模式，支持 `SS(.ms)` / `MM:SS(.ms)` / `HH:MM:SS(.ms)` 时间格式，不受静态缩略图 `< 10s` 时长限制，默认长边上限 `480px`、`12 fps`、体积上限 `5 MB`）。
  - 新增纯 FFmpeg 多宫格动图拼图（`--generate-gif-grid`，默认 `4x4`，支持 `--gif-grid RxC` 且约束 `1<=R,C<=6`、`2<=R*C<=25` 并明确拒绝 `1x1`；默认目标总宽 `720px`、`8 fps`、每格 `2.0s`、体积上限 `5 MB`），采用 N 路独立输入前 `-ss` 快速寻帧、避首尾采样公式与超短视频（`1.0s <= D < clip_dur * 2`）自动降级。
  - 同时支持默认 `gif`（单命令流内分叉 2-pass `palettegen` / `paletteuse`，`-loop 0`）与 `webp`（`format=yuv420p` + `libwebp_anim -lossless 0 -compression_level 4 -loop 0 -an`），并在体积超限时自动执行最多 3 轮确定性压缩收敛（存在 `gifsicle` 时自动辅助二次压缩）。
  - 统一将所有动图产物（含 GIF 与 WebP）收纳至 `$THUMBS_DIR/gif/{clips,grid}/`，配备独立 `.pending/anim_grid/` 完成度门禁（重跑静态缩略图绝不误删已有动图）；`upload_thumbs` 新增 `--upload-exclude-gif` / `--upload-include-gif` 及交互分类统计确认，可在统计及首次/二次分卷 `7z` 打包中精准排除顶层 `gif/` 目录（不误排 `detailed/` 下同名子目录）。
  - 快捷功能菜单新增「制作视频动图」子菜单（单段、单视频 4×4、批量 4×4、动图默认参数设置与恢复默认）及全部动图 CLI 参数（`--gif-video`、`--gif-start`、`--gif-end`、`--gif-duration`、`--gif-format`、`--gif-fps`、`--gif-width`、`--gif-max-mb`、`--gif-grid`、`--gif-clip-sec`、`--gif-no-header`）。

- **`seeder` 全局命令注册/卸载与双启动模式**（详见 [USAGE.md · 安装与全局命令](USAGE.md#安装与全局命令)）
  - 新增 `--install` / `--uninstall`（兼容裸首参 `install` / `uninstall`，跳过配置缓存并早于依赖检测退出）及 `--install-scope`（`--user` / `--system`）、`--install-mode`（`copy` 默认原子复制 / `symlink` 软链）、`--install-dir`、`--install-name`、`--purge-data` 选项与设置菜单管理入口。
  - 默认采用免 `sudo` 用户级复制到 `${XDG_BIN_HOME:-~/.local/bin}/seeder`；系统级 `/usr/local/bin/seeder` 无写权限时绝不静默调用 `sudo`，仅打印可审阅的手工命令。
  - 引入 `SCRIPT_APP_ID="seeder_improved"` 归属指纹（兼容旧版 v1.0.4），安装与卸载前严格拒绝覆盖或删除第三方同名 `seeder` 文件或软链；若安装目录不在 `$PATH`，按当前 `$SHELL`（`bash`/`zsh`/`fish`/`.profile`）打印配置指引而不自动篡改用户配置文件。
  - 完整支持「命令启动」与「脚本直启」双模式，自动解引用软链获取真实脚本物理路径，并在 `-v` / `--version` 中展示启动模式、真实路径、注册状态与 XDG 资产路径。

- **默认 `$PWD` 任务根目录、位置参数与单视频编号点选**（详见 [USAGE.md · 交互式使用](USAGE.md#交互式使用)）
  - 任务根目录解析优先级重构为 `CLI -d / 单位置参数 [PATH]` > `--use-cached-dir`（读取 `LAST_SRC_DIR`，兼容旧配置键 `SRC_DIR`）> 当前工作目录 `$PWD`；支持 `--torrent-dir-auto` 与 `TORRENT_DIR_MODE`（默认 `follow_src` 跟随任务目录，或 `fixed` 固定输出目录）。
  - 交互主菜单新增顶部常驻上下文状态栏（显示启动模式、任务目录、种子输出策略、Tracker 与 Logo 生效状态）及一级快捷入口「切换任务目录 / 点选单个视频」。
  - 升级 `choose_dir`：TTY 下自动启用 `read -e` Tab 路径补全，新增 `.`（当前目录）、`..`（上级目录）、`h`（最近 5 条历史任务目录 `RECENT_DIR_1..5`）、`v`（当前目录视频编号点选器，超过 30 个视频支持关键字过滤与分页）、`t`（固定/自动种子输出目录）快捷操作。
  - 持久化配置扩展至 21 项，环境变量扩展至 13 项，CLI 流水线升级为 7 步固定执行顺序（`--update` → `--generate-thumbnails` → `--generate-gif` → `--generate-gif-grid` → `--generate-torrent` → `--upload-thumbs` → `--upload-torrent`）。

- **PotPlayer 风格顶部留白 Header 与脚本内嵌 `logo.svg` 纯矢量零落盘渲染**（详见 [USAGE.md · 静态缩略图与内置 Logo](USAGE.md#静态缩略图与内置-logo)）
  - 新增统一 `render_header_strip` + `vstack` 渲染管线，覆盖静态 4×4 详图、合并缩略图与 4×4 动图拼图；采用独立纯白 `#FFFFFF` 顶部留白元数据栏与深色实心抗锯齿字，彻底消除第 1 帧画面遮挡。
  - 扩展 `get_video_info` 元数据输出（保留原有变量兼容），新增千分位精确字节数、约分 DAR、帧率 `fps`、音视频解码器与 `HH:MM:SS` 时长；支持 CJK 感知折行（文件名最多 2 行并以 `...` 截断）与硬裁切边界，防止超长文件名穿透右侧 Logo。
  - 静态 4×4 详图升级避首尾采样公式 `D * i / 17`、暗色格框与白间隙，以及带半透明暗底衬的单格时间戳（`--timestamp-pos`，默认 `bottom-center`，可选 `bottom-right`/`off`）；新增 `--header-note`、`--no-header`、`--thumb-width`（`960–4096` 偶数，默认 `2048`，竖屏内置最大高度保护）。
  - 脚本直接内嵌官方 `512×512` 纯几何 `logo.svg` 矢量源码，仅在单次运行的 `mktemp -d` 沙盒中临时渲染 32-bit RGBA 透明 PNG 并随退出销毁，**绝不向用户系统写入任何持久化 Logo 文件**；支持三层渲染策略（Tier 1 外部光栅化器优先 → Tier 2 内置纯 POSIX `awk` + FFmpeg `libass` 零额外依赖矢量直渲 → Tier 3 优雅降级为无 Logo 宽文本布局），并支持 `--logo`（含 `builtin`/`none`）、`--no-logo`、`SEEDER_LOGO_PATH`、配置键 `LOGO_PATH` 与用户自行放置 `~/.config/seeder_improved/logo.png` 的只读覆盖优先级，同时提供 `SEEDER_DISABLE_ASS` / `SEEDER_DISABLE_ASS_SVG` 调试开关。

- **品牌 Logo 资产与独立文档体系**
  - 新增 `assets/` 品牌与缩略图 Logo 资产（`assets/logo.svg`、`assets/logo.png`、`assets/logo-full.svg`、`assets/logo-full.png`，提交 `d9126a7`）。
  - 新增独立完整工程手册 [USAGE.md](USAGE.md)（全量同步 66 项 CLI 选项、21 项配置键、13 项环境变量、多场景命令示例与 FAQ，补充 Arch Linux `pacman` 安装指引）与本变更日志 [CHANGELOG.md](CHANGELOG.md)。

### 变更与改进

- **3 层 `TORRENT_DIR == SRC_DIR` 防自包含竞争保护**（详见 [USAGE.md · 种子生成与防自包含](USAGE.md#种子生成与防自包含)）：当种子输出目录等于或位于源目录子树内时，自动启用第 1 层外部临时输出（源目录父目录非 `/` 且可写时优先放父目录，否则回退 `mktemp -d`）、第 2 层硬链接过滤暂存（排除 `.seeder_out.*`/`.seeder_stage.*` 与既有 `*.torrent`，严格尊重 `INCLUDE_THUMBS`，并在已暂存时避免重复向 `mktorrent` 追加排除标志）与第 3 层 `mktorrent` 退出后原子发布，彻底杜绝种子自包含竞争。
- **XDG 持久字体缓存与二级文字渲染**：Header 文字渲染优先使用 `libass`（原生 fontconfig per-glyph 回退），回退 `drawtext` 时严格排除缺失 ASCII 字形的 `*DroidSansFallback*`；中文字体 `LXGWWenKai-Regular.ttf` 迁移至 `${XDG_CACHE_HOME:-~/.cache}/seeder_improved/fonts/` 按需单次下载并持久复用，不再在 `$THUMBS_DIR` 反复下载删除。
- **三层按需依赖分级与 XDG 解耦**：重构 `check_dependencies` 为「核心必需（`ffmpeg`/`ffprobe`/`mktorrent`）· 常用可选（`mediainfo`/`curl`/`7z`，缺失不阻塞交互主菜单进入）· 静默增强（`gifsicle`/`fc-list`/外部 SVG 光栅化器）」；全部持久化资产与配置彻底与脚本所在目录解耦。
- **精简项目主页 `README.md`**：顶部居中新增带文字品牌 Logo（`assets/logo-full.png`），精简为聚焦核心特性、3 步快速开始、高频示例与文档导航索引的清爽首页。
- **特殊目录边界保护**：在根目录 `/` 启动交互模式时给出友好切换提示而不崩溃（CLI 模式报错返回 `1`）；在 `$HOME` 等大目录启动主菜单不执行全盘递归扫描。

### 修复

- **`NEW-001`**：修复 `compare_semver` 在比较含前导零的纯数字预发布标识（如 `1.0.4-01` 与 `1.0.4-1`）时正反向均返回 `1`、违反反对称性的边界缺陷，改为显式区分小于、大于与相等继续比较。
- **`NEW-002`**：在交互输入提示、`--help`、错误提示、制种阶段提示与文档中明确说明标准 `mktorrent 1.1` 实际仅支持分片指数 `15–28`（`32KiB–256MiB`），仅部分扩展分支支持 `14–30`（`16KiB–1GiB`）。
- **`NEW-003`**：修复 CLI 显式传入 `--save-config` 时忽略 `save_config_cache` 失败返回码的问题，缓存持久化失败时明确输出错误并返回退出码 `1`。
- **`NEW-005`**：修复 `update_script` 在目标脚本只读时先创建 `.backup.*` 备份文件再检查写权限导致残留冗余备份的问题，将脚本与所在目录写权限校验前置至备份之前；同时自更新重启保留原命令启动方式。

---

## [1.0.4] - 2026-12-24

> 对应提交：`323e6e9`（全面修复 60 项安全、健壮性与文档审计缺陷：`BUG-001`..`BUG-054`、`DOC-001`..`DOC-006`）。

### 安全

- 修复 `upload_single_file` 中 `curl -F` 参数与 HTTP 头注入风险（改为 `stdin` 传文件与 `--form-string`），并修复含 `,`/`;` 文件路径上传失败（`BUG-001`）。
- 修复 `PIECE_SIZE` 先写入全局状态再校验导致的 Bash 算术任意命令执行，以及前导零八进制解析引起的校验绕过与分片错算（`BUG-002`）。
- 将配置缓存由 `/tmp` 可预测路径迁移至 `${XDG_CACHE_HOME:-${HOME}/.cache}/seeder_improved/config.conf`（目录 `0700`、文件 `0600`、原子 `mktemp + mv` 写入），拒绝软链/目录劫持及非当前属主或组/其他用户可写配置，属主检查失败关闭；拦截配置值换行符注入与无 `=` 畸形行覆写（`BUG-003`、`BUG-019`）。
- 修复 `save_config_cache` 在主进程永久设置 `umask 077` 导致的权限泄漏，改为子 Shell 隔离（`BUG-007`）。
- 强化在线自更新：`verify_remote_checksum` 在配置 `SEEDER_GITHUB_SHA256_URL` 后严格失败关闭并锚定 64 位十六进制边界；`resolve_script_path` 与 `update_script` 改为解引用符号链接真实目标并原子 `mv` 替换（`BUG-004`、`BUG-005`）。
- 为私有 `.torrent` 公网暂存上传增加 Passkey 泄露风险强制确认（非交互模式需显式传入 `--allow-public-upload` 或 `SEEDER_ALLOW_PUBLIC_UPLOAD=1`，单传 `-y` 拒绝），并将上传短链改为 96-bit 高熵随机十六进制前缀（`BUG-018`）。
- 修复 `download_file` URL 选项注入、缺失超时与 BusyBox `wget` 兼容问题，以及 `calculate_sha256` 处理含反斜杠或 `-` 开头文件名时的异常（`BUG-020`、`BUG-021`）。

### 修复

- **路径与制种**（`BUG-006`、`BUG-008`..`BUG-011`、`BUG-015`、`BUG-029`..`BUG-032`）：统一规范化 `.`/`..`/`/` 与尾随斜杠路径，全局补齐 `--` 与 `./` 保护以防御 `-` 开头路径注入；转义 `find -path` 中的通配符（`[...]`/`*`/`?`）；支持符号链接目录与文件解引用；修复单文件模式生成真单文件种子、跨设备硬链接回退与 `thumbs_<完整文件名>` 隔离目录；修复 `mktorrent` 在 `set -o pipefail` 下的排除探测、`thumbs`/`thumbs_new` 体积计算一致性与原子写盘。
- **媒体与上传**（`BUG-012`..`BUG-017`、`BUG-022`..`BUG-028`、`BUG-033`、`BUG-049`..`BUG-050`）：修复 `.pending/` 空目录树永久泄漏及切换缩略图模式误清门禁；详细缩略图保留完整源文件名与扩展名防止同名异格式覆盖；修复 FFmpeg `%`/`:`/`side_data` 尾逗号及 `drawtext` 临时目录特殊字符转义，并为全部 `ffmpeg` 调用添加 `-nostdin`；统一合并与详细模式 `< 10` 秒短视频阈值与 `.pending` 清理；支持大小写无关视频扩展名匹配；分离 `curl` stderr、严格解析 JSON 返回 URL、按字典序排序分卷上传并修复相对 `TMPDIR` 压缩失败与交互上传缺暂停问题。
- **CLI、交互与兼容性**（`BUG-034`..`BUG-048`、`BUG-051`..`BUG-054`）：修复交互菜单 EOF 死循环；消除 Bash 4+ 语法（`${var,,}`）与 GNU `sort -V`，实现 Bash 3.2+ 兼容与纯 Bash SemVer 比较；支持多 CLI 动作按固定流水线顺序执行；修复 `HUP`/`INT`/`TERM` 信号清理、`clear_screen` 非 TTY 污染、`color_echo`/`check_color_support` 边界、`CDPATH` 与 `/etc/os-release` 全局污染、RHEL/CentOS 缺少 `p7zip-plugins` 提示及多处返回码吞噬问题。

### 新增与文档

- 新增 `--no-cache`、`--save-config`、`-l auto`、`-y` / `--yes`、`--thumb-mode`、`--include-thumbs` / `--exclude-thumbs`、`--allow-public-upload` 等非交互 CLI 参数。
- 同步修订 `README.md`（`DOC-001`..`DOC-006`）：修正下载命令、移除未使用的 `imagemagick` 并补全 `ffprobe`/`curl`/`p7zip-plugins` 依赖清单、修正 CLI 示例、分片默认值与产物目录结构。

---

## [1.0.3] - 2026-09-09

> 对应提交：`47c94db`。

### 新增与改进

- 完善单文件做种与目录递归扫描能力（`analyze_source_path`、`prepare_single_file_torrent_source`、`prepare_filtered_torrent_source`）。
- 完善 `thumbs` 缩略图流水线及 `.pending` 完成度校验门禁（`create_thumbnail_markers`、`has_pending_thumbnail_markers`、`remove_thumbnail_marker`）。
- 新增本地配置缓存读写与清除机制（`load_config_cache`、`save_config_cache`、`clear_config_cache`）及基于目录体积的自动分片指数计算（`calculate_auto_piece_size`，默认 `18–26`，目标约 20,000 片）。
- 增加旧版 `mktorrent`（无 `-e`/`--exclude` 参数）的过滤暂存兼容、系统依赖检测与全局临时路径注册清理机制（`register_temp_path`、`remove_temp_path`、`cleanup_temp_paths`）。
- 引入安全的 GitHub 在线自更新框架（支持版本提取、路径解析、`bash -n` 语法校验与可选 SHA-256 校验）。

---

## [1.0.2] - 2025-07-28

> 对应提交：`97a7073`、`80a120e`、`e29ade5`、`00cce06`、`c4cadcd`。

### 改进

- 新增通用终端交互工具函数：`clear_screen`、`pause_and_continue`、`color_echo`、`show_separator`。
- 全面优化主菜单、设置菜单、快捷功能菜单、上传菜单及版本信息、当前设置、检查更新、制种与视频信息输出的清屏、分隔线、彩色状态反馈（红/绿/黄）与按回车继续体验。
- 优化种子文件、上传文件、压缩包与文件夹大小的自动 MB/KB 友好显示。
- 清理冗余调试输出，简化系统依赖检查、缩略图进度、压缩上传与字体下载展示过程。
- 编写并完善初版中文 `README.md` 项目使用文档。

---

## [1.0.1] - 2025-07-28

> 对应提交：`43f9ee6`、`1f28780`。

### 新增

- 初始化项目仓库（添加 MIT [LICENSE](LICENSE) 与基础 [README.md](README.md)），发布首个完整脚本 `seeder_improved.sh`（`v1.0.1`）。
- 实现 PT 做种与媒体处理核心功能：交互式菜单与基础 CLI 参数解析、`mktorrent` 私人/公开种子生成与分片配置、`ffmpeg`/`ffprobe` 合并缩略图与 4×4 详细缩略图生成、`mediainfo` 最大视频媒体信息提取、`7z` 压缩分卷及临时文件分享上传、系统依赖检查与基础在线更新功能。
