# 更新日志 (Changelog)

[← 返回项目主页 (README.md)](README.md) · [详细使用文档 (USAGE.md)](USAGE.md)

本项目的所有重要变更都将记录在此文件中。

本变更日志遵循 [Keep a Changelog](https://keepachangelog.com/zh-CN/1.1.0/) 规范，版本号遵循 [语义化版本（SemVer）](https://semver.org/lang/zh-CN/)。

---

## [1.0.11] - 2027-01-01

### 新增

- **公开种子（BT）自动获取一条最佳公开 Tracker（`REQ-BT-01`）**：
  - 在制作公开 BT 种子（`IS_PRIVATE="0"`）且通过源路径、分片、依赖与输出目录前置校验后，交互模式自动询问是否联网获取一条最佳公开 Tracker（区分 `TRACKER_URL` 为空与已有配置场景，并支持跳过以生成无 Tracker 纯 DHT 公开种子；菜单 `[7]` 同步支持输入 `none`/`clear` 清空 Tracker 并补充公开种子提示）。
  - 新增 `parse_first_valid_public_tracker()` 与 `fetch_best_public_tracker()`：复用 `download_file()`（向后兼容扩展可选超时参数 `[max_time=300] [connect_timeout=15]`，拉取列表采用 `15s/8s` 短超时并保持 HTTPS / TLS 1.2 强制校验）从主源 `https://raw.githubusercontent.com/ngosang/trackerslist/master/trackers_best.txt` 拉取列表，主源失败时自动回退至 jsDelivr 镜像 `https://cdn.jsdelivr.net/gh/ngosang/trackerslist@master/trackers_best.txt`；严格过滤 UTF-8 BOM、CRLF、空行、`#` 注释、内部空白/控制字符、非白名单协议与英文逗号 `,`（防 `mktorrent -a` 单行注入多 Tracker），仅校验并提取**第 1 条**合法 `udp://` / `http://` / `https://` 地址。
  - 新增 CLI 标志 `--auto-public-tracker`（BT 公开制种自动拉取 1 条最佳公开 Tracker，默认拉取失败严格失败关闭）与 `--allow-trackerless-fallback`（允许拉取失败时降级生成无 Tracker 纯 DHT 公开种子）；新增 3 项环境变量 `SEEDER_PUBLIC_TRACKER_LIST_URL`（自定义非空地址时自动禁用默认镜像回退）、`SEEDER_PUBLIC_TRACKER_FALLBACK_URL`（显式设为空串 `""` 可禁用回退）与 `SEEDER_ALLOW_TRACKERLESS_FALLBACK`。
- **公开种子制种完成后自动显示磁力链接与 `InfoHash`（`REQ-BT-02`）**：
  - 公开 BT 种子原子发布 `.torrent` 成功后，先清理原地进度条（`progress_ui_clear`），再于 `progress_ui_summary` 汇总内展示本次 `Tracker`、40 位小写十六进制 `InfoHash` 以及独立整行、无前导空格与无 ANSI 转义码的 RFC 3986 编码 `magnet:?xt=urn:btih:...` 链接（位于交互暂停之前防清屏吞掉输出，便于直接三击复制或脚本提取；纯 DHT 无 Tracker 种子绝不附加空 `&tr=`）。
  - 新增零新增强制依赖、二进制安全（完整免疫 `info.pieces` 中 `\x00` 字节与非 UTF-8 字节）的 `extract_torrent_magnet()` 三级互斥引擎：Tier 1 优先采用 `python3` 标准库严格 Bencode 解析（`MAX_DEPTH=64`、`memoryview` 零拷贝 SHA-1、`name.utf-8` 优先回退 `name`、`announce` + `announce-list` 保序去重）；无 `python3` 时自动启用 Tier 2 `perl` 纯字节 `:raw` 解析（Tier 2a 优先 `Digest::SHA`，缺失时自动走 Tier 2b 隔离临时文件 + `sha1sum` / `shasum -a 1` / `openssl dgst -sha1` 规避管道死锁）；两者均不可用时走 Tier 3 优雅降级（返回 `127` 并输出非阻塞提示，制种仍正常返回 `0`）。

### 安全与兼容

- **PT 私人种子安全隔离与持久化配置零污染（`REQ-BT-03`）**：
  - 严守 PT 红线：`IS_PRIVATE="1"` 时绝不询问或附带公开 Tracker、绝不计算或显示磁力链接；CLI 传入 `--auto-public-tracker` 但处于 PT 模式或同时显式指定 `-a/--announce` 时在 `parse_arguments()` 前置报错拒绝并在 `generate_torrent()` 入口二次断言防御；底层 `extract_torrent_magnet()` 内置 BEP 27 `info.private == 1` 纵深防泄守卫（返回退出码 `2` 且引擎互斥绝不回退重试）。
  - 新增 `is_likely_private_tracker_url()` 启发式识别常见私有站鉴权参数（`passkey=`、`authkey=`、`torrent_pass=`、`secret=`、`announce_key=`、`/passkey/`）：BT 公开制种检测到缓存中的疑似私有地址时，交互模式输出黄色告警并默认引导临时替换（禁止回退使用疑似私有地址，且拒绝/EOF/非法输入严格失败关闭），非交互 `-y` 模式直接失败关闭以杜绝 Passkey 误泄。
  - 公开制种自动获取的公开 Tracker 仅存于局部变量 `effective_tracker` 透传给 `build_mktorrent_args()`，**绝不修改**全局 `TRACKER_URL` 或覆盖磁盘配置缓存 `config.conf`。
- **纯 DHT 无 Tracker 兼容、Bash 3.2+ 与既有契约保障**：
  - 改造 `build_mktorrent_args()` 支持可选第 2 参数 `effective_tracker`（按参数个数严格区分未传参回退与显式空串 `""`，纯 DHT 场景彻底省略 `-a` 而不回退全局 `TRACKER_URL`）；无 Tracker 制种遇到老旧 `mktorrent` 强制要求 `-a` 报错时补充清晰诊断提示。
  - 非交互 `-y` 模式在未配置 Tracker 且未传 `--auto-public-tracker` 时零意外外网请求，直接生成纯 DHT 公开种子；所有新增代码严格保持 Bash 3.2+ 兼容与 `register_temp_path`/`remove_temp_path` 临时文件全路径清理，新增无值布尔标志不进入 `main()` 预扫描 `skip_next=1` 白名单。

### 文档与测试

- **版本号升级与文档同步（`REQ-BT-DOC`）**：升级脚本版本号 `SCRIPT_VERSION` 至 `1.0.11`，同步更新 `show_help()`、`show_current_settings()`、[README.md](README.md)、[USAGE.md](USAGE.md)（补充公开种子自动最佳公开 Tracker 与磁力链接章节、CLI 标志与示例、环境变量表扩展至 21 项及 PT/无 `python3` 磁力 FAQ）与本变更日志。
- **新增 v1.0.11 公开种子 Tracker 与磁力链接回归测试**：新增 `tests/test_v111_bt_tracker_magnet.sh` 自动化回归测试套件（基于本地自签 HTTPS Mock 服务与隔离 `/tmp` 沙盒、零公网依赖），覆盖 `TC-01`–`TC-19` 全量场景（含 BT 交互与非交互分支、PT Passkey 隔离与缓存零污染、BEP 27 `rc=2` 守卫与引擎互斥、列表畸形与逗号注入过滤、镜像回退与失败降级、中文/特殊符号/`\x00` 字节种子磁力精度、Tier 1 `python3` / Tier 2a+2b `perl` / Tier 3 全链路验证及静态 Bash 3.2+ 扫描）。

---

## [1.0.10] - 2027-01-01

### 修复

- **修复极简 Linux 服务器（如 Ubuntu 22.04 无系统中文字体）下 `libass` 顶部信息栏中文标签显示 `□□□` 方框乱码**：
  - `render_header_strip()` 将中文字体可用性判定提前至 `raw_records` 组装与折行排版之前，修复 `libass` 路径过去固定采用 `Sans` 且未检查系统 CJK 字体或调用 `ensure_thumbnail_font()` 导致无中文字体环境出现 `□□□`（tofu）方框的问题。
  - 新增 `system_has_any_cjk_font()`：存在 `fc-list` 时查询 `fc-list ':lang=zh' file` 并验证可读非空字体文件（自动尊重 `FONTCONFIG_FILE`）；缺失 `fc-list` 时自动扫描常见 Linux/macOS 字体目录。系统已有中文字体时零下载直出；缺失时自动复用或原子单次下载持久化字体 `${XDG_CACHE_HOME:-~/.cache}/seeder_improved/fonts/LXGWWenKai-Regular.ttf`，保留原始扩展名（`.ttf`/`.otf`/`.ttc`/`.otc`）拷入隔离沙盒为 `header_font.<ext>` 并通过 `:fontsdir=.` 注入 `libass` 渲染清晰中文，绝不在 `$THUMBS_DIR` 残留字体文件。
  - 新增三级字族名解析函数 `resolve_font_family_name()`：优先使用 `fc-query --format='%{family[0]}\n'`（兼容 `.ttc` 多面字体），缺失时通过内置文件名映射识别 `LXGW WenKai` / `LXGW WenKai Mono`（零外部工具依赖），并支持 `python3` 解析 OpenType/TrueType/TTC `name` 表（优先 `nameID 16`，回退 `nameID 1`）与 ASS 逗号/换行清理；若自定义字体字族仍无法解析且支持 `drawtext` 滤镜，自动平滑回退至 `drawtext`（`fontfile=`）。
  - **离线无中文字体优雅降级为英文 ASCII 标签**：当系统无中文字体且离线/禁用自动下载导致无法获取缓存字体时，自动切换为英文 ASCII 标签（`File` / `Size` / `Resolution` / `Duration` 或 `Directory` / `Videos` / `Total Size`）彻底杜绝 `□□□` 乱码，并通过全局标记 `HEADER_ASCII_WARNED` 确保每次运行仅向 `stderr` 输出一次黄色提示（建议安装 `fonts-wqy-zenhei` / `fonts-noto-cjk` 或联网运行一次自动缓存）。
- **修复渲染告警被调用方吞噬与字体下载提示污染标准输出**：
  - 移除静态 4×4 详图、合并缩略图与动图拼图 3 处 `render_header_strip()` 调用上的外部 `2>"$temp_dir/ffmpeg.err"` 重定向，改为在 `render_header_strip()` 内部按 `ffmpeg` 子命令捕获错误并仅在失败时输出；`ensure_thumbnail_font()` 的下载及异常提示统一配合 `progress_ui_clear` 输出至 `stderr`，避免污染 `stdout`。

### 变更与改进

- **新增 `SEEDER_FONT_DOWNLOAD_URL` 环境变量与扩展系统字体探测**：
  - `ensure_thumbnail_font()` 新增 `SEEDER_FONT_DOWNLOAD_URL` 覆盖支持（默认指向 `LXGWWenKai-Regular.ttf` v1.520 官方 Release，显式设为空串 `""` 可禁用自动下载）。
  - 扩展 `find_system_cjk_ascii_font()` 系统完整字体匹配列表，新增 `*notoserifcjk*`、`*sourcehanserif*`、`*pingfang*`、`*hiraginosansgb*`、`*stheiti*`（同时严格保持 `*DroidSansFallback*` 在 `drawtext` 单字体黑名单中）。
- **补齐依赖检查中文字体提示与帮助文案**：
  - `check_dependencies()` 在未检测到系统中文字体且尚无本地字体缓存时输出非阻塞提示；`show_help()` 新增「字体与渲染环境变量」段落说明 `SEEDER_FONT_PATH` 与 `SEEDER_FONT_DOWNLOAD_URL`。

### 文档与测试

- **版本号升级与文档同步**：升级脚本版本号 `SCRIPT_VERSION` 至 `1.0.10`，同步更新 [README.md](README.md)、[USAGE.md](USAGE.md)（补充 `libass` 中文字体检测与 `:fontsdir=.` 自动加载机制、离线 ASCII 降级 FAQ 及全部 18 项环境变量表）与本变更日志。
- **新增 v1.0.10 零中文字体 `libass` 渲染回归测试**：新增 `tests/test_v110_cjk_font_libass.sh` 回归测试套件，基于最小化 `FONTCONFIG_FILE`（仅含 `DejaVuSans.ttf`）模拟极简 Linux 服务器，覆盖系统字体零下载快路径、`libass :fontsdir=.` 字体缓存与复用、无 `fc-query` 字族解析、离线 ASCII 降级与一次性告警以及 `SEEDER_FONT_PATH` 边界验证。

---

## [1.0.9] - 2027-01-01

### 新增

- **GitHub Actions 自动发布流水线（`.github/workflows/release.yml`）**：
  - 支持推送 `v*` 版本标签（`push.tags: ['v*']`）及手动 `workflow_dispatch`（可选填写 `tag` 输入，留空默认解析为 `v<SCRIPT_VERSION>`）触发自动发布；仅使用官方 `actions/checkout@v4` 与托管环境预装 `gh` CLI（零第三方 Action），权限最小化为 `contents: write` 并按 `ref` 配置并发防重入锁。
  - 自动执行 `bash -n seeder_improved.sh` 语法检查、单行锚定提取并校验 `v${SCRIPT_VERSION} == ${RELEASE_TAG}` 版本一致、生成并自检 GNU 格式 `seeder_improved.sh.sha256`、从 `CHANGELOG.md` 精确提取对应版本变更并附带 Linux / macOS 校验命令（无匹配章节时平滑回退 `--generate-notes`）、幂等创建或覆盖更新 GitHub Release（上传 `seeder_improved.sh` 与 `seeder_improved.sh.sha256`）并核验发布产物非空。

### 变更与改进

- **默认自更新源切换至 GitHub Releases 并默认启用失败关闭 SHA-256 校验**：
  - `GITHUB_RAW_URL` 默认地址切换为 `https://github.com/Lord2333/seeder_improved/releases/latest/download/seeder_improved.sh`。
  - 新增 `SEEDER_GITHUB_SHA256_URL_CUSTOM` 判定：`GITHUB_SHA256_URL` 默认自动指向 `https://github.com/Lord2333/seeder_improved/releases/latest/download/seeder_improved.sh.sha256`，官方常规 `seeder --update` 自动完成 SHA-256 完整性校验（不再弹出「未提供远程 SHA-256」二次确认提示），且下载失败或哈希不匹配严格失败关闭（`-y` / `--yes` 不可绕过）。
  - 自定义 `SEEDER_GITHUB_RAW_URL` 且未设置 `SEEDER_GITHUB_SHA256_URL` 时自动清空默认上游 `.sha256` 地址，避免与官方 Release 哈希错配；显式设置 `SEEDER_GITHUB_SHA256_URL=""` 可手动禁用远程 `.sha256` 拉取；`SEEDER_TRUSTED_UPDATE_SHA256` 仍保持最高优先级。
- **补齐短域名回退链路下的 `.sha256` 校验回退**：
  - `download_remote_script_with_fallback()` 维护 `REMOTE_SCRIPT_USED_SHORT_DOMAIN` 状态标记；当主源失败回退至 `${SHORT_DOMAIN_URL}/seeder_improved.sh` 且主 `.sha256` 拉取失败、未显式自定义 `SEEDER_GITHUB_SHA256_URL` 时，`verify_remote_checksum()` 会继续尝试 `${SHORT_DOMAIN_URL}/seeder_improved.sh.sha256` 完成校验，回退失败（如 404）或哈希不匹配仍严格失败关闭。
- **强化下载重定向安全**：
  - `download_file()` 的 `curl` 调用新增 `--proto-redir '=https'`（配合 `--proto '=https' --tlsv1.2`），确保 GitHub Releases 302 跳转至对象存储全程仅允许 HTTPS 重定向，杜绝协议降级至明文 HTTP。
- **更新指引与帮助输出同步**：
  - 更新 `check_update()` 手动下载与更新日志入口，指向 `${GITHUB_REPO_URL%/}/releases/latest`、`.sha256` 校验文件及 `CHANGELOG.md`；在 `show_help()` 中更新 `--update` 说明并补充 `SEEDER_GITHUB_RAW_URL`、`SEEDER_GITHUB_SHA256_URL`、`SEEDER_TRUSTED_UPDATE_SHA256` 与 `SEEDER_SHORT_DOMAIN_URL` 环境变量摘要。

### 文档与测试

- **版本号升级与文档同步**：升级脚本版本号 `SCRIPT_VERSION` 至 `1.0.9`，同步更新 [README.md](README.md)、[USAGE.md](USAGE.md)（含 GitHub Releases 手动下载校验、默认 SHA-256 自更新机制、环境变量覆盖规则与维护者自动发布流程）与本变更日志。
- **新增 v1.0.9 发布与校验回归测试**：新增 `tests/test_v109_release_sha256.sh` 回归测试套件，覆盖默认 Releases URL、自定义源自动清空与显式空串 opt-out、HTTPS 302 重定向校验、防篡改与 404 失败关闭、短域名 `.sha256` 回退及 `.github/workflows/release.yml` 静态验证。

---

## [1.0.8] - 2027-01-01

### 修复

- **修复 FFmpeg 4.x（Ubuntu 22.04 `ffprobe 4.4.2`）主视频流探测失败（`V108-BUG-001`）**：
  - 将 `get_video_info()` 主视频流探测由 FFmpeg 5.0+ 专属的 `-show_entries ...:stream_side_data=rotation` 改为全版本通用的 `-show_streams`（单次探测仅解析容器与流头，兼容 FFmpeg 4.x–8.x，严禁使用 FFmpeg 4.x 会触发整片逐包扫描卡死的裸 `side_data` / `side_data_list`）。
  - 完整保留全部 17 个既有 `VIDEO_INFO_*` 变量、`[ -z "$var" ]` 首次命中保护、`BUG-023` 尾逗号清理（`LC_ALL=C tr -d ', \t\r'`）及 `TAG:rotate` / Display Matrix `rotation`（`90°/-90°/270°/-270°`）宽高与 DAR 自动互换逻辑，彻底修复动图拼图 100% 误报视频损坏、静态 4×4 详图顶栏分辨率退化为 `Unknown`（竖屏/超宽屏误按 `16:9` 排版）以及选片回显分辨率缺失的问题。
- **增强 `ffprobe` 选项与版本不兼容报错透出防御（`V108-DEF-001`）**：
  - `get_video_info()` 新增 `VIDEO_INFO_PROBE_ERROR` 与 `VIDEO_INFO_PROBE_COMPAT_ERROR` 字段，在单次 `ffprobe` 调用中捕获非零退出码与标准错误，提取精简单行错误摘要并识别 `Failed to set value` / `Invalid argument` / `No match for section` / `Unrecognized option` / `Error setting option` 等环境不兼容特征。
  - `generate_video_gif_grid()` 将探测异常分类写入 `LAST_TASK_ERROR`，精准区分 `ffprobe 探测参数不兼容（请检查 FFmpeg 版本）`、带具体报错原因的损坏文件以及合法纯音频无视频流文件（维持原提示 `无法读取有效视频流（可能损坏或纯音频）`）。
- **补齐 `ffprobe_first_value()` 标准输入隔离**：为 `ffprobe_first_value()` 内的 `ffprobe` 调用补齐 `</dev/null` 重定向，确保全脚本全部 `ffprobe` / `ffmpeg` 调用在交互式终端下均不会吞噬标准输入。

### 变更与改进

- **优化目录设置页路径与括号防终端误染色显示（`V108-UX-001`）**：
  - 将 `choose_dir()` 中快捷指令 `.` 由 `切换到当前终端目录 ($cur_pwd)` 调整为冒号分隔的 `切换到当前终端目录: $cur_pwd`，与上方 `当前任务目录:` / `当前终端目录:` 风格统一且路径位于行尾便于直接复制。
  - 在同页 `当前种子输出` 路径与全角括号 `（跟随任务目录）` / `（固定目录）` 间补充 ASCII 空格，彻底消除现代 SSH 终端路径语法高亮将紧贴路径的括号与状态文字连带着色的问题（非 TTY 输出严格保持零 ANSI 转义污染）。
- **全文件同类路径展示行一致性清理（`V108-UX-002`）**：
  - 同步规范 `choose_dir()`（`t` 分支提示与路径更新回显）、`set_torrent_info()`、`show_current_settings()`、`format_logo_status_brief()`、`configure_header_logo_settings()`、`check_update()`、`detect_install_status()`、`offer_add_dir_to_shell_rc()`、`print_path_setup_hint()`、`install_command()`、`offer_switch_after_ephemeral_install()`、`manage_command_install_menu()` 与 `show_version_info()` 中路径紧贴括号或中文标点的展示文案，全面避免括号连带染色并保持既有命令与菜单关键字兼容。

### 文档与测试

- **版本号升级与文档同步（`V108-DOC-001`）**：升级脚本版本号 `SCRIPT_VERSION` 至 `1.0.8`，同步更新 [README.md](README.md)、[USAGE.md](USAGE.md) 与本变更日志，明确标注兼容 FFmpeg 4.4+（含 Ubuntu 22.04 官方源 `4.4.2`）至 FFmpeg 8.x 及相关排查与界面说明。
- **新增 FFmpeg 4.x 兼容与目录页 UI 回归测试**：新增 `tests/test_v108_ffprobe44_and_dir_ui.sh` 回归测试套件（覆盖目录页渲染与路径括号分离、Mock `ffprobe 4.4.2` 兼容与裸 `side_data` 红线守卫、Display Matrix / `TAG:rotate` 旋转与 `BUG-023` 尾逗号、`V108-DEF-001` 三态错误诊断及性能/静态兼容检查），并同步既有测试套件的版本断言。

---

## [1.0.7] - 2027-01-01

### 新增

- **方案 B 双列三区全直达交互看板（`0-14`）**（详见 [USAGE.md · 交互式使用](USAGE.md#交互式使用)）
  - 重构 `main_menu()` 为 56 列等宽双列三区直达看板（`核心创作与发种` / `参数与样式配置` / `依赖与系统维护`，右列编号 `.` 严格对齐第 31 列），将目录切换、制种、静态缩略图、动图、MediaInfo、打包上传、各类参数、一键安装依赖、命令安装、更新与版本信息全部一级直达。
  - 新增 56 列统一分隔线 `show_separator` / `show_thin_separator`、超 40 字符路径头部省略 `truncate_path_head`、6 列定宽动态状态徽标（`[就绪]`/`[缺核]`/`[缺选]`、`[已装]`/`[冲突]`/`[未装]`）及 `[10] 查看 / 重置配置` 二级子菜单（`config_view_or_reset_menu`）。
- **跨 6 大平台一键安装依赖（主菜单 `[11]`）**（详见 [USAGE.md · 依赖说明](USAGE.md#依赖说明)）
  - 新增 `detect_os_info()`、`detect_pkg_manager()`、`manage_dependencies_menu()`、`install_dependencies_by_tier()` 与分阶段批装 + 逐单元/候选包回退引擎，全面覆盖 `apt-get`（Debian/Ubuntu）、`dnf`/`yum`（Fedora/RHEL/Rocky/Alma/CentOS）、`pacman`（Arch）、`apk`（Alpine）与 `brew`（macOS）。
  - 提供「只安装必要依赖（`ffmpeg`/`mktorrent`）」「安装全部依赖（必要 + `mediainfo`/`curl`/`7z` + `gifsicle`/`fc-list`）」「重新检测依赖状态」三项操作；装完自动执行 `hash -r` 刷新并分类汇总结果。
  - 引入唯一提权封装门禁 `run_pkg_manager_cmd()`：执行前完整预览待执行命令，非 `root` Linux 必须经用户显式输入 `y`（默认 `n`）确认（`DEP_INSTALL_USER_CONFIRMED=1`）方可调用 `sudo`；macOS `brew` 严禁 `sudo` 且拒绝以 `root` 身份运行；交互 TTY 启动缺核心依赖时仅温和询问是否进入 `[11]` 菜单，绝不静默装包。
- **制种与作图极简 2 行原地实时进度 UI 与失败明细查看**（详见 [USAGE.md · 交互式使用](USAGE.md#交互式使用)）
  - 新增 `progress_ui_init()`、`progress_ui_render()`、`progress_ui_clear()`、`progress_ui_record_failure()`、`progress_ui_summary()` 与 `parse_mktorrent_progress_pct()`，全面接入制种（隔离 `mktorrent` 原始刷屏输出并实时解析分片百分比）、静态合并缩略图、静态 4×4 详图、模式 3 双生成、单段动图与单视频/批量动图拼图。
  - 交互 TTY 原地 2 行刷新（第 1 行 `<路径> 正在制种/作图` + 第 2 行总进度条）不堆积历史；结束自动清行展示 `完成：成功 X 个  失败 Y 个`，有失败时提示 **`按 d 查看失败文件`**（按 `d`/`D` 展开失败文件路径与原因明细，按其他键直接返回）；非 TTY / `-y` 环境严格零 ANSI 转义、不阻塞等待按键并将失败明细输出至 `stderr`。
- **在线临时启动装完无缝 `exec` 切换本地与安全临时目录交接回收**
  - `web/src/bootstrap.js` 在全部 3 个主脚本启动分支同行透传 `SEEDER_EPHEMERAL_TMPDIR="$tmp_dir"`（保留 `EXIT`/`HUP`/`INT`/`TERM` 清理陷阱与零 `exec`），并更新 `web/test/worker.test.mjs` 单元测试覆盖。
  - 主脚本新增 `is_safe_ephemeral_run_dir()`、`cleanup_ephemeral_handoff_dir()` 与 `switch_to_installed_seeder()`：在线临时启动在 `[12]` 安装完 `seeder` 后可一键无缝 `exec` 切换至本地已安装命令（立即变为 `[命令模式: seeder]`），并通过内部交接变量 `SEEDER_CLEANUP_EPHEMERAL_DIR` 在新进程启动初期经严格安全校验后立即回收 `/tmp/seeder_run.*` 沙盒。

### 变更与改进

- **智能全局命令安装与 `PATH` 体验升级**：
  - `root` 账号在交互菜单 `[12]` 默认将 `[1]` 推荐为系统级安装 `/usr/local/bin/seeder`；CLI `--install` 新增 `INSTALL_SCOPE_EXPLICIT` 判定，在未显式指定作用域/目录且未设 `XDG_BIN_HOME` 时 `root` 自动选用系统级。
  - 在线临时启动模式下菜单 `[12]` 直接隐藏不可用的软链选项（仅展示独立复制安装与卸载，本机已安装时另展示 `[5] 立即切换运行本地已安装的 seeder`）。
  - 新增 `resolve_shell_rc_file()` 与 `offer_add_dir_to_shell_rc()`：非 `root` 交互安装且目标目录不在 `$PATH` 时，展示待追加行并经用户显式确认（默认 `n`）后幂等安全写入对应 Shell 配置文件（拒写目录或异常软链；CLI 模式严格只读）。
  - 升级 `detect_install_status()` 独立展示用户级与系统级双安装状态不互相遮蔽；升级 `resolve_installed_seeder_target()` 优先命中当前 `$PATH` 中可执行的真实 `seeder`。
- **顶部状态栏与参数表述清理**：
  - 主菜单顶部状态栏配置行统一为 `配置: <种子跟随目录|种子固定目录> | Tracker: <已设|未设>(<PT|BT>)`，移除冗余的 `进度: 开`；`set_torrent_info()`（主菜单 `[7]`）整合 `PT (私人种子) / BT (公开种子)` 与实时进度条开关，`show_current_settings()` 同步展示 `PT/BT` 标识。
  - `check_dependencies()` 补齐静默增强 `gifsicle` 与 `fc-list` 的三层只读计数检测（`CORE_MISSING_COUNT` / `OPT_MISSING_COUNT` / `ENH_MISSING_COUNT`）。
- **引导页、预览图与文档全面同步**：
  - 基于真实 `v1.0.7` 方案 B 双列三区主菜单重绘高清暗色终端截图 `web/public/assets/preview.png`（`1080×760`），并同步更新 `web/public/index.html`、`README.md`、`USAGE.md`（同步全部 17 项环境变量含 `SEEDER_EPHEMERAL_TMPDIR`）与本变更日志。

### 修复

- **修复 macOS 平台探测大小写问题**：`detect_os()` / `detect_os_info()` 将 macOS 统一规范为小写 `darwin`，修复 `detect_pkg_manager()` 下 Homebrew 识别链路。
- **修复交互子菜单返回体验与历史编号/废弃文案残留**：修复 `upload_files()` 选择后无法循环返回的问题（改为 `while true` 循环直至输入 `0`）；`generate_thumbnails()` 新增 `0. 取消并返回主菜单`；清理 `[8]` 拼图设置残留废弃文字；同步根目录 `/` 切换提示为 `[1]` 与 `check_update()` 临时启动安装提示为 `[12]`。

---

## [1.0.6] - 2026-12-28

### 新增

- **短域名双入口与 Cloudflare Workers + D1 零成本中文引导站（`web/`）**（详见 [web/DEPLOY.md](web/DEPLOY.md)）
  - 新增独立子目录 `web/`（`wrangler.toml`、`migrations/0001_init.sql`、`src/bootstrap.js`、`src/worker.js`、`test/worker.test.mjs`、`public/` 及 `DEPLOY.md`），基于 Cloudflare Workers（Static Assets）+ D1 免费版在 `si.j8.pics` 实现同域分流：浏览器返回精简中文引导页，终端 CLI 客户端（`curl`/`wget`/`httpie`/`aria2`/`powershell`/`busybox` 等）或 `?sh=1`/`?raw=1`、`/sh` 返回可执行 Bash 3.2+ 引导脚本并通过 `ctx.waitUntil` 异步原子自增 D1 计数。
  - 新增 `/seeder_improved.sh` 边缘缓存代理（TTL 300s，`X-Seeder-Upstream: github`，不计入启动数）与 `/api/stats` 统计接口（30s 缓存，返回 `{"launches": <number|null>}`），浏览器访问、`HEAD` 探测、`/api/stats` 与 `/seeder_improved.sh` 均不虚增启动计数。
  - 新增精简单页中文引导页（`web/public/`）：沿用 `#0F736B` 品牌青绿与浅/深色主题切换（含首屏防闪烁与深色模式 Logo 高对比背板）、一键复制 `bash <(curl -sL si.j8.pics)`、实时启动计数优雅降级，以及基于真实 `v1.0.6` 主菜单渲染的高清深色终端截图 `public/assets/preview.png`（零第三方追踪器与外部 CDN）。
  - 新增零依赖 Node `node:test` Worker 单元测试套件（`web/test/worker.test.mjs`）。
- **方案 A 轻量引导启动器与在线临时启动模式（`SEEDER_LAUNCH_MODE="ephemeral"`）**
  - 短域名引导脚本严格兼容 Bash 3.2+，采用 `{ ... }` 包裹防 `curl | bash` 半截执行，在独立 `${TMPDIR:-/tmp}/seeder_run.XXXXXX` 下载主脚本并通过 `trap` 在 `EXIT`/`HUP`/`INT`/`TERM` 自动销毁（零 `exec`、退出后 `/tmp` 与 `$HOME` 零残留）；优先拉取 `https://si.j8.pics/seeder_improved.sh` 并在 HTTP 异常或 `bash -n` 校验失败时自动回退 GitHub Raw；支持 `curl`/`wget` 双工具、含空格/空串参数完整透传，以及无头/PTY 安全的 `</dev/tty` 重绑。
  - 主脚本新增 `SEEDER_EPHEMERAL_LAUNCH`、`SEEDER_LAUNCH_ORIGIN`、`SEEDER_SHORT_DOMAIN_URL` 环境变量与 `format_launch_mode_badge()`，在主菜单顶部状态栏、`show_version_info()`、`manage_command_install_menu()` 与 `show_help()` 中清晰展示 `[在线临时启动: si.j8.pics]`。
- **主菜单一级提升安装/卸载与检查更新入口**
  - 重排 `main_menu()` 一级结构：新增 `5. 安装/卸载 seeder 命令（<已安装|冲突|未安装>）`（轻量实时状态徽标）、`6. 检查更新`、`7. 显示版本信息`，同时保留 `settings_menu` 第 6 项作为向后兼容快捷入口。

### 变更与改进

- **在线更新源智能回退（`download_remote_script_with_fallback`）**：`check_update()` 默认优先从 `GITHUB_RAW_URL` 下载；仅当用户未显式设置 `SEEDER_GITHUB_RAW_URL` 且 `SHORT_DOMAIN_URL` 非空（默认 `https://si.j8.pics`）时，主源失败才自动回退至 `${SHORT_DOMAIN_URL%/}/seeder_improved.sh`；显式设置 `SEEDER_GITHUB_RAW_URL` 或 `SEEDER_SHORT_DOMAIN_URL=""` 严格禁用回退。
- **临时启动模式更新协同（`resolve_installed_seeder_target` / `check_update` / `update_script`）**：临时启动下未安装真实 `seeder` 时提示按 `[5]` 安装或附加 `--install`（不覆写 `/tmp` 副本）；已安装真实 `seeder`（优先用户级，其次系统级）时自动提取其本地版本号对比远程并定向备份更新，完成后不重启至 `/tmp` 临时路径。
- **文档全面同步**：更新 [README.md](README.md) 快速开始首推 `bash <(curl -sL si.j8.pics)` 与引导页入口，同步更新 [USAGE.md](USAGE.md) 至 `v1.0.6`（补齐短域名机制、1–7 一级主菜单、更新回退及全部 16 项环境变量），并新增 [web/DEPLOY.md](web/DEPLOY.md)。

### 修复与安全防护

- **临时启动防 `/tmp` 断链软链保护**：`install_command()` 与 `manage_command_install_menu()` 在 `ephemeral` 模式下严格拦截 `symlink` 软链安装（防止临时文件退出销毁后产生悬空断链），放行 `copy` 复制安装并提示退出后直接运行；无写权限时给出的手动 `sudo` 命令自动指向短域名来源而非 `/tmp` 临时路径。
- **第三方同名程序与只读目标保护**：`resolve_installed_seeder_target()` 与 `update_script()` 严格校验 `is_seeder_script_file` 指纹，自动忽略并保护第三方同名 `foreign` 程序；定向更新只读目标或只读目录时完整保留 `NEW-005` 写权限前置校验（零 `.backup.*` 残留、零静默 `sudo`）。
- **Worker 边缘分流与 D1 故障隔离**：非 `GET`/`HEAD` 请求统一返回 `405` + `Allow: GET, HEAD`；空 `User-Agent` 安全走静态网页、`Mozilla/` + `Accept: text/html` 守卫生效；D1 未初始化或执行抛错时绝不阻断 CLI 脚本返回，`/api/stats` 平滑降级返回 `200 {"launches": null}`。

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
  - 持久化配置扩展至 20 项（兼容静默忽略旧配置键 `HEADER_CUSTOM_TEXT`），环境变量扩展至 13 项，CLI 流水线升级为 7 步固定执行顺序（`--update` → `--generate-thumbnails` → `--generate-gif` → `--generate-gif-grid` → `--generate-torrent` → `--upload-thumbs` → `--upload-torrent`）。

- **PotPlayer 风格顶部留白 Header 与脚本内嵌 `logo.svg` 纯矢量零落盘渲染**（详见 [USAGE.md · 静态缩略图与内置 Logo](USAGE.md#静态缩略图与内置-logo)）
  - 新增统一 `render_header_strip` + `vstack` 渲染管线，覆盖静态 4×4 详图、合并缩略图与 4×4 动图拼图；采用独立纯白 `#FFFFFF` 顶部留白元数据栏与深色实心抗锯齿字，**顶栏采用紧凑半帧高（`0.50×` 单帧高，偶数对齐并带可读最小高度下限且不高于单帧）**，彻底消除第 1 帧画面遮挡。
  - 扩展 `get_video_info` 元数据输出（保留原有变量及 `VIDEO_INFO_VCODEC`/`VIDEO_INFO_ACODEC`/`VIDEO_INFO_BYTES`/`VIDEO_INFO_BYTES_COMMA` 内部兼容），顶栏精简展示核心字段：单视频拼图展示 4 项（文件名 / 大小 / 分辨率 / 时长；ASCII 回退 `File` / `Size` / `Resolution` / `Duration`），合并缩略图展示 3 项（目录 / 视频数 / 总大小；ASCII 回退 `Directory` / `Videos` / `Total Size`），体积行仅展示人类可读单位，不渲染音视频解码器行、备注行与精确字节数括号后缀；支持 CJK 感知折行（文件名/目录名最多 2 行并以 `...` 截断）、1 行/2 行自适应字号垂直居中、临界宽度回退二分步进与硬裁切边界，防止超长文件名穿透右侧 Logo。
  - 静态 4×4 详图升级避首尾采样公式 `D * i / 17`、暗色格框与白间隙，以及带半透明暗底衬的单格时间戳（`--timestamp-pos`，默认 `bottom-center`，可选 `bottom-right`/`off`）；新增 `--no-header` 与 `--thumb-width`（`960–4096` 偶数，默认 `2048`，竖屏内置最大高度保护；实际画布宽度按单格偶数像素向下对齐至不超过该值，如 `2048px` 在 4 列布局下产出 `2042px`）。
  - 脚本直接内嵌官方 `512×512` 纯几何 `logo.svg` 矢量源码，仅在单次运行的 `mktemp -d` 沙盒中临时渲染 32-bit RGBA 透明 PNG 并随退出销毁，**绝不向用户系统写入任何持久化 Logo 文件**；支持三层渲染策略（Tier 1 外部光栅化器优先 → Tier 2 内置纯 POSIX `awk` + FFmpeg `libass` 零额外依赖矢量直渲 → Tier 3 优雅降级为无 Logo 宽文本布局），并支持 `--logo`（含 `builtin`/`none`）、`--no-logo`、`SEEDER_LOGO_PATH`、配置键 `LOGO_PATH` 与用户自行放置 `~/.config/seeder_improved/logo.png` 的只读覆盖优先级，同时提供 `SEEDER_DISABLE_ASS` / `SEEDER_DISABLE_ASS_SVG` 调试开关。

- **品牌 Logo 资产与独立文档体系**
  - 新增 `assets/` 品牌与缩略图 Logo 资产（`assets/logo.svg`、`assets/logo.png`、`assets/logo-full.svg`、`assets/logo-full.png`，提交 `d9126a7`）。
  - 新增独立完整工程手册 [USAGE.md](USAGE.md)（全量同步 66 项 CLI 选项、20 项配置键、13 项环境变量、多场景命令示例与 FAQ，补充 Arch Linux `pacman` 安装指引）与本变更日志 [CHANGELOG.md](CHANGELOG.md)。

### 变更与改进

- **`V105-ENH-001` & 方案 D 顶栏重构（精简字段、紧凑半帧高 `0.50×` 与 `--header-note` 向后兼容弃用）**：
  - 精简 `render_header_strip` 输出字段，移除音视频解码器行、备注行与体积行尾部精确字节数括号后缀：单视频拼图保留 4 项（文件名 / 大小 / 分辨率 / 时长；ASCII 回退 `File` / `Size` / `Resolution` / `Duration`），合并缩略图保留 3 项（目录 / 视频数 / 总大小；ASCII 回退 `Directory` / `Videos` / `Total Size`），大小与总大小仅展示人类可读单位（如 `4.6GB`、`226.4GB`）；`get_video_info` 内保留 `VIDEO_INFO_VCODEC` / `VIDEO_INFO_ACODEC` / `VIDEO_INFO_BYTES` / `VIDEO_INFO_BYTES_COMMA` / `format_number_commas` 及 `render_header_strip` 既有 `combined` 5 参/4 参签名以保持向后兼容。
  - 新增 `compute_compact_header_height` 并扩展 `render_header_strip` 支持固定目标高度 `target_h`，将三类拼图顶栏高度统一收紧为方案 D **紧凑半帧高（`0.50×` 单帧高，严格偶数对齐、带可读最小高度下限且绝不高于单帧）**：静态 4×4 详图下限 `84px`（如默认 `2048px` 目标宽 / 实际 `2042px` 16:9 下为 `140px`，`1280px` 为 `88px`，`960px` 触发下限 `84px`）、合并缩略图下限 `108px`（1/2/3+ 列分别为 `180` / `136` / `108px`）、动图拼图下限 `84px` 且钳位 `<= cell_h`（缓存键升级为 `"${grid_total_w}x${header_h}"` 以随体积收敛缩图轮次自动重绘顶栏）。
  - 重构 `compute_fixed_header_typography` 紧凑垂直居中排版公式（默认 `2042×140` 精确命中 4 行 `24/29/14`、5 行 `21/25/9`）、将右侧 Logo 缩放盒升级至约顶栏高度 `84%`（上限不超过 `H - 4` 保留安全白边）、在两阶段折行 Pass 2 回退至更少行数时引入纯 Bash 整数二分步进寻找最大不折行字号以消除临界宽度字号骤降，并针对紧凑高度调优 `drawtext`（`SEEDER_DISABLE_ASS=1`）回退引擎 `line_spacing`，确保 `libass` 与 `drawtext` 双引擎像素级高度一致且零裁切。
  - 弃用 `--header-note` 并保持向后兼容：保留参数解析与 `main()` 参数预扫描白名单，传入时校验非空且不含换行符并向 stderr 输出黄色弃用提示，不中断退出码且不再渲染；`load_config_cache` 静默忽略旧配置缓存中的 `HEADER_CUSTOM_TEXT`，`save_config_cache` 停止写出该键，并移除交互式「拼图样式与 Logo 设置」与「显示当前设置」中的旧附注项。
- **`V105-OBS-001`（`--thumb-width` 单格偶对齐说明）**：在 `--help` 与 [USAGE.md](USAGE.md) 中补充说明静态 4×4 详图实际画布宽度会按单格偶数像素向下对齐至不超过 `--thumb-width`（例如默认 `2048px` 在 4 列布局下每格偶对齐为 `500px`，实际产出 `2042px`），保障像素级等宽与预期一致。

- **3 层 `TORRENT_DIR == SRC_DIR` 防自包含竞争保护**（详见 [USAGE.md · 种子生成与防自包含](USAGE.md#种子生成与防自包含)）：当种子输出目录等于或位于源目录子树内时，自动启用第 1 层外部临时输出（源目录父目录非 `/` 且可写时优先放父目录，否则回退 `mktemp -d`）、第 2 层硬链接过滤暂存（排除 `.seeder_out.*`/`.seeder_stage.*` 与既有 `*.torrent`，严格尊重 `INCLUDE_THUMBS`，并在已暂存时避免重复向 `mktorrent` 追加排除标志）与第 3 层 `mktorrent` 退出后原子发布，彻底杜绝种子自包含竞争。
- **XDG 持久字体缓存与二级文字渲染**：Header 文字渲染优先使用 `libass`（原生 fontconfig per-glyph 回退），回退 `drawtext` 时严格排除缺失 ASCII 字形的 `*DroidSansFallback*`；中文字体 `LXGWWenKai-Regular.ttf` 迁移至 `${XDG_CACHE_HOME:-~/.cache}/seeder_improved/fonts/` 按需单次下载并持久复用，不再在 `$THUMBS_DIR` 反复下载删除。
- **三层按需依赖分级与 XDG 解耦**：重构 `check_dependencies` 为「核心必需（`ffmpeg`/`ffprobe`/`mktorrent`）· 常用可选（`mediainfo`/`curl`/`7z`，缺失不阻塞交互主菜单进入）· 静默增强（`gifsicle`/`fc-list`/外部 SVG 光栅化器）」；全部持久化资产与配置彻底与脚本所在目录解耦。
- **精简项目主页 `README.md`**：顶部居中新增带文字品牌 Logo（`assets/logo-full.png`），精简为聚焦核心特性、3 步快速开始、高频示例与文档导航索引的清爽首页。
- **特殊目录边界保护**：在根目录 `/` 启动交互模式时给出友好切换提示而不崩溃（CLI 模式报错返回 `1`）；在 `$HOME` 等大目录启动主菜单不执行全盘递归扫描。

### 修复

- **`V105-BUG-001`**：修复 `generate_single_gif` 将 `-t "$clip_dur"` 置于 `-i "$abs_video"` 之后（输出端截断）与 GIF `palettegen` 需消费输入流至 EOF 冲突、导致长影片前段单段 GIF 解码剩余全片超时的高危性能缺陷；已将 GIF 与 WebP 双分支统一调整为输入端截断（`-ss "$start_sec" -t "$clip_dur" -i "$abs_video"`），实测长片前段单段截取耗时从 `>120s` 超时降至 `< 1s`（提速 `>100×`），并完成全脚本全部 18 处 `ffmpeg` 调用审计确认无同类缺陷。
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
