<p align="center">
  <img src="assets/logo-full.png" alt="SeederImproved" width="460">
</p>

<p align="center">
  <strong>兼容 Bash 3.2+ 的命令行 PT 做种与媒体预览工具（v1.0.6）</strong><br>
  短域名 <code>si.j8.pics</code> 一行即开即用，集成智能制种、PotPlayer 风格缩略图、单段与 4×4 动图（GIF / WebP）、MediaInfo 与分卷上传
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

- **短域名双入口与即开即用（`si.j8.pics`）**：浏览器访问 [https://si.j8.pics](https://si.j8.pics) 展示精简中文引导页；终端执行 `bash <(curl -sL si.j8.pics)` 通过临时沙盒拉起交互菜单，**退出自动清理不写盘**，并在主菜单一级直接提供 `安装/卸载 seeder 命令` 与 `检查更新` 入口。
- **智能制种与 3 层防自包含**：支持目录/单文件做种、私人/公开种子与自动分片优化（默认目标约 20,000 片）；种子默认输出至当前任务目录，内置 **3 层防自包含竞争保护** 与未完成 `.pending` 拦截，绝不将自身种子或残缺预览图打入包内。
- **PotPlayer 风格顶部留白 + 内置矢量 SVG Logo 零落盘**：统一采用纯白独立元数据栏与深色抗锯齿字，精简核心元数据字段（单视频 4 项：文件名 / 大小 / 分辨率 / 时长；合并图 3 项：目录 / 视频数 / 总大小），顶栏采用**紧凑半帧高（`0.50×` 单帧高，偶数对齐并带可读最小高度下限且不高于单帧）**；脚本内嵌纯几何 SVG 矢量 Logo，仅在临时沙盒渲染并随退出销毁，**不在用户系统写入任何持久化 Logo 文件**，支持 `--logo` 覆写或 `--no-logo` 关闭。
- **单段精彩动图与 4×4 动图拼图（GIF / Animated WebP）**：支持自定义时段单段截取及多宫格（默认 `4x4`，支持 `2<=R*C<=25`）动图拼图，采用 N 路独立 `-ss` 快速寻帧与 3 轮确定性体积自动收敛，统一收纳至 `$THUMBS_DIR/gif/{clips,grid}/`。
- **全局 `seeder` 命令与默认 `$PWD` 工作流**：通过主菜单 `[5]` 或 `--install` 免 `sudo` 注册用户级全局命令 `~/.local/bin/seeder`，进入任意发布目录直接执行即可处理当前目录；支持 7 步固定序 CLI 自动化流水线与短域名镜像更新回退。
- **MediaInfo、自动分卷上传与跨平台零额外强制依赖**：支持最大视频 `mediainfo`、`7z` 极限压缩与超 25 MiB 自动 25 MB 分卷上传（`--upload-exclude-gif` 精准排除顶层 `gif/`）、私有种子 Passkey 确认与 SHA-256 自更新；静态拼图、动图与内置 SVG 均基于原生 `ffmpeg` + `ffprobe`，严格兼容 Bash 3.2+（Linux / macOS）。

## 快速开始

### 一行短命令即开即用（推荐）

访问引导页 **[https://si.j8.pics](https://si.j8.pics)**，或在任意终端直接运行：

```bash
# 1. 在线临时启动交互式主菜单（即开即用不写盘，退出自动清理临时目录）
bash <(curl -sL si.j8.pics)

# 2. 直接拉取并注册全局 seeder 命令（默认用户级 ~/.local/bin/seeder，免 sudo；也可在主菜单按 [5] 安装）
bash <(curl -sL si.j8.pics) --install
```

> 若暂不安装，也可在发布目录直接执行 `bash <(curl -sL si.j8.pics)` 处理当前目录（`$PWD`）；已注册 `seeder` 后，在任意目录输入 `seeder` 即可启动（如提示 `command not found`，请按安装提示将 `~/.local/bin` 加入 `$PATH`）。

### 手动下载单文件（备选）

```bash
curl -fsSL -o seeder_improved.sh https://raw.githubusercontent.com/Lord2333/seeder_improved/main/seeder_improved.sh
chmod +x seeder_improved.sh
./seeder_improved.sh --install   # 注册全局 seeder 命令，或直接 ./seeder_improved.sh 运行
```

### 常用命令示例

```bash
# 对当前目录 ($PWD) 快速制种（种子默认输出到当前目录，内置 3 层防自包含）
seeder -a http://tracker.example.com/announce --generate-torrent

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

# 检查最新版本并在线更新（默认 GitHub Raw，失败自动回退 si.j8.pics 镜像）
seeder --update
```

## 依赖说明

采用三层按需依赖策略，可选工具缺失不阻塞交互主菜单进入：

- **核心必需**：`ffmpeg`、`ffprobe`（通常随 `ffmpeg` 提供）、`mktorrent`
- **常用可选**：`mediainfo`（媒体信息）、`curl`（上传 / 在线更新 / 首次字体缓存）、`7z`（缩略图压缩与分卷上传）
- **静默增强**：`gifsicle`（GIF 超限二次压缩）、`fc-list`（字体扫描）、`rsvg-convert` / `inkscape` / `magick` / `cairosvg`（复杂外部 SVG 光栅化）

各系统（Debian/Ubuntu、CentOS/RHEL/Fedora、Arch Linux、macOS）详细安装命令请参阅 **[USAGE.md · 依赖说明](USAGE.md#依赖说明)**。

## 详细文档指引

完整参数说明、配置项、自部署指南与排错手册已整理至 **[USAGE.md](USAGE.md)** 与 **[web/DEPLOY.md](web/DEPLOY.md)**：

| 主题 | 文档章节 |
|------|----------|
| 短域名临时启动、安装卸载、`PATH` 配置与默认 `$PWD` 规则 | [安装与全局命令](USAGE.md#安装与全局命令) |
| 三层依赖与各 Linux / macOS 发行版安装命令 | [依赖说明](USAGE.md#依赖说明) |
| 交互式 1–7 一级主菜单、目录切换与单视频编号点选器 | [交互式使用](USAGE.md#交互式使用) |
| PotPlayer 顶部留白 Header、内置 SVG 零落盘渲染与自定义 Logo 规范 | [静态缩略图与内置 Logo](USAGE.md#静态缩略图与内置-logo) |
| 单段动图、4×4 / `RxC` 动图拼图、GIF/WebP 切换与 3 轮体积收敛 | [动图制作指南](USAGE.md#动图制作指南) |
| 3 层防自包含、单文件种子结构与 `mktorrent 1.1` 分片范围 | [种子生成与防自包含](USAGE.md#种子生成与防自包含) |
| 25 MiB 自动分卷上传、Passkey 防护与在线自更新回退 | [文件上传与在线自更新](USAGE.md#文件上传与在线自更新) |
| 7 步执行流水线、全量 CLI 参数表与多场景命令示例 | [命令行完整参考](USAGE.md#命令行完整参考) |
| XDG 目录规范、全部 20 项持久化配置键与全部 16 项环境变量 | [配置缓存与环境变量](USAGE.md#配置缓存与环境变量) |
| Cloudflare Workers + D1 短域名引导站零成本部署指南 | [web/DEPLOY.md](web/DEPLOY.md) |
| 产物目录结构、安全机制与常见问题（FAQ） | [目录结构](USAGE.md#目录结构) · [安全机制与常见问题](USAGE.md#安全机制与常见问题) |

## 更新日志

- **v1.0.6**（2026-12-28）：新增 `si.j8.pics` 短域名双入口与 Cloudflare Workers + D1 零成本中文引导站（`web/`）；支持 `bash <(curl -sL si.j8.pics)` 方案 A 在线临时启动（退出自动清理 `/tmp` 零写盘，兼容 `curl | bash`）；主菜单一级提升 `5. 安装/卸载 seeder 命令`、`6. 检查更新`、`7. 显示版本信息`；新增临时启动防 `/tmp` 断链软链拦截、已安装 `seeder` 定向更新与默认 GitHub Raw 失败自动回退 `si.j8.pics/seeder_improved.sh` 镜像。
- **v1.0.5**（2026-12-24）：新增 `--install` / `--uninstall` 全局 `seeder` 命令注册与双启动模式；默认任务目录统一为 `$PWD` 并实现种子 3 层防自包含；全新 PotPlayer 风格纯白顶部 Header（紧凑半帧高 `0.50×`）与脚本内嵌纯矢量 SVG Logo（零落盘）；新增单段动图与 4×4 动图拼图（GIF / WebP、3 轮体积收敛）及三层依赖与 XDG 解耦。
- **v1.0.4**（2026-12-24）：全面修复 60 项安全、健壮性与文档审计缺陷，强化缓存权限（`0700`/`0600`）、私有种子上传确认与原子更新保护。
- **v1.0.3**（2026-09-09）：完善单文件与递归扫描、`thumbs` 缩略图与 `.pending` 校验、配置缓存、自动分片、旧版 `mktorrent` 兼容及安全在线自更新框架。

完整版本变更记录与缺陷修复明细请参阅 **[CHANGELOG.md](CHANGELOG.md)**。

## 许可证与支持

本项目基于 **[MIT License](LICENSE)** 开源。问题反馈或功能建议欢迎前往 [GitHub Issues](https://github.com/Lord2333/seeder_improved/issues) 提交，或直接发起 Pull Request。

---

![访客计数](https://count.getloli.com/@:seeder_improved?name=%3Aseeder_improved&theme=gelbooru&padding=7&offset=0&align=center&scale=1&pixelated=1&darkmode=auto)
