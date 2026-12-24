<p align="center">
  <img src="assets/logo-full.png" alt="SeederImproved" width="460">
</p>

<p align="center">
  <strong>兼容 Bash 3.2+ 的命令行 PT 做种与媒体预览工具（v1.0.5）</strong><br>
  集成智能制种、PotPlayer 风格缩略图、单段与 4×4 动图（GIF / WebP）、MediaInfo 与临时分享上传
</p>

<p align="center">
  <a href="#快速开始">快速开始</a> ·
  <a href="#核心特性">核心特性</a> ·
  <a href="USAGE.md">详细使用文档 (USAGE.md)</a> ·
  <a href="CHANGELOG.md">更新日志 (CHANGELOG.md)</a>
</p>

---

## 核心特性

- **智能制种与 3 层防自包含**：支持目录/单文件做种、私人/公开种子与自动分片优化（默认目标约 20,000 片）；种子默认输出至当前任务目录，内置 **3 层防自包含竞争保护** 与未完成 `.pending` 拦截，绝不将自身种子或残缺预览图打入包内。
- **PotPlayer 风格顶部留白 + 内置矢量 SVG Logo 零落盘**：统一采用纯白独立元数据栏与深色抗锯齿字（第 1 帧零遮挡、CJK 感知折行防重叠）；脚本直接内嵌纯几何 SVG 矢量 Logo，仅在单次运行临时沙盒中渲染并随退出自动清理，**不在用户系统写入任何持久化 Logo 文件**，亦支持 `--logo` 覆写或 `--no-logo` 关闭。
- **单段精彩动图与 4×4 动图拼图（GIF / Animated WebP）**：支持自定义时段单段截取及多宫格（默认 `4x4`，支持 `2<=R*C<=25`）动图拼图，采用 N 路独立 `-ss` 快速寻帧与 3 轮确定性体积自动收敛，统一收纳至 `$THUMBS_DIR/gif/{clips,grid}/`。
- **全局 `seeder` 命令与默认 `$PWD` 工作流**：通过 `--install` 一键免 `sudo` 注册用户级全局命令 `~/.local/bin/seeder`，进入任意发布目录直接执行即可处理当前目录；同时提供上下文交互式菜单与 7 步固定序 CLI 自动化流水线。
- **MediaInfo、自动分卷上传与安全自更新**：支持一键提取最大视频 `mediainfo`、`7z` 极限压缩及超 25 MiB 自动 25 MB 分卷上传（支持 `--upload-exclude-gif` 精准排除顶层 `gif/`）、私有 `.torrent` 上传强制 Passkey 风险确认，以及支持 SHA-256 校验的原子在线自更新。
- **纯 FFmpeg 零新增强制依赖 & 跨平台**：静态拼图、动图与内置 SVG 渲染全部基于原生 `ffmpeg` + `ffprobe`，不引入 ImageMagick 或 Python Pillow 强制依赖；严守 Bash 3.2+ 兼容，覆盖 Debian/Ubuntu、CentOS/RHEL/Fedora、Arch Linux 与 macOS。

## 快速开始

### 3 步上手

```bash
# 1. 下载脚本并赋予执行权限
curl -fsSL -o seeder_improved.sh https://raw.githubusercontent.com/Lord2333/seeder_improved/main/seeder_improved.sh
chmod +x seeder_improved.sh

# 2. 注册全局 seeder 命令（默认用户级 ~/.local/bin/seeder，免 sudo）
./seeder_improved.sh --install

# 3. 进入目标发布目录，直接启动交互式菜单（默认以当前目录 $PWD 为任务根目录）
cd /path/to/your/release_folder
seeder
```

> 若提示 `seeder: command not found`，请按 `--install` 打印的指引将 `~/.local/bin` 加入 `$PATH`；也可随时通过 `./seeder_improved.sh` 直接运行脚本。

### 常用命令示例

```bash
# 对当前目录 ($PWD) 快速制种（种子默认输出到当前目录，内置 3 层防自包含）
seeder -a http://tracker.example.com/announce --generate-torrent

# 生成 PotPlayer 风格 4×4 静态缩略图（默认自带内置矢量 SVG Logo）
seeder /path/to/videos --generate-thumbnails --thumb-mode detailed --header-note "Released by Demo"

# 制作单段精彩动图（GIF）与 4×4 动图拼图（Animated WebP）
seeder /path/to/movie.mkv --generate-gif --gif-start 00:15 --gif-duration 5 --gif-format gif
seeder /path/to/videos --generate-gif-grid --gif-grid 4x4 --gif-format webp

# 一站式自动化流水线（静态图 + 动图拼图 + 排除缩略图制种 + 仅上传静态图）
seeder --no-cache /path/to/videos -a http://tracker.example.com/announce \
  --generate-thumbnails --thumb-mode both \
  --generate-gif-grid --generate-torrent --exclude-thumbs \
  --upload-thumbs --upload-exclude-gif

# 检查 GitHub 最新版本并在线更新
seeder --update
```

## 依赖说明

采用三层按需依赖策略，可选工具缺失不阻塞交互主菜单进入：

- **核心必需**：`ffmpeg`、`ffprobe`（通常随 `ffmpeg` 提供）、`mktorrent`
- **常用可选**：`mediainfo`（媒体信息）、`curl`（上传 / 在线更新 / 首次字体缓存）、`7z`（缩略图压缩与分卷上传）
- **静默增强**：`gifsicle`（GIF 超限二次压缩）、`fc-list`（字体扫描）、`rsvg-convert` / `inkscape` / `magick` / `cairosvg`（复杂外部 SVG 光栅化）

各系统（Debian/Ubuntu、CentOS/RHEL/Fedora、Arch Linux、macOS）详细安装命令请参阅 **[USAGE.md · 依赖说明](USAGE.md#依赖说明)**。

## 详细文档指引

完整参数说明、配置项与排错手册已整理至 **[USAGE.md](USAGE.md)**：

| 主题 | 文档章节 |
|------|----------|
| 安装、卸载、`PATH` 配置与默认 `$PWD` 迁移规则 | [安装与全局命令](USAGE.md#安装与全局命令) |
| 三层依赖与各 Linux / macOS 发行版安装命令 | [依赖说明](USAGE.md#依赖说明) |
| 交互式主菜单、目录切换与单视频编号点选器 | [交互式使用](USAGE.md#交互式使用) |
| PotPlayer 顶部留白 Header、内置 SVG 零落盘渲染与自定义 Logo 规范 | [静态缩略图与内置 Logo](USAGE.md#静态缩略图与内置-logo) |
| 单段动图、4×4 / `RxC` 动图拼图、GIF/WebP 切换与 3 轮体积收敛 | [动图制作指南](USAGE.md#动图制作指南) |
| 3 层防自包含、单文件种子结构与 `mktorrent 1.1` 分片范围 | [种子生成与防自包含](USAGE.md#种子生成与防自包含) |
| 25 MiB 自动分卷上传、Passkey 防护与 SHA-256 在线自更新 | [文件上传与在线自更新](USAGE.md#文件上传与在线自更新) |
| 7 步执行流水线、全量 CLI 参数表与多场景命令示例 | [命令行完整参考](USAGE.md#命令行完整参考) |
| XDG 目录规范、全部 21 项持久化配置键与全部 13 项环境变量 | [配置缓存与环境变量](USAGE.md#配置缓存与环境变量) |
| 产物目录结构、安全机制与常见问题（FAQ） | [目录结构](USAGE.md#目录结构) · [安全机制与常见问题](USAGE.md#安全机制与常见问题) |

## 更新日志

- **v1.0.5**（2026-12-24）：新增 `--install` / `--uninstall` 全局 `seeder` 命令注册与双启动模式；默认任务目录统一为 `$PWD`（旧脚本可加 `--use-cached-dir` 兼容）并实现种子 3 层防自包含；全新 PotPlayer 风格纯白顶部 Header 与脚本内嵌纯矢量 SVG Logo（零系统落盘，纯 POSIX `awk` + FFmpeg `libass` 零依赖直渲）；新增单段精彩动图与 4×4（`2<=R*C<=25`）动图拼图（GIF / WebP、3 轮体积收敛）及三层依赖与 XDG 规范解耦。
- **v1.0.4**（2026-12-24）：全面修复 60 项安全、健壮性与文档审计缺陷，强化缓存权限（`0700`/`0600`）、私有种子上传确认与原子更新保护。
- **v1.0.3**（2026-09-09）：完善单文件与递归扫描、`thumbs` 缩略图与 `.pending` 校验、配置缓存、自动分片、旧版 `mktorrent` 兼容及安全在线自更新框架。

完整版本变更记录与缺陷修复明细请参阅 **[CHANGELOG.md](CHANGELOG.md)**。

## 许可证与支持

本项目基于 **[MIT License](LICENSE)** 开源。问题反馈或功能建议欢迎前往 [GitHub Issues](https://github.com/Lord2333/seeder_improved/issues) 提交，或直接发起 Pull Request。

---

![访客计数](https://count.getloli.com/@:seeder_improved?name=%3Aseeder_improved&theme=gelbooru&padding=7&offset=0&align=center&scale=1&pixelated=1&darkmode=auto)
