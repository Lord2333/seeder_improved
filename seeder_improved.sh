#!/bin/bash
set -o pipefail

SCRIPT_INVOKED_PATH="${BASH_SOURCE[0]:-$0}"
SCRIPT_DIR="$(CDPATH='' cd -- "$(dirname -- "${BASH_SOURCE[0]}")" 2>/dev/null && pwd)"
SCRIPT_REAL_PATH="$SCRIPT_INVOKED_PATH"
SCRIPT_REAL_DIR="$SCRIPT_DIR"
SEEDER_LAUNCH_MODE="script"
SEEDER_INVOKED_CMD="$SCRIPT_INVOKED_PATH"

# ========================================
# 版本信息
# ========================================
SCRIPT_VERSION="1.0.11"
SCRIPT_APP_ID="seeder_improved"
SEEDER_GITHUB_RAW_URL_CUSTOM="0"
if [ -n "${SEEDER_GITHUB_RAW_URL:-}" ]; then
    SEEDER_GITHUB_RAW_URL_CUSTOM="1"
fi
GITHUB_RAW_URL="${SEEDER_GITHUB_RAW_URL:-https://github.com/Lord2333/seeder_improved/releases/latest/download/seeder_improved.sh}"
SHORT_DOMAIN_URL="${SEEDER_SHORT_DOMAIN_URL-https://si.j8.pics}"
REMOTE_SCRIPT_USED_SHORT_DOMAIN="0"
SEEDER_EPHEMERAL_LAUNCH="${SEEDER_EPHEMERAL_LAUNCH:-0}"
SEEDER_LAUNCH_ORIGIN="${SEEDER_LAUNCH_ORIGIN:-}"
SEEDER_EPHEMERAL_TMPDIR="${SEEDER_EPHEMERAL_TMPDIR:-}"
GITHUB_REPO_URL="${SEEDER_GITHUB_REPO_URL:-https://github.com/Lord2333/seeder_improved}"
# 远程 SHA-256 校验文件地址：
# - 默认自动指向 GitHub Releases 的 seeder_improved.sh.sha256（失败关闭自动校验）；
# - 自定义 SEEDER_GITHUB_RAW_URL 且未设置 SEEDER_GITHUB_SHA256_URL 时自动留空，避免与上游 Release .sha256 错配；
# - 显式传入 SEEDER_GITHUB_SHA256_URL="" 可手动禁用远程 .sha256 拉取。
SEEDER_GITHUB_SHA256_URL_CUSTOM="0"
if [ -n "${SEEDER_GITHUB_SHA256_URL+x}" ]; then
    SEEDER_GITHUB_SHA256_URL_CUSTOM="1"
    GITHUB_SHA256_URL="$SEEDER_GITHUB_SHA256_URL"
elif [ "$SEEDER_GITHUB_RAW_URL_CUSTOM" = "0" ]; then
    GITHUB_SHA256_URL="https://github.com/Lord2333/seeder_improved/releases/latest/download/seeder_improved.sh.sha256"
else
    GITHUB_SHA256_URL=""
fi
# 可选的固定可信 SHA-256（64 位十六进制）；设置后优先直接校验，不依赖远程 .sha256 文件。
TRUSTED_UPDATE_SHA256="${SEEDER_TRUSTED_UPDATE_SHA256:-}"
# 公开种子（BT）最佳公开 Tracker 列表配置：
# - 显式设置非空 SEEDER_PUBLIC_TRACKER_LIST_URL 时自动禁用内置默认镜像回退；
# - 显式设置 SEEDER_PUBLIC_TRACKER_FALLBACK_URL=""（无冒号语法区分未设置与显式空串）可禁用镜像回退。
SEEDER_PUBLIC_TRACKER_LIST_URL_CUSTOM="0"
if [ -n "${SEEDER_PUBLIC_TRACKER_LIST_URL:-}" ]; then
    SEEDER_PUBLIC_TRACKER_LIST_URL_CUSTOM="1"
fi
PUBLIC_TRACKER_LIST_URL="${SEEDER_PUBLIC_TRACKER_LIST_URL:-https://raw.githubusercontent.com/ngosang/trackerslist/master/trackers_best.txt}"
PUBLIC_TRACKER_FALLBACK_URL="${SEEDER_PUBLIC_TRACKER_FALLBACK_URL-https://cdn.jsdelivr.net/gh/ngosang/trackerslist@master/trackers_best.txt}"

# ========================================
# OD-01 动图默认参数常量（可由配置缓存与 CLI 覆盖）
# ========================================
DEFAULT_GIF_FORMAT="gif"
DEFAULT_GIF_SINGLE_WIDTH="480"
DEFAULT_GIF_SINGLE_FPS="12"
DEFAULT_GIF_SINGLE_DURATION="5"
DEFAULT_GIF_SINGLE_MAX_MB="5"
DEFAULT_GIF_GRID_WIDTH="720"
DEFAULT_GIF_GRID_MAX_HEIGHT="960"
DEFAULT_GIF_GRID_FPS="8"
DEFAULT_GIF_GRID_CLIP_SEC="2.0"
DEFAULT_GIF_GRID_SPEC="4x4"
DEFAULT_GIF_GRID_MAX_MB="5"

# ========================================
# 通用工具与路径/校验辅助函数
# ========================================

# Bash 3.2 兼容的小写转换
to_lower() {
    printf '%s' "$1" | LC_ALL=C tr '[:upper:]' '[:lower:]'
}

# 为以 '-' 开头的相对路径补齐 './' 前缀，避免被外部命令解析为选项
safe_path() {
    local path="$1"
    case "$path" in
        -*) printf './%s\n' "$path" ;;
        *) printf '%s\n' "$path" ;;
    esac
}

# 转义 find -path 使用的通配符（\, *, ?, [, ]），兼容 Bash 3.2+
escape_find_pattern() {
    local input="$1"
    local output=""
    local i ch len=${#input}
    for (( i = 0; i < len; i++ )); do
        ch="${input:i:1}"
        case "$ch" in
            \\|\*|\?|\[|\]) output="${output}\\${ch}" ;;
            *) output="${output}${ch}" ;;
        esac
    done
    printf '%s\n' "$output"
}

# 展开路径开头的 ~ 或 ~/
expand_tilde_path() {
    local path="$1"
    case "$path" in
        "~")
            if [ -n "${HOME:-}" ]; then
                printf '%s\n' "$HOME"
            else
                printf '%s\n' "$path"
            fi
            ;;
        "~/"*)
            if [ -n "${HOME:-}" ]; then
                printf '%s/%s\n' "${HOME%/}" "${path#"~/"}"
            else
                printf '%s\n' "$path"
            fi
            ;;
        *)
            printf '%s\n' "$path"
            ;;
    esac
}

# 规范化路径为绝对路径：去除尾部斜杠，对目录用 pwd -P 解析，对文件/不存在路径解析其父目录
normalize_path() {
    local path="$1"
    local dir base abs_dir

    [ -n "$path" ] || return 1
    while [ "$path" != "/" ] && [[ "$path" == */ ]]; do
        path="${path%/}"
    done

    if [ -d "$path" ]; then
        if abs_dir=$(CDPATH='' cd -- "$path" 2>/dev/null && pwd -P); then
            printf '%s\n' "$abs_dir"
            return 0
        fi
    fi

    dir=$(dirname -- "$path")
    base=$(basename -- "$path")
    if [ "$base" != "." ] && [ "$base" != ".." ] && [ -d "$dir" ]; then
        if abs_dir=$(CDPATH='' cd -- "$dir" 2>/dev/null && pwd -P); then
            if [ "$abs_dir" = "/" ]; then
                printf '/%s\n' "$base"
            else
                printf '%s/%s\n' "$abs_dir" "$base"
            fi
            return 0
        fi
    fi

    case "$path" in
        /*) printf '%s\n' "$path" ;;
        *)
            if [ "$PWD" = "/" ]; then
                printf '/%s\n' "$path"
            else
                printf '%s/%s\n' "$PWD" "$path"
            fi
            ;;
    esac
}

# 递归解引用符号链接，返回现有文件或目录的物理规范路径（跨 Linux/macOS/BSD）
canonicalize_path() {
    local target="$1"
    local dir base link_target
    local depth=0

    [ -n "$target" ] || return 1
    while [ "$target" != "/" ] && [[ "$target" == */ ]]; do
        target="${target%/}"
    done
    case "$target" in
        -*) target="./$target" ;;
    esac

    if [ -d "$target" ] && [ ! -L "$target" ]; then
        (CDPATH='' cd -- "$target" 2>/dev/null && pwd -P)
        return $?
    fi

    while [ -L "$target" ]; do
        depth=$((depth + 1))
        if (( depth > 40 )); then
            return 1
        fi
        dir=$(dirname -- "$target")
        dir=$(CDPATH='' cd -- "$dir" 2>/dev/null && pwd -P) || return 1
        link_target=$(readlink "$target" 2>/dev/null) || return 1
        case "$link_target" in
            /*) target="$link_target" ;;
            *)
                if [ "$dir" = "/" ]; then
                    target="/$link_target"
                else
                    target="$dir/$link_target"
                fi
                ;;
        esac
        while [ "$target" != "/" ] && [[ "$target" == */ ]]; do
            target="${target%/}"
        done
    done

    if [ -d "$target" ]; then
        (CDPATH='' cd -- "$target" 2>/dev/null && pwd -P)
        return $?
    elif [ -e "$target" ]; then
        dir=$(dirname -- "$target")
        base=$(basename -- "$target")
        dir=$(CDPATH='' cd -- "$dir" 2>/dev/null && pwd -P) || return 1
        if [ "$dir" = "/" ]; then
            printf '/%s\n' "$base"
        else
            printf '%s/%s\n' "$dir" "$base"
        fi
        return 0
    fi
    return 1
}

# 解析当前脚本真实物理路径（支持多层软链与 PATH 命令调用）
init_script_paths() {
    local src_path="${SCRIPT_INVOKED_PATH:-${BASH_SOURCE[0]:-$0}}"
    local cmd_path="" real_path="" real_dir=""

    if [[ "$src_path" != */* ]] && [ ! -e "$src_path" ] && [ ! -L "$src_path" ]; then
        cmd_path=$(command -v -- "$src_path" 2>/dev/null || true)
        [ -n "$cmd_path" ] && src_path="$cmd_path"
    fi

    real_path=$(canonicalize_path "$src_path" 2>/dev/null) || \
        real_path=$(normalize_path "$src_path" 2>/dev/null) || \
        real_path="$src_path"
    SCRIPT_REAL_PATH="$real_path"

    real_dir=$(dirname -- "$SCRIPT_REAL_PATH")
    real_dir=$(normalize_path "$real_dir" 2>/dev/null) || true
    SCRIPT_REAL_DIR="$real_dir"
    SCRIPT_DIR="$SCRIPT_REAL_DIR"
}

# 识别当前启动方式：ephemeral（短域名在线临时启动）、command（通过 PATH 命令启动，如 seeder）或 script（通过脚本文件路径直启）
detect_launch_mode() {
    local invoked="${1:-${BASH_SOURCE[0]:-$0}}"
    local invoked_dir="" invoked_base="" norm_invoked_dir=""
    local path_entry="" norm_entry=""
    local -a path_parts=()

    if [ "${SEEDER_EPHEMERAL_LAUNCH:-0}" = "1" ]; then
        SEEDER_LAUNCH_MODE="ephemeral"
        SEEDER_INVOKED_CMD="${SEEDER_LAUNCH_ORIGIN:-$invoked}"
        return 0
    fi

    case "$invoked" in
        */*)
            case "$invoked" in
                ./*|../*)
                    SEEDER_LAUNCH_MODE="script"
                    SEEDER_INVOKED_CMD="$invoked"
                    return 0
                    ;;
            esac
            invoked_dir=$(dirname -- "$invoked")
            invoked_base=$(basename -- "$invoked")
            norm_invoked_dir=$(normalize_path "$invoked_dir" 2>/dev/null) || norm_invoked_dir="${invoked_dir%/}"
            if [ "$invoked_base" = "seeder" ] || [[ "$invoked_base" != *.sh ]]; then
                case ":${PATH:-}:" in
                    *":${invoked_dir}:"*|*":${norm_invoked_dir}:"*)
                        SEEDER_LAUNCH_MODE="command"
                        SEEDER_INVOKED_CMD="$invoked_base"
                        return 0
                        ;;
                esac
                IFS=':' read -ra path_parts <<< "${PATH:-}"
                for path_entry in "${path_parts[@]}"; do
                    [ -n "$path_entry" ] || continue
                    norm_entry=$(normalize_path "$path_entry" 2>/dev/null) || norm_entry="${path_entry%/}"
                    if [ "$norm_entry" = "$norm_invoked_dir" ]; then
                        SEEDER_LAUNCH_MODE="command"
                        SEEDER_INVOKED_CMD="$invoked_base"
                        return 0
                    fi
                done
            fi
            SEEDER_LAUNCH_MODE="script"
            SEEDER_INVOKED_CMD="$invoked"
            ;;
        *)
            SEEDER_LAUNCH_MODE="command"
            SEEDER_INVOKED_CMD="$invoked"
            ;;
    esac
    return 0
}

# 格式化启动模式徽标（供主菜单、版本信息与安装管理菜单共用）
format_launch_mode_badge() {
    local origin_host=""
    if [ "$SEEDER_LAUNCH_MODE" = "ephemeral" ]; then
        origin_host="${SEEDER_LAUNCH_ORIGIN:-}"
        origin_host="${origin_host#https://}"
        origin_host="${origin_host#http://}"
        while [ -n "$origin_host" ] && [[ "$origin_host" == */ ]]; do
            origin_host="${origin_host%/}"
        done
        origin_host="${origin_host%%/*}"
        if [ -n "$origin_host" ]; then
            printf '在线临时启动: %s\n' "$origin_host"
        else
            printf '在线临时启动\n'
        fi
    elif [ "$SEEDER_LAUNCH_MODE" = "command" ]; then
        printf '命令模式: %s\n' "${SEEDER_INVOKED_CMD:-seeder}"
    else
        printf '脚本直启\n'
    fi
}

# 获取当前工作目录的物理规范路径
resolve_current_pwd() {
    local cur_pwd=""
    cur_pwd=$(pwd -P 2>/dev/null) || cur_pwd="${PWD:-/}"
    if [ -z "$cur_pwd" ]; then
        cur_pwd="/"
    fi
    printf '%s\n' "$cur_pwd"
}

init_script_paths
if [[ "${BASH_SOURCE[0]:-}" == "$0" ]]; then
    detect_launch_mode "$0"
else
    detect_launch_mode "${BASH_SOURCE[0]:-$0}"
fi

# 严格校验分片大小指数：仅允许无前导零的十进制 14-30，禁止 Bash 算术求值与八进制误判
validate_piece_size() {
    local val="$1"
    case "$val" in
        14|15|16|17|18|19|20|21|22|23|24|25|26|27|28|29|30)
            return 0
            ;;
        *)
            return 1
            ;;
    esac
}

# 解析 y/yes/n/no 输入；空输入时返回默认值（若提供），非法输入返回 1
parse_yes_no() {
    local input="$1"
    local default_val="${2:-}"
    local lower_val

    if [ -z "$input" ]; then
        if [ -n "$default_val" ]; then
            printf '%s\n' "$default_val"
            return 0
        fi
        return 1
    fi

    lower_val=$(to_lower "$input")
    case "$lower_val" in
        y|yes)
            printf 'y\n'
            return 0
            ;;
        n|no)
            printf 'n\n'
            return 0
            ;;
        *)
            return 1
            ;;
    esac
}

# 判断当前是否以 root (UID=0) 身份运行
is_root_user() {
    [ "$(id -u 2>/dev/null || printf '1')" = "0" ]
}

# 判断目录是否已包含在当前 PATH 环境变量中（物理规范化比较）
is_dir_in_path() {
    local target_dir="$1"
    local norm_target="" entry="" norm_entry=""
    local -a path_entries=()

    [ -n "$target_dir" ] || return 1
    norm_target=$(normalize_path "$(safe_path "$target_dir")" 2>/dev/null) || norm_target="${target_dir%/}"
    [ -n "$norm_target" ] || norm_target="/"

    case ":${PATH:-}:" in
        *":${target_dir}:"*|*":${norm_target}:"*)
            return 0
            ;;
    esac

    IFS=':' read -ra path_entries <<< "${PATH:-}"
    for entry in "${path_entries[@]}"; do
        [ -n "$entry" ] || continue
        norm_entry=$(normalize_path "$(safe_path "$entry")" 2>/dev/null) || norm_entry="${entry%/}"
        [ -n "$norm_entry" ] || norm_entry="/"
        if [ "$norm_entry" = "$norm_target" ]; then
            return 0
        fi
    done
    return 1
}

# 头部省略超长路径（兼容 Bash 3.2+，无负偏移切片）
truncate_path_head() {
    local path="$1"
    local max_len="${2:-40}"
    local len=${#path}
    local keep=0 offset=0

    if (( len <= max_len )); then
        printf '%s\n' "$path"
        return 0
    fi
    keep=$(( max_len - 3 ))
    (( keep < 1 )) && keep=1
    offset=$(( len - keep ))
    printf '...%s\n' "${path:offset}"
}

# 为 TTY 单行进度截断路径（确保不超终端列宽而折行破坏原地刷新，兼容 Bash 3.2+）
truncate_path_for_tty() {
    local path="$1"
    local max_cols="${2:-60}"
    local char_len=${#path}
    local byte_len=0 keep_chars=0 offset=0

    (( max_cols < 16 )) && max_cols=16
    byte_len=$(LC_ALL=C printf '%s' "$path" | wc -c | tr -d '[:space:]')
    if [[ "$byte_len" =~ ^[0-9]+$ ]] && (( byte_len <= max_cols )); then
        printf '%s\n' "$path"
        return 0
    fi
    if [[ "$byte_len" =~ ^[0-9]+$ ]] && (( byte_len == char_len )); then
        keep_chars=$(( max_cols - 3 ))
    else
        keep_chars=$(( (max_cols - 3) / 2 ))
    fi
    (( keep_chars < 6 )) && keep_chars=6
    if (( char_len <= keep_chars + 3 )); then
        printf '%s\n' "$path"
        return 0
    fi
    offset=$(( char_len - keep_chars ))
    printf '...%s\n' "${path:offset}"
}

# 判断当前是否处于交互式 TTY 会话
is_tty_interactive() {
    [ "${INTERACTIVE_MODE:-0}" = "1" ] && [ -t 0 ] && [ -t 1 ]
}

# 清屏函数（仅在交互模式且具备有效 TTY/TERM 时清屏）
clear_screen() {
    [ "${INTERACTIVE_MODE:-0}" = "1" ] || return 0
    [ -t 1 ] || return 0
    [ -n "${TERM:-}" ] && [ "${TERM:-}" != "dumb" ] || return 0
    if command -v clear &>/dev/null; then
        clear 2>/dev/null || true
    else
        printf '\033[2J\033[H'
    fi
}

# 暂停等待用户按回车（仅交互式 TTY 下生效）
pause_and_continue() {
    local _pause_key=""
    is_tty_interactive || return 0
    printf '\n'
    IFS= read -r -n 1 -p "按回车键继续..." _pause_key || true
    printf '\n'
}

# 带颜色的输出函数（使用 printf 避免 echo 转义与选项解析缺陷）
color_echo() {
    local color_code="$1"
    local message="$2"

    if [ "$COLOR_SUPPORT" = "1" ]; then
        printf '\033[%sm%s\033[0m\n' "$color_code" "$message"
    else
        printf '%s\n' "$message"
    fi
}

# 行内着色（不换行，不改变纯文本视觉列宽）
color_inline() {
    local color_code="$1"
    local text="$2"

    if [ "$COLOR_SUPPORT" = "1" ]; then
        printf '\033[%sm%s\033[0m' "$color_code" "$text"
    else
        printf '%s' "$text"
    fi
}

# 显示主分隔线（56 列纯 ASCII，兼容各类终端不折行）
show_separator() {
    printf '%s\n' "========================================================"
}

# 显示细分隔线（56 列纯 ASCII）
show_thin_separator() {
    printf '%s\n' "--------------------------------------------------------"
}

# ========================================
# 极简实时进度 UI 引擎（2 行原地刷新 + 任务结束汇总 + 按 d 查看失败）
# ========================================
PROGRESS_UI_ACTIVE="0"
PROGRESS_UI_DRAWN="0"
PROGRESS_UI_LAST_COLS="80"
PROGRESS_UI_SUPPRESS_LOGS="0"
PROGRESS_UI_SUMMARY_SHOWN="0"
PROGRESS_UI_MANAGED="0"
PROGRESS_UI_BATCH_CUR="0"
PROGRESS_UI_BATCH_TOTAL="0"
LAST_TASK_ERROR=""
ACTIVE_BG_PID=""

progress_ui_init() {
    local cols=""
    PROGRESS_UI_DRAWN="0"
    PROGRESS_UI_SUMMARY_SHOWN="0"
    PROGRESS_UI_ACTIVE="0"

    if [ "${SHOW_PROGRESS:-1}" = "1" ] && [ -t 1 ] && [ "${TERM:-dumb}" != "dumb" ]; then
        PROGRESS_UI_ACTIVE="1"
        cols=""
        if command -v tput &>/dev/null; then
            cols=$(tput cols 2>/dev/null || true)
        fi
        if ! [[ "$cols" =~ ^[1-9][0-9]*$ ]]; then
            cols="${COLUMNS:-80}"
        fi
        if ! [[ "$cols" =~ ^[1-9][0-9]*$ ]]; then
            cols=80
        fi
        (( cols < 40 )) && cols=40
        (( cols > 200 )) && cols=200
        PROGRESS_UI_LAST_COLS="$cols"
    fi
    return 0
}

progress_ui_render() {
    local target_path="$1"
    local verb="${2:-正在处理}"
    local current="${3:-0}"
    local total="${4:-1}"
    local sub_percent="${5:-}"
    local pct=0 bar_w=24 filled=0 empty=0 i=0
    local filled_str="" empty_str="" display_path="" max_path_cols=60 bar_line=""

    [ "$PROGRESS_UI_ACTIVE" = "1" ] || return 0

    if ! [[ "$current" =~ ^[0-9]+$ ]]; then current=0; fi
    if ! [[ "$total" =~ ^[0-9]+$ ]] || (( total <= 0 )); then total=1; fi

    if [ -n "$sub_percent" ] && [[ "$sub_percent" =~ ^[0-9]+$ ]]; then
        if (( total > 1 )); then
            if (( current >= 1 )); then
                pct=$(( ((current - 1) * 100 + 10#$sub_percent) / total ))
            else
                pct=0
            fi
        else
            pct=$(( 10#$sub_percent ))
        fi
    else
        pct=$(( (10#$current * 100) / total ))
    fi
    (( pct < 0 )) && pct=0
    (( pct > 100 )) && pct=100

    if (( PROGRESS_UI_LAST_COLS < 50 )); then
        bar_w=16
    fi
    filled=$(( pct * bar_w / 100 ))
    (( filled < 0 )) && filled=0
    (( filled > bar_w )) && filled=$bar_w
    empty=$(( bar_w - filled ))
    for (( i = 0; i < filled; i++ )); do
        filled_str="${filled_str}#"
    done
    for (( i = 0; i < empty; i++ )); do
        empty_str="${empty_str}-"
    done

    max_path_cols=$(( PROGRESS_UI_LAST_COLS - 12 ))
    (( max_path_cols < 20 )) && max_path_cols=20
    display_path=$(truncate_path_for_tty "$target_path" "$max_path_cols")

    if (( total > 1 )); then
        printf -v bar_line '[%s%s] %3d%% (%d/%d)' "$filled_str" "$empty_str" "$pct" "$current" "$total"
    else
        printf -v bar_line '[%s%s] %3d%%' "$filled_str" "$empty_str" "$pct"
    fi

    if [ "$PROGRESS_UI_DRAWN" = "1" ]; then
        printf '\r\033[1A\033[K%s %s\n\r\033[K%s' "$display_path" "$verb" "$bar_line"
    else
        printf '\r\033[K%s %s\n\r\033[K%s' "$display_path" "$verb" "$bar_line"
        PROGRESS_UI_DRAWN="1"
    fi
    return 0
}

progress_ui_clear() {
    if [ "$PROGRESS_UI_ACTIVE" = "1" ] && [ "$PROGRESS_UI_DRAWN" = "1" ]; then
        printf '\r\033[K\033[1A\r\033[K'
        PROGRESS_UI_DRAWN="0"
    fi
    return 0
}

progress_ui_record_failure() {
    local fail_detail_file="$1"
    local target_path="$2"
    local reason="${3:-处理失败}"
    local clean_reason=""

    [ -n "$fail_detail_file" ] || return 0
    clean_reason=$(printf '%s' "$reason" | tr '\r\n' '  ' | sed 's/[[:space:]]\{2,\}/ /g; s/^[[:space:]]*//; s/[[:space:]]*$//')
    [ -n "$clean_reason" ] || clean_reason="处理失败"
    printf '  - %s | %s\n' "$target_path" "$clean_reason" >> "$fail_detail_file"
    return 0
}

progress_ui_summary() {
    local action_label="${1:-任务}"
    local ok_count="${2:-0}"
    local fail_count="${3:-0}"
    local fail_detail_file="${4:-}"
    local extra_hint="${5:-}"
    local key=""

    progress_ui_clear
    PROGRESS_UI_SUMMARY_SHOWN="1"

    if ! [[ "$ok_count" =~ ^[0-9]+$ ]]; then ok_count=0; fi
    if ! [[ "$fail_count" =~ ^[0-9]+$ ]]; then fail_count=0; fi

    if (( fail_count <= 0 )); then
        color_echo "32" "完成：成功 ${ok_count} 个  失败 0 个"
        if [ -n "$extra_hint" ]; then
            printf '%s\n' "$extra_hint"
        fi
        show_separator
        if is_tty_interactive && [ "${AUTO_YES:-0}" != "1" ]; then
            pause_and_continue
        fi
        return 0
    fi

    if is_tty_interactive && [ "${AUTO_YES:-0}" != "1" ]; then
        color_echo "33" "完成：成功 ${ok_count} 个  失败 ${fail_count} 个  按 d 查看失败文件"
        if [ -n "$extra_hint" ]; then
            printf '%s\n' "$extra_hint"
        fi
        show_separator
        IFS= read -r -n 1 -p "按 d 查看失败文件，按其他键返回: " key || true
        printf '\n'
        if [ "$key" = "d" ] || [ "$key" = "D" ]; then
            show_thin_separator
            color_echo "31" "失败文件明细 (${action_label}，共 ${fail_count} 个):"
            if [ -n "$fail_detail_file" ] && [ -s "$fail_detail_file" ]; then
                cat -- "$fail_detail_file"
            else
                printf '  (无详细错误日志)\n'
            fi
            show_thin_separator
            pause_and_continue
        fi
    else
        printf '完成：成功 %d 个  失败 %d 个\n' "$ok_count" "$fail_count"
        if [ -n "$extra_hint" ]; then
            printf '%s\n' "$extra_hint"
        fi
        if [ -n "$fail_detail_file" ] && [ -s "$fail_detail_file" ]; then
            printf '失败文件明细 (%s，共 %d 个):\n' "$action_label" "$fail_count" >&2
            cat -- "$fail_detail_file" >&2
        fi
    fi
    return 0
}

# 从 mktorrent 输出日志解析最新哈希百分比（兼容 \r 与 \n 分隔）
parse_mktorrent_progress_pct() {
    local prog_log="$1"
    local err_log="${2:-}"
    local line="" hashed="" total="" pct=""

    if [ -s "$prog_log" ]; then
        line=$(tail -c 4096 -- "$prog_log" 2>/dev/null | LC_ALL=C tr '\r' '\n' | \
            LC_ALL=C awk '/Hashed[[:space:]]+[0-9]+[[:space:]]+of[[:space:]]+[0-9]+/ { last=$0 } END { print last }')
    fi
    if [ -z "$line" ] && [ -n "$err_log" ] && [ -s "$err_log" ]; then
        line=$(tail -c 4096 -- "$err_log" 2>/dev/null | LC_ALL=C tr '\r' '\n' | \
            LC_ALL=C awk '/Hashed[[:space:]]+[0-9]+[[:space:]]+of[[:space:]]+[0-9]+/ { last=$0 } END { print last }')
    fi
    [ -n "$line" ] || return 1

    read -r hashed total <<< "$(LC_ALL=C awk '{
        for (i = 1; i <= NF; i++) {
            if ($i == "Hashed" && (i + 3) <= NF && $(i + 2) == "of") {
                print $(i + 1), $(i + 3)
                exit
            }
        }
    }' <<< "$line")"

    if [[ "$hashed" =~ ^[0-9]+$ ]] && [[ "$total" =~ ^[1-9][0-9]*$ ]]; then
        pct=$(( (10#$hashed * 100) / 10#$total ))
        (( pct < 0 )) && pct=0
        (( pct > 100 )) && pct=100
        printf '%d\n' "$pct"
        return 0
    fi
    return 1
}

# 获取文件大小（解引用符号链接且防护 '-' 开头路径）
get_file_size() {
    local file_path="$1"
    local safe_file file_size

    [ -n "$file_path" ] || return 1
    safe_file=$(safe_path "$file_path")
    [ -e "$safe_file" ] || return 1

    file_size=$(stat -L -c%s -- "$safe_file" 2>/dev/null) || \
        file_size=$(stat -L -f%z -- "$safe_file" 2>/dev/null) || return 1
    [[ "$file_size" =~ ^[0-9]+$ ]] || return 1
    printf '%s\n' "$file_size"
}

# 安全 HTTPS 下载（校验协议、防选项注入、带可配置超时、兼容 GNU/BusyBox wget 且无不安全降级）
# 用法: download_file <url> <output_path> [max_time=300] [connect_timeout=15]
download_file() {
    local url="$1"
    local output_path="$2"
    local max_time="${3:-300}"
    local connect_timeout="${4:-15}"
    local safe_out="" rc=0 wget_help="" wget_tries=2
    local -a wget_args=()

    if ! [[ "$max_time" =~ ^[1-9][0-9]*$ ]]; then
        max_time=300
    fi
    if ! [[ "$connect_timeout" =~ ^[1-9][0-9]*$ ]]; then
        connect_timeout=15
    fi

    case "$url" in
        https://*) ;;
        *) return 1 ;;
    esac
    [ -n "$output_path" ] || return 1
    safe_out=$(safe_path "$output_path")

    if command -v curl &>/dev/null; then
        curl --fail --location --silent --show-error \
            --proto '=https' --proto-redir '=https' --tlsv1.2 \
            --connect-timeout "$connect_timeout" --max-time "$max_time" \
            --output "$safe_out" -- "$url"
        rc=$?
        if [ "$rc" -ne 0 ]; then
            rm -f -- "$safe_out"
            return "$rc"
        fi
        return 0
    elif command -v wget &>/dev/null; then
        if (( 10#$max_time <= 30 )); then
            wget_tries=1
        fi
        wget_help=$(wget --help 2>&1 || true)
        case "$wget_help" in
            *--https-only*)
                wget_args+=(--https-only)
                ;;
        esac
        case "$wget_help" in
            *--secure-protocol*)
                wget_args+=(--secure-protocol=TLSv1_2)
                ;;
        esac
        case "$wget_help" in
            *--timeout*)
                wget_args+=("--timeout=$connect_timeout")
                ;;
            *"-T "*)
                wget_args+=(-T "$connect_timeout")
                ;;
        esac
        case "$wget_help" in
            *--tries*)
                wget_args+=("--tries=$wget_tries")
                ;;
        esac
        wget "${wget_args[@]}" -q -O "$safe_out" -- "$url"
        rc=$?
        if [ "$rc" -ne 0 ]; then
            rm -f -- "$safe_out"
            return "$rc"
        fi
        return 0
    else
        return 127
    fi
}

# 计算文件 SHA-256（通过 stdin 防护 '\' 前缀与 '-' 文件名，并严格校验 64 位十六进制）
calculate_sha256() {
    local file_path="$1"
    local safe_file raw_out hash

    [ -n "$file_path" ] || return 1
    safe_file=$(safe_path "$file_path")
    [ -f "$safe_file" ] && [ -r "$safe_file" ] || return 1

    if command -v sha256sum &>/dev/null; then
        raw_out=$(sha256sum < "$safe_file") || return 1
    elif command -v shasum &>/dev/null; then
        raw_out=$(shasum -a 256 < "$safe_file") || return 1
    else
        return 127
    fi

    hash="${raw_out%%[[:space:]]*}"
    hash="${hash#\\}"
    if [[ "$hash" =~ ^[A-Fa-f0-9]{64}$ ]]; then
        printf '%s\n' "$hash"
        return 0
    fi
    return 1
}

TEMP_PATHS=()

# 校验临时路径是否安全可清理（必须为规范绝对路径，禁止 /、.、..、$HOME 等危险路径）
is_safe_temp_path() {
    local p="$1"
    local stripped norm_home

    [ -n "$p" ] || return 1
    stripped="$p"
    while [ "$stripped" != "/" ] && [[ "$stripped" == */ ]]; do
        stripped="${stripped%/}"
    done

    case "$stripped" in
        ""|"/"|"/."|"/.."|"."|"..") return 1 ;;
    esac
    case "$stripped" in
        /*) ;;
        *) return 1 ;;
    esac
    case "$stripped" in
        */..|*/../*|*/.|*/./*) return 1 ;;
    esac
    if [ -n "${HOME:-}" ]; then
        norm_home="${HOME%/}"
        [ -n "$norm_home" ] && [ "$stripped" = "$norm_home" ] && return 1
    fi
    return 0
}

register_temp_path() {
    local temp_path="$1"
    local stripped norm_path

    [ -n "$temp_path" ] || return 1
    stripped="$temp_path"
    while [ "$stripped" != "/" ] && [[ "$stripped" == */ ]]; do
        stripped="${stripped%/}"
    done
    case "$stripped" in
        ""|"/"|"/."|"/.."|"."|"..") return 1 ;;
    esac

    norm_path=$(normalize_path "$temp_path") || return 1
    is_safe_temp_path "$norm_path" || return 1
    TEMP_PATHS+=("$norm_path")
}

remove_temp_path() {
    local target="$1"
    local norm_target path
    local -a remaining=()
    local registered=0

    [ -n "$target" ] || return 1
    norm_target=$(normalize_path "$target" 2>/dev/null) || norm_target="$target"

    for path in "${TEMP_PATHS[@]}"; do
        if [ "$path" = "$target" ] || [ "$path" = "$norm_target" ]; then
            registered=1
        else
            remaining+=("$path")
        fi
    done
    TEMP_PATHS=("${remaining[@]}")

    if [ "$registered" = "1" ] && is_safe_temp_path "$norm_target"; then
        rm -rf -- "$norm_target"
    fi
}

cleanup_temp_paths() {
    local path
    if [ -n "${ACTIVE_BG_PID:-}" ]; then
        kill "$ACTIVE_BG_PID" 2>/dev/null || true
        ACTIVE_BG_PID=""
    fi
    for path in "${TEMP_PATHS[@]}"; do
        if is_safe_temp_path "$path"; then
            rm -rf -- "$path"
        fi
    done
    TEMP_PATHS=()
}

# 严格校验在线临时启动目录（必须为 ${TMPDIR:-/tmp}/seeder_run.* 且非软链、不含受保护目标路径）
is_safe_ephemeral_run_dir() {
    local cand="$1"
    local protect_path="${2:-}"
    local safe_cand="" norm_cand="" parent_dir="" base_name=""
    local tmp_base="" norm_tmp="" norm_sys_tmp=""

    [ -n "$cand" ] || return 1
    safe_cand=$(safe_path "$cand")
    [ -d "$safe_cand" ] && [ ! -L "$safe_cand" ] || return 1

    norm_cand=$(normalize_path "$safe_cand" 2>/dev/null) || return 1
    is_safe_temp_path "$norm_cand" || return 1

    base_name=$(basename -- "$norm_cand")
    case "$base_name" in
        seeder_run.?*) ;;
        *) return 1 ;;
    esac

    parent_dir=$(dirname -- "$norm_cand")
    tmp_base="${TMPDIR:-/tmp}"
    norm_tmp=$(normalize_path "$(safe_path "$tmp_base")" 2>/dev/null) || norm_tmp="${tmp_base%/}"
    norm_sys_tmp=$(normalize_path "/tmp" 2>/dev/null) || norm_sys_tmp="/tmp"
    if [ "$parent_dir" != "$norm_tmp" ] && [ "$parent_dir" != "$norm_sys_tmp" ] && [ "$parent_dir" != "/tmp" ]; then
        return 1
    fi

    if [ -n "$protect_path" ] && is_path_within "$protect_path" "$norm_cand"; then
        return 1
    fi
    return 0
}

# 本地 exec 接管后，新进程入口立即安全清理前序在线临时启动目录
cleanup_ephemeral_handoff_dir() {
    local cleanup_dir="${SEEDER_CLEANUP_EPHEMERAL_DIR:-}"
    local norm_dir=""

    [ -n "$cleanup_dir" ] || return 0
    unset SEEDER_CLEANUP_EPHEMERAL_DIR
    if is_safe_ephemeral_run_dir "$cleanup_dir" "$SCRIPT_REAL_PATH"; then
        norm_dir=$(normalize_path "$(safe_path "$cleanup_dir")" 2>/dev/null) || return 0
        rm -rf -- "$norm_dir" 2>/dev/null || true
    fi
    return 0
}

# 从在线临时启动无缝切换（exec）至已安装的本地 seeder 脚本
switch_to_installed_seeder() {
    local target_path="$1"
    local safe_target="" eph_dir="" norm_eph=""

    [ -n "$target_path" ] || {
        color_echo "31" "错误: 未指定要切换运行的本地 seeder 路径" >&2
        return 1
    }
    safe_target=$(safe_path "$target_path")
    if [ ! -f "$safe_target" ] || [ ! -x "$safe_target" ] || ! is_seeder_script_file "$safe_target"; then
        color_echo "31" "错误: 目标文件不可执行或不属于 Seeder Improved，已拒绝切换: $target_path" >&2
        return 1
    fi

    if [ -n "${SEEDER_EPHEMERAL_TMPDIR:-}" ] && is_safe_ephemeral_run_dir "$SEEDER_EPHEMERAL_TMPDIR" "$target_path"; then
        eph_dir="$SEEDER_EPHEMERAL_TMPDIR"
    elif [ -n "${SCRIPT_REAL_DIR:-}" ] && is_safe_ephemeral_run_dir "$SCRIPT_REAL_DIR" "$target_path"; then
        eph_dir="$SCRIPT_REAL_DIR"
    fi

    if [ -n "$eph_dir" ]; then
        norm_eph=$(normalize_path "$(safe_path "$eph_dir")" 2>/dev/null) || norm_eph=""
        if [ -n "$norm_eph" ] && is_safe_ephemeral_run_dir "$norm_eph" "$target_path"; then
            export SEEDER_CLEANUP_EPHEMERAL_DIR="$norm_eph"
        fi
    fi

    # exec 不会触发当前进程 EXIT 陷阱，先清理已注册临时路径
    cleanup_temp_paths
    unset SEEDER_EPHEMERAL_LAUNCH SEEDER_LAUNCH_ORIGIN SEEDER_EPHEMERAL_TMPDIR

    color_echo "32" "正在切换运行本地已安装的 seeder: $target_path ..."
    exec "$target_path"
    color_echo "31" "✗ 切换运行失败: $target_path" >&2
    return 1
}

cache_dir_path() {
    local cache_base=""
    if [ -n "${XDG_CACHE_HOME:-}" ]; then
        cache_base="${XDG_CACHE_HOME%/}"
    elif [ -n "${HOME:-}" ]; then
        cache_base="${HOME%/}/.cache"
    else
        return 1
    fi
    printf '%s/seeder_improved\n' "$cache_base"
}

cache_file_path() {
    local cache_dir=""
    cache_dir=$(cache_dir_path) || return 1
    printf '%s/config.conf\n' "$cache_dir"
}

config_dir_path() {
    local config_base=""
    if [ -n "${XDG_CONFIG_HOME:-}" ]; then
        config_base="${XDG_CONFIG_HOME%/}"
    elif [ -n "${HOME:-}" ]; then
        config_base="${HOME%/}/.config"
    else
        return 1
    fi
    printf '%s/seeder_improved\n' "$config_base"
}

font_cache_dir_path() {
    local cache_dir=""
    cache_dir=$(cache_dir_path) || return 1
    printf '%s/fonts\n' "$cache_dir"
}

# 校验 v1.0.5 新增配置项取值
validate_timestamp_pos() {
    case "$1" in
        bottom-center|bottom-right|off) return 0 ;;
        *) return 1 ;;
    esac
}

validate_thumb_canvas_width() {
    local val="$1"
    local num=0
    [[ "$val" =~ ^[1-9][0-9]*$ ]] || return 1
    num=$(( 10#$val ))
    if (( num >= 960 && num <= 4096 && (num % 2) == 0 )); then
        return 0
    fi
    return 1
}

validate_gif_format() {
    case "$1" in
        gif|webp) return 0 ;;
        *) return 1 ;;
    esac
}

validate_gif_max_mb() {
    local val="$1"
    local re='^[0-9]+(\.[0-9]+)?$'
    [[ "$val" =~ $re ]] || return 1
    return 0
}

validate_gif_grid_spec() {
    local val="$1"
    local lower_spec="" rows=0 cols=0 total=0
    local re='^[1-6]x[1-6]$'
    lower_spec=$(to_lower "$val")
    [[ "$lower_spec" =~ $re ]] || return 1
    rows=$(( 10#${lower_spec%x*} ))
    cols=$(( 10#${lower_spec#*x} ))
    total=$(( rows * cols ))
    if (( rows >= 1 && rows <= 6 && cols >= 1 && cols <= 6 && total >= 2 && total <= 25 )); then
        return 0
    fi
    return 1
}

validate_gif_clip_sec() {
    local val="$1"
    local re='^[0-9]+(\.[0-9]+)?$'
    [[ "$val" =~ $re ]] || return 1
    LC_ALL=C awk -v v="$val" 'BEGIN { exit (v >= 0.5 && v <= 5.0 ? 0 : 1) }'
}

is_gif_grid_1x1() {
    local lower_spec=""
    lower_spec=$(to_lower "$1")
    [ "$lower_spec" = "1x1" ]
}

validate_gif_fps() {
    local val="$1"
    local num=0
    [[ "$val" =~ ^[1-9][0-9]*$ ]] || return 1
    num=$(( 10#$val ))
    if (( num >= 4 && num <= 24 )); then
        return 0
    fi
    return 1
}

validate_gif_width() {
    local val="$1"
    local num=0
    [[ "$val" =~ ^[1-9][0-9]*$ ]] || return 1
    num=$(( 10#$val ))
    if (( num >= 240 && num <= 1920 )); then
        return 0
    fi
    return 1
}

# 记录最近使用的任务目录至 LAST_SRC_DIR 与 RECENT_DIR_1..5（FIFO 去重，无换行）
record_recent_dir() {
    local dir="$1"
    local norm_dir="" existing=""
    local -a new_list=()

    [ -n "$dir" ] || return 0
    if [[ "$dir" == *$'\n'* ]] || [[ "$dir" == *$'\r'* ]]; then
        return 1
    fi
    norm_dir=$(normalize_path "$(safe_path "$dir")" 2>/dev/null) || norm_dir="$dir"
    [ -n "$norm_dir" ] && [ "$norm_dir" != "/" ] || return 0

    LAST_SRC_DIR="$norm_dir"
    new_list+=("$norm_dir")
    for existing in "$RECENT_DIR_1" "$RECENT_DIR_2" "$RECENT_DIR_3" "$RECENT_DIR_4" "$RECENT_DIR_5"; do
        [ -n "$existing" ] || continue
        [ "$existing" = "$norm_dir" ] && continue
        if [ "${#new_list[@]}" -lt 5 ]; then
            new_list+=("$existing")
        fi
    done

    RECENT_DIR_1="${new_list[0]:-}"
    RECENT_DIR_2="${new_list[1]:-}"
    RECENT_DIR_3="${new_list[2]:-}"
    RECENT_DIR_4="${new_list[3]:-}"
    RECENT_DIR_5="${new_list[4]:-}"
    return 0
}

# 依据 TORRENT_DIR_MODE 同步种子输出目录（follow_src 跟随当前任务目录或单文件所在父目录）
sync_torrent_dir_with_src() {
    local safe_src="" norm_src="" parent_dir=""

    if [ "$TORRENT_DIR_MODE" = "fixed" ] && [ -n "$TORRENT_DIR" ]; then
        return 0
    fi

    TORRENT_DIR_MODE="follow_src"
    if [ -z "$SRC_DIR" ]; then
        TORRENT_DIR=$(resolve_current_pwd)
        return 0
    fi

    safe_src=$(safe_path "$SRC_DIR")
    if [ -f "$safe_src" ]; then
        norm_src=$(normalize_path "$safe_src" 2>/dev/null) || norm_src="$SRC_DIR"
        parent_dir=$(dirname -- "$norm_src")
        TORRENT_DIR="$parent_dir"
    elif [ -d "$safe_src" ]; then
        norm_src=$(normalize_path "$safe_src" 2>/dev/null) || norm_src="$SRC_DIR"
        TORRENT_DIR="$norm_src"
    else
        TORRENT_DIR="$SRC_DIR"
    fi
    return 0
}

# 校验缓存目录/文件的属主与权限（stat/id 失败时失败关闭）
get_owned_path_mode() {
    local target="$1"
    local safe_target current_user owner mode

    [ -n "$target" ] || return 1
    safe_target=$(safe_path "$target")
    current_user=$(id -u 2>/dev/null) || return 1
    owner=$(stat -c '%u' -- "$safe_target" 2>/dev/null || stat -f '%u' -- "$safe_target" 2>/dev/null || printf '')
    mode=$(stat -c '%a' -- "$safe_target" 2>/dev/null || stat -f '%Lp' -- "$safe_target" 2>/dev/null || printf '')

    if ! [[ "$current_user" =~ ^[0-9]+$ ]] || ! [[ "$owner" =~ ^[0-9]+$ ]] || ! [[ "$mode" =~ ^[0-7]{3,4}$ ]]; then
        return 1
    fi
    if [ "$owner" != "$current_user" ]; then
        return 2
    fi
    printf '%s\n' "$mode"
    return 0
}

load_config_cache() {
    local cache_file cache_dir safe_cache safe_dir
    local dir_mode file_mode dir_perm file_perm rc=0
    local line key value lower_val

    cache_file=$(cache_file_path) || return 1
    cache_dir="${cache_file%/*}"
    safe_cache=$(safe_path "$cache_file")
    safe_dir=$(safe_path "$cache_dir")

    if [ ! -e "$safe_cache" ] && [ ! -L "$safe_cache" ]; then
        return 0
    fi
    if [ -L "$safe_dir" ] || [ ! -d "$safe_dir" ]; then
        color_echo "33" "⚠️ 忽略无效的缓存目录: $cache_dir" >&2
        return 1
    fi
    if [ -L "$safe_cache" ]; then
        color_echo "33" "⚠️ 忽略符号链接缓存文件: $cache_file" >&2
        return 1
    fi
    if [ -d "$safe_cache" ] || [ ! -f "$safe_cache" ]; then
        color_echo "33" "⚠️ 忽略非普通缓存文件: $cache_file" >&2
        return 1
    fi

    dir_mode=$(get_owned_path_mode "$safe_dir")
    rc=$?
    if [ "$rc" -eq 2 ]; then
        color_echo "33" "⚠️ 忽略不属于当前用户的缓存目录: $cache_dir" >&2
        return 1
    elif [ "$rc" -ne 0 ]; then
        color_echo "33" "⚠️ 无法验证缓存目录属主或权限，已忽略: $cache_dir" >&2
        return 1
    fi
    dir_perm=$(( 8#$dir_mode ))
    if (( (dir_perm & 0022) != 0 )); then
        color_echo "33" "⚠️ 忽略组或其他用户可写的缓存目录: $cache_dir" >&2
        return 1
    fi

    file_mode=$(get_owned_path_mode "$safe_cache")
    rc=$?
    if [ "$rc" -eq 2 ]; then
        color_echo "33" "⚠️ 忽略不属于当前用户的缓存文件: $cache_file" >&2
        return 1
    elif [ "$rc" -ne 0 ]; then
        color_echo "33" "⚠️ 无法验证缓存文件属主或权限，已忽略: $cache_file" >&2
        return 1
    fi
    file_perm=$(( 8#$file_mode ))
    if (( (file_perm & 0022) != 0 )); then
        color_echo "33" "⚠️ 忽略组或其他用户可写的缓存文件: $cache_file" >&2
        return 1
    fi
    if (( (file_perm & 0077) != 0 )); then
        chmod 600 -- "$safe_cache" 2>/dev/null || true
    fi

    local loaded_legacy_src="" loaded_last_src=""
    local loaded_torrent_mode="" loaded_torrent_dir=""
    local lower_grid=""

    while IFS= read -r line || [ -n "$line" ]; do
        line="${line%$'\r'}"
        [[ "$line" == *=* ]] || continue
        key="${line%%=*}"
        value="${line#*=}"
        case "$key" in
            SRC_DIR) loaded_legacy_src="$value" ;;
            LAST_SRC_DIR) loaded_last_src="$value" ;;
            RECENT_DIR_1) RECENT_DIR_1="$value" ;;
            RECENT_DIR_2) RECENT_DIR_2="$value" ;;
            RECENT_DIR_3) RECENT_DIR_3="$value" ;;
            RECENT_DIR_4) RECENT_DIR_4="$value" ;;
            RECENT_DIR_5) RECENT_DIR_5="$value" ;;
            TORRENT_DIR_MODE)
                case "$value" in
                    follow_src|fixed) loaded_torrent_mode="$value" ;;
                esac
                ;;
            TORRENT_DIR) loaded_torrent_dir="$value" ;;
            TRACKER_URL) TRACKER_URL="$value" ;;
            PIECE_SIZE)
                if [ -z "$value" ] || validate_piece_size "$value"; then
                    PIECE_SIZE="$value"
                fi
                ;;
            IS_PRIVATE) [[ "$value" =~ ^[01]$ ]] && IS_PRIVATE="$value" ;;
            AUTO_PUBLIC_TRACKER) [[ "$value" =~ ^[01]$ ]] && AUTO_PUBLIC_TRACKER="$value" ;;
            SHOW_PROGRESS) [[ "$value" =~ ^[01]$ ]] && SHOW_PROGRESS="$value" ;;
            INCLUDE_THUMBS)
                lower_val=$(to_lower "$value")
                case "$lower_val" in
                    y) INCLUDE_THUMBS="y" ;;
                    n) INCLUDE_THUMBS="n" ;;
                esac
                ;;
            LOGO_PATH) LOGO_PATH="$value" ;;
            HEADER_CUSTOM_TEXT) ;; # 已弃用，静默忽略旧配置缓存中的顶部自定义附注
            TIMESTAMP_POS)
                lower_val=$(to_lower "$value")
                if validate_timestamp_pos "$lower_val"; then
                    TIMESTAMP_POS="$lower_val"
                fi
                ;;
            THUMB_CANVAS_WIDTH)
                if validate_thumb_canvas_width "$value"; then
                    THUMB_CANVAS_WIDTH="$value"
                fi
                ;;
            GIF_FORMAT)
                lower_val=$(to_lower "$value")
                if validate_gif_format "$lower_val"; then
                    GIF_FORMAT="$lower_val"
                fi
                ;;
            GIF_MAX_MB)
                if validate_gif_max_mb "$value"; then
                    GIF_MAX_MB="$value"
                fi
                ;;
            GIF_GRID_SPEC)
                lower_grid=$(to_lower "$value")
                if validate_gif_grid_spec "$lower_grid"; then
                    GIF_GRID_SPEC="$lower_grid"
                fi
                ;;
            GIF_CLIP_SEC)
                if validate_gif_clip_sec "$value"; then
                    GIF_CLIP_SEC="$value"
                fi
                ;;
        esac
    done < "$safe_cache"

    if [ -n "$loaded_last_src" ]; then
        LAST_SRC_DIR="$loaded_last_src"
    elif [ -n "$loaded_legacy_src" ]; then
        LAST_SRC_DIR="$loaded_legacy_src"
    fi

    if [ -n "$loaded_torrent_mode" ]; then
        TORRENT_DIR_MODE="$loaded_torrent_mode"
    fi
    if [ "$TORRENT_DIR_MODE" = "fixed" ] && [ -n "$loaded_torrent_dir" ]; then
        TORRENT_DIR="$loaded_torrent_dir"
    fi
}

save_config_cache() {
    local cache_file cache_dir safe_cache safe_dir temp_cache
    local dir_mode dir_perm safe_piece_size="" val
    local save_torrent_dir="" save_last_src="$LAST_SRC_DIR"
    local save_torrent_mode="$TORRENT_DIR_MODE"
    local save_auto_pub="${AUTO_PUBLIC_TRACKER:-0}"
    local save_ts_pos="$TIMESTAMP_POS" save_canvas_w="$THUMB_CANVAS_WIDTH"
    local save_gif_fmt="$GIF_FORMAT" save_gif_mb="$GIF_MAX_MB"
    local save_gif_grid="$GIF_GRID_SPEC" save_gif_clip="$GIF_CLIP_SEC"

    if [ -z "$save_last_src" ] && [ -n "$SRC_DIR" ] && [ "$SRC_DIR" != "/" ]; then
        save_last_src="$SRC_DIR"
    fi
    case "$save_torrent_mode" in
        follow_src|fixed) ;;
        *) save_torrent_mode="follow_src" ;;
    esac
    if [ "$save_torrent_mode" = "fixed" ]; then
        save_torrent_dir="$TORRENT_DIR"
    else
        save_torrent_dir=""
    fi
    case "$save_auto_pub" in
        0|1) ;;
        *) save_auto_pub="0" ;;
    esac

    validate_timestamp_pos "$save_ts_pos" || save_ts_pos="bottom-center"
    validate_thumb_canvas_width "$save_canvas_w" || save_canvas_w="2048"
    validate_gif_format "$save_gif_fmt" || save_gif_fmt="$DEFAULT_GIF_FORMAT"
    validate_gif_max_mb "$save_gif_mb" || save_gif_mb="$DEFAULT_GIF_SINGLE_MAX_MB"
    validate_gif_grid_spec "$save_gif_grid" || save_gif_grid="$DEFAULT_GIF_GRID_SPEC"
    validate_gif_clip_sec "$save_gif_clip" || save_gif_clip="$DEFAULT_GIF_GRID_CLIP_SEC"

    for val in \
        "$save_last_src" "$RECENT_DIR_1" "$RECENT_DIR_2" "$RECENT_DIR_3" "$RECENT_DIR_4" "$RECENT_DIR_5" \
        "$save_torrent_mode" "$save_torrent_dir" "$TRACKER_URL" "$PIECE_SIZE" \
        "$IS_PRIVATE" "$save_auto_pub" "$SHOW_PROGRESS" "$INCLUDE_THUMBS" \
        "$LOGO_PATH" "$save_ts_pos" "$save_canvas_w" \
        "$save_gif_fmt" "$save_gif_mb" "$save_gif_grid" "$save_gif_clip"; do
        if [[ "$val" == *$'\n'* ]] || [[ "$val" == *$'\r'* ]]; then
            color_echo "33" "⚠️ 配置值包含非法换行符，已拒绝保存缓存" >&2
            return 1
        fi
    done

    if [ -n "$PIECE_SIZE" ] && validate_piece_size "$PIECE_SIZE"; then
        safe_piece_size="$PIECE_SIZE"
    fi

    cache_file=$(cache_file_path) || return 1
    cache_dir="${cache_file%/*}"
    safe_cache=$(safe_path "$cache_file")
    safe_dir=$(safe_path "$cache_dir")

    if [ -L "$safe_dir" ] || { [ -e "$safe_dir" ] && [ ! -d "$safe_dir" ]; }; then
        return 1
    fi
    ( umask 077 && mkdir -p -- "$safe_dir" ) 2>/dev/null || return 1
    [ -d "$safe_dir" ] && [ ! -L "$safe_dir" ] || return 1

    dir_mode=$(get_owned_path_mode "$safe_dir") || return 1
    dir_perm=$(( 8#$dir_mode ))
    if (( (dir_perm & 0022) != 0 )); then
        return 1
    fi
    if (( (dir_perm & 0077) != 0 )); then
        chmod 700 -- "$safe_dir" 2>/dev/null || return 1
        dir_mode=$(get_owned_path_mode "$safe_dir") || return 1
        dir_perm=$(( 8#$dir_mode ))
        (( (dir_perm & 0077) == 0 )) || return 1
    fi

    if [ -L "$safe_cache" ] || [ -d "$safe_cache" ] || { [ -e "$safe_cache" ] && [ ! -f "$safe_cache" ]; }; then
        return 1
    fi

    temp_cache=$( ( umask 077 && mktemp "${safe_dir}/.config.conf.XXXXXX" ) ) || return 1
    if ! chmod 600 -- "$temp_cache" 2>/dev/null; then
        rm -f -- "$temp_cache"
        return 1
    fi

    if ! (
        umask 077
        {
            printf 'LAST_SRC_DIR=%s\n' "$save_last_src"
            printf 'RECENT_DIR_1=%s\n' "$RECENT_DIR_1"
            printf 'RECENT_DIR_2=%s\n' "$RECENT_DIR_2"
            printf 'RECENT_DIR_3=%s\n' "$RECENT_DIR_3"
            printf 'RECENT_DIR_4=%s\n' "$RECENT_DIR_4"
            printf 'RECENT_DIR_5=%s\n' "$RECENT_DIR_5"
            printf 'TORRENT_DIR_MODE=%s\n' "$save_torrent_mode"
            printf 'TORRENT_DIR=%s\n' "$save_torrent_dir"
            printf 'TRACKER_URL=%s\n' "$TRACKER_URL"
            printf 'PIECE_SIZE=%s\n' "$safe_piece_size"
            printf 'IS_PRIVATE=%s\n' "$IS_PRIVATE"
            printf 'AUTO_PUBLIC_TRACKER=%s\n' "$save_auto_pub"
            printf 'SHOW_PROGRESS=%s\n' "$SHOW_PROGRESS"
            printf 'INCLUDE_THUMBS=%s\n' "$INCLUDE_THUMBS"
            printf 'LOGO_PATH=%s\n' "$LOGO_PATH"
            printf 'TIMESTAMP_POS=%s\n' "$save_ts_pos"
            printf 'THUMB_CANVAS_WIDTH=%s\n' "$save_canvas_w"
            printf 'GIF_FORMAT=%s\n' "$save_gif_fmt"
            printf 'GIF_MAX_MB=%s\n' "$save_gif_mb"
            printf 'GIF_GRID_SPEC=%s\n' "$save_gif_grid"
            printf 'GIF_CLIP_SEC=%s\n' "$save_gif_clip"
        } > "$temp_cache"
    ); then
        rm -f -- "$temp_cache"
        return 1
    fi

    if [ -L "$safe_cache" ] || [ -d "$safe_cache" ]; then
        rm -f -- "$temp_cache"
        return 1
    fi
    if ! mv -f -- "$temp_cache" "$safe_cache" 2>/dev/null; then
        rm -f -- "$temp_cache"
        return 1
    fi
    return 0
}

reset_config_defaults() {
    SRC_DIR=$(resolve_current_pwd)
    LAST_SRC_DIR=""
    RECENT_DIR_1=""
    RECENT_DIR_2=""
    RECENT_DIR_3=""
    RECENT_DIR_4=""
    RECENT_DIR_5=""
    TORRENT_DIR_MODE="follow_src"
    TORRENT_DIR="$SRC_DIR"
    TRACKER_URL=""
    PIECE_SIZE=""
    IS_PRIVATE="1"
    AUTO_PUBLIC_TRACKER="0"
    SHOW_PROGRESS="1"
    INCLUDE_THUMBS="n"
    LOGO_PATH=""
    HEADER_CUSTOM_TEXT=""
    TIMESTAMP_POS="bottom-center"
    THUMB_CANVAS_WIDTH="2048"
    GIF_FORMAT="$DEFAULT_GIF_FORMAT"
    GIF_MAX_MB="$DEFAULT_GIF_SINGLE_MAX_MB"
    GIF_GRID_SPEC="$DEFAULT_GIF_GRID_SPEC"
    GIF_CLIP_SEC="$DEFAULT_GIF_GRID_CLIP_SEC"
    MKTORRENT_ARGS=()
    SOURCE_KIND="unknown"
    SOURCE_FILE=""
    SOURCE_BASENAME=""
    SOURCE_STEM=""
    THUMBS_DIR=""
    THUMB_MARKER_DIR=""
    analyze_source_path || true
    sync_torrent_dir_with_src
}

clear_config_cache() {
    local cache_file safe_cache had_cache=0
    local confirm_reset="" parsed_reset=""

    if [ "${AUTO_YES:-0}" != "1" ]; then
        echo "即将清除磁盘配置缓存，并将当前会话的所有参数恢复为默认值。"
        if ! IFS= read -rp "确认重置配置并清除缓存？(y/n，默认n): " confirm_reset; then
            printf '\n'
            echo "已取消重置配置"
            pause_and_continue
            return 0
        fi
        if ! parsed_reset=$(parse_yes_no "$confirm_reset" "n") || [ "$parsed_reset" != "y" ]; then
            echo "已取消重置配置"
            pause_and_continue
            return 0
        fi
    fi

    cache_file=$(cache_file_path) || cache_file=""
    if [ -n "$cache_file" ]; then
        safe_cache=$(safe_path "$cache_file")
        if [ -f "$safe_cache" ] || [ -L "$safe_cache" ]; then
            if ! rm -f -- "$safe_cache"; then
                color_echo "31" "✗ 清除配置缓存失败: $cache_file" >&2
                pause_and_continue
                return 1
            fi
            had_cache=1
        fi
    fi

    reset_config_defaults

    if [ "$had_cache" = "1" ]; then
        color_echo "32" "✓ 临时配置缓存已清除，当前会话配置已重置为默认值"
    else
        color_echo "32" "✓ 当前没有磁盘配置缓存，当前会话配置已重置为默认值"
    fi
    pause_and_continue
    return 0
}

# 判断 child 路径是否等于或位于 parent 目录子树内（两者均规范化为物理绝对路径）
is_path_within() {
    local child="$1"
    local parent="$2"
    local norm_child="" norm_parent=""

    [ -n "$child" ] && [ -n "$parent" ] || return 1
    norm_child=$(normalize_path "$(safe_path "$child")" 2>/dev/null) || return 1
    norm_parent=$(normalize_path "$(safe_path "$parent")" 2>/dev/null) || return 1

    if [ "$norm_child" = "$norm_parent" ]; then
        return 0
    fi
    if [ "$norm_parent" = "/" ]; then
        case "$norm_child" in
            /*) return 0 ;;
            *) return 1 ;;
        esac
    fi
    case "$norm_child" in
        "${norm_parent%/}/"*) return 0 ;;
        *) return 1 ;;
    esac
}

# 判断相对路径是否命中待排除的种子输出目录内 *.torrent（不含更深层子目录）
is_excluded_torrent_relpath() {
    local rel_path="$1"
    local rel_tdir="$2"
    local sub_rest=""

    [ -n "$rel_tdir" ] || return 1
    if [ "$rel_tdir" = "." ]; then
        case "$rel_path" in
            */*) return 1 ;;
            *.torrent) return 0 ;;
            *) return 1 ;;
        esac
    else
        case "$rel_path" in
            "${rel_tdir%/}/"*)
                sub_rest="${rel_path#"${rel_tdir%/}/"}"
                case "$sub_rest" in
                    */*) return 1 ;;
                    *.torrent) return 0 ;;
                    *) return 1 ;;
                esac
                ;;
            *) return 1 ;;
        esac
    fi
}

# 检测源目录中是否存在可能自包含的已有 *.torrent 或残留 .seeder_out.*/.seeder_stage.*/.seeder_pub.*
has_self_inclusion_artifacts() {
    local src_dir="$1"
    local rel_tdir="$2"
    local safe_src="" abs_src="" target_scan_dir="" entry=""

    [ -n "$src_dir" ] && [ -n "$rel_tdir" ] || return 1
    safe_src=$(safe_path "$src_dir")
    abs_src=$(normalize_path "$safe_src") || return 1

    if [ "$rel_tdir" = "." ]; then
        target_scan_dir="$abs_src"
    else
        target_scan_dir="${abs_src%/}/${rel_tdir}"
    fi

    if [ -d "$target_scan_dir" ]; then
        while IFS= read -r -d '' entry; do
            return 0
        done < <(find "$target_scan_dir" -maxdepth 1 \( -type f -o -type l \) -name '*.torrent' -print0 2>/dev/null)
    fi

    while IFS= read -r -d '' entry; do
        return 0
    done < <(
        CDPATH='' cd -- "$abs_src" || exit 1
        find . \( -name '.seeder_out.*' -o -name '.seeder_stage.*' -o -name '.seeder_pub.*' \) -print0 2>/dev/null
    )

    return 1
}

# 计算文件或目录体积（字节）；
# 第 2 参数为 1 时排除顶层 thumbs 与 thumbs_new；
# 第 3 参数非空时同步排除对应相对路径内的 *.torrent（始终排除 .seeder_out.*/.seeder_stage.*/.seeder_pub.*）
get_directory_size_bytes() {
    local source_dir="$1"
    local exclude_thumbs="${2:-0}"
    local exclude_torrent_rel_dir="${3:-}"
    local safe_src abs_src file relative_path file_size total=0 find_failed=0

    [ -n "$source_dir" ] || return 1
    safe_src=$(safe_path "$source_dir")

    if [ -f "$safe_src" ]; then
        [ -r "$safe_src" ] || return 1
        get_file_size "$safe_src"
        return $?
    fi
    [ -d "$safe_src" ] && [ -r "$safe_src" ] && [ -x "$safe_src" ] || return 1
    abs_src=$(normalize_path "$safe_src") || return 1

    while IFS= read -r -d '' file; do
        if [ -z "$file" ]; then
            find_failed=1
            continue
        fi
        relative_path="${file#./}"
        if [ -n "$exclude_torrent_rel_dir" ] && is_excluded_torrent_relpath "$relative_path" "$exclude_torrent_rel_dir"; then
            continue
        fi
        file_size=$(get_file_size "$abs_src/$relative_path") || {
            find_failed=1
            continue
        }
        total=$((total + file_size))
    done < <(
        CDPATH='' cd -- "$abs_src" || { printf '\0'; exit 1; }
        if [ "$exclude_thumbs" = "1" ]; then
            find -L . \( -path './thumbs' -o -path './thumbs_new' -o -name '.seeder_out.*' -o -name '.seeder_stage.*' -o -name '.seeder_pub.*' \) -prune -o \
                -type f -print0 2>/dev/null || printf '\0'
        else
            find -L . \( -name '.seeder_out.*' -o -name '.seeder_stage.*' -o -name '.seeder_pub.*' \) -prune -o \
                -type f -print0 2>/dev/null || printf '\0'
        fi
    )

    [ "$find_failed" -eq 0 ] || return 1
    printf '%s\n' "$total"
}

calculate_auto_piece_size() {
    local total_bytes="$1"
    local target_pieces=20000
    local min_exponent=18
    local max_exponent=26
    local exponent="$min_exponent"
    local piece_bytes=$((1 << min_exponent))
    local desired_bytes

    if ! [[ "$total_bytes" =~ ^[0-9]+$ ]] || (( 10#$total_bytes <= 0 )); then
        total_bytes=1
    fi
    desired_bytes=$(( (total_bytes + target_pieces - 1) / target_pieces ))
    while (( piece_bytes < desired_bytes && exponent < max_exponent )); do
        exponent=$((exponent + 1))
        piece_bytes=$((piece_bytes * 2))
    done

    AUTO_PIECE_SIZE="$exponent"
    AUTO_PIECE_BYTES="$piece_bytes"
    AUTO_PIECE_COUNT=$(( (total_bytes + piece_bytes - 1) / piece_bytes ))
}

build_mktorrent_args() {
    local effective_piece_size="${1:-$PIECE_SIZE}"
    local effective_tracker=""
    if [ $# -ge 2 ]; then
        effective_tracker="$2"
    else
        effective_tracker="$TRACKER_URL"
    fi

    MKTORRENT_ARGS=()
    if [ -n "$effective_tracker" ]; then
        MKTORRENT_ARGS+=(-a "$effective_tracker")
    fi
    if [ -n "$effective_piece_size" ] && validate_piece_size "$effective_piece_size"; then
        MKTORRENT_ARGS+=(-l "$effective_piece_size")
    fi
    [ "$IS_PRIVATE" = "1" ] && MKTORRENT_ARGS+=(-p)
    return 0
}

# 启发式检测 Tracker URL 是否疑似包含私有 PT Passkey/鉴权参数
is_likely_private_tracker_url() {
    local url="${1:-}"
    local lower_url=""

    [ -n "$url" ] || return 1
    lower_url=$(to_lower "$url")
    case "$lower_url" in
        *passkey=*|*authkey=*|*torrent_pass=*|*secret=*|*announce_key=*|*credential=*|*/passkey/*)
            return 0
            ;;
        *)
            return 1
            ;;
    esac
}

# 从公开 Tracker 列表文件中解析并严格只输出第 1 条合法 udp/http/https Tracker
parse_first_valid_public_tracker() {
    local list_file="$1"
    local safe_list="" line="" lower_line="" rest="" authority="" clean_ctrl=""
    local auth_re='^[]A-Za-z0-9._:[-]+$'
    local space_re='[[:space:]]'
    local first_line=1

    [ -n "$list_file" ] || return 1
    safe_list=$(safe_path "$list_file")
    [ -f "$safe_list" ] && [ -r "$safe_list" ] || return 1

    while IFS= read -r line || [ -n "$line" ]; do
        if [ "$first_line" = "1" ]; then
            first_line=0
            line="${line#$'\xef\xbb\xbf'}"
        fi
        line="${line%$'\r'}"
        line=$(printf '%s\n' "$line" | LC_ALL=C sed 's/^[[:blank:]]*//; s/[[:blank:]]*$//')
        [ -n "$line" ] || continue
        case "$line" in
            \#*) continue ;;
            *,*) continue ;;
        esac
        if [ "${#line}" -gt 2048 ]; then
            continue
        fi
        [[ "$line" =~ $space_re ]] && continue
        clean_ctrl=$(printf '%s' "$line" | LC_ALL=C tr -d '\000-\037\177')
        [ "$clean_ctrl" = "$line" ] || continue

        lower_line=$(to_lower "$line")
        case "$lower_line" in
            udp://*)   rest="${line#??????}" ;;
            http://*)  rest="${line#???????}" ;;
            https://*) rest="${line#????????}" ;;
            *) continue ;;
        esac
        authority="${rest%%/*}"
        authority="${authority%%\?*}"
        authority="${authority%%#*}"
        [ -n "$authority" ] || continue
        case "$authority" in
            :*|@*|*@*) continue ;;
        esac
        if [[ "$authority" =~ $auth_re ]]; then
            printf '%s\n' "$line"
            return 0
        fi
    done < "$safe_list"
    return 1
}

# 获取一条最佳公开 Tracker（必须在当前 Shell 直接调用，严禁使用 $(...) 子 Shell 捕获！）
# 输出全局变量:
#   FETCHED_PUBLIC_TRACKER   -> 成功时写入严格 1 条最佳公开 Tracker URL，失败时置空 ""
#   LAST_TRACKER_FETCH_ERROR -> 失败时写入清晰原因摘要，成功时置空 ""
# 返回值: 0=成功, 127=未安装 curl/wget, 1=主源无效/下载失败/无有效公开 Tracker
fetch_best_public_tracker() {
    local primary_url="${PUBLIC_TRACKER_LIST_URL:-}"
    local fallback_url="${PUBLIC_TRACKER_FALLBACK_URL:-}"
    local tmp_list="" dl_rc=0 fb_rc=0 parsed_url=""
    local primary_err="" fallback_err=""

    FETCHED_PUBLIC_TRACKER=""
    LAST_TRACKER_FETCH_ERROR=""

    case "$primary_url" in
        https://*) ;;
        *)
            LAST_TRACKER_FETCH_ERROR="公开 Tracker 列表主源地址无效（仅支持 https://）"
            return 1
            ;;
    esac

    tmp_list=$(mktemp) || {
        LAST_TRACKER_FETCH_ERROR="无法创建公开 Tracker 临时文件"
        return 1
    }
    if ! register_temp_path "$tmp_list"; then
        rm -f -- "$tmp_list"
        LAST_TRACKER_FETCH_ERROR="无法注册公开 Tracker 临时文件"
        return 1
    fi

    dl_rc=0
    download_file "$primary_url" "$tmp_list" 15 8 >/dev/null 2>&1 || dl_rc=$?
    if [ "$dl_rc" -eq 127 ]; then
        LAST_TRACKER_FETCH_ERROR="未安装 curl 或 wget，无法联网获取公开 Tracker"
        remove_temp_path "$tmp_list"
        return 127
    fi

    if [ "$dl_rc" -eq 0 ]; then
        if [ -s "$tmp_list" ]; then
            parsed_url=$(parse_first_valid_public_tracker "$tmp_list" 2>/dev/null || true)
            if [ -n "$parsed_url" ]; then
                FETCHED_PUBLIC_TRACKER="$parsed_url"
                remove_temp_path "$tmp_list"
                return 0
            fi
        fi
        primary_err="主源列表为空或不含有效 udp://、http://、https:// Tracker"
    else
        primary_err="主源下载失败或超时（退出码 ${dl_rc}）"
    fi
    remove_temp_path "$tmp_list"
    tmp_list=""

    if [ "${SEEDER_PUBLIC_TRACKER_LIST_URL_CUSTOM:-0}" = "0" ] && [ -n "$fallback_url" ]; then
        case "$fallback_url" in
            https://*)
                tmp_list=$(mktemp) || {
                    LAST_TRACKER_FETCH_ERROR="${primary_err}；无法创建备用镜像临时文件"
                    return 1
                }
                if ! register_temp_path "$tmp_list"; then
                    rm -f -- "$tmp_list"
                    LAST_TRACKER_FETCH_ERROR="${primary_err}；无法注册备用镜像临时文件"
                    return 1
                fi

                fb_rc=0
                download_file "$fallback_url" "$tmp_list" 15 8 >/dev/null 2>&1 || fb_rc=$?
                if [ "$fb_rc" -eq 127 ]; then
                    LAST_TRACKER_FETCH_ERROR="未安装 curl 或 wget，无法联网获取公开 Tracker"
                    remove_temp_path "$tmp_list"
                    return 127
                fi
                if [ "$fb_rc" -eq 0 ]; then
                    if [ -s "$tmp_list" ]; then
                        parsed_url=$(parse_first_valid_public_tracker "$tmp_list" 2>/dev/null || true)
                        if [ -n "$parsed_url" ]; then
                            FETCHED_PUBLIC_TRACKER="$parsed_url"
                            remove_temp_path "$tmp_list"
                            printf '提示: 主源不可达，已从备用镜像获取最佳公开 Tracker\n' >&2
                            return 0
                        fi
                    fi
                    fallback_err="备用镜像列表为空或不含有效 udp://、http://、https:// Tracker"
                else
                    fallback_err="备用镜像下载失败或超时（退出码 ${fb_rc}）"
                fi
                remove_temp_path "$tmp_list"
                tmp_list=""
                ;;
            *)
                fallback_err="备用镜像地址无效（仅支持 https://）"
                ;;
        esac
    fi

    if [ -n "$fallback_err" ]; then
        LAST_TRACKER_FETCH_ERROR="${primary_err}；${fallback_err}"
    else
        LAST_TRACKER_FETCH_ERROR="${primary_err}"
    fi
    return 1
}

# 从公开 .torrent 提取 40 位小写 InfoHash 与 RFC 3986 编码 Magnet URI（必须在当前 Shell 直接调用，严禁 $(...)！）
# 引擎互斥分发: Tier 1 python3 -> Tier 2 perl (2a Digest::SHA / 2b 原始 info 切片 + sha1sum/shasum/openssl) -> Tier 3 返回 127
# 输出全局变量:
#   EXTRACTED_TORRENT_INFOHASH -> 40 位小写十六进制 InfoHash
#   EXTRACTED_TORRENT_MAGNET   -> 完整 magnet:?xt=urn:btih:<hash>...
# stdout: 严格静默无输出
# 返回值: 0=成功, 2=BEP 27 私有种子 (info.private==1) 拒绝输出, 127=缺少解析/哈希工具, 1=文件不可读或畸形 Bencode
extract_torrent_magnet() {
    local torrent_file="$1"
    local safe_torrent="" py_out="" py_rc=0 pl_out="" pl_rc=0 pl_suffix=""
    local tier2_mode="" info_slice_tmp="" raw_out="" sha_rc=0
    local ih="" magnet=""
    local hex40_re='^[0-9a-f]{40}$'
    local space_re='[[:space:]]'

    EXTRACTED_TORRENT_INFOHASH=""
    EXTRACTED_TORRENT_MAGNET=""

    [ -n "$torrent_file" ] || return 1
    safe_torrent=$(safe_path "$torrent_file")
    [ -f "$safe_torrent" ] && [ -r "$safe_torrent" ] && [ -s "$safe_torrent" ] || return 1

    if command -v python3 &>/dev/null; then
        py_rc=0
        py_out=$(python3 - "$safe_torrent" 2>/dev/null <<'PYEOF'
import hashlib, sys, urllib.parse

MAX_DEPTH = 64

def parse_bencode(data):
    n = len(data)
    info_span = [None]

    def decode(pos, is_top=False, depth=0):
        if depth > MAX_DEPTH or pos >= n:
            raise ValueError("invalid bencode")
        b = data[pos:pos + 1]
        if b == b"i":
            end = data.index(b"e", pos + 1)
            raw_num = data[pos + 1:end]
            digits = raw_num[1:] if raw_num.startswith(b"-") else raw_num
            if not digits or not all(48 <= c <= 57 for c in digits):
                raise ValueError("invalid integer bytes")
            if raw_num == b"-0" or (len(digits) > 1 and digits[0] == 48):
                raise ValueError("invalid integer")
            return int(raw_num), end + 1
        if b == b"l":
            pos += 1
            out = []
            while pos < n and data[pos:pos + 1] != b"e":
                val, pos = decode(pos, False, depth + 1)
                out.append(val)
            if pos >= n:
                raise ValueError("unterminated list")
            return out, pos + 1
        if b == b"d":
            pos += 1
            out = {}
            while pos < n and data[pos:pos + 1] != b"e":
                key, pos = decode(pos, False, depth + 1)
                if not isinstance(key, bytes):
                    raise ValueError("dict key must be bytes")
                v_start = pos
                val, pos = decode(pos, False, depth + 1)
                if is_top and key == b"info":
                    info_span[0] = (v_start, pos)
                out[key] = val
            if pos >= n:
                raise ValueError("unterminated dict")
            return out, pos + 1
        if b"0" <= b <= b"9":
            colon = data.index(b":", pos)
            raw_len = data[pos:colon]
            if not raw_len or not all(48 <= c <= 57 for c in raw_len):
                raise ValueError("invalid string length bytes")
            if len(raw_len) > 1 and raw_len[0] == 48:
                raise ValueError("leading zero length")
            length = int(raw_len)
            start = colon + 1
            end = start + length
            if length < 0 or end > n:
                raise ValueError("truncated byte string")
            return data[start:end], end
        raise ValueError("unexpected token")

    root, end_pos = decode(0, True, 0)
    if end_pos != n or not isinstance(root, dict) or info_span[0] is None:
        raise ValueError("missing top-level info dict")
    if not isinstance(root.get(b"info"), dict):
        raise ValueError("info must be dict")
    return root, info_span[0]

try:
    with open(sys.argv[1], "rb") as f:
        raw = f.read()
    root, (info_s, info_e) = parse_bencode(raw)
except Exception:
    sys.exit(1)

info = root[b"info"]
if info.get(b"private") == 1:
    sys.exit(2)

ih = hashlib.sha1(memoryview(raw)[info_s:info_e]).hexdigest()
name_b = info.get(b"name.utf-8") if isinstance(info.get(b"name.utf-8"), bytes) else None
if not name_b:
    name_b = info.get(b"name") if isinstance(info.get(b"name"), bytes) else b""

parts = ["xt=urn:btih:" + ih]
if name_b:
    parts.append("dn=" + urllib.parse.quote(name_b, safe=""))

seen = set()
def add_tr(item):
    if not isinstance(item, bytes):
        return
    try:
        s = item.decode("utf-8", errors="strict").strip()
    except UnicodeDecodeError:
        return
    if not s or any(ord(c) < 32 or ord(c) == 127 for c in s) or s in seen:
        return
    seen.add(s)
    parts.append("tr=" + urllib.parse.quote(s.encode("utf-8"), safe=""))

add_tr(root.get(b"announce"))
ann_list = root.get(b"announce-list")
if isinstance(ann_list, list):
    for tier in ann_list:
        if isinstance(tier, list):
            for entry in tier:
                add_tr(entry)

sys.stdout.write(ih + "\nmagnet:?" + "&".join(parts) + "\n")
PYEOF
        ) || py_rc=$?

        if [ "$py_rc" -eq 2 ]; then
            return 2
        elif [ "$py_rc" -ne 0 ]; then
            return 1
        fi

        {
            IFS= read -r ih || true
            IFS= read -r magnet || true
        } <<< "$py_out"

        if [[ "$ih" =~ $hex40_re ]] && \
            { [ "$magnet" = "magnet:?xt=urn:btih:${ih}" ] || [[ "$magnet" == "magnet:?xt=urn:btih:${ih}&"* ]]; } && \
            ! [[ "$magnet" =~ $space_re ]]; then
            EXTRACTED_TORRENT_INFOHASH="$ih"
            EXTRACTED_TORRENT_MAGNET="$magnet"
            return 0
        fi
        return 1
    elif command -v perl &>/dev/null; then
        if perl -MDigest::SHA -e 1 &>/dev/null; then
            tier2_mode="digest"
        else
            tier2_mode="slice"
            if ! command -v sha1sum &>/dev/null && ! command -v shasum &>/dev/null && ! command -v openssl &>/dev/null; then
                return 127
            fi

            info_slice_tmp=$(mktemp) || return 1
            if ! register_temp_path "$info_slice_tmp"; then
                rm -f -- "$info_slice_tmp"
                return 1
            fi
        fi

        pl_rc=0
        pl_out=$(perl - "$safe_torrent" "$info_slice_tmp" 2>/dev/null <<'PLEOF'
use strict;
use warnings;

my $MAX_DEPTH = 64;
my $path = $ARGV[0];
my $slice_out = defined($ARGV[1]) ? $ARGV[1] : "";

open my $fh, '<:raw', $path or exit 1;
local $/ = undef;
my $data = <$fh>;
close $fh;
exit 1 if !defined($data) || length($data) == 0;

my $n = length($data);
my ($info_s, $info_e);

my $decode;
$decode = sub {
    my ($pos, $is_top, $depth) = @_;
    exit 1 if $depth > $MAX_DEPTH || $pos >= $n;
    my $ch = substr($data, $pos, 1);

    if ($ch eq 'i') {
        my $end = index($data, 'e', $pos + 1);
        exit 1 if $end < 0;
        my $raw = substr($data, $pos + 1, $end - $pos - 1);
        exit 1 if $raw !~ /\A-?(?:0|[1-9][0-9]*)\z/;
        exit 1 if $raw eq '-0';
        return ([ 'I', $raw ], $end + 1);
    }
    if ($ch eq 'l') {
        $pos++;
        my @out;
        while ($pos < $n && substr($data, $pos, 1) ne 'e') {
            my ($val, $npos) = $decode->($pos, 0, $depth + 1);
            push @out, $val;
            $pos = $npos;
        }
        exit 1 if $pos >= $n;
        return ([ 'L', \@out ], $pos + 1);
    }
    if ($ch eq 'd') {
        $pos++;
        my %out;
        while ($pos < $n && substr($data, $pos, 1) ne 'e') {
            my ($knode, $kpos) = $decode->($pos, 0, $depth + 1);
            exit 1 if $knode->[0] ne 'S';
            my $key = $knode->[1];
            my $v_start = $kpos;
            my ($val, $vpos) = $decode->($kpos, 0, $depth + 1);
            if ($is_top && $key eq 'info') {
                $info_s = $v_start;
                $info_e = $vpos;
            }
            $out{$key} = $val;
            $pos = $vpos;
        }
        exit 1 if $pos >= $n;
        return ([ 'D', \%out ], $pos + 1);
    }
    if ($ch ge '0' && $ch le '9') {
        my $colon = index($data, ':', $pos);
        exit 1 if $colon < 0;
        my $raw_len = substr($data, $pos, $colon - $pos);
        exit 1 if $raw_len !~ /\A(?:0|[1-9][0-9]*)\z/;
        exit 1 if length($raw_len) > 12;
        my $len = $raw_len + 0;
        my $start = $colon + 1;
        exit 1 if $len < 0 || $len > ($n - $start);
        return ([ 'S', substr($data, $start, $len) ], $start + $len);
    }
    exit 1;
};

my ($root_node, $end_pos) = $decode->(0, 1, 0);
exit 1 if !defined($end_pos) || $end_pos != $n;
exit 1 if !defined($root_node) || $root_node->[0] ne 'D';
exit 1 if !defined($info_s) || !defined($info_e);

my $root = $root_node->[1];
my $info_node = $root->{'info'};
exit 1 if !defined($info_node) || $info_node->[0] ne 'D';
my $info = $info_node->[1];

if (defined($info->{'private'}) && $info->{'private'}->[0] eq 'I' && $info->{'private'}->[1] eq '1') {
    exit 2;
}

sub is_valid_utf8 {
    my ($b) = @_;
    return $b =~ /\A(?:
          [\x00-\x7F]
        | [\xC2-\xDF][\x80-\xBF]
        | \xE0[\xA0-\xBF][\x80-\xBF]
        | [\xE1-\xEC\xEE-\xEF][\x80-\xBF]{2}
        | \xED[\x80-\x9F][\x80-\xBF]
        | \xF0[\x90-\xBF][\x80-\xBF]{2}
        | [\xF1-\xF3][\x80-\xBF]{3}
        | \xF4[\x80-\x8F][\x80-\xBF]{2}
    )*\z/x;
}

sub pct_encode {
    my ($s) = @_;
    $s =~ s/([^A-Za-z0-9\-_.~])/sprintf("%%%02X", ord($1))/ge;
    return $s;
}

my $name_b = "";
if (defined($info->{'name.utf-8'}) && $info->{'name.utf-8'}->[0] eq 'S' && length($info->{'name.utf-8'}->[1]) > 0) {
    $name_b = $info->{'name.utf-8'}->[1];
} elsif (defined($info->{'name'}) && $info->{'name'}->[0] eq 'S') {
    $name_b = $info->{'name'}->[1];
}

my @qparts;
if (length($name_b) > 0) {
    push @qparts, "dn=" . pct_encode($name_b);
}

my %seen;
my $add_tr = sub {
    my ($node) = @_;
    return if !defined($node) || $node->[0] ne 'S';
    my $s = $node->[1];
    return if !is_valid_utf8($s);
    $s =~ s/\A[\x09-\x0D\x20]+//;
    $s =~ s/[\x09-\x0D\x20]+\z//;
    return if !length($s) || $s =~ /[\x00-\x1F\x7F]/ || $seen{$s};
    $seen{$s} = 1;
    push @qparts, "tr=" . pct_encode($s);
};

$add_tr->($root->{'announce'});
if (defined($root->{'announce-list'}) && $root->{'announce-list'}->[0] eq 'L') {
    for my $tier (@{ $root->{'announce-list'}->[1] }) {
        next if !defined($tier) || $tier->[0] ne 'L';
        for my $entry (@{ $tier->[1] }) {
            $add_tr->($entry);
        }
    }
}

my $suffix = @qparts ? ("&" . join("&", @qparts)) : "";
my $info_raw = substr($data, $info_s, $info_e - $info_s);
if (length($slice_out) > 0) {
    open my $ofh, '>:raw', $slice_out or exit 1;
    print {$ofh} $info_raw or exit 1;
    close $ofh or exit 1;
    print $suffix, "\n";
    exit 0;
}
require Digest::SHA;
my $ih = lc(Digest::SHA::sha1_hex($info_raw));
print $ih, "\nmagnet:?xt=urn:btih:", $ih, $suffix, "\n";
PLEOF
        ) || pl_rc=$?

        if [ "$pl_rc" -eq 2 ]; then
            [ -n "$info_slice_tmp" ] && remove_temp_path "$info_slice_tmp"
            return 2
        elif [ "$pl_rc" -ne 0 ]; then
            [ -n "$info_slice_tmp" ] && remove_temp_path "$info_slice_tmp"
            return 1
        fi

        if [ "$tier2_mode" = "digest" ]; then
            {
                IFS= read -r ih || true
                IFS= read -r magnet || true
            } <<< "$pl_out"
        else
            if [ ! -s "$info_slice_tmp" ]; then
                remove_temp_path "$info_slice_tmp"
                return 1
            fi

            ih=""
            if command -v sha1sum &>/dev/null; then
                sha_rc=0
                raw_out=$(sha1sum < "$info_slice_tmp" 2>/dev/null) || sha_rc=$?
                if [ "$sha_rc" -eq 0 ]; then
                    ih="${raw_out%%[[:space:]]*}"
                    ih="${ih#\\}"
                    ih=$(to_lower "$ih")
                    [[ "$ih" =~ $hex40_re ]] || ih=""
                fi
            fi
            if [ -z "$ih" ] && command -v shasum &>/dev/null; then
                sha_rc=0
                raw_out=$(shasum -a 1 < "$info_slice_tmp" 2>/dev/null) || sha_rc=$?
                if [ "$sha_rc" -eq 0 ]; then
                    ih="${raw_out%%[[:space:]]*}"
                    ih="${ih#\\}"
                    ih=$(to_lower "$ih")
                    [[ "$ih" =~ $hex40_re ]] || ih=""
                fi
            fi
            if [ -z "$ih" ] && command -v openssl &>/dev/null; then
                sha_rc=0
                raw_out=$(openssl dgst -sha1 < "$info_slice_tmp" 2>/dev/null) || sha_rc=$?
                if [ "$sha_rc" -eq 0 ]; then
                    raw_out="${raw_out%$'\r'}"
                    while [[ "$raw_out" == *[[:space:]] ]]; do
                        raw_out="${raw_out%?}"
                    done
                    ih="${raw_out##*[[:space:]]}"
                    ih="${ih##*=}"
                    ih=$(to_lower "$ih")
                    [[ "$ih" =~ $hex40_re ]] || ih=""
                fi
            fi
            remove_temp_path "$info_slice_tmp"

            if [ -z "$ih" ]; then
                return 1
            fi

            pl_suffix="$pl_out"
            magnet="magnet:?xt=urn:btih:${ih}${pl_suffix}"
        fi

        if [[ "$ih" =~ $hex40_re ]] && \
            { [ "$magnet" = "magnet:?xt=urn:btih:${ih}" ] || [[ "$magnet" == "magnet:?xt=urn:btih:${ih}&"* ]]; } && \
            ! [[ "$magnet" =~ $space_re ]]; then
            EXTRACTED_TORRENT_INFOHASH="$ih"
            EXTRACTED_TORRENT_MAGNET="$magnet"
            return 0
        fi
        return 1
    else
        return 127
    fi
}

# 将源文件链接至暂存目标：先解引用物理路径，优先硬链接，跨文件系统/EXDEV 回退至绝对符号链接，最后回退复制
stage_file_entry() {
    local src_file="$1"
    local dest_file="$2"
    local resolved_src

    resolved_src=$(canonicalize_path "$src_file") || {
        color_echo "31" "无法解析源文件路径: $src_file" >&2
        return 1
    }
    [ -f "$resolved_src" ] || {
        color_echo "31" "源文件不存在或不是普通文件: $src_file" >&2
        return 1
    }
    mkdir -p -- "${dest_file%/*}" || return 1
    if ln -- "$resolved_src" "$dest_file" 2>/dev/null; then
        return 0
    fi
    if ln -s -- "$resolved_src" "$dest_file" 2>/dev/null; then
        return 0
    fi
    if cp -- "$resolved_src" "$dest_file" 2>/dev/null; then
        return 0
    fi
    color_echo "31" "无法为种子暂存副本链接或复制文件: $src_file" >&2
    return 1
}

# 准备过滤后的目录制种暂存副本（优先硬链接）；
# 参数: source_dir stage_root [exclude_thumbs=1] [exclude_torrent_rel_dir=""]
prepare_filtered_torrent_source() {
    local source_dir="$1"
    local stage_root="$2"
    local exclude_thumbs="${3:-1}"
    local exclude_torrent_rel_dir="${4:-}"
    local safe_src abs_src file relative_path destination find_failed=0

    [ -n "$source_dir" ] && [ -n "$stage_root" ] || return 1
    safe_src=$(safe_path "$source_dir")
    [ -d "$safe_src" ] && [ -r "$safe_src" ] && [ -x "$safe_src" ] || {
        color_echo "31" "错误: 源目录不存在或不可读: $source_dir" >&2
        return 1
    }
    abs_src=$(normalize_path "$safe_src") || return 1

    mkdir -p -- "$stage_root" || return 1
    while IFS= read -r -d '' file; do
        if [ -z "$file" ]; then
            find_failed=1
            continue
        fi
        relative_path="${file#./}"
        [ -n "$relative_path" ] || continue
        if [ -n "$exclude_torrent_rel_dir" ] && is_excluded_torrent_relpath "$relative_path" "$exclude_torrent_rel_dir"; then
            continue
        fi
        destination="$stage_root/$relative_path"
        if ! stage_file_entry "$abs_src/$relative_path" "$destination"; then
            return 1
        fi
    done < <(
        CDPATH='' cd -- "$abs_src" || { printf '\0'; exit 1; }
        if [ "$exclude_thumbs" = "1" ]; then
            find -L . \( -path './thumbs' -o -path './thumbs_new' -o -name '.seeder_out.*' -o -name '.seeder_stage.*' -o -name '.seeder_pub.*' \) -prune -o \
                -type f -print0 2>/dev/null || printf '\0'
        else
            find -L . \( -name '.seeder_out.*' -o -name '.seeder_stage.*' -o -name '.seeder_pub.*' \) -prune -o \
                -type f -print0 2>/dev/null || printf '\0'
        fi
    )

    if [ "$find_failed" -ne 0 ]; then
        color_echo "31" "错误: 扫描源目录时发生读取错误: $source_dir" >&2
        return 1
    fi
    return 0
}

prepare_single_file_torrent_source() {
    local source_file="$1"
    local thumbs_dir="$2"
    local stage_root="$3"
    local include_thumbs="$4"
    local safe_src source_name source_stem source_dir
    local safe_thumbs abs_thumbs thumbs_subdir_name
    local file relative_path destination find_failed=0

    [ -n "$source_file" ] && [ -n "$stage_root" ] || return 1
    safe_src=$(safe_path "$source_file")
    source_name=$(basename -- "$safe_src")
    source_stem="${source_name%.*}"
    if [ -z "$source_stem" ]; then
        source_stem="$source_name"
    fi

    source_dir="$stage_root/$source_stem"
    mkdir -p -- "$source_dir" || return 1
    if ! stage_file_entry "$safe_src" "$source_dir/$source_name"; then
        return 1
    fi

    if [ "$include_thumbs" = "1" ] && [ -n "$thumbs_dir" ]; then
        safe_thumbs=$(safe_path "$thumbs_dir")
        if [ -d "$safe_thumbs" ]; then
            [ -r "$safe_thumbs" ] && [ -x "$safe_thumbs" ] || {
                color_echo "31" "错误: 缩略图目录不可读: $thumbs_dir" >&2
                return 1
            }
            abs_thumbs=$(normalize_path "$safe_thumbs") || return 1
            thumbs_subdir_name="thumbs"
            if [ "$source_name" = "$thumbs_subdir_name" ]; then
                thumbs_subdir_name="thumbs_dir"
            fi

            while IFS= read -r -d '' file; do
                if [ -z "$file" ]; then
                    find_failed=1
                    continue
                fi
                relative_path="${file#./}"
                [ -n "$relative_path" ] || continue
                destination="$source_dir/$thumbs_subdir_name/$relative_path"
                if ! stage_file_entry "$abs_thumbs/$relative_path" "$destination"; then
                    return 1
                fi
            done < <(
                CDPATH='' cd -- "$abs_thumbs" || { printf '\0'; exit 1; }
                find -L . -path './.pending' -prune -o -type f -print0 2>/dev/null || printf '\0'
            )

            if [ "$find_failed" -ne 0 ]; then
                color_echo "31" "错误: 扫描缩略图目录时发生读取错误: $thumbs_dir" >&2
                return 1
            fi
        fi
    fi

    printf '%s\n' "$source_dir"
}

analyze_source_path() {
    local safe_src norm_src parent_dir

    SOURCE_KIND="unknown"
    SOURCE_FILE=""
    SOURCE_BASENAME=""
    SOURCE_STEM=""
    THUMBS_DIR=""
    THUMB_MARKER_DIR=""

    [ -n "$SRC_DIR" ] || return 1
    while [ "$SRC_DIR" != "/" ] && [[ "$SRC_DIR" == */ ]]; do
        SRC_DIR="${SRC_DIR%/}"
    done

    safe_src=$(safe_path "$SRC_DIR")
    if [ -f "$safe_src" ]; then
        norm_src=$(normalize_path "$safe_src") || return 1
        [ "$norm_src" != "/" ] || return 1
        SRC_DIR="$norm_src"
        SOURCE_KIND="file"
        SOURCE_FILE="$SRC_DIR"
        SOURCE_BASENAME="${SRC_DIR##*/}"
        [ -n "$SOURCE_BASENAME" ] && [ "$SOURCE_BASENAME" != "." ] && [ "$SOURCE_BASENAME" != ".." ] || {
            SOURCE_KIND="unknown"
            SOURCE_FILE=""
            SOURCE_BASENAME=""
            return 1
        }
        SOURCE_STEM="${SOURCE_BASENAME%.*}"
        if [ -z "$SOURCE_STEM" ]; then
            SOURCE_STEM="$SOURCE_BASENAME"
        fi
        parent_dir=$(dirname -- "$SRC_DIR")
        if [ "$parent_dir" = "/" ]; then
            THUMBS_DIR="/thumbs_${SOURCE_BASENAME}"
        else
            THUMBS_DIR="${parent_dir}/thumbs_${SOURCE_BASENAME}"
        fi
        THUMB_MARKER_DIR="${THUMBS_DIR}/.pending"
        return 0
    elif [ -d "$safe_src" ]; then
        norm_src=$(normalize_path "$safe_src") || return 1
        if [ "$norm_src" = "/" ]; then
            SRC_DIR="/"
            return 1
        fi
        SRC_DIR="$norm_src"
        SOURCE_BASENAME="${SRC_DIR##*/}"
        [ -n "$SOURCE_BASENAME" ] && [ "$SOURCE_BASENAME" != "." ] && [ "$SOURCE_BASENAME" != ".." ] || {
            SOURCE_BASENAME=""
            return 1
        }
        SOURCE_KIND="directory"
        SOURCE_STEM="$SOURCE_BASENAME"
        THUMBS_DIR="${SRC_DIR}/thumbs"
        THUMB_MARKER_DIR="${THUMBS_DIR}/.pending"
        return 0
    fi

    return 1
}

format_source_kind() {
    case "$SOURCE_KIND" in
        file) printf '单个文件\n' ;;
        directory) printf '目录\n' ;;
        *) printf '不存在/未知\n' ;;
    esac
}

# 轻量格式化 Logo 状态摘要（供主菜单状态栏与设置概览使用，O(1) 文件检测）
format_logo_status_brief() {
    local cand="" lower_cand="" safe_cand="" cfg_dir="" explicit=0

    if [ "${NO_LOGO:-0}" = "1" ]; then
        printf '已关闭 (--no-logo)\n'
        return 0
    fi
    if [ -n "${CLI_LOGO_PATH:-}" ]; then
        lower_cand=$(to_lower "$CLI_LOGO_PATH")
        if [ "$lower_cand" = "none" ]; then
            printf '已关闭\n'
            return 0
        fi
        if [ "$lower_cand" = "builtin" ] || [ "$lower_cand" = "builtin:svg" ]; then
            printf '内置矢量 Logo (SVG)\n'
            return 0
        fi
        if [ -e "$CLI_LOGO_PATH" ] || [ -L "$CLI_LOGO_PATH" ]; then
            cand="$CLI_LOGO_PATH"
        else
            cand=$(expand_tilde_path "$CLI_LOGO_PATH")
        fi
        explicit=1
    elif [ -n "${SEEDER_LOGO_PATH:-}" ]; then
        lower_cand=$(to_lower "$SEEDER_LOGO_PATH")
        if [ "$lower_cand" = "none" ]; then
            printf '已关闭 (环境变量)\n'
            return 0
        fi
        if [ "$lower_cand" = "builtin" ] || [ "$lower_cand" = "builtin:svg" ]; then
            printf '内置矢量 Logo (SVG)\n'
            return 0
        fi
        if [ -e "$SEEDER_LOGO_PATH" ] || [ -L "$SEEDER_LOGO_PATH" ]; then
            cand="$SEEDER_LOGO_PATH"
        else
            cand=$(expand_tilde_path "$SEEDER_LOGO_PATH")
        fi
        explicit=1
    elif [ -n "${LOGO_PATH:-}" ]; then
        lower_cand=$(to_lower "$LOGO_PATH")
        if [ "$lower_cand" = "none" ]; then
            printf '已关闭 (none)\n'
            return 0
        fi
        if [ "$lower_cand" = "builtin" ] || [ "$lower_cand" = "builtin:svg" ]; then
            printf '内置矢量 Logo (SVG)\n'
            return 0
        fi
        if [ -e "$LOGO_PATH" ] || [ -L "$LOGO_PATH" ]; then
            cand="$LOGO_PATH"
        else
            cand=$(expand_tilde_path "$LOGO_PATH")
        fi
        explicit=1
    else
        cfg_dir=$(config_dir_path 2>/dev/null || true)
        [ -n "$cfg_dir" ] && cand="${cfg_dir}/logo.png"
    fi

    if [ -n "$cand" ]; then
        safe_cand=$(safe_path "$cand")
        if [ -f "$safe_cand" ] && [ -r "$safe_cand" ] && [ -s "$safe_cand" ]; then
            basename -- "$safe_cand"
            return 0
        fi
    fi

    if [ "$explicit" = "1" ]; then
        printf '未找到 ( %s )\n' "$cand"
    else
        printf '内置矢量 Logo (SVG)\n'
    fi
    return 0
}

# ========================================
# 主菜单函数
# ========================================

# 查看 / 重置配置子菜单（方案 B 主菜单 [10]）
config_view_or_reset_menu() {
    local sub_choice=""
    while true; do
        clear_screen
        show_separator
        printf '  查看 / 重置配置\n'
        show_separator
        echo "  1. 查看当前完整配置"
        echo "  2. 重置配置并清除磁盘缓存"
        echo "  0. 返回主菜单"
        show_separator
        if ! IFS= read -rp "请选择操作 [0-2]: " sub_choice; then
            printf '\n'
            break
        fi
        case "$sub_choice" in
            1) show_current_settings ;;
            2) clear_config_cache ;;
            0) break ;;
            *)
                echo "无效选择，请重新输入"
                pause_and_continue
                ;;
        esac
    done
}

# 主菜单（方案 B：双列三区全直达看板 0-14，严格 56 列无错位，顶部常驻任务与环境状态栏）
main_menu() {
    local choice="" mode_badge="" kind_label="" torrent_mode_label=""
    local target_display="" tracker_state="" pt_bt_label=""
    local dep_env_label="" dep_menu_badge="" cmd_env_label="" cmd_menu_badge=""

    INTERACTIVE_MODE="1"
    while true; do
        clear_screen
        analyze_source_path || true
        sync_torrent_dir_with_src
        refresh_dependency_status

        mode_badge=$(format_launch_mode_badge)
        detect_install_status "seeder"
        if [ "$INSTALL_STATUS_USER_STATE" = "copy" ] || [ "$INSTALL_STATUS_USER_STATE" = "symlink" ] || \
            [ "$INSTALL_STATUS_SYSTEM_STATE" = "copy" ] || [ "$INSTALL_STATUS_SYSTEM_STATE" = "symlink" ]; then
            cmd_env_label=$(color_inline "32" "已安装")
            cmd_menu_badge=$(color_inline "32" "[已装]")
        elif [ "$INSTALL_STATUS_USER_STATE" = "foreign" ] || [ "$INSTALL_STATUS_SYSTEM_STATE" = "foreign" ]; then
            cmd_env_label=$(color_inline "31" "冲突")
            cmd_menu_badge=$(color_inline "31" "[冲突]")
        else
            cmd_env_label=$(color_inline "33" "未安装")
            cmd_menu_badge=$(color_inline "33" "[未装]")
        fi

        if (( CORE_MISSING_COUNT > 0 )); then
            if (( OPT_MISSING_COUNT > 0 )); then
                dep_env_label=$(color_inline "33" "缺核${CORE_MISSING_COUNT}/选${OPT_MISSING_COUNT}")
            else
                dep_env_label=$(color_inline "33" "缺核${CORE_MISSING_COUNT}")
            fi
            dep_menu_badge=$(color_inline "33" "[缺核]")
        elif (( OPT_MISSING_COUNT > 0 )); then
            dep_env_label=$(color_inline "33" "缺选${OPT_MISSING_COUNT}")
            dep_menu_badge=$(color_inline "33" "[缺选]")
        else
            dep_env_label=$(color_inline "32" "已就绪")
            dep_menu_badge=$(color_inline "32" "[就绪]")
        fi

        kind_label=$(format_source_kind)
        if [ -n "$SRC_DIR" ]; then
            target_display=$(truncate_path_head "$SRC_DIR" 40)
        else
            target_display="未设置"
        fi

        if [ "$TORRENT_DIR_MODE" = "fixed" ]; then
            torrent_mode_label="种子固定目录"
        else
            torrent_mode_label="种子跟随目录"
        fi
        if [ "$IS_PRIVATE" != "1" ] && { [ "${CLI_AUTO_PUBLIC_TRACKER:-0}" = "1" ] || { [ "${AUTO_PUBLIC_TRACKER:-0}" = "1" ] && [ "${CLI_TRACKER_SET:-0}" != "1" ]; }; }; then
            tracker_state="自动"
        elif [ -n "$TRACKER_URL" ]; then
            tracker_state="已设"
        else
            tracker_state="未设"
        fi
        if [ "$IS_PRIVATE" = "1" ]; then
            pt_bt_label="PT"
        else
            pt_bt_label="BT"
        fi

        show_separator
        printf '  Seeder Improved v%s  [%s]\n' "$SCRIPT_VERSION" "$mode_badge"
        show_separator
        printf '  目标: %s [%s]\n' "$target_display" "$kind_label"
        if [ "$SRC_DIR" = "/" ]; then
            color_echo "33" "  [!] 当前为系统根目录 '/'，不可做种，请先按 [1] 切换"
        fi
        printf '  配置: %s | Tracker: %s(%s)\n' "$torrent_mode_label" "$tracker_state" "$pt_bt_label"
        printf '  环境: 依赖 [%s] | 命令 [%s]\n' "$dep_env_label" "$cmd_env_label"
        printf '%s\n' "-- [ 核心创作与发种 ] ----------------------------------"
        printf '%s\n' "   1. 切换目录 / 选视频      2. 生成种子文件"
        printf '%s\n' "   3. 生成静态缩略图         4. 制作视频动图"
        printf '%s\n' "   5. 获取 MediaInfo         6. 打包上传文件"
        printf '%s\n' "-- [ 参数与样式配置 ] ----------------------------------"
        printf '%s\n' "   7. 种子与输出参数         8. 拼图与 Logo 样式"
        printf '%s\n' "   9. 动图默认参数          10. 查看 / 重置配置"
        printf '%s\n' "-- [ 依赖与系统维护 ] ----------------------------------"
        printf '  11. 一键安装依赖 %s   12. 安装/卸载命令 %s\n' "$dep_menu_badge" "$cmd_menu_badge"
        printf '%s\n' "  13. 检查脚本更新          14. 版本与系统信息"
        show_thin_separator
        printf '%s\n' "   0. 退出"
        show_separator
        if ! IFS= read -rp "请选择功能 [0-14]: " choice; then
            printf '\n'
            exit 0
        fi
        case "$choice" in
            1) choose_dir ;;
            2) generate_torrent ;;
            3) generate_thumbnails ;;
            4) generate_animated_media_menu ;;
            5) get_largest_mediainfo ;;
            6) upload_files ;;
            7) set_torrent_info ;;
            8) configure_header_logo_settings ;;
            9) configure_gif_settings ;;
            10) config_view_or_reset_menu ;;
            11) manage_dependencies_menu ;;
            12) manage_command_install_menu ;;
            13) check_update ;;
            14) show_version_info ;;
            0)
                echo "感谢使用 Seeder Improved！"
                exit 0
                ;;
            *)
                echo "无效选择，请重新输入"
                pause_and_continue
                ;;
        esac
    done
}

# 快捷功能菜单（向后兼容保留，方案 B 主菜单已全项直达）
quick_functions() {
    local quick_choice=""
    while true; do
        clear_screen
        show_separator
        printf '  快捷功能菜单\n'
        show_separator
        echo "  1. 生成静态视频缩略图"
        echo "  2. 制作视频动图（单段精彩动图 / 4x4 动图拼图）"
        echo "  3. 上传文件"
        echo "  4. 获取体积最大视频的 mediainfo"
        echo "  0. 返回主菜单"
        show_separator
        if ! IFS= read -rp "请选择快捷功能 [0-4]: " quick_choice; then
            printf '\n'
            break
        fi
        case "$quick_choice" in
            1) generate_thumbnails ;;
            2) generate_animated_media_menu ;;
            3) upload_files ;;
            4) get_largest_mediainfo ;;
            0) break ;;
            *)
                echo "无效选择，请重新输入"
                pause_and_continue
                ;;
        esac
    done
}

# 设置子菜单（向后兼容保留，已清理废弃文案，方案 B 主菜单已直达各项）
settings_menu() {
    local setting_choice=""
    while true; do
        clear_screen
        show_separator
        printf '  设置菜单\n'
        show_separator
        echo "  1. 选择任务目录 / 种子输出目录"
        echo "  2. 种子与输出参数（Tracker / PT-BT / 进度）"
        echo "  3. 设置进度显示选项"
        echo "  4. 拼图与 Logo 样式（Logo / 时间戳 / 画布宽）"
        echo "  5. 动图默认参数设置（格式 / 体积上限 / 网格 / 时长）"
        echo "  6. 安装/卸载 seeder 全局命令"
        echo "  7. 显示当前完整配置"
        echo "  8. 重置配置并清除缓存"
        echo "  0. 返回主菜单"
        show_separator
        if ! IFS= read -rp "请选择设置选项 [0-8]: " setting_choice; then
            printf '\n'
            break
        fi
        case "$setting_choice" in
            1) choose_dir ;;
            2) set_torrent_info ;;
            3) set_progress_option ;;
            4) configure_header_logo_settings ;;
            5) configure_gif_settings ;;
            6) manage_command_install_menu ;;
            7) show_current_settings ;;
            8) clear_config_cache ;;
            0) break ;;
            *)
                echo "无效选择，请重新输入"
                pause_and_continue
                ;;
        esac
    done
}

# ========================================
# 默认参数
# ========================================

SRC_DIR=$(resolve_current_pwd)
LAST_SRC_DIR=""
RECENT_DIR_1=""
RECENT_DIR_2=""
RECENT_DIR_3=""
RECENT_DIR_4=""
RECENT_DIR_5=""
TORRENT_DIR_MODE="follow_src" # follow_src（默认跟随任务目录）| fixed（固定目录）
TORRENT_DIR="$SRC_DIR"
TRACKER_URL=""
PIECE_SIZE="" # 留空时根据目录大小自动选择分片大小
MKTORRENT_ARGS=()
IS_PRIVATE="1"  # 默认是私人种子
AUTO_PUBLIC_TRACKER="0"  # BT 公开种子是否在制种时自动获取最新最佳公开 Tracker（0=关闭 / 1=开启）
SHOW_PROGRESS="1"  # 默认显示进度
INCLUDE_THUMBS="n"  # 默认不将缩略图加入种子
COLOR_SUPPORT="0"
OS="unknown"
OS_LIKE=""
OS_DISPLAY="Unknown"
PKG_MANAGER="unknown"
INTERACTIVE_MODE="0"
MISSING_DEPENDENCIES="0"
CORE_MISSING_COUNT="0"
OPT_MISSING_COUNT="0"
ENH_MISSING_COUNT="0"
CORE_MISSING_LIST=()
OPT_MISSING_LIST=()
ENH_MISSING_LIST=()
DEP_INSTALL_USER_CONFIRMED="0"
NO_CACHE="0"
SAVE_CONFIG="0"
AUTO_YES="0"
CLI_THUMB_MODE=""
CLI_INCLUDE_THUMBS=""
CLI_SRC_DIR_SET="0"
CLI_SRC_VIA_FLAG="0"
CLI_SRC_VIA_POS="0"
CLI_TORRENT_DIR_SET="0"
CLI_TORRENT_DIR_AUTO="0"
USE_CACHED_DIR="0"
ALLOW_PUBLIC_TORRENT_UPLOAD="0"
CLI_TRACKER_SET="0"
CLI_AUTO_PUBLIC_TRACKER="0"
ALLOW_TRACKERLESS_FALLBACK="0"
FETCHED_PUBLIC_TRACKER=""
LAST_TRACKER_FETCH_ERROR=""
EXTRACTED_TORRENT_INFOHASH=""
EXTRACTED_TORRENT_MAGNET=""
GENERATE_TORRENT_ONLY="0"
GENERATE_THUMBNAILS_ONLY="0"
UPLOAD_THUMBS_ONLY="0"
UPLOAD_TORRENT_ONLY="0"
UPDATE_ONLY="0"
SHOW_HELP_ONLY="0"
SHOW_VERSION_ONLY="0"
INSTALL_COMMAND_ONLY="0"
UNINSTALL_COMMAND_ONLY="0"
INSTALL_SCOPE="user"
INSTALL_SCOPE_EXPLICIT="0"
INSTALL_MODE="copy"
INSTALL_DIR=""
INSTALL_NAME="seeder"
PURGE_DATA="0"
LAST_INSTALLED_TARGET_PATH=""
# Phase 2 (REQ-04) 持久化与会话配置项
LOGO_PATH=""
HEADER_CUSTOM_TEXT="" # 已弃用，仅保留兼容占位（不再写入缓存或渲染）
TIMESTAMP_POS="bottom-center"
THUMB_CANVAS_WIDTH="2048"
CLI_LOGO_PATH=""
NO_LOGO="0"
NO_HEADER="0"
# Phase 3 (REQ-01) 持久化与会话配置项
GIF_FORMAT="$DEFAULT_GIF_FORMAT"
GIF_MAX_MB="$DEFAULT_GIF_SINGLE_MAX_MB"
GIF_GRID_SPEC="$DEFAULT_GIF_GRID_SPEC"
GIF_CLIP_SEC="$DEFAULT_GIF_GRID_CLIP_SEC"
GENERATE_GIF_ONLY="0"
GENERATE_GIF_GRID_ONLY="0"
CLI_GIF_VIDEO=""
CLI_GIF_START=""
CLI_GIF_END=""
CLI_GIF_DURATION=""
CLI_GIF_FPS=""
CLI_GIF_WIDTH=""
GIF_NO_HEADER="0"
CLI_UPLOAD_INCLUDE_GIF=""
EFFECTIVE_GIF_FORMAT=""
RESOLVED_GIF_VIDEO=""
# 运行时状态变量
THUMBS_DIR=""
THUMB_MARKER_DIR=""
THUMB_FONT_PATH=""
THUMB_FONT_FAILED="0"
HEADER_ASCII_WARNED="0"
RENDERED_HEADER_HEIGHT="0"
RENDERED_HEADER_HAS_LOGO="0"
RENDERED_HEADER_ENGINE=""
SOURCE_KIND="unknown"
SOURCE_FILE=""
SOURCE_BASENAME=""
SOURCE_STEM=""
READ_PATH_RESULT=""
SELECTED_VIDEO_PATH=""
ORIGINAL_ARGS=("$@")

# ========================================
# 基础设置相关函数
# ========================================

# 拼图样式与 Logo 设置（REQ-04）
configure_header_logo_settings() {
    local sub_choice="" input="" lower_in="" expanded="" safe_cand=""
    local cfg_dir="" default_logo="" default_logo_state=""

    while true; do
        clear_screen
        cfg_dir=$(config_dir_path 2>/dev/null || true)
        if [ -n "$cfg_dir" ]; then
            default_logo="${cfg_dir}/logo.png"
            if [ -f "$(safe_path "$default_logo")" ] && [ -r "$(safe_path "$default_logo")" ] && [ -s "$(safe_path "$default_logo")" ]; then
                default_logo_state="已放置 ( $default_logo ，优先于内置矢量 SVG )"
            else
                default_logo_state="未放置（自动启用内置矢量 SVG，不向系统写入 Logo 文件）"
            fi
        else
            default_logo_state="未放置（自动启用内置矢量 SVG）"
        fi

        echo "====== 拼图样式与 Logo 设置 ======"
        echo "当前生效 Logo  : $(format_logo_status_brief)"
        echo "持久化 LOGO_PATH: $([ -n "$LOGO_PATH" ] && printf '%s' "$LOGO_PATH" || printf '默认（内置矢量 SVG；若存在自定义 logo.png 则优先）')"
        echo "自定义覆盖路径 : $default_logo_state"
        [ -n "${SEEDER_LOGO_PATH:-}" ] && echo "环境变量覆盖   : SEEDER_LOGO_PATH=$SEEDER_LOGO_PATH"
        [ "${NO_LOGO:-0}" = "1" ] && echo "本次禁用标志   : --no-logo（已启用）"
        echo "顶部信息栏开关 : $([ "${NO_HEADER:-0}" = "1" ] && printf '本次已禁用 (--no-header)' || printf '开启（默认，紧凑半帧高 0.50×）')"
        echo "单格时间戳位置 : $TIMESTAMP_POS"
        echo "静态详图画布宽 : ${THUMB_CANVAS_WIDTH}px"
        show_separator
        echo "1. 设置 Logo 路径（留空恢复默认内置 SVG，输入 builtin 强制内置，输入 none 永久关闭）"
        echo "2. 设置单格时间戳位置（bottom-center / bottom-right / off）"
        echo "3. 设置静态 4×4 拼图目标画布宽度（960-4096 偶数，默认 2048）"
        echo "0. 返回主菜单"
        show_separator

        if ! IFS= read -rp "请选择选项: " sub_choice; then
            printf '\n'
            return 0
        fi

        case "$sub_choice" in
            1)
                if ! read_path_input "请输入 Logo 文件路径（支持 PNG/WebP/JPG/SVG；留空恢复默认内置 SVG；输入 builtin 强制内置；输入 none 禁用）: "; then
                    printf '\n'
                    return 0
                fi
                input="$READ_PATH_RESULT"
                if [[ "$input" == *$'\n'* ]] || [[ "$input" == *$'\r'* ]]; then
                    color_echo "31" "错误: Logo 路径不能包含换行符"
                    pause_and_continue
                    continue
                fi
                lower_in=$(to_lower "$input")
                if [ -z "$input" ]; then
                    LOGO_PATH=""
                    CLI_LOGO_PATH=""
                    NO_LOGO="0"
                    color_echo "32" "✓ 已恢复默认 Logo 策略（默认内置矢量 SVG；若自行放置自定义 logo.png 则优先）"
                elif [ "$lower_in" = "builtin" ] || [ "$lower_in" = "builtin:svg" ]; then
                    LOGO_PATH="builtin:svg"
                    CLI_LOGO_PATH=""
                    NO_LOGO="0"
                    color_echo "32" "✓ 已设置为强制使用内置矢量 Logo (SVG)"
                elif [ "$lower_in" = "none" ]; then
                    LOGO_PATH="none"
                    CLI_LOGO_PATH=""
                    NO_LOGO="0"
                    color_echo "33" "✓ 已永久关闭拼图右侧 Logo（LOGO_PATH=none）"
                else
                    if [ -e "$input" ] || [ -L "$input" ]; then
                        expanded="$input"
                    else
                        expanded=$(expand_tilde_path "$input")
                    fi
                    safe_cand=$(safe_path "$expanded")
                    if [ ! -f "$safe_cand" ] || [ ! -r "$safe_cand" ]; then
                        color_echo "33" "⚠️ 提示: 当前无法读取该文件（ $expanded ），生成拼图时若仍不可用将自动降级为无 Logo 模式"
                    fi
                    LOGO_PATH="$expanded"
                    CLI_LOGO_PATH=""
                    NO_LOGO="0"
                    color_echo "32" "✓ 已更新 Logo 路径: $LOGO_PATH"
                fi
                [ "$NO_CACHE" != "1" ] && save_config_cache
                pause_and_continue
                ;;
            2)
                echo "可选时间戳位置:"
                echo "  1) bottom-center（底部居中，默认）"
                echo "  2) bottom-right（底部右侧）"
                echo "  3) off（关闭时间戳）"
                if ! IFS= read -rp "请选择 (1/2/3 或直接输入名称，回车保持 $TIMESTAMP_POS): " input; then
                    printf '\n'
                    return 0
                fi
                [ -z "$input" ] && continue
                lower_in=$(to_lower "$input")
                case "$lower_in" in
                    1|bottom-center) TIMESTAMP_POS="bottom-center" ;;
                    2|bottom-right) TIMESTAMP_POS="bottom-right" ;;
                    3|off) TIMESTAMP_POS="off" ;;
                    *)
                        color_echo "31" "错误: 无效的时间戳位置 '$input'（可选: bottom-center|bottom-right|off）"
                        pause_and_continue
                        continue
                        ;;
                esac
                color_echo "32" "✓ 已更新单格时间戳位置: $TIMESTAMP_POS"
                [ "$NO_CACHE" != "1" ] && save_config_cache
                pause_and_continue
                ;;
            3)
                if ! IFS= read -rp "请输入静态 4×4 拼图目标画布宽度（960-4096 偶数，当前 ${THUMB_CANVAS_WIDTH}，回车不变）: " input; then
                    printf '\n'
                    return 0
                fi
                [ -z "$input" ] && continue
                if ! validate_thumb_canvas_width "$input"; then
                    color_echo "31" "错误: 画布宽度必须是 960 到 4096 之间的偶数（不含前导零）"
                    pause_and_continue
                    continue
                fi
                THUMB_CANVAS_WIDTH="$input"
                color_echo "32" "✓ 已更新静态 4×4 拼图目标画布宽度: ${THUMB_CANVAS_WIDTH}px"
                [ "$NO_CACHE" != "1" ] && save_config_cache
                pause_and_continue
                ;;
            0) return 0 ;;
            *)
                echo "无效选择，请重新输入"
                pause_and_continue
                ;;
        esac
    done
}

# 动图默认参数设置（REQ-01，设置菜单第 5 项）
configure_gif_settings() {
    local sub_choice="" input="" lower_in=""

    while true; do
        clear_screen
        echo "====== 动图默认参数设置 ======"
        echo "当前默认格式  : $GIF_FORMAT（输出均存放于 \$THUMBS_DIR/gif/{clips,grid}/）"
        echo "当前体积上限  : $([ "$GIF_MAX_MB" = "0" ] && printf '不限制 (0)' || printf '%sMB' "$GIF_MAX_MB")"
        echo "当前默认网格  : $GIF_GRID_SPEC（范围 1<=R,C<=6 且 2<=R*C<=25，不支持 1x1）"
        echo "当前每格时长  : ${GIF_CLIP_SEC}s（范围 0.5-5.0s）"
        echo "OD-01 参考默认: 单段 ${DEFAULT_GIF_SINGLE_WIDTH}px/${DEFAULT_GIF_SINGLE_FPS}fps/${DEFAULT_GIF_SINGLE_DURATION}s | 拼图 ${DEFAULT_GIF_GRID_WIDTH}px(高上限${DEFAULT_GIF_GRID_MAX_HEIGHT}px)/${DEFAULT_GIF_GRID_FPS}fps/${DEFAULT_GIF_GRID_CLIP_SEC}s"
        show_separator
        echo "1. 设置默认输出格式（gif / webp）"
        echo "2. 设置单张默认体积上限 MB（0 表示关闭限制，支持小数如 4.5）"
        echo "3. 设置动图拼图默认网格（如 4x4 / 3x3 / 2x2）"
        echo "4. 设置动图拼图每格片段时长（0.5-5.0 秒）"
        echo "5. 恢复 OD-01 出厂默认参数"
        echo "0. 返回上级菜单"
        show_separator

        if ! IFS= read -rp "请选择选项: " sub_choice; then
            printf '\n'
            return 0
        fi

        case "$sub_choice" in
            1)
                echo "可选输出格式:"
                echo "  1) gif（默认，兼容全部论坛）"
                echo "  2) webp（Animated WebP，画质更高体积更小，需 FFmpeg 支持 libwebp_anim）"
                if ! IFS= read -rp "请选择 (1/2 或 gif/webp，回车保持 $GIF_FORMAT): " input; then
                    printf '\n'
                    return 0
                fi
                [ -z "$input" ] && continue
                lower_in=$(to_lower "$input")
                case "$lower_in" in
                    1|gif) GIF_FORMAT="gif" ;;
                    2|webp)
                        if ! ffmpeg_has_encoder "libwebp_anim"; then
                            color_echo "33" "⚠️ 提示: 当前 FFmpeg 未检测到 libwebp_anim 编码器，生成 WebP 时将提示切换为 gif"
                        fi
                        GIF_FORMAT="webp"
                        ;;
                    *)
                        color_echo "31" "错误: 无效格式 '$input'（可选: gif|webp）"
                        pause_and_continue
                        continue
                        ;;
                esac
                color_echo "32" "✓ 已更新动图默认格式: $GIF_FORMAT"
                [ "$NO_CACHE" != "1" ] && save_config_cache
                pause_and_continue
                ;;
            2)
                if ! IFS= read -rp "请输入单张动图体积上限 MB（当前 ${GIF_MAX_MB}，0 为不限制，回车不变）: " input; then
                    printf '\n'
                    return 0
                fi
                [ -z "$input" ] && continue
                if ! validate_gif_max_mb "$input"; then
                    color_echo "31" "错误: 体积上限必须是非负数字（如 5、4.5 或 0）"
                    pause_and_continue
                    continue
                fi
                GIF_MAX_MB="$input"
                color_echo "32" "✓ 已更新动图默认体积上限: $([ "$GIF_MAX_MB" = "0" ] && printf '不限制' || printf '%sMB' "$GIF_MAX_MB")"
                [ "$NO_CACHE" != "1" ] && save_config_cache
                pause_and_continue
                ;;
            3)
                if ! IFS= read -rp "请输入动图拼图默认网格 RxC（当前 ${GIF_GRID_SPEC}，如 4x4/3x3/2x2，回车不变）: " input; then
                    printf '\n'
                    return 0
                fi
                [ -z "$input" ] && continue
                lower_in=$(to_lower "$input")
                if is_gif_grid_1x1 "$lower_in"; then
                    color_echo "31" "错误: 动图拼图不支持 1x1 网格（FFmpeg xstack 要求至少 2 格），请改用单段动图功能（--generate-gif）"
                    pause_and_continue
                    continue
                fi
                if ! validate_gif_grid_spec "$lower_in"; then
                    color_echo "31" "错误: 无效网格 '$input'（仅支持 RxC，1<=R<=6, 1<=C<=6 且 2<=R*C<=25）"
                    pause_and_continue
                    continue
                fi
                GIF_GRID_SPEC="$lower_in"
                color_echo "32" "✓ 已更新动图拼图默认网格: $GIF_GRID_SPEC"
                [ "$NO_CACHE" != "1" ] && save_config_cache
                pause_and_continue
                ;;
            4)
                if ! IFS= read -rp "请输入动图拼图每格片段时长秒数（0.5-5.0，当前 ${GIF_CLIP_SEC}，回车不变）: " input; then
                    printf '\n'
                    return 0
                fi
                [ -z "$input" ] && continue
                if ! validate_gif_clip_sec "$input"; then
                    color_echo "31" "错误: 每格片段时长必须在 0.5 到 5.0 秒之间"
                    pause_and_continue
                    continue
                fi
                GIF_CLIP_SEC="$input"
                color_echo "32" "✓ 已更新动图拼图每格片段时长: ${GIF_CLIP_SEC}s"
                [ "$NO_CACHE" != "1" ] && save_config_cache
                pause_and_continue
                ;;
            5)
                GIF_FORMAT="$DEFAULT_GIF_FORMAT"
                GIF_MAX_MB="$DEFAULT_GIF_SINGLE_MAX_MB"
                GIF_GRID_SPEC="$DEFAULT_GIF_GRID_SPEC"
                GIF_CLIP_SEC="$DEFAULT_GIF_GRID_CLIP_SEC"
                color_echo "32" "✓ 已恢复 OD-01 出厂默认参数（格式=${GIF_FORMAT}, 上限=${GIF_MAX_MB}MB, 网格=${GIF_GRID_SPEC}, 每格=${GIF_CLIP_SEC}s）"
                [ "$NO_CACHE" != "1" ] && save_config_cache
                pause_and_continue
                ;;
            0) return 0 ;;
            *)
                echo "无效选择，请重新输入"
                pause_and_continue
                ;;
        esac
    done
}

# 检测当前 TTY 与 Bash 是否支持 readline (-e) 补全
supports_read_readline() {
    local help_text=""
    [ -t 0 ] && [ -t 1 ] && [ "${TERM:-dumb}" != "dumb" ] || return 1
    help_text=$(help read 2>/dev/null || true)
    case "$help_text" in
        *"-e"*) return 0 ;;
        *) return 1 ;;
    esac
}

# 安全读取路径或交互输入（TTY 且支持 -e 时启用 Tab 路径补全，EOF 返回非零防死循环）
read_path_input() {
    local prompt="$1"
    READ_PATH_RESULT=""
    if supports_read_readline; then
        IFS= read -e -r -p "$prompt" READ_PATH_RESULT
        return $?
    else
        IFS= read -r -p "$prompt" READ_PATH_RESULT
        return $?
    fi
}

# 格式化字节数为人类可读文本
format_bytes_human() {
    local bytes="$1"
    if ! [[ "$bytes" =~ ^[0-9]+$ ]]; then
        printf '0B\n'
        return 0
    fi
    if (( 10#$bytes >= 1073741824 )); then
        awk -v b="$bytes" 'BEGIN {printf "%.1fGB\n", b / 1073741824}'
    elif (( 10#$bytes >= 1048576 )); then
        awk -v b="$bytes" 'BEGIN {printf "%.1fMB\n", b / 1048576}'
    elif (( 10#$bytes >= 1024 )); then
        awk -v b="$bytes" 'BEGIN {printf "%.1fKB\n", b / 1024}'
    else
        printf '%sB\n' "$bytes"
    fi
}

# 公共交互组件：从指定目录（默认当前任务根目录）扫描并编号点选单个视频文件
# 成功返回 0 并设置全局变量 SELECTED_VIDEO_PATH（物理规范路径）；取消/无视频/EOF 返回 1
select_video_from_current_dir() {
    local search_root="${1:-}"
    local safe_root="" abs_root="" rel_file="" full_path=""
    local page_size=30 page=1 total_filtered=0 total_pages=1
    local start_idx=0 end_idx=0 i=0 fsize=0 fsize_str=""
    local filter_kw="" lower_kw="" lower_rel=""
    local pick_input="" lower_pick="" direct_path="" safe_direct="" norm_direct=""
    local -a all_rel_videos=()
    local -a filtered_rel=()

    SELECTED_VIDEO_PATH=""

    if [ -z "$search_root" ]; then
        if [ -f "$(safe_path "${SRC_DIR:-}")" ]; then
            search_root=$(dirname -- "$(normalize_path "$(safe_path "$SRC_DIR")" 2>/dev/null || printf '%s' "$SRC_DIR")")
        else
            search_root="${SRC_DIR:-$(resolve_current_pwd)}"
        fi
    fi

    safe_root=$(safe_path "$search_root")
    if [ ! -d "$safe_root" ] || [ ! -r "$safe_root" ] || [ ! -x "$safe_root" ]; then
        color_echo "31" "错误: 目录不存在或不可读: $search_root"
        return 1
    fi
    abs_root=$(normalize_path "$safe_root") || {
        color_echo "31" "错误: 无法解析目录: $search_root"
        return 1
    }
    if [ "$abs_root" = "/" ]; then
        color_echo "31" "错误: 不支持扫描根目录 '/' 下的视频文件"
        return 1
    fi

    echo "正在扫描视频文件: $abs_root ..."
    while IFS= read -r -d '' rel_file; do
        rel_file="${rel_file#./}"
        [ -n "$rel_file" ] || continue
        full_path="${abs_root%/}/$rel_file"
        if [ -n "${THUMBS_DIR:-}" ] && is_path_within "$full_path" "$THUMBS_DIR"; then
            continue
        fi
        all_rel_videos+=("$rel_file")
    done < <(
        CDPATH='' cd -- "$abs_root" || exit 1
        find -L . \( -path './thumbs' -o -path './thumbs_new' -o -name '.seeder_out.*' -o -name '.seeder_stage.*' \) -prune -o \
            -type f \( -iname '*.mp4' -o -iname '*.avi' -o -iname '*.mkv' -o -iname '*.mov' \
            -o -iname '*.wmv' -o -iname '*.flv' -o -iname '*.webm' -o -iname '*.m4v' \
            -o -iname '*.3gp' -o -iname '*.ts' \) -print0 2>/dev/null
    )

    if [ "${#all_rel_videos[@]}" -eq 0 ]; then
        color_echo "33" "⚠️ 当前目录下未找到受支持的视频文件: $abs_root"
        return 1
    fi

    while true; do
        filtered_rel=()
        if [ -n "$filter_kw" ]; then
            lower_kw=$(to_lower "$filter_kw")
            for rel_file in "${all_rel_videos[@]}"; do
                lower_rel=$(to_lower "$rel_file")
                case "$lower_rel" in
                    *"$lower_kw"*) filtered_rel+=("$rel_file") ;;
                esac
            done
        else
            filtered_rel=("${all_rel_videos[@]}")
        fi

        total_filtered="${#filtered_rel[@]}"
        if (( total_filtered == 0 )); then
            color_echo "33" "⚠️ 未匹配到包含 '$filter_kw' 的视频（共 ${#all_rel_videos[@]} 个视频）"
            if ! read_path_input "输入 c 清除过滤、/新关键词 或 0 取消: "; then
                printf '\n'
                return 1
            fi
            pick_input="$READ_PATH_RESULT"
            case "$pick_input" in
                0|"") return 1 ;;
                c|C) filter_kw=""; page=1; continue ;;
                /*) filter_kw="${pick_input#/}"; page=1; continue ;;
                *) continue ;;
            esac
        fi

        total_pages=$(( (total_filtered + page_size - 1) / page_size ))
        if (( page > total_pages )); then
            page="$total_pages"
        fi
        if (( page < 1 )); then
            page=1
        fi
        start_idx=$(( (page - 1) * page_size ))
        end_idx=$(( start_idx + page_size ))
        if (( end_idx > total_filtered )); then
            end_idx="$total_filtered"
        fi

        echo ""
        echo "====== 选择视频文件（共 ${total_filtered} 个，第 ${page}/${total_pages} 页）======"
        [ -n "$filter_kw" ] && echo "当前过滤关键词: $filter_kw"
        for (( i = start_idx; i < end_idx; i++ )); do
            rel_file="${filtered_rel[i]}"
            full_path="${abs_root%/}/$rel_file"
            fsize=$(get_file_size "$full_path" 2>/dev/null || printf '0')
            fsize_str=$(format_bytes_human "$fsize")
            printf '  %2d. %s [%s]\n' "$((i + 1))" "$rel_file" "$fsize_str"
        done
        echo "------------------------------------------"
        if (( total_pages > 1 )); then
            echo "操作: 输入编号(1-${total_filtered}) | n 下一页 | p 上一页 | /关键词 过滤 | c 清过滤 | 或直接输入路径 | 0 取消"
        else
            echo "操作: 输入编号(1-${total_filtered}) | /关键词 过滤 | 或直接输入路径 | 0 取消"
        fi

        if ! read_path_input "请选择视频: "; then
            printf '\n'
            return 1
        fi
        pick_input="$READ_PATH_RESULT"
        lower_pick=$(to_lower "$pick_input")

        case "$lower_pick" in
            ""|0)
                return 1
                ;;
            n)
                if (( page < total_pages )); then
                    page=$((page + 1))
                fi
                continue
                ;;
            p)
                if (( page > 1 )); then
                    page=$((page - 1))
                fi
                continue
                ;;
            c)
                filter_kw=""
                page=1
                continue
                ;;
        esac

        case "$pick_input" in
            /*)
                # 先检查是否为真实存在的绝对路径，否则按 /关键词 过滤处理
                safe_direct=$(safe_path "$pick_input")
                if [ -f "$safe_direct" ] && is_video_file "$safe_direct"; then
                    norm_direct=$(normalize_path "$safe_direct") || return 1
                    SELECTED_VIDEO_PATH="$norm_direct"
                    return 0
                fi
                filter_kw="${pick_input#/}"
                page=1
                continue
                ;;
        esac

        if [[ "$pick_input" =~ ^[0-9]+$ ]]; then
            local pick_num=0
            pick_num=$(( 10#$pick_input ))
            if (( pick_num >= 1 && pick_num <= total_filtered )); then
                full_path="${abs_root%/}/${filtered_rel[pick_num - 1]}"
                norm_direct=$(normalize_path "$(safe_path "$full_path")") || return 1
                SELECTED_VIDEO_PATH="$norm_direct"
                return 0
            else
                color_echo "33" "⚠️ 编号超出范围（1-${total_filtered}）"
                continue
            fi
        fi

        direct_path=$(expand_tilde_path "$pick_input")
        safe_direct=$(safe_path "$direct_path")
        if [ -f "$safe_direct" ]; then
            if is_video_file "$safe_direct"; then
                norm_direct=$(normalize_path "$safe_direct") || return 1
                SELECTED_VIDEO_PATH="$norm_direct"
                return 0
            else
                color_echo "33" "⚠️ 指定文件不是受支持的视频格式: $direct_path"
                continue
            fi
        fi

        color_echo "33" "⚠️ 无效选择或文件不存在: $pick_input"
    done
}

# 选择目录（支持 read -e 补全及 . / .. / h / v / t 快捷交互）
choose_dir() {
    local cur_pwd="" kind_label="" torrent_mode_label=""
    local input="" lower_input="" new_src=""
    local safe_new_src="" norm_new_src=""
    local safe_new_torrent="" norm_new_torrent=""
    local t_input="" lower_t="" new_torrent=""
    local hist_choice="" hist_num=0 idx=0 item=""
    local -a hist_list=()

    cur_pwd=$(resolve_current_pwd)
    analyze_source_path || true
    sync_torrent_dir_with_src
    kind_label=$(format_source_kind)
    if [ "$TORRENT_DIR_MODE" = "fixed" ]; then
        torrent_mode_label="固定目录"
    else
        torrent_mode_label="跟随任务目录"
    fi

    clear_screen
    echo "====== 切换任务目录 / 设置路径 ======"
    echo "当前任务目录: ${SRC_DIR:-未设置} [$kind_label]"
    echo "当前终端目录: $cur_pwd"
    echo "当前种子输出: ${TORRENT_DIR:-未设置} （${torrent_mode_label}）"
    show_separator
    echo "快捷指令:"
    echo "  .    切换到当前终端目录: $cur_pwd"
    echo "  ..   切换到上级目录"
    echo "  h    从最近历史目录中选择"
    echo "  v    从当前目录编号点选单个视频文件"
    echo "  t    单独设置种子输出目录 / 切换自动跟随"
    echo "  回车 保持当前任务目录不变（或直接输入新路径，TTY 下支持 Tab 补全）"
    show_separator

    if ! read_path_input "请输入目标路径或快捷指令: "; then
        printf '\n'
        return 1
    fi
    input="$READ_PATH_RESULT"
    if [ -z "$input" ]; then
        return 0
    fi
    lower_input=$(to_lower "$input")

    case "$lower_input" in
        .)
            new_src="$cur_pwd"
            ;;
        ..)
            if [ -n "$SRC_DIR" ] && [ "$SRC_DIR" != "/" ]; then
                new_src=$(dirname -- "$SRC_DIR")
            else
                new_src=$(dirname -- "$cur_pwd")
            fi
            ;;
        h)
            hist_list=()
            for item in "$RECENT_DIR_1" "$RECENT_DIR_2" "$RECENT_DIR_3" "$RECENT_DIR_4" "$RECENT_DIR_5" "$LAST_SRC_DIR"; do
                [ -n "$item" ] || continue
                local dup=0 h_exist=""
                for h_exist in "${hist_list[@]}"; do
                    if [ "$h_exist" = "$item" ]; then
                        dup=1
                        break
                    fi
                done
                [ "$dup" = "0" ] && hist_list+=("$item")
            done
            if [ "${#hist_list[@]}" -eq 0 ]; then
                color_echo "33" "⚠️ 暂无历史任务目录记录"
                pause_and_continue
                return 0
            fi
            echo ""
            echo "最近历史任务目录:"
            for (( idx = 0; idx < ${#hist_list[@]}; idx++ )); do
                printf '  %d. %s\n' "$((idx + 1))" "${hist_list[idx]}"
            done
            echo "  0. 取消"
            if ! read_path_input "请选择历史目录编号: "; then
                printf '\n'
                return 1
            fi
            hist_choice="$READ_PATH_RESULT"
            if [ -z "$hist_choice" ] || [ "$hist_choice" = "0" ]; then
                return 0
            fi
            if [[ "$hist_choice" =~ ^[0-9]+$ ]]; then
                hist_num=$(( 10#$hist_choice ))
                if (( hist_num >= 1 && hist_num <= ${#hist_list[@]} )); then
                    new_src="${hist_list[hist_num - 1]}"
                else
                    color_echo "31" "错误: 编号超出范围"
                    pause_and_continue
                    return 1
                fi
            else
                color_echo "31" "错误: 无效的历史目录编号: $hist_choice"
                pause_and_continue
                return 1
            fi
            ;;
        v)
            if ! select_video_from_current_dir; then
                pause_and_continue
                return 1
            fi
            new_src="$SELECTED_VIDEO_PATH"
            ;;
        t)
            echo ""
            echo "当前种子输出: ${TORRENT_DIR:-未设置} （${torrent_mode_label}）"
            echo "输入目录路径设为固定输出目录，输入 auto 恢复跟随任务目录，直接回车取消"
            if ! read_path_input "请输入种子输出目录 (或 auto): "; then
                printf '\n'
                return 1
            fi
            t_input="$READ_PATH_RESULT"
            if [ -z "$t_input" ]; then
                return 0
            fi
            lower_t=$(to_lower "$t_input")
            if [ "$lower_t" = "auto" ] || [ "$lower_t" = "a" ]; then
                TORRENT_DIR_MODE="follow_src"
                TORRENT_DIR=""
                sync_torrent_dir_with_src
                [ "$NO_CACHE" != "1" ] && save_config_cache
                color_echo "32" "✓ 种子输出已切换为跟随任务目录: $TORRENT_DIR"
                show_separator
                pause_and_continue
                return 0
            fi
            new_torrent=$(expand_tilde_path "$t_input")
            safe_new_torrent=$(safe_path "$new_torrent")
            if [ -e "$safe_new_torrent" ] && [ ! -d "$safe_new_torrent" ]; then
                color_echo "31" "错误: 种子存放路径已存在且不是目录: $new_torrent"
                show_separator
                pause_and_continue
                return 1
            fi
            norm_new_torrent=$(normalize_path "$safe_new_torrent") || norm_new_torrent="$new_torrent"
            TORRENT_DIR_MODE="fixed"
            TORRENT_DIR="$norm_new_torrent"
            [ "$NO_CACHE" != "1" ] && save_config_cache
            color_echo "32" "✓ 种子输出已设为固定目录: $TORRENT_DIR"
            show_separator
            pause_and_continue
            return 0
            ;;
        *)
            if [ -e "$input" ]; then
                new_src="$input"
            else
                new_src=$(expand_tilde_path "$input")
            fi
            ;;
    esac

    safe_new_src=$(safe_path "$new_src")
    if [ ! -f "$safe_new_src" ] && [ ! -d "$safe_new_src" ]; then
        color_echo "31" "错误: 源路径不存在: $new_src"
        echo "源类型: 不存在/未知"
        show_separator
        pause_and_continue
        return 1
    fi
    norm_new_src=$(normalize_path "$safe_new_src") || {
        color_echo "31" "错误: 无法解析源路径: $new_src"
        show_separator
        pause_and_continue
        return 1
    }
    if [ "$norm_new_src" = "/" ]; then
        color_echo "31" "错误: 不支持使用根目录 '/' 作为源路径"
        show_separator
        pause_and_continue
        return 1
    fi

    SRC_DIR="$norm_new_src"
    analyze_source_path || true
    sync_torrent_dir_with_src
    record_recent_dir "$SRC_DIR" || true
    [ "$NO_CACHE" != "1" ] && save_config_cache

    echo ""
    color_echo "32" "✓ 任务路径已更新"
    echo "任务目录: $SRC_DIR"
    echo "源类型  : $(format_source_kind)"
    echo "种子输出: $TORRENT_DIR （$([ "$TORRENT_DIR_MODE" = "fixed" ] && printf '固定目录' || printf '跟随任务目录')）"
    show_separator
    pause_and_continue
}

# 设置种子参数（先选 PT/BT 种子类型，再按类型配置 Tracker、分片与进度显示开关）
set_torrent_info() {
    local new_tracker="$TRACKER_URL"
    local new_piece_size="$PIECE_SIZE"
    local new_is_private="$IS_PRIVATE"
    local new_auto_public_tracker="${AUTO_PUBLIC_TRACKER:-0}"
    local new_show_progress="$SHOW_PROGRESS"
    local current_tracker_display="" default_tracker_hint=""
    local input_public="" default_public="" parsed_public=""
    local input_auto_bt="" default_auto_bt="" parsed_auto_bt=""
    local input_tracker="" lower_tracker="" need_manual_tracker="0"
    local input_piece_size="" lower_piece=""
    local input_progress="" default_progress="" parsed_progress=""
    local fetch_rc=0

    if [ "$IS_PRIVATE" = "0" ] && [ "${AUTO_PUBLIC_TRACKER:-0}" = "1" ]; then
        if [ -n "$TRACKER_URL" ]; then
            current_tracker_display="自动获取最佳公开 Tracker （已保留原 Tracker 配置）"
        else
            current_tracker_display="自动获取最佳公开 Tracker"
        fi
    elif [ -n "$TRACKER_URL" ]; then
        current_tracker_display="$TRACKER_URL"
    else
        current_tracker_display="未设置"
    fi

    clear_screen
    show_separator
    printf '  种子与输出参数设置\n'
    show_separator
    echo "当前种子类型  : $([ "$IS_PRIVATE" = "1" ] && printf 'PT (私人种子)' || printf 'BT (公开种子)')"
    echo "当前 Tracker  : $current_tracker_display"
    echo "当前分片大小  : $([ -n "$PIECE_SIZE" ] && printf '%s' "$PIECE_SIZE" || printf '自动')"
    echo "种子输出目录  : ${TORRENT_DIR:-未设置} （$([ "$TORRENT_DIR_MODE" = "fixed" ] && printf '固定目录' || printf '跟随任务目录')）"
    echo "实时进度条    : $([ "$SHOW_PROGRESS" = "1" ] && printf '开启' || printf '关闭')"
    show_separator

    # 1. 先询问是否为 BT 公开种子
    default_public=$([ "$IS_PRIVATE" = "0" ] && printf 'y' || printf 'n')
    printf '%s' "是否为 BT 公开种子？(y=BT公开种子 / n=PT私人种子，默认${default_public}): "
    if ! IFS= read -r input_public; then
        printf '\n'
        return 1
    fi
    [ -t 0 ] || printf '\n'
    if ! parsed_public=$(parse_yes_no "$input_public" "$default_public"); then
        color_echo "31" "错误: 无效输入 '$input_public'，请输入 y/yes (BT公开种子) 或 n/no (PT私人种子)（未修改现有设置）"
        pause_and_continue
        return 1
    fi

    # 2. 按种子类型分流配置 Tracker
    if [ "$parsed_public" = "y" ]; then
        new_is_private="0"
        if [ "${AUTO_PUBLIC_TRACKER:-0}" = "1" ] || [ -z "$TRACKER_URL" ] || is_likely_private_tracker_url "$TRACKER_URL"; then
            default_auto_bt="y"
        else
            default_auto_bt="n"
        fi
        printf '%s' "是否在制种时自动获取最新一条最佳公开 Tracker？(y=自动获取 / n=手动输入或留空，默认${default_auto_bt}): "
        if ! IFS= read -r input_auto_bt; then
            printf '\n'
            return 1
        fi
        [ -t 0 ] || printf '\n'
        if ! parsed_auto_bt=$(parse_yes_no "$input_auto_bt" "$default_auto_bt"); then
            color_echo "31" "错误: 无效输入 '$input_auto_bt'，请输入 y/yes 或 n/no（未修改现有设置）"
            pause_and_continue
            return 1
        fi
        if [ "$parsed_auto_bt" = "y" ]; then
            new_auto_public_tracker="1"
            echo "正在联网预览最新一条最佳公开 Tracker..."
            fetch_rc=0
            fetch_best_public_tracker || fetch_rc=$?
            if [ "$fetch_rc" -eq 0 ] && [ -n "$FETCHED_PUBLIC_TRACKER" ]; then
                color_echo "32" "✓ 已自动获取最新最佳公开 Tracker: ${FETCHED_PUBLIC_TRACKER} （制种时将自动选用最新一条，无需再次询问）"
            else
                color_echo "33" "⚠️ 当前暂无法联网预览公开 Tracker（${LAST_TRACKER_FETCH_ERROR:-未知错误}），已开启自动获取，制种时将自动尝试获取"
            fi
        else
            new_auto_public_tracker="0"
            need_manual_tracker="1"
        fi
    else
        new_is_private="1"
        new_auto_public_tracker="0"
        need_manual_tracker="1"
    fi

    if [ "$need_manual_tracker" = "1" ]; then
        if [ -n "$TRACKER_URL" ]; then
            default_tracker_hint="$TRACKER_URL"
        else
            default_tracker_hint="留空"
        fi
        printf '%s' "请输入Tracker地址（默认${default_tracker_hint}；输入 none/clear 清空）: "
        if ! IFS= read -r input_tracker; then
            printf '\n'
            return 1
        fi
        [ -t 0 ] || printf '\n'
        if [ -n "$input_tracker" ]; then
            lower_tracker=$(to_lower "$input_tracker")
            if [ "$lower_tracker" = "none" ] || [ "$lower_tracker" = "clear" ]; then
                new_tracker=""
            else
                new_tracker="$input_tracker"
            fi
        fi
    fi

    # 3. 分片大小指数
    printf '%s' "请输入分片大小指数（14-30，标准 mktorrent 1.1 支持 15-28 [32KiB-256MiB]，扩展分支支持 14-30；如18=256KiB，20=1MiB，留空或输入auto自动）: "
    if ! IFS= read -r input_piece_size; then
        printf '\n'
        return 1
    fi
    [ -t 0 ] || printf '\n'
    lower_piece=$(to_lower "$input_piece_size")
    if [ -z "$input_piece_size" ] || [ "$lower_piece" = "auto" ]; then
        new_piece_size=""
    elif validate_piece_size "$input_piece_size"; then
        new_piece_size="$input_piece_size"
    else
        color_echo "31" "错误: 分片大小指数必须是14到30之间的十进制整数（不允许前导零；标准 mktorrent 1.1 支持 15-28）"
        pause_and_continue
        return 1
    fi

    # 4. 实时进度条开关
    default_progress=$([ "$SHOW_PROGRESS" = "1" ] && printf 'y' || printf 'n')
    printf '%s' "是否在制种与作图时显示实时进度条？(y/n，默认${default_progress}): "
    if ! IFS= read -r input_progress; then
        printf '\n'
        return 1
    fi
    [ -t 0 ] || printf '\n'
    if ! parsed_progress=$(parse_yes_no "$input_progress" "$default_progress"); then
        color_echo "31" "错误: 无效输入 '$input_progress'，请输入 y/yes 或 n/no（未修改现有设置）"
        pause_and_continue
        return 1
    fi
    if [ "$parsed_progress" = "y" ]; then
        new_show_progress="1"
    else
        new_show_progress="0"
    fi

    if [ -n "$input_tracker" ] || [ "$new_auto_public_tracker" = "1" ]; then
        CLI_TRACKER_SET="0"
    fi
    if [ "$new_is_private" = "1" ] || [ "$new_auto_public_tracker" = "0" ]; then
        CLI_AUTO_PUBLIC_TRACKER="0"
    fi
    TRACKER_URL="$new_tracker"
    PIECE_SIZE="$new_piece_size"
    IS_PRIVATE="$new_is_private"
    AUTO_PUBLIC_TRACKER="$new_auto_public_tracker"
    SHOW_PROGRESS="$new_show_progress"

    if [ "$IS_PRIVATE" = "1" ]; then
        color_echo "32" "✓ 设置为 PT (私人种子)"
    else
        color_echo "33" "✓ 设置为 BT (公开种子)"
        if [ "$AUTO_PUBLIC_TRACKER" = "1" ]; then
            color_echo "32" "✓ 公开 Tracker: 自动获取最新最佳公开 Tracker（制种时无需重复询问）"
        elif [ -z "$TRACKER_URL" ]; then
            echo "提示: 公开种子可在制种时自动获取一条最佳公开 Tracker（无需提前配置）"
        fi
    fi
    if [ "$SHOW_PROGRESS" = "1" ]; then
        color_echo "32" "✓ 实时进度条: 开启"
    else
        color_echo "33" "✓ 实时进度条: 关闭"
    fi

    build_mktorrent_args
    [ "$NO_CACHE" != "1" ] && save_config_cache

    echo ""
    color_echo "32" "✓ 种子与输出参数设置已更新"
    show_separator
    pause_and_continue
}

# 设置进度显示
set_progress_option() {
    local default_progress="" progress_choice="" parsed_progress=""

    clear_screen
    echo "====== 设置进度显示 ======"
    echo "当前进度显示设置: $([ "$SHOW_PROGRESS" = "1" ] && printf '开启' || printf '关闭')"
    show_separator

    default_progress=$([ "$SHOW_PROGRESS" = "1" ] && printf 'y' || printf 'n')
    if ! IFS= read -rp "是否在生成种子时显示进度？(y/n，默认${default_progress}): " progress_choice; then
        printf '\n'
        return 1
    fi
    if ! parsed_progress=$(parse_yes_no "$progress_choice" "$default_progress"); then
        color_echo "31" "错误: 无效输入 '$progress_choice'，请输入 y/yes 或 n/no（未修改现有设置）"
        show_separator
        pause_and_continue
        return 1
    fi

    if [ "$parsed_progress" = "y" ]; then
        SHOW_PROGRESS="1"
        color_echo "32" "✓ 已开启进度显示"
    else
        SHOW_PROGRESS="0"
        color_echo "33" "✓ 已关闭进度显示"
    fi

    [ "$NO_CACHE" != "1" ] && save_config_cache

    show_separator
    pause_and_continue
}

# 显示当前设置
show_current_settings() {
    local cfg_dir="" default_logo="" logo_detail=""

    clear_screen
    echo "====== 当前设置 ======"
    analyze_source_path || true
    sync_torrent_dir_with_src
    cfg_dir=$(config_dir_path 2>/dev/null || true)
    [ -n "$cfg_dir" ] && default_logo="${cfg_dir}/logo.png"

    if [ "${NO_LOGO:-0}" = "1" ]; then
        logo_detail="本次已禁用 (--no-logo)"
    elif [ -n "${CLI_LOGO_PATH:-}" ]; then
        logo_detail="命令行指定: $CLI_LOGO_PATH （$(format_logo_status_brief)）"
    elif [ -n "${SEEDER_LOGO_PATH:-}" ]; then
        logo_detail="环境变量: $SEEDER_LOGO_PATH （$(format_logo_status_brief)）"
    elif [ -n "${LOGO_PATH:-}" ]; then
        local lower_lp=""
        lower_lp=$(to_lower "$LOGO_PATH")
        if [ "$lower_lp" = "none" ]; then
            logo_detail="已关闭 (none)"
        elif [ "$lower_lp" = "builtin" ] || [ "$lower_lp" = "builtin:svg" ]; then
            logo_detail="强制内置: 内置矢量 Logo (SVG，临时沙盒渲染，不落盘用户目录)"
        else
            logo_detail="自定义: $LOGO_PATH （$(format_logo_status_brief)）"
        fi
    elif [ -n "$default_logo" ] && [ -f "$(safe_path "$default_logo")" ] && [ -r "$(safe_path "$default_logo")" ] && [ -s "$(safe_path "$default_logo")" ]; then
        logo_detail="自定义覆盖: $default_logo （高于内置矢量 Logo）"
    else
        logo_detail="默认启用: 内置矢量 Logo (SVG，仅在临时沙盒渲染，不写入用户系统文件)"
    fi

    echo "任务目录: $SRC_DIR"
    echo "源类型: $(format_source_kind)"
    [ -n "$LAST_SRC_DIR" ] && echo "上次缓存目录: $LAST_SRC_DIR"
    [ "$SOURCE_KIND" != "unknown" ] && echo "缩略图目录: $THUMBS_DIR"
    echo "种子输出模式: $([ "$TORRENT_DIR_MODE" = "fixed" ] && printf '固定目录' || printf '跟随任务目录')"
    echo "种子目录: $TORRENT_DIR"
    if [ "$IS_PRIVATE" = "0" ] && { [ "${CLI_AUTO_PUBLIC_TRACKER:-0}" = "1" ] || { [ "${AUTO_PUBLIC_TRACKER:-0}" = "1" ] && [ "${CLI_TRACKER_SET:-0}" != "1" ]; }; }; then
        if [ -n "$TRACKER_URL" ]; then
            echo "Tracker: 自动获取最佳公开 Tracker （已保留原 Tracker 配置）"
        else
            echo "Tracker: 自动获取最佳公开 Tracker"
        fi
    else
        echo "Tracker: $([ -n "$TRACKER_URL" ] && printf '%s' "$TRACKER_URL" || printf '未设置')"
    fi
    echo "分片大小指数: $([ -n "$PIECE_SIZE" ] && printf '%s' "$PIECE_SIZE" || printf '自动（按目录大小计算）')"
    echo "种子类型: $([ "$IS_PRIVATE" = "1" ] && printf 'PT (私人种子)' || printf 'BT (公开种子) （制种支持自动公开 Tracker 与磁力链接显示）')"
    if [ "${CLI_AUTO_PUBLIC_TRACKER:-0}" = "1" ]; then
        echo "自动公开 Tracker: 本次已启用 (--auto-public-tracker)"
    elif [ "$IS_PRIVATE" = "0" ] && [ "${AUTO_PUBLIC_TRACKER:-0}" = "1" ]; then
        if [ "${CLI_TRACKER_SET:-0}" = "1" ]; then
            echo "自动公开 Tracker: 已开启（本次因显式指定 -a/--announce 而暂不生效）"
        else
            echo "自动公开 Tracker: 已开启（制种时自动获取最新一条，无需重复询问）"
        fi
    fi
    echo "进度显示: $([ "$SHOW_PROGRESS" = "1" ] && printf '开启' || printf '关闭')"
    echo "缩略图加入种子: $([ "$INCLUDE_THUMBS" = "y" ] && printf '是' || printf '否')"
    echo "拼图 Logo: $logo_detail"
    echo "顶部信息栏: $([ "${NO_HEADER:-0}" = "1" ] && printf '本次已禁用 (--no-header)' || printf '开启（紧凑半帧高 0.50×）')"
    echo "拼图时间戳位置: $TIMESTAMP_POS"
    echo "静态详图画布宽: ${THUMB_CANVAS_WIDTH}px"
    echo "动图默认格式: $GIF_FORMAT"
    echo "动图体积上限: ${GIF_MAX_MB}MB"
    echo "动图拼图网格: $GIF_GRID_SPEC（每格 ${GIF_CLIP_SEC}s）"
    show_separator
    pause_and_continue
}

# ========================================
# 快捷功能相关函数
# ========================================

is_video_file() {
    local file_path="$1"
    local base ext lower_ext

    base="${file_path##*/}"
    case "$base" in
        *.*) ext="${base##*.}" ;;
        *) return 1 ;;
    esac
    lower_ext=$(to_lower "$ext")
    case "$lower_ext" in
        mp4|avi|mkv|mov|wmv|flv|webm|m4v|3gp|ts) return 0 ;;
        *) return 1 ;;
    esac
}

# 获取最大视频的mediainfo
get_largest_mediainfo() {
    clear_screen
    echo "====== 获取最大视频信息 ======"

    if ! command -v mediainfo &>/dev/null; then
        color_echo "31" "错误: mediainfo未安装"
        show_separator
        pause_and_continue
        return 1
    fi

    analyze_source_path
    local safe_src escaped_thumbs mi_status=0
    if [ "$SOURCE_KIND" = "file" ]; then
        if ! is_video_file "$SRC_DIR"; then
            color_echo "31" "源文件不是受支持的视频格式: $SRC_DIR"
            show_separator
            pause_and_continue
            return 1
        fi
        safe_src=$(safe_path "$SRC_DIR")
        echo "视频文件: $SRC_DIR"
        show_separator
        mediainfo "$safe_src" || mi_status=$?
        show_separator
        pause_and_continue
        return "$mi_status"
    elif [ "$SOURCE_KIND" != "directory" ]; then
        color_echo "31" "错误: 源路径不存在或无效: $SRC_DIR"
        show_separator
        pause_and_continue
        return 1
    fi

    safe_src=$(safe_path "$SRC_DIR")
    escaped_thumbs=$(escape_find_pattern "$(safe_path "$THUMBS_DIR")")

    local largest=""
    local largest_size=-1
    local file file_size safe_largest
    while IFS= read -r -d '' file; do
        file_size=$(get_file_size "$file") || continue
        if (( file_size > largest_size )); then
            largest="$file"
            largest_size=$file_size
        fi
    done < <(find -L "$safe_src" -path "$escaped_thumbs" -prune -o -type f \
        \( -iname '*.mp4' -o -iname '*.avi' -o -iname '*.mkv' -o -iname '*.mov' \
        -o -iname '*.wmv' -o -iname '*.flv' -o -iname '*.webm' -o -iname '*.m4v' \
        -o -iname '*.3gp' -o -iname '*.ts' \) -print0 2>/dev/null)

    if [ -n "$largest" ]; then
        safe_largest=$(safe_path "$largest")
        echo "体积最大的视频文件: $largest"
        show_separator
        mediainfo "$safe_largest" || mi_status=$?
        show_separator
        pause_and_continue
        return "$mi_status"
    else
        color_echo "31" "未找到视频文件"
        echo "请检查源路径: $SRC_DIR"
        show_separator
        pause_and_continue
        return 1
    fi
}

# 上传功能（循环菜单，0 返回主菜单）
upload_files() {
    local upload_choice=""
    while true; do
        clear_screen
        show_separator
        printf '  打包上传文件\n'
        show_separator
        echo "  1. 上传 thumbs 文件夹（自动压缩）"
        echo "  2. 上传种子文件"
        echo "  0. 返回主菜单"
        show_separator
        if ! IFS= read -rp "请选择上传选项 [0-2]: " upload_choice; then
            printf '\n'
            return 0
        fi

        case "$upload_choice" in
            1) upload_thumbs ;;
            2) upload_torrent ;;
            0) return 0 ;;
            *)
                echo "无效选择，请重新输入"
                pause_and_continue
                ;;
        esac
    done
}

# 生成缩略图并合并
generate_thumbnails() {
    clear_screen
    show_separator
    printf '  生成静态视频缩略图\n'
    show_separator

    # 先校验 ffmpeg 与 ffprobe，避免缺少依赖时破坏已有缩略图或创建空目录
    if ! command -v ffmpeg &>/dev/null || ! command -v ffprobe &>/dev/null; then
        color_echo "31" "错误: 缺少 ffmpeg 或 ffprobe，无法生成缩略图"
        show_separator
        pause_and_continue
        return 1
    fi

    analyze_source_path
    if [ "$SOURCE_KIND" = "unknown" ]; then
        color_echo "31" "错误: 源路径不存在或无效: $SRC_DIR"
        show_separator
        pause_and_continue
        return 1
    fi
    if [ "$SOURCE_KIND" = "file" ] && ! is_video_file "$SRC_DIR"; then
        color_echo "31" "错误: 源文件不是受支持的视频格式: $SRC_DIR"
        show_separator
        pause_and_continue
        return 1
    fi

    local display_target
    if [ "$SOURCE_KIND" = "file" ]; then
        display_target=$(basename -- "$(safe_path "$SRC_DIR")")
    else
        display_target="$SRC_DIR"
    fi
    echo "目标路径: $display_target"

    # 先扫描视频，确认存在至少一个视频后再创建/清理 THUMBS_DIR
    echo "正在扫描视频文件..."
    total_videos=0
    video_files=()

    local safe_src escaped_thumbs f
    if [ "$SOURCE_KIND" = "file" ]; then
        video_files=("$SRC_DIR")
        total_videos=1
    else
        safe_src=$(safe_path "$SRC_DIR")
        escaped_thumbs=$(escape_find_pattern "$(safe_path "$THUMBS_DIR")")
        while IFS= read -r -d '' f; do
            total_videos=$((total_videos + 1))
            video_files+=("$f")
        done < <(find -L "$safe_src" -path "$escaped_thumbs" -prune -o -type f \
            \( -iname '*.mp4' -o -iname '*.avi' -o -iname '*.mkv' -o -iname '*.mov' \
            -o -iname '*.wmv' -o -iname '*.flv' -o -iname '*.webm' -o -iname '*.m4v' \
            -o -iname '*.3gp' -o -iname '*.ts' \) -print0 2>/dev/null)
    fi

    if [ "$total_videos" -eq 0 ]; then
        color_echo "31" "未找到支持的视频文件"
        echo "请检查源路径: $SRC_DIR"
        show_separator
        pause_and_continue
        return 1
    fi

    echo "找到 $total_videos 个视频文件"
    show_separator

    # 确定生成模式：优先使用非交互 CLI_THUMB_MODE / AUTO_YES；交互模式下提供 0 取消且输错不静默跑模式 1
    local mode_choice="" lower_mode=""
    if [ -n "$CLI_THUMB_MODE" ]; then
        lower_mode=$(to_lower "$CLI_THUMB_MODE")
        case "$lower_mode" in
            1|combined) mode_choice="1" ;;
            2|detailed) mode_choice="2" ;;
            3|both|all) mode_choice="3" ;;
            *)
                color_echo "31" "错误: 无效的缩略图模式 '$CLI_THUMB_MODE'" >&2
                return 1
                ;;
        esac
    elif [ "${AUTO_YES:-0}" = "1" ]; then
        mode_choice="1"
    else
        while true; do
            echo "请选择缩略图生成模式："
            echo "  1. 生成合并缩略图（所有视频合并为一张）"
            echo "  2. 生成详细缩略图（每个视频单独生成 4x4 缩略图）"
            echo "  3. 两种模式都生成"
            echo "  0. 取消并返回"
            show_separator
            if ! IFS= read -rp "请选择 [0-3]: " mode_choice; then
                printf '\n'
                return 0
            fi
            lower_mode=$(to_lower "$mode_choice")
            case "$lower_mode" in
                0|q|quit|cancel)
                    return 0
                    ;;
                1|combined)
                    mode_choice="1"
                    break
                    ;;
                2|detailed)
                    mode_choice="2"
                    break
                    ;;
                3|both|all)
                    mode_choice="3"
                    break
                    ;;
                *)
                    color_echo "33" "无效选择 '$mode_choice'，请输入 0-3"
                    show_thin_separator
                    ;;
            esac
        done
    fi

    # 遵循 analyze_source_path 的隔离缩略图/标记目录契约
    if [ -z "$THUMB_MARKER_DIR" ]; then
        THUMB_MARKER_DIR="${THUMBS_DIR%/}/.pending"
    fi
    THUMB_FONT_FAILED="0"

    if ! mkdir -p -- "$THUMBS_DIR"; then
        color_echo "31" "错误: 无法创建缩略图目录: $THUMBS_DIR"
        show_separator
        pause_and_continue
        return 1
    fi
    if ! mkdir -p -- "$THUMB_MARKER_DIR"; then
        color_echo "31" "错误: 无法创建缩略图标识目录: $THUMB_MARKER_DIR"
        show_separator
        pause_and_continue
        return 1
    fi

    local safe_thumbs stale_file
    safe_thumbs=$(safe_path "$THUMBS_DIR")
    rm -f -- "$THUMBS_DIR/combined_thumbnails_info.jpg"
    while IFS= read -r -d '' stale_file; do
        rm -f -- "$stale_file"
    done < <(find "$safe_thumbs" -maxdepth 1 -type f -name 't_*.jpg' -print0 2>/dev/null)

    # 仅清理当前选定模式对应的旧产物与 .pending 子目录，保留另一模式未解决的失败标识
    case "$mode_choice" in
        1)
            rm -rf -- "$THUMB_MARKER_DIR/combined"
            rm -f -- "$THUMBS_DIR/combined_thumbnails.jpg"
            ;;
        2)
            rm -rf -- "$THUMB_MARKER_DIR/detailed"
            rm -rf -- "$THUMBS_DIR/detailed"
            ;;
        3)
            rm -rf -- "$THUMB_MARKER_DIR/combined" "$THUMB_MARKER_DIR/detailed"
            rm -f -- "$THUMBS_DIR/combined_thumbnails.jpg"
            rm -rf -- "$THUMBS_DIR/detailed"
            ;;
    esac

    local fail_detail_file=""
    fail_detail_file=$(mktemp) || return 1
    register_temp_path "$fail_detail_file" || { rm -f -- "$fail_detail_file"; return 1; }

    THUMB_BATCH_MANAGED="1"
    THUMB_BATCH_FAIL_FILE="$fail_detail_file"
    THUMB_STEP_OK=0
    THUMB_STEP_FAIL=0
    THUMB_STEP_SKIP=0

    local ok_total=0 fail_total=0 skip_total=0 generation_status=0 summary_hint=""
    progress_ui_init

    case "$mode_choice" in
        1)
            generate_combined_thumbnails || generation_status=1
            ok_total=$((ok_total + THUMB_STEP_OK))
            fail_total=$((fail_total + THUMB_STEP_FAIL))
            skip_total=$((skip_total + THUMB_STEP_SKIP))
            if ! has_pending_thumbnail_markers "$THUMB_MARKER_DIR/combined"; then
                rm -rf -- "$THUMB_MARKER_DIR/combined"
            fi
            [ -s "$THUMBS_DIR/combined_thumbnails.jpg" ] && summary_hint="输出文件: $THUMBS_DIR/combined_thumbnails.jpg"
            ;;
        2)
            generate_detailed_thumbnails || generation_status=1
            ok_total=$((ok_total + THUMB_STEP_OK))
            fail_total=$((fail_total + THUMB_STEP_FAIL))
            skip_total=$((skip_total + THUMB_STEP_SKIP))
            if ! has_pending_thumbnail_markers "$THUMB_MARKER_DIR/detailed"; then
                rm -rf -- "$THUMB_MARKER_DIR/detailed"
            fi
            [ "$ok_total" -gt 0 ] && summary_hint="输出目录: $THUMBS_DIR/detailed"
            ;;
        3)
            generate_combined_thumbnails || generation_status=1
            ok_total=$((ok_total + THUMB_STEP_OK))
            fail_total=$((fail_total + THUMB_STEP_FAIL))
            skip_total=$((skip_total + THUMB_STEP_SKIP))
            if ! has_pending_thumbnail_markers "$THUMB_MARKER_DIR/combined"; then
                rm -rf -- "$THUMB_MARKER_DIR/combined"
            fi
            generate_detailed_thumbnails || generation_status=1
            ok_total=$((ok_total + THUMB_STEP_OK))
            fail_total=$((fail_total + THUMB_STEP_FAIL))
            skip_total=$((skip_total + THUMB_STEP_SKIP))
            if ! has_pending_thumbnail_markers "$THUMB_MARKER_DIR/detailed"; then
                rm -rf -- "$THUMB_MARKER_DIR/detailed"
            fi
            summary_hint="输出目录: $THUMBS_DIR"
            ;;
    esac

    THUMB_BATCH_MANAGED="0"
    THUMB_BATCH_FAIL_FILE=""

    if has_pending_thumbnail_markers "$THUMB_MARKER_DIR"; then
        generation_status=1
    elif [ -n "$THUMB_MARKER_DIR" ] && [ "$THUMB_MARKER_DIR" = "${THUMBS_DIR%/}/.pending" ] && [ -d "$THUMB_MARKER_DIR" ]; then
        rm -rf -- "$THUMB_MARKER_DIR"
    fi

    if (( skip_total > 0 )); then
        if [ -n "$summary_hint" ]; then
            summary_hint="${summary_hint}（已跳过短于10秒视频 ${skip_total} 个）"
        else
            summary_hint="已跳过短于10秒视频 ${skip_total} 个"
        fi
    fi

    if (( generation_status != 0 )) && (( fail_total == 0 )); then
        fail_total=1
        if [ ! -s "$fail_detail_file" ]; then
            progress_ui_record_failure "$fail_detail_file" "$SRC_DIR" "未生成有效缩略图（可能所有视频均短于10秒）"
        fi
    fi

    progress_ui_summary "静态缩略图" "$ok_total" "$fail_total" "$fail_detail_file" "$summary_hint"
    remove_temp_path "$fail_detail_file"

    if (( generation_status != 0 )) || (( fail_total > 0 )); then
        return 1
    fi
    return 0
}

# ========================================
# 系统检测和工具函数
# ========================================

# 检查终端颜色支持
check_color_support() {
    local colors=0
    COLOR_SUPPORT="0"
    if [ -t 1 ] && [ -n "${TERM:-}" ] && command -v tput &>/dev/null; then
        colors=$(tput colors 2>/dev/null) || colors=0
        if [[ "$colors" =~ ^[0-9]+$ ]] && (( 10#$colors >= 8 )); then
            COLOR_SUPPORT="1"
        fi
    fi
}

# 探测当前系统可用包管理器（按 OS 族优先，macOS 仅识别 brew）
detect_pkg_manager() {
    local os_hint="${OS} ${OS_LIKE}"
    PKG_MANAGER="unknown"

    if [ "$OS" = "darwin" ]; then
        if command -v brew &>/dev/null; then
            PKG_MANAGER="brew"
        fi
        return 0
    fi

    case "$os_hint" in
        *debian*|*ubuntu*)
            if command -v apt-get &>/dev/null; then PKG_MANAGER="apt-get"; return 0; fi
            ;;
        *fedora*|*rhel*|*centos*|*rocky*|*alma*)
            if command -v dnf &>/dev/null; then PKG_MANAGER="dnf"; return 0; fi
            if command -v yum &>/dev/null; then PKG_MANAGER="yum"; return 0; fi
            ;;
        *arch*)
            if command -v pacman &>/dev/null; then PKG_MANAGER="pacman"; return 0; fi
            ;;
        *alpine*)
            if command -v apk &>/dev/null; then PKG_MANAGER="apk"; return 0; fi
            ;;
    esac

    if command -v apt-get &>/dev/null; then
        PKG_MANAGER="apt-get"
    elif command -v dnf &>/dev/null; then
        PKG_MANAGER="dnf"
    elif command -v yum &>/dev/null; then
        PKG_MANAGER="yum"
    elif command -v pacman &>/dev/null; then
        PKG_MANAGER="pacman"
    elif command -v apk &>/dev/null; then
        PKG_MANAGER="apk"
    elif command -v brew &>/dev/null; then
        PKG_MANAGER="brew"
    fi
    return 0
}

# 静默解析系统发行版与包管理器（支持传入自定义 os-release 文件路径供测试）
detect_os_info() {
    local os_release_file="${1:-/etc/os-release}"
    local os_id="" os_like="" line="" key="" val="" uname_s="" os_hint=""
    OS="unknown"
    OS_LIKE=""
    OS_DISPLAY="Unknown"
    PKG_MANAGER="unknown"

    if [ -n "$os_release_file" ] && [ -r "$os_release_file" ]; then
        while IFS= read -r line || [ -n "$line" ]; do
            line="${line%$'\r'}"
            [[ "$line" == *=* ]] || continue
            key="${line%%=*}"
            val="${line#*=}"
            case "$val" in
                \"*\") val="${val#\"}"; val="${val%\"}" ;;
                \'*\') val="${val#\'}"; val="${val%\'}" ;;
            esac
            case "$key" in
                ID) os_id="$val" ;;
                ID_LIKE) os_like="$val" ;;
            esac
        done < "$os_release_file"
    fi

    if [ -n "$os_id" ]; then
        OS=$(to_lower "$os_id")
    else
        uname_s=$(uname -s 2>/dev/null || printf 'unknown')
        OS=$(to_lower "$uname_s")
    fi
    if [ -n "$os_like" ]; then
        OS_LIKE=$(to_lower "$os_like")
    fi

    os_hint="${OS} ${OS_LIKE}"
    case "$OS" in
        ubuntu|debian|linuxmint|pop|kali|raspbian|armbian|deepin)
            OS_DISPLAY="Debian/Ubuntu"
            ;;
        fedora)
            OS_DISPLAY="Fedora"
            ;;
        centos|rhel|rocky|almalinux|ol|amzn)
            OS_DISPLAY="RHEL/Rocky/CentOS"
            ;;
        arch|manjaro|endeavouros|cachyos)
            OS_DISPLAY="Arch Linux"
            ;;
        alpine)
            OS_DISPLAY="Alpine Linux"
            ;;
        darwin)
            OS_DISPLAY="macOS"
            ;;
        *)
            case "$os_hint" in
                *debian*|*ubuntu*) OS_DISPLAY="Debian/Ubuntu" ;;
                *fedora*) OS_DISPLAY="Fedora" ;;
                *rhel*|*centos*|*rocky*|*alma*) OS_DISPLAY="RHEL/Rocky/CentOS" ;;
                *arch*) OS_DISPLAY="Arch Linux" ;;
                *alpine*) OS_DISPLAY="Alpine Linux" ;;
                *) OS_DISPLAY="$OS" ;;
            esac
            ;;
    esac

    detect_pkg_manager
    return 0
}

# 检查系统类型（不污染全局命名空间，修复 Darwin 小写并附带包管理器识别）
detect_os() {
    detect_os_info "${1:-/etc/os-release}"
    echo "系统检测: $OS (${OS_DISPLAY} | 包管理器: ${PKG_MANAGER})"
}

# 静默刷新三层依赖缺失计数与列表（100% 只读，供主菜单与依赖菜单实时复用）
refresh_dependency_status() {
    local pkg=""
    CORE_MISSING_LIST=()
    OPT_MISSING_LIST=()
    ENH_MISSING_LIST=()

    for pkg in ffmpeg ffprobe mktorrent; do
        if ! command -v "$pkg" &>/dev/null; then
            CORE_MISSING_LIST+=("$pkg")
        fi
    done

    for pkg in mediainfo curl 7z; do
        if ! command -v "$pkg" &>/dev/null; then
            OPT_MISSING_LIST+=("$pkg")
        fi
    done

    for pkg in gifsicle fc-list; do
        if ! command -v "$pkg" &>/dev/null; then
            ENH_MISSING_LIST+=("$pkg")
        fi
    done

    CORE_MISSING_COUNT="${#CORE_MISSING_LIST[@]}"
    OPT_MISSING_COUNT="${#OPT_MISSING_LIST[@]}"
    ENH_MISSING_COUNT="${#ENH_MISSING_LIST[@]}"
    MISSING_DEPENDENCIES="$CORE_MISSING_COUNT"
    return 0
}

# 格式化对应包管理器的手动安装参考命令
format_manual_pkg_hint() {
    local tier="$1"
    local pm="${PKG_MANAGER:-unknown}"
    local prefix="sudo "

    if [ "$pm" = "brew" ] || is_root_user; then
        prefix=""
    fi

    if [ "$tier" = "core" ]; then
        case "$pm" in
            apt-get) printf '%sapt-get install -y ffmpeg mktorrent\n' "$prefix" ;;
            dnf) printf '%sdnf install -y ffmpeg mktorrent\n' "$prefix" ;;
            yum) printf '%syum install -y ffmpeg mktorrent\n' "$prefix" ;;
            pacman) printf '%spacman -S --needed ffmpeg mktorrent\n' "$prefix" ;;
            apk) printf '%sapk add ffmpeg mktorrent\n' "$prefix" ;;
            brew) printf 'brew install ffmpeg mktorrent\n' ;;
            *) printf '请使用当前系统的包管理器按需安装: ffmpeg mktorrent\n' ;;
        esac
    else
        case "$pm" in
            apt-get) printf '%sapt-get install -y mediainfo p7zip-full curl gifsicle fontconfig\n' "$prefix" ;;
            dnf) printf '%sdnf install -y mediainfo p7zip p7zip-plugins curl gifsicle fontconfig\n' "$prefix" ;;
            yum) printf '%syum install -y mediainfo p7zip p7zip-plugins curl gifsicle fontconfig\n' "$prefix" ;;
            pacman) printf '%spacman -S --needed mediainfo 7zip curl gifsicle fontconfig\n' "$prefix" ;;
            apk) printf '%sapk add mediainfo 7zip curl gifsicle fontconfig\n' "$prefix" ;;
            brew) printf 'brew install mediainfo p7zip gifsicle fontconfig\n' ;;
            *) printf '如需使用可选/增强功能，请按需安装: mediainfo 7z curl gifsicle fontconfig\n' ;;
        esac
    fi
}

# 分层检查依赖（100% 只读：核心必需 + 常用可选 + 静默增强，绝不自动调用 sudo）
check_dependencies() {
    echo "正在检查系统依赖..."
    refresh_dependency_status

    local pkg=""
    for pkg in ffmpeg ffprobe mktorrent; do
        if command -v "$pkg" &>/dev/null; then
            color_echo "32" "  [OK] $pkg 已安装（核心必需）"
        else
            color_echo "33" "  [缺] $pkg 未安装（核心必需）"
        fi
    done

    for pkg in mediainfo curl 7z; do
        if command -v "$pkg" &>/dev/null; then
            color_echo "32" "  [OK] $pkg 已安装（常用可选）"
        else
            color_echo "33" "  [缺] $pkg 未安装（常用可选，不影响主菜单进入）"
        fi
    done

    for pkg in gifsicle fc-list; do
        if command -v "$pkg" &>/dev/null; then
            color_echo "32" "  [OK] $pkg 已安装（静默增强）"
        else
            color_echo "33" "  [缺] $pkg 未安装（静默增强，可选）"
        fi
    done

    if (( CORE_MISSING_COUNT > 0 )); then
        echo "缺少核心依赖: ${CORE_MISSING_LIST[*]}"
        echo "参考安装命令: $(format_manual_pkg_hint core)"
        echo "提示: 可在主菜单 [11] 使用「一键安装依赖」自动按平台安装"
    fi

    if (( OPT_MISSING_COUNT > 0 )); then
        echo "可选依赖未安装: ${OPT_MISSING_LIST[*]}"
        echo "参考安装命令: $(format_manual_pkg_hint optional)"
    fi

    if (( ENH_MISSING_COUNT > 0 )); then
        echo "静默增强未安装: ${ENH_MISSING_LIST[*]}"
    fi

    local cjk_cache_dir="" cjk_cache_font=""
    if ! system_has_any_cjk_font; then
        cjk_cache_dir=$(font_cache_dir_path 2>/dev/null || true)
        cjk_cache_font="${cjk_cache_dir}/LXGWWenKai-Regular.ttf"
        if [ -z "$cjk_cache_dir" ] || [ ! -s "$(safe_path "$cjk_cache_font")" ]; then
            echo "提示: 未检测到系统中文字体，生成缩略图时将自动缓存 LXGWWenKai-Regular.ttf（离线可安装 fonts-wqy-zenhei / fonts-noto-cjk）"
        fi
    fi

    if (( CORE_MISSING_COUNT == 0 )); then
        color_echo "32" "✓ 核心系统依赖检查完成"
    fi
}

# ========================================
# 跨平台一键安装依赖引擎（Bash 3.2+ 纯索引数组 + 严格提权门禁）
# ========================================

is_dep_unit_installed() {
    case "$1" in
        ffmpeg) command -v ffmpeg &>/dev/null && command -v ffprobe &>/dev/null ;;
        mktorrent) command -v mktorrent &>/dev/null ;;
        mediainfo) command -v mediainfo &>/dev/null ;;
        curl) command -v curl &>/dev/null ;;
        7z) command -v 7z &>/dev/null ;;
        gifsicle) command -v gifsicle &>/dev/null ;;
        fc-list) command -v fc-list &>/dev/null ;;
        *) return 1 ;;
    esac
}

# 将逻辑依赖单元映射为主包组与可选回退包组（全局变量 DEP_PRIMARY_PKGS / DEP_FALLBACK_PKGS）
resolve_dep_unit_packages() {
    local pm="$1"
    local unit="$2"

    DEP_PRIMARY_PKGS=""
    DEP_FALLBACK_PKGS=""

    case "$pm" in
        apt-get)
            case "$unit" in
                ffmpeg) DEP_PRIMARY_PKGS="ffmpeg" ;;
                mktorrent) DEP_PRIMARY_PKGS="mktorrent" ;;
                mediainfo) DEP_PRIMARY_PKGS="mediainfo" ;;
                curl) DEP_PRIMARY_PKGS="curl" ;;
                7z)
                    if command -v apt-cache &>/dev/null && apt-cache show p7zip-full >/dev/null 2>&1; then
                        DEP_PRIMARY_PKGS="p7zip-full"
                        DEP_FALLBACK_PKGS="7zip"
                    elif command -v apt-cache &>/dev/null && apt-cache show 7zip >/dev/null 2>&1; then
                        DEP_PRIMARY_PKGS="7zip"
                        DEP_FALLBACK_PKGS="p7zip-full"
                    else
                        DEP_PRIMARY_PKGS="p7zip-full"
                        DEP_FALLBACK_PKGS="7zip"
                    fi
                    ;;
                gifsicle) DEP_PRIMARY_PKGS="gifsicle" ;;
                fc-list) DEP_PRIMARY_PKGS="fontconfig" ;;
            esac
            ;;
        dnf|yum)
            case "$unit" in
                ffmpeg) DEP_PRIMARY_PKGS="ffmpeg" ;;
                mktorrent) DEP_PRIMARY_PKGS="mktorrent" ;;
                mediainfo) DEP_PRIMARY_PKGS="mediainfo" ;;
                curl) DEP_PRIMARY_PKGS="curl" ;;
                7z)
                    DEP_PRIMARY_PKGS="p7zip p7zip-plugins"
                    DEP_FALLBACK_PKGS="7zip"
                    ;;
                gifsicle) DEP_PRIMARY_PKGS="gifsicle" ;;
                fc-list) DEP_PRIMARY_PKGS="fontconfig" ;;
            esac
            ;;
        pacman)
            case "$unit" in
                ffmpeg) DEP_PRIMARY_PKGS="ffmpeg" ;;
                mktorrent) DEP_PRIMARY_PKGS="mktorrent" ;;
                mediainfo) DEP_PRIMARY_PKGS="mediainfo" ;;
                curl) DEP_PRIMARY_PKGS="curl" ;;
                7z) DEP_PRIMARY_PKGS="7zip" ;;
                gifsicle) DEP_PRIMARY_PKGS="gifsicle" ;;
                fc-list) DEP_PRIMARY_PKGS="fontconfig" ;;
            esac
            ;;
        apk)
            case "$unit" in
                ffmpeg) DEP_PRIMARY_PKGS="ffmpeg" ;;
                mktorrent) DEP_PRIMARY_PKGS="mktorrent" ;;
                mediainfo) DEP_PRIMARY_PKGS="mediainfo" ;;
                curl) DEP_PRIMARY_PKGS="curl" ;;
                7z)
                    DEP_PRIMARY_PKGS="7zip"
                    DEP_FALLBACK_PKGS="p7zip"
                    ;;
                gifsicle) DEP_PRIMARY_PKGS="gifsicle" ;;
                fc-list) DEP_PRIMARY_PKGS="fontconfig" ;;
            esac
            ;;
        brew)
            case "$unit" in
                ffmpeg) DEP_PRIMARY_PKGS="ffmpeg" ;;
                mktorrent) DEP_PRIMARY_PKGS="mktorrent" ;;
                mediainfo) DEP_PRIMARY_PKGS="mediainfo" ;;
                curl) DEP_PRIMARY_PKGS="curl" ;;
                7z) DEP_PRIMARY_PKGS="p7zip" ;;
                gifsicle) DEP_PRIMARY_PKGS="gifsicle" ;;
                fc-list) DEP_PRIMARY_PKGS="fontconfig" ;;
            esac
            ;;
        *)
            return 1
            ;;
    esac
    [ -n "$DEP_PRIMARY_PKGS" ]
}

# 检测 Arch pacman sync 数据库是否为空（仅空库时执行 -Sy，避免部分升级风险）
pacman_needs_sync() {
    local sync_dir="${SEEDER_PACMAN_SYNC_DIR:-/var/lib/pacman/sync}"
    local f=""
    if [ ! -d "$sync_dir" ]; then
        return 0
    fi
    for f in "$sync_dir"/*.db; do
        if [ -e "$f" ]; then
            return 1
        fi
    done
    return 0
}

# 唯一受提权门禁保护的包管理器调用封装（严禁 macOS 使用 sudo，非 root Linux 必须显式确认）
run_pkg_manager_cmd() {
    [ $# -gt 0 ] || return 1

    if [ "$PKG_MANAGER" = "brew" ] || [ "$OS" = "darwin" ]; then
        if is_root_user; then
            color_echo "31" "✗ macOS 下禁止以 root 身份运行 brew，请切换普通用户后再执行依赖安装" >&2
            return 1
        fi
        "$@"
        return $?
    fi

    if is_root_user; then
        if [ "$1" = "apt-get" ]; then
            env DEBIAN_FRONTEND=noninteractive "$@"
        else
            "$@"
        fi
        return $?
    fi

    if [ "${DEP_INSTALL_USER_CONFIRMED:-0}" != "1" ]; then
        color_echo "31" "✗ 安全门禁拦截: 未经用户显式确认禁止提权执行: $*" >&2
        return 1
    fi
    if ! command -v sudo &>/dev/null; then
        color_echo "31" "✗ 未找到 sudo 命令，请切换到 root 手动执行安装" >&2
        return 1
    fi

    if [ "$1" = "apt-get" ]; then
        command sudo env DEBIAN_FRONTEND=noninteractive "$@"
    else
        command sudo "$@"
    fi
    return $?
}

# 按包管理器拼装安装命令（纯索引数组，无 eval）
install_dep_pkg_group() {
    local pm="$1"
    local pkg_str="$2"
    local -a pkgs=()

    [ -n "$pkg_str" ] || return 1
    IFS=' ' read -r -a pkgs <<< "$pkg_str"
    [ "${#pkgs[@]}" -gt 0 ] || return 1

    case "$pm" in
        apt-get) run_pkg_manager_cmd apt-get install -y "${pkgs[@]}" ;;
        dnf)     run_pkg_manager_cmd dnf install -y "${pkgs[@]}" ;;
        yum)     run_pkg_manager_cmd yum install -y "${pkgs[@]}" ;;
        pacman)  run_pkg_manager_cmd pacman -S --noconfirm --needed "${pkgs[@]}" ;;
        apk)     run_pkg_manager_cmd apk add "${pkgs[@]}" ;;
        brew)    run_pkg_manager_cmd brew install "${pkgs[@]}" ;;
        *)       return 1 ;;
    esac
}

# 格式化包管理器安装预览命令文本（用于确认前完整展示）
format_pkg_install_preview() {
    local pm="$1"
    local pkg_str="$2"
    local use_sudo="$3"
    local prefix=""

    if [ "$use_sudo" = "1" ]; then
        if [ "$pm" = "apt-get" ]; then
            prefix="sudo env DEBIAN_FRONTEND=noninteractive "
        else
            prefix="sudo "
        fi
    elif [ "$pm" = "apt-get" ]; then
        prefix="env DEBIAN_FRONTEND=noninteractive "
    fi

    case "$pm" in
        apt-get) printf '%sapt-get install -y %s\n' "$prefix" "$pkg_str" ;;
        dnf)     printf '%sdnf install -y %s\n' "$prefix" "$pkg_str" ;;
        yum)     printf '%syum install -y %s\n' "$prefix" "$pkg_str" ;;
        pacman)  printf '%spacman -S --noconfirm --needed %s\n' "$prefix" "$pkg_str" ;;
        apk)     printf '%sapk add %s\n' "$prefix" "$pkg_str" ;;
        brew)    printf 'brew install %s\n' "$pkg_str" ;;
        *)       printf '%s\n' "$pkg_str" ;;
    esac
}

# 执行单个依赖阶段安装（批装 + 失败逐单元/候选包回退，单包不可用绝不拖垮同阶段其他包）
install_dep_stage() {
    local stage_label="$1"
    shift
    local -a stage_units=("$@")
    local -a missing_units=()
    local -a batch_pkgs=()
    local -a still_missing=()
    local unit="" w="" batch_rc=0

    for unit in "${stage_units[@]}"; do
        if ! is_dep_unit_installed "$unit"; then
            missing_units+=("$unit")
        fi
    done
    [ "${#missing_units[@]}" -gt 0 ] || return 0

    for unit in "${missing_units[@]}"; do
        resolve_dep_unit_packages "$PKG_MANAGER" "$unit" || continue
        for w in $DEP_PRIMARY_PKGS; do
            batch_pkgs+=("$w")
        done
    done
    [ "${#batch_pkgs[@]}" -gt 0 ] || return 0

    echo "正在安装${stage_label} (${missing_units[*]})..."
    batch_rc=0
    install_dep_pkg_group "$PKG_MANAGER" "${batch_pkgs[*]}" || batch_rc=$?
    hash -r 2>/dev/null || true

    for unit in "${missing_units[@]}"; do
        if ! is_dep_unit_installed "$unit"; then
            still_missing+=("$unit")
        fi
    done

    if [ "$batch_rc" -ne 0 ] || [ "${#still_missing[@]}" -gt 0 ]; then
        if [ "${#still_missing[@]}" -gt 0 ]; then
            color_echo "33" "部分${stage_label}未在批量安装中就绪，启动逐单元与候选包回退..."
        fi
        for unit in "${still_missing[@]}"; do
            resolve_dep_unit_packages "$PKG_MANAGER" "$unit" || continue
            if [ "${#missing_units[@]}" -gt 1 ]; then
                echo "  -> 单独尝试安装 ${unit} (${DEP_PRIMARY_PKGS})..."
                install_dep_pkg_group "$PKG_MANAGER" "$DEP_PRIMARY_PKGS" || true
                hash -r 2>/dev/null || true
            fi
            if ! is_dep_unit_installed "$unit" && [ -n "$DEP_FALLBACK_PKGS" ]; then
                echo "  -> 尝试候选包安装 ${unit} (${DEP_FALLBACK_PKGS})..."
                install_dep_pkg_group "$PKG_MANAGER" "$DEP_FALLBACK_PKGS" || true
                hash -r 2>/dev/null || true
            fi
        done
    fi
    return 0
}

# 按层级一键安装依赖：tier = core（只安装必要依赖）| all（安装全部依赖）
install_dependencies_by_tier() {
    local tier="${1:-core}"
    local -a target_units=()
    local -a already_units=()
    local -a core_need=()
    local -a opt_need=()
    local -a enh_need=()
    local -a preview_cmds=()
    local -a newly_ok=()
    local -a failed_units=()
    local unit="" w="" pkgs_line="" use_sudo="0"
    local confirm_in="" parsed_confirm="" idx_cmd=""

    DEP_INSTALL_USER_CONFIRMED="0"

    if [ "$OS" = "unknown" ] || [ "$PKG_MANAGER" = "unknown" ]; then
        detect_os_info
    fi

    if [ "$tier" = "all" ]; then
        target_units=(ffmpeg mktorrent mediainfo curl 7z gifsicle fc-list)
    else
        target_units=(ffmpeg mktorrent)
    fi

    for unit in "${target_units[@]}"; do
        if is_dep_unit_installed "$unit"; then
            already_units+=("$unit")
        else
            case "$unit" in
                ffmpeg|mktorrent) core_need+=("$unit") ;;
                mediainfo|curl|7z) opt_need+=("$unit") ;;
                gifsicle|fc-list) enh_need+=("$unit") ;;
            esac
        fi
    done

    if [ "${#core_need[@]}" -eq 0 ] && [ "${#opt_need[@]}" -eq 0 ] && [ "${#enh_need[@]}" -eq 0 ]; then
        color_echo "32" "✓ 所选依赖已全部安装就绪，无需重复安装"
        refresh_dependency_status
        return 0
    fi

    if [ "$OS" = "darwin" ] && [ "$PKG_MANAGER" != "brew" ]; then
        color_echo "31" "✗ 未检测到 Homebrew (brew)，无法自动安装依赖" >&2
        echo "请先按官方文档安装 Homebrew（https://brew.sh），安装后再重试:" >&2
        echo '  /bin/bash -c "$(curl -fsSL https://raw.githubusercontent.com/Homebrew/install/HEAD/install.sh)"' >&2
        return 1
    fi

    if [ "$PKG_MANAGER" = "unknown" ]; then
        color_echo "31" "✗ 未识别到受支持的系统包管理器（当前系统: $OS）" >&2
        echo "请手动安装以下缺失依赖: ${core_need[*]} ${opt_need[*]} ${enh_need[*]}" >&2
        return 1
    fi

    if [ "$PKG_MANAGER" = "brew" ] || [ "$OS" = "darwin" ]; then
        if is_root_user; then
            color_echo "31" "✗ macOS 下禁止以 root 身份运行 brew，请退出 root 切换普通用户后再安装" >&2
            return 1
        fi
        use_sudo="0"
    elif is_root_user; then
        use_sudo="0"
    else
        use_sudo="1"
    fi

    # 拼装完整预览命令
    case "$PKG_MANAGER" in
        apt-get)
            idx_cmd=$([ "$use_sudo" = "1" ] && printf 'sudo env DEBIAN_FRONTEND=noninteractive apt-get update' || printf 'env DEBIAN_FRONTEND=noninteractive apt-get update')
            preview_cmds+=("$idx_cmd")
            ;;
        apk)
            idx_cmd=$([ "$use_sudo" = "1" ] && printf 'sudo apk update' || printf 'apk update')
            preview_cmds+=("$idx_cmd")
            ;;
        pacman)
            if pacman_needs_sync; then
                idx_cmd=$([ "$use_sudo" = "1" ] && printf 'sudo pacman -Sy --noconfirm' || printf 'pacman -Sy --noconfirm')
                preview_cmds+=("$idx_cmd")
            fi
            ;;
    esac

    if [ "${#core_need[@]}" -gt 0 ]; then
        pkgs_line=""
        for unit in "${core_need[@]}"; do
            resolve_dep_unit_packages "$PKG_MANAGER" "$unit" || continue
            for w in $DEP_PRIMARY_PKGS; do
                pkgs_line="${pkgs_line:+${pkgs_line} }${w}"
            done
        done
        [ -n "$pkgs_line" ] && preview_cmds+=("$(format_pkg_install_preview "$PKG_MANAGER" "$pkgs_line" "$use_sudo")")
    fi
    if [ "${#opt_need[@]}" -gt 0 ]; then
        pkgs_line=""
        for unit in "${opt_need[@]}"; do
            resolve_dep_unit_packages "$PKG_MANAGER" "$unit" || continue
            for w in $DEP_PRIMARY_PKGS; do
                pkgs_line="${pkgs_line:+${pkgs_line} }${w}"
            done
        done
        [ -n "$pkgs_line" ] && preview_cmds+=("$(format_pkg_install_preview "$PKG_MANAGER" "$pkgs_line" "$use_sudo")")
    fi
    if [ "${#enh_need[@]}" -gt 0 ]; then
        pkgs_line=""
        for unit in "${enh_need[@]}"; do
            resolve_dep_unit_packages "$PKG_MANAGER" "$unit" || continue
            for w in $DEP_PRIMARY_PKGS; do
                pkgs_line="${pkgs_line:+${pkgs_line} }${w}"
            done
        done
        [ -n "$pkgs_line" ] && preview_cmds+=("$(format_pkg_install_preview "$PKG_MANAGER" "$pkgs_line" "$use_sudo")")
    fi

    if [ "$use_sudo" = "1" ] && ! command -v sudo &>/dev/null; then
        color_echo "31" "✗ 当前非 root 且系统未安装 sudo，请切换 root 后手动执行:" >&2
        for idx_cmd in "${preview_cmds[@]}"; do
            printf '  %s\n' "${idx_cmd#sudo }" >&2
        done
        return 1
    fi

    show_thin_separator
    echo "系统环境: ${OS_DISPLAY} (${OS}) | 包管理器: ${PKG_MANAGER}"
    [ "${#already_units[@]}" -gt 0 ] && echo "已安装跳过: ${already_units[*]}"
    echo "即将执行以下命令:"
    for idx_cmd in "${preview_cmds[@]}"; do
        printf '  %s\n' "$idx_cmd"
    done
    show_thin_separator

    if [ "$use_sudo" = "1" ]; then
        if ! IFS= read -rp "以上操作需要 sudo 提权执行，确认继续？(y/n，默认n): " confirm_in; then
            printf '\n'
            echo "已取消安装依赖"
            return 1
        fi
    else
        if ! IFS= read -rp "确认执行以上命令安装依赖？(y/n，默认n): " confirm_in; then
            printf '\n'
            echo "已取消安装依赖"
            return 1
        fi
    fi

    if ! parsed_confirm=$(parse_yes_no "$confirm_in" "n") || [ "$parsed_confirm" != "y" ]; then
        echo "已取消安装依赖"
        return 1
    fi

    if [ "$use_sudo" = "1" ]; then
        DEP_INSTALL_USER_CONFIRMED="1"
    fi

    # 1. 按需刷新软件源索引
    case "$PKG_MANAGER" in
        apt-get)
            echo "正在刷新 apt 软件源索引..."
            run_pkg_manager_cmd apt-get update || color_echo "33" "提示: apt-get update 返回非零，将继续尝试安装"
            ;;
        apk)
            echo "正在刷新 apk 软件源索引..."
            run_pkg_manager_cmd apk update || color_echo "33" "提示: apk update 返回非零，将继续尝试安装"
            ;;
        pacman)
            if pacman_needs_sync; then
                echo "检测到 pacman 本地同步库为空，正在初始化同步索引..."
                run_pkg_manager_cmd pacman -Sy --noconfirm || color_echo "33" "提示: pacman -Sy 返回非零，将继续尝试安装"
            fi
            ;;
    esac

    # 2. 分阶段执行安装（必要 -> 常用可选 -> 静默增强）
    if [ "${#core_need[@]}" -gt 0 ]; then
        install_dep_stage "必要依赖" "${core_need[@]}"
    fi
    if [ "${#opt_need[@]}" -gt 0 ]; then
        install_dep_stage "常用可选依赖" "${opt_need[@]}"
    fi
    if [ "${#enh_need[@]}" -gt 0 ]; then
        install_dep_stage "静默增强依赖" "${enh_need[@]}"
    fi

    DEP_INSTALL_USER_CONFIRMED="0"
    hash -r 2>/dev/null || true

    # 3. 汇总结果并自动刷新 check_dependencies
    for unit in "${core_need[@]}" "${opt_need[@]}" "${enh_need[@]}"; do
        if is_dep_unit_installed "$unit"; then
            newly_ok+=("$unit")
        else
            failed_units+=("$unit")
        fi
    done

    show_thin_separator
    echo "依赖安装结果汇总:"
    [ "${#newly_ok[@]}" -gt 0 ] && color_echo "32" "  [成功安装] ${newly_ok[*]}"
    [ "${#already_units[@]}" -gt 0 ] && echo "  [本就已装] ${already_units[*]}"
    if [ "${#failed_units[@]}" -gt 0 ]; then
        color_echo "31" "  [安装失败] ${failed_units[*]}"
        case "$OS" in
            fedora)
                color_echo "33" "  提示: Fedora 官方源默认不含完整 ffmpeg，可按需启用 RPM Fusion (free) 后重试"
                ;;
            centos|rhel|rocky|almalinux|ol)
                color_echo "33" "  提示: RHEL/Rocky/Alma/CentOS 多数多媒体包位于 EPEL + RPM Fusion 源，请按需启用后重试"
                ;;
            alpine)
                color_echo "33" "  提示: Alpine 多数包位于 community 源，请检查 /etc/apk/repositories 是否启用 community"
                ;;
            *)
                echo "  可检查软件源或手动安装失败项: $(format_manual_pkg_hint "$tier")"
                ;;
        esac
    fi
    show_thin_separator
    check_dependencies

    [ "${#failed_units[@]}" -eq 0 ]
}

# 格式化依赖单项状态徽标（[OK] 绿 / [缺] 黄）
format_dep_cmd_tag() {
    local cmd_name="$1"
    if command -v "$cmd_name" &>/dev/null; then
        printf '%s%s' "$cmd_name" "$(color_inline "32" "[OK]")"
    else
        printf '%s%s' "$cmd_name" "$(color_inline "33" "[缺]")"
    fi
}

# 交互式「一键安装依赖」二级菜单（主菜单 [11]，严格 56 列）
manage_dependencies_menu() {
    local dep_choice=""
    while true; do
        clear_screen
        if [ "$OS" = "unknown" ] || [ "$PKG_MANAGER" = "unknown" ]; then
            detect_os_info
        fi
        refresh_dependency_status

        show_separator
        printf '  一键安装依赖  [系统: %s | 包管: %s]\n' "$OS_DISPLAY" "$PKG_MANAGER"
        show_separator
        printf '  核心必需: %s  %s  %s\n' \
            "$(format_dep_cmd_tag ffmpeg)" \
            "$(format_dep_cmd_tag ffprobe)" \
            "$(format_dep_cmd_tag mktorrent)"
        printf '  常用可选: %s  %s  %s\n' \
            "$(format_dep_cmd_tag mediainfo)" \
            "$(format_dep_cmd_tag curl)" \
            "$(format_dep_cmd_tag 7z)"
        printf '  静默增强: %s  %s\n' \
            "$(format_dep_cmd_tag gifsicle)" \
            "$(format_dep_cmd_tag fc-list)"
        show_thin_separator
        echo "  1. 只安装必要依赖  (ffmpeg, mktorrent)"
        echo "  2. 安装全部依赖    (必要 + mediainfo/curl/7z + 增强)"
        echo "  3. 重新检测依赖状态"
        echo "  0. 返回主菜单"
        show_separator

        if ! IFS= read -rp "请选择操作 [0-3]: " dep_choice; then
            printf '\n'
            break
        fi
        case "$dep_choice" in
            1)
                install_dependencies_by_tier "core" || true
                pause_and_continue
                ;;
            2)
                install_dependencies_by_tier "all" || true
                pause_and_continue
                ;;
            3)
                hash -r 2>/dev/null || true
                detect_os_info
                check_dependencies
                pause_and_continue
                ;;
            0) break ;;
            *)
                echo "无效选择，请重新输入"
                pause_and_continue
                ;;
        esac
    done
}

# 将已完成的临时种子原子发布到最终路径（同文件系统直接 mv -f，跨文件系统经目标目录隐藏临时文件原子提交）
publish_torrent_atomically() {
    local src_torrent="$1"
    local dest_torrent="$2"
    local dest_dir="" src_dir="" src_dev="" dest_dev=""
    local pub_tmp="" src_mode=""

    [ -s "$src_torrent" ] && [ -n "$dest_torrent" ] || return 1
    dest_dir=$(dirname -- "$dest_torrent")
    src_dir=$(dirname -- "$src_torrent")

    src_dev=$(stat -c '%d' -- "$src_dir" 2>/dev/null || stat -f '%d' -- "$src_dir" 2>/dev/null || printf '')
    dest_dev=$(stat -c '%d' -- "$dest_dir" 2>/dev/null || stat -f '%d' -- "$dest_dir" 2>/dev/null || printf '')

    if [ -n "$src_dev" ] && [ -n "$dest_dev" ] && [ "$src_dev" = "$dest_dev" ]; then
        mv -f -- "$src_torrent" "$dest_torrent"
        return $?
    fi

    pub_tmp=$(mktemp "${dest_dir%/}/.seeder_pub.XXXXXX") || return 1
    register_temp_path "$pub_tmp" || { rm -f -- "$pub_tmp"; return 1; }

    if ! cp -- "$src_torrent" "$pub_tmp"; then
        remove_temp_path "$pub_tmp"
        return 1
    fi
    src_mode=$(stat -c '%a' -- "$src_torrent" 2>/dev/null || stat -f '%Lp' -- "$src_torrent" 2>/dev/null || printf '')
    if [[ "$src_mode" =~ ^[0-7]{3,4}$ ]]; then
        chmod "$src_mode" -- "$pub_tmp" 2>/dev/null || true
    fi
    if ! mv -f -- "$pub_tmp" "$dest_torrent"; then
        remove_temp_path "$pub_tmp"
        return 1
    fi
    remove_temp_path "$pub_tmp"
    return 0
}

# ========================================
# 种子生成功能
# ========================================

# 生成种子文件
generate_torrent() {
    clear_screen
    echo "====== 生成种子文件 ======"
    analyze_source_path

    if [ "$IS_PRIVATE" = "1" ]; then
        if [ "${CLI_AUTO_PUBLIC_TRACKER:-0}" = "1" ]; then
            color_echo "31" "错误: 私人 PT 种子禁止使用 --auto-public-tracker（如需制作公开种子请显式配合 -P/--public）" >&2
            show_separator
            pause_and_continue
            return 1
        fi
        if [ -z "$TRACKER_URL" ]; then
            color_echo "31" "错误: 请先设置Tracker地址" >&2
            echo "请在主菜单 [7] 种子与输出参数 中配置 Tracker 地址"
            show_separator
            pause_and_continue
            return 1
        fi
    elif [ "${CLI_AUTO_PUBLIC_TRACKER:-0}" = "1" ] && [ "${CLI_TRACKER_SET:-0}" = "1" ]; then
        color_echo "31" "错误: --auto-public-tracker 与 -a/--announce 互斥，请二选一" >&2
        show_separator
        pause_and_continue
        return 1
    fi

    if [ "$SOURCE_KIND" = "unknown" ]; then
        color_echo "31" "错误: 源文件或目录不存在或无效: $SRC_DIR" >&2
        show_separator
        pause_and_continue
        return 1
    fi

    if [ "$SOURCE_KIND" = "directory" ]; then
        if [ ! -r "$SRC_DIR" ] || [ ! -x "$SRC_DIR" ]; then
            color_echo "31" "错误: 源目录不可读: $SRC_DIR" >&2
            show_separator
            pause_and_continue
            return 1
        fi
    elif [ ! -r "$SRC_DIR" ]; then
        color_echo "31" "错误: 源文件不可读: $SRC_DIR" >&2
        show_separator
        pause_and_continue
        return 1
    fi

    if [ -n "$PIECE_SIZE" ] && ! validate_piece_size "$PIECE_SIZE"; then
        color_echo "31" "错误: 无效的分片大小指数: $PIECE_SIZE（必须是14到30之间的十进制整数）" >&2
        show_separator
        pause_and_continue
        return 1
    fi

    # 检查mktorrent是否安装
    if ! command -v mktorrent &>/dev/null; then
        color_echo "31" "错误: mktorrent未安装，请先安装（或在主菜单 [11] 一键安装依赖）" >&2
        echo "参考安装命令: $(format_manual_pkg_hint core)" >&2
        show_separator
        pause_and_continue
        return 1
    fi

    # 规范化并创建种子文件存放目录
    local norm_torrent_dir safe_torrent_dir
    if [ -z "$TORRENT_DIR" ]; then
        sync_torrent_dir_with_src
    fi
    safe_torrent_dir=$(safe_path "$TORRENT_DIR")
    if [ -e "$safe_torrent_dir" ] && [ ! -d "$safe_torrent_dir" ]; then
        color_echo "31" "错误: 种子存放路径已存在且不是目录: $TORRENT_DIR" >&2
        show_separator
        pause_and_continue
        return 1
    fi
    if ! mkdir -p -- "$safe_torrent_dir"; then
        color_echo "31" "错误: 无法创建种子目录: $TORRENT_DIR" >&2
        show_separator
        pause_and_continue
        return 1
    fi
    norm_torrent_dir=$(normalize_path "$safe_torrent_dir") || {
        color_echo "31" "错误: 无法解析种子目录: $TORRENT_DIR" >&2
        show_separator
        pause_and_continue
        return 1
    }
    TORRENT_DIR="$norm_torrent_dir"
    if [ ! -w "$TORRENT_DIR" ]; then
        color_echo "31" "错误: 种子输出目录不可写: $TORRENT_DIR" >&2
        echo "提示: 请使用 -t/--torrent-dir 指定可写的种子输出目录，或在设置中更改种子目录" >&2
        show_separator
        pause_and_continue
        return 1
    fi

    # 使用目录名或单文件名作为种子文件名
    local dir_name
    if [ "$SOURCE_KIND" = "file" ]; then
        dir_name="$SOURCE_STEM"
    else
        dir_name="$SOURCE_BASENAME"
    fi
    if [ -z "$dir_name" ] || [ "$dir_name" = "." ] || [ "$dir_name" = ".." ]; then
        color_echo "31" "错误: 无法确定有效的种子文件名" >&2
        show_separator
        pause_and_continue
        return 1
    fi
    local torrent_file="${TORRENT_DIR%/}/${dir_name}.torrent"
    local effective_tracker="$TRACKER_URL"
    local tracker_source_mode="configured"
    local fetch_rc=0 allow_tl_fallback="0" cached_is_private="0"
    local tracker_choice="" parsed_tracker_choice="" fallback_choice="" parsed_fallback_choice=""

    if [ "${ALLOW_TRACKERLESS_FALLBACK:-0}" = "1" ] || [ "${SEEDER_ALLOW_TRACKERLESS_FALLBACK:-0}" = "1" ]; then
        allow_tl_fallback="1"
    fi

    # 公开种子（BT）最佳公开 Tracker 解析与询问矩阵（S5-S10，绝不修改全局 TRACKER_URL 与磁盘缓存）
    if [ "$IS_PRIVATE" != "1" ]; then
        if [ "${CLI_TRACKER_SET:-0}" = "1" ]; then
            # S6: CLI 显式指定 -a/--announce（优先于持久化 AUTO_PUBLIC_TRACKER）
            effective_tracker="$TRACKER_URL"
            tracker_source_mode="configured"
        elif [ "${CLI_AUTO_PUBLIC_TRACKER:-0}" = "1" ] || [ "${AUTO_PUBLIC_TRACKER:-0}" = "1" ]; then
            # S5 / 持久化 AUTO_PUBLIC_TRACKER=1: 自动获取一条最佳公开 Tracker（无需重复询问）
            echo "正在自动获取一条最佳公开 Tracker..."
            fetch_rc=0
            fetch_best_public_tracker || fetch_rc=$?
            if [ "$fetch_rc" -eq 0 ] && [ -n "$FETCHED_PUBLIC_TRACKER" ]; then
                effective_tracker="$FETCHED_PUBLIC_TRACKER"
                tracker_source_mode="auto_public"
                color_echo "32" "✓ 已自动获取最佳公开 Tracker: $effective_tracker"
            else
                color_echo "33" "⚠️ 自动获取公开 Tracker 失败: ${LAST_TRACKER_FETCH_ERROR:-未知错误}" >&2
                if [ "${CLI_AUTO_PUBLIC_TRACKER:-0}" = "1" ] || [ "${AUTO_YES:-0}" = "1" ]; then
                    if [ "$allow_tl_fallback" = "1" ]; then
                        color_echo "33" "⚠️ 已按 --allow-trackerless-fallback 降级为无 Tracker（纯 DHT）公开种子继续制种" >&2
                        effective_tracker=""
                        tracker_source_mode="trackerless"
                    else
                        if [ "${CLI_AUTO_PUBLIC_TRACKER:-0}" = "1" ]; then
                            color_echo "31" "错误: --auto-public-tracker 获取最佳公开 Tracker 失败，已终止制种（如需允许降级生成纯 DHT 无 Tracker 种子，请附加 --allow-trackerless-fallback）" >&2
                        else
                            color_echo "31" "错误: 自动获取最佳公开 Tracker 失败，非交互模式下已终止制种（如需允许降级生成纯 DHT 无 Tracker 种子，请附加 --allow-trackerless-fallback）" >&2
                        fi
                        show_separator
                        pause_and_continue
                        return 1
                    fi
                else
                    # 交互模式（已开启 AUTO_PUBLIC_TRACKER=1）拉取失败：沿用 §3.6 降级策略
                    if [ -z "$TRACKER_URL" ] || is_likely_private_tracker_url "$TRACKER_URL"; then
                        # Subcase A: 未配置 Tracker 或疑似含私有 PT Passkey -> 禁止回退至原配置 Tracker
                        printf '%s' "是否继续生成无 Tracker（纯 DHT）公开种子？(y=继续生成 / n=取消制种，默认n): "
                        if ! IFS= read -r fallback_choice; then
                            printf '\n'
                            echo "已取消本次制种"
                            show_separator
                            pause_and_continue
                            return 1
                        fi
                        [ -t 0 ] || printf '\n'
                        if parsed_fallback_choice=$(parse_yes_no "$fallback_choice" "n") && [ "$parsed_fallback_choice" = "y" ]; then
                            effective_tracker=""
                            tracker_source_mode="trackerless"
                        else
                            echo "已取消本次制种"
                            show_separator
                            pause_and_continue
                            return 1
                        fi
                    else
                        # Subcase B: 普通手动公开 Tracker 配置 -> 可选纯 DHT / 回退原配置 / 取消
                        printf '%s' "请选择后续操作 [1=生成无 Tracker（纯 DHT）公开种子 / 2=回退使用原配置 Tracker / 0=取消制种，默认0]: "
                        if ! IFS= read -r fallback_choice; then
                            printf '\n'
                            echo "已取消本次制种"
                            show_separator
                            pause_and_continue
                            return 1
                        fi
                        [ -t 0 ] || printf '\n'
                        case "$fallback_choice" in
                            1)
                                effective_tracker=""
                                tracker_source_mode="trackerless"
                                ;;
                            2)
                                effective_tracker="$TRACKER_URL"
                                tracker_source_mode="configured"
                                ;;
                            *)
                                echo "已取消本次制种"
                                show_separator
                                pause_and_continue
                                return 1
                                ;;
                        esac
                    fi
                fi
            fi
        elif [ "${AUTO_YES:-0}" = "1" ]; then
            # S7 / S8: 非交互 -y/--yes 且未指定 --auto-public-tracker / -a
            if [ -n "$TRACKER_URL" ]; then
                if is_likely_private_tracker_url "$TRACKER_URL"; then
                    color_echo "31" "错误: 检测到缓存中的 Tracker 疑似包含私有 PT Passkey 参数，非交互模式下拒绝将其写入公开种子与磁力链接！" >&2
                    echo "请改用 --auto-public-tracker 自动获取公开 Tracker、使用 --no-cache 忽略缓存，或通过 -a/--announce 显式指定公开 Tracker" >&2
                    show_separator
                    pause_and_continue
                    return 1
                fi
                effective_tracker="$TRACKER_URL"
                tracker_source_mode="configured"
            else
                echo "提示: 非交互模式未指定 --auto-public-tracker 且未配置 Tracker，将生成无 Tracker（纯 DHT）公开种子"
                effective_tracker=""
                tracker_source_mode="trackerless"
            fi
        else
            # S9 / S10: 交互模式询问
            if [ -z "$TRACKER_URL" ]; then
                # S9: 未配置 Tracker
                printf '%s' "当前为 BT 公开种子，是否自动获取一条最佳公开 Tracker？(Y/n，默认y): "
                if ! IFS= read -r tracker_choice; then
                    printf '\n'
                    echo "提示: 未检测到交互输入（EOF），将生成无 Tracker（纯 DHT）公开种子"
                    effective_tracker=""
                    tracker_source_mode="trackerless"
                else
                    [ -t 0 ] || printf '\n'
                    if ! parsed_tracker_choice=$(parse_yes_no "$tracker_choice" "y"); then
                        color_echo "31" "错误: 无效输入 '${tracker_choice}'，请输入 y/yes 或 n/no（已取消本次制种）" >&2
                        show_separator
                        pause_and_continue
                        return 1
                    fi
                    if [ "$parsed_tracker_choice" = "y" ]; then
                        echo "正在自动获取一条最佳公开 Tracker..."
                        fetch_rc=0
                        fetch_best_public_tracker || fetch_rc=$?
                        if [ "$fetch_rc" -eq 0 ] && [ -n "$FETCHED_PUBLIC_TRACKER" ]; then
                            effective_tracker="$FETCHED_PUBLIC_TRACKER"
                            tracker_source_mode="auto_public"
                            color_echo "32" "✓ 已自动获取最佳公开 Tracker: $effective_tracker"
                        else
                            color_echo "33" "⚠️ 自动获取公开 Tracker 失败: ${LAST_TRACKER_FETCH_ERROR:-未知错误}" >&2
                            printf '%s' "是否继续生成无 Tracker（纯 DHT）公开种子？(y=继续生成 / n=取消制种，默认n): "
                            if ! IFS= read -r fallback_choice; then
                                printf '\n'
                                echo "已取消本次制种"
                                show_separator
                                pause_and_continue
                                return 1
                            fi
                            [ -t 0 ] || printf '\n'
                            if parsed_fallback_choice=$(parse_yes_no "$fallback_choice" "n") && [ "$parsed_fallback_choice" = "y" ]; then
                                effective_tracker=""
                                tracker_source_mode="trackerless"
                            else
                                echo "已取消本次制种"
                                show_separator
                                pause_and_continue
                                return 1
                            fi
                        fi
                    else
                        echo "已跳过自动添加 Tracker，将生成无 Tracker（纯 DHT）公开种子"
                        effective_tracker=""
                        tracker_source_mode="trackerless"
                    fi
                fi
            else
                # S10: 已有配置/缓存 Tracker
                cached_is_private="0"
                if is_likely_private_tracker_url "$TRACKER_URL"; then
                    cached_is_private="1"
                fi

                if [ "$cached_is_private" = "1" ]; then
                    # S10a: 疑似包含私有 PT Passkey（严格失败关闭）
                    color_echo "33" "⚠️ 检测到已配置的 Tracker 疑似包含私有 PT Passkey 参数，公开种子切勿附带私有 Tracker！"
                    printf '%s' "是否忽略上述地址并临时自动获取一条最佳公开 Tracker？（不影响已保存配置）(Y/n，默认y): "
                    if ! IFS= read -r tracker_choice; then
                        printf '\n'
                        color_echo "31" "错误: 未检测到交互确认（EOF），已拒绝将疑似包含私有 PT Passkey 的缓存 Tracker 写入公开种子（请改用 --auto-public-tracker、--no-cache 或通过 -a/--announce 显式指定公开 Tracker）" >&2
                        show_separator
                        pause_and_continue
                        return 1
                    fi
                    [ -t 0 ] || printf '\n'
                    if ! parsed_tracker_choice=$(parse_yes_no "$tracker_choice" "y"); then
                        color_echo "31" "错误: 无效输入 '${tracker_choice}'，请输入 y/yes 或 n/no（已安全取消本次制种）" >&2
                        show_separator
                        pause_and_continue
                        return 1
                    fi
                    if [ "$parsed_tracker_choice" = "y" ]; then
                        echo "正在自动获取一条最佳公开 Tracker..."
                        fetch_rc=0
                        fetch_best_public_tracker || fetch_rc=$?
                        if [ "$fetch_rc" -eq 0 ] && [ -n "$FETCHED_PUBLIC_TRACKER" ]; then
                            effective_tracker="$FETCHED_PUBLIC_TRACKER"
                            tracker_source_mode="auto_public"
                            color_echo "32" "✓ 已自动获取最佳公开 Tracker: $effective_tracker"
                        else
                            color_echo "33" "⚠️ 自动获取公开 Tracker 失败: ${LAST_TRACKER_FETCH_ERROR:-未知错误}" >&2
                            # 疑似私有地址禁止回退使用原配置 Tracker，仅允许生成纯 DHT 或取消
                            printf '%s' "是否继续生成无 Tracker（纯 DHT）公开种子？(y=继续生成 / n=取消制种，默认n): "
                            if ! IFS= read -r fallback_choice; then
                                printf '\n'
                                echo "已取消本次制种"
                                show_separator
                                pause_and_continue
                                return 1
                            fi
                            [ -t 0 ] || printf '\n'
                            if parsed_fallback_choice=$(parse_yes_no "$fallback_choice" "n") && [ "$parsed_fallback_choice" = "y" ]; then
                                effective_tracker=""
                                tracker_source_mode="trackerless"
                            else
                                echo "已取消本次制种"
                                show_separator
                                pause_and_continue
                                return 1
                            fi
                        fi
                    else
                        color_echo "33" "已取消制种以避免将疑似含 Passkey 的缓存地址写入公开种子；如需清空请在 [7] 修改，或通过命令行 -a 显式指定" >&2
                        show_separator
                        pause_and_continue
                        return 1
                    fi
                else
                    # S10b: 普通已配置 Tracker
                    echo "当前为 BT 公开种子，检测到已配置 Tracker: $TRACKER_URL"
                    printf '%s' "是否忽略上述地址并临时自动获取一条最佳公开 Tracker？（不影响已保存配置）(y/N，默认n): "
                    if ! IFS= read -r tracker_choice; then
                        printf '\n'
                        effective_tracker="$TRACKER_URL"
                        tracker_source_mode="configured"
                    else
                        [ -t 0 ] || printf '\n'
                        if ! parsed_tracker_choice=$(parse_yes_no "$tracker_choice" "n"); then
                            color_echo "31" "错误: 无效输入 '${tracker_choice}'，请输入 y/yes 或 n/no（已取消本次制种）" >&2
                            show_separator
                            pause_and_continue
                            return 1
                        fi
                        if [ "$parsed_tracker_choice" = "y" ]; then
                            echo "正在自动获取一条最佳公开 Tracker..."
                            fetch_rc=0
                            fetch_best_public_tracker || fetch_rc=$?
                            if [ "$fetch_rc" -eq 0 ] && [ -n "$FETCHED_PUBLIC_TRACKER" ]; then
                                effective_tracker="$FETCHED_PUBLIC_TRACKER"
                                tracker_source_mode="auto_public"
                                color_echo "32" "✓ 已自动获取最佳公开 Tracker: $effective_tracker"
                            else
                                color_echo "33" "⚠️ 自动获取公开 Tracker 失败: ${LAST_TRACKER_FETCH_ERROR:-未知错误}" >&2
                                printf '%s' "请选择后续操作 [1=生成无 Tracker（纯 DHT）公开种子 / 2=回退使用原配置 Tracker / 0=取消制种，默认0]: "
                                if ! IFS= read -r fallback_choice; then
                                    printf '\n'
                                    echo "已取消本次制种"
                                    show_separator
                                    pause_and_continue
                                    return 1
                                fi
                                [ -t 0 ] || printf '\n'
                                case "$fallback_choice" in
                                    1)
                                        effective_tracker=""
                                        tracker_source_mode="trackerless"
                                        ;;
                                    2)
                                        effective_tracker="$TRACKER_URL"
                                        tracker_source_mode="configured"
                                        ;;
                                    *)
                                        echo "已取消本次制种"
                                        show_separator
                                        pause_and_continue
                                        return 1
                                        ;;
                                esac
                            fi
                        else
                            effective_tracker="$TRACKER_URL"
                            tracker_source_mode="configured"
                        fi
                    fi
                fi
            fi
        fi
    fi

    local tracker_display=""
    if [ -n "$effective_tracker" ]; then
        if [ "$tracker_source_mode" = "auto_public" ]; then
            tracker_display="${effective_tracker} （自动获取公开 Tracker）"
        else
            tracker_display="$effective_tracker"
        fi
    else
        tracker_display="无（纯 DHT 公开种子）"
    fi

    echo "源路径  : $SRC_DIR"
    echo "种子文件: $torrent_file"
    echo "Tracker : $tracker_display"
    echo "种子类型: $([ "$IS_PRIVATE" = "1" ] && printf 'PT (私人种子)' || printf 'BT (公开种子)')"

    local include_thumbs="$INCLUDE_THUMBS"
    local torrent_source="$SRC_DIR"
    local torrent_stage_dir=""
    local exclude_flag=""
    local mktorrent_help="" mktorrent_h_help=""

    # 避免在 set -o pipefail 下向 grep -q 管道触发 SIGPIPE，并分别探测 -e 与 --exclude
    mktorrent_help=$(mktorrent --help 2>&1 || true)
    if ! grep -E -- '(^|[[:space:],])(--exclude|-e)([=[:space:],]|$)' <<< "$mktorrent_help" >/dev/null 2>&1; then
        mktorrent_h_help=$(mktorrent -h 2>&1 || true)
        if [ -n "$mktorrent_h_help" ]; then
            mktorrent_help="$mktorrent_h_help"
        fi
    fi
    if grep -E -- '(^|[[:space:],])-e([=[:space:],]|$)' <<< "$mktorrent_help" >/dev/null 2>&1; then
        exclude_flag="-e"
    elif grep -E -- '(^|[[:space:],])--exclude([=[:space:],]|$)' <<< "$mktorrent_help" >/dev/null 2>&1; then
        exclude_flag="--exclude"
    fi

    local has_thumbs_dir=0 has_thumbs_new=0
    [ -n "$THUMBS_DIR" ] && [ -d "$THUMBS_DIR" ] && has_thumbs_dir=1
    [ "$SOURCE_KIND" = "directory" ] && [ -d "$SRC_DIR/thumbs_new" ] && has_thumbs_new=1

    # 规范化当前默认 include_thumbs 为 y/n
    case "$(to_lower "$include_thumbs")" in
        y|yes) include_thumbs="y" ;;
        *) include_thumbs="n" ;;
    esac

    if [ -n "$CLI_INCLUDE_THUMBS" ]; then
        include_thumbs="$CLI_INCLUDE_THUMBS"
    elif [ "$has_thumbs_dir" = "1" ]; then
        local thumbs_label input="" parsed_inc=""
        thumbs_label=$(basename -- "$THUMBS_DIR")
        if [ "$AUTO_YES" = "1" ]; then
            : # 非交互 -y 模式沿用当前默认设置
        else
            if IFS= read -rp "是否将 $thumbs_label 缩略图目录加入种子文件？(y/n，默认${include_thumbs}): " input; then
                if parsed_inc=$(parse_yes_no "$input" "$include_thumbs"); then
                    include_thumbs="$parsed_inc"
                else
                    color_echo "33" "⚠️ 无效输入 '$input'，沿用默认设置: $include_thumbs"
                fi
            fi
        fi
    fi
    INCLUDE_THUMBS="$include_thumbs"

    if [ "$INCLUDE_THUMBS" = "y" ] && [ "$has_thumbs_dir" = "1" ] && \
        [ -n "$THUMB_MARKER_DIR" ] && [ -d "$THUMB_MARKER_DIR" ] && \
        has_pending_thumbnail_markers "$THUMB_MARKER_DIR"; then
        color_echo "31" "错误: 缩略图尚未全部生成，不能加入种子" >&2
        show_separator
        pause_and_continue
        return 1
    fi

    local src_parent=""
    src_parent=$(dirname -- "$SRC_DIR")

    # 3 层防自包含竞争检测：判断 TORRENT_DIR 是否等于或位于目录型 SRC_DIR 子树内
    local torrent_dir_within_src=0 rel_torrent_dir=""
    if [ "$SOURCE_KIND" = "directory" ] && is_path_within "$TORRENT_DIR" "$SRC_DIR"; then
        torrent_dir_within_src=1
        if [ "$TORRENT_DIR" = "$SRC_DIR" ]; then
            rel_torrent_dir="."
        else
            rel_torrent_dir="${TORRENT_DIR#"${SRC_DIR%/}/"}"
        fi
    fi

    if [ "$SOURCE_KIND" = "file" ]; then
        if [ "$INCLUDE_THUMBS" = "y" ] && [ "$has_thumbs_dir" = "1" ]; then
            if [ "$src_parent" != "/" ]; then
                torrent_stage_dir=$(mktemp -d "${src_parent%/}/.seeder_stage.XXXXXX" 2>/dev/null) || \
                    torrent_stage_dir=$(mktemp -d) || {
                        color_echo "31" "错误: 无法创建临时暂存目录" >&2
                        show_separator
                        pause_and_continue
                        return 1
                    }
            else
                torrent_stage_dir=$(mktemp -d) || {
                    color_echo "31" "错误: 无法创建临时暂存目录" >&2
                    show_separator
                    pause_and_continue
                    return 1
                }
            fi
            register_temp_path "$torrent_stage_dir" || {
                rm -rf -- "$torrent_stage_dir"
                show_separator
                pause_and_continue
                return 1
            }
            torrent_source=$(prepare_single_file_torrent_source "$SRC_DIR" "$THUMBS_DIR" "$torrent_stage_dir" "1") || {
                remove_temp_path "$torrent_stage_dir"
                show_separator
                pause_and_continue
                return 1
            }
            echo "将源文件和 $(basename -- "$THUMBS_DIR") 一起加入种子"
        else
            # 不包含缩略图时直接传单文件给 mktorrent，生成真正的单文件种子
            torrent_source="$SRC_DIR"
        fi
    elif [ "$SOURCE_KIND" = "directory" ]; then
        local need_dir_stage=0 stage_exclude_thumbs=0 has_self_artifacts=0
        if [ "$INCLUDE_THUMBS" != "y" ]; then
            stage_exclude_thumbs=1
            if [ -z "$exclude_flag" ] && { [ "$has_thumbs_dir" = "1" ] || [ "$has_thumbs_new" = "1" ]; }; then
                need_dir_stage=1
            fi
        fi
        if [ "$torrent_dir_within_src" = "1" ] && has_self_inclusion_artifacts "$SRC_DIR" "$rel_torrent_dir"; then
            has_self_artifacts=1
            need_dir_stage=1
        fi

        if [ "$need_dir_stage" = "1" ]; then
            if [ "$src_parent" != "/" ] && [ -w "$src_parent" ]; then
                torrent_stage_dir=$(mktemp -d "${src_parent%/}/.seeder_stage.XXXXXX" 2>/dev/null) || \
                    torrent_stage_dir=$(mktemp -d) || {
                        color_echo "31" "错误: 无法创建临时暂存目录" >&2
                        show_separator
                        pause_and_continue
                        return 1
                    }
            else
                torrent_stage_dir=$(mktemp -d) || {
                    color_echo "31" "错误: 无法创建临时暂存目录" >&2
                    show_separator
                    pause_and_continue
                    return 1
                }
            fi
            register_temp_path "$torrent_stage_dir" || {
                rm -rf -- "$torrent_stage_dir"
                show_separator
                pause_and_continue
                return 1
            }
            torrent_source="$torrent_stage_dir/$SOURCE_BASENAME"
            if ! prepare_filtered_torrent_source "$SRC_DIR" "$torrent_source" "$stage_exclude_thumbs" "$rel_torrent_dir"; then
                remove_temp_path "$torrent_stage_dir"
                show_separator
                pause_and_continue
                return 1
            fi
            if [ "$has_self_artifacts" = "1" ]; then
                echo "检测到输出目录内存在已有 *.torrent 或临时目录，已启用硬链接隔离暂存防止种子自包含"
            else
                echo "当前 mktorrent 不支持排除参数，将使用不含缩略图目录的临时暂存副本"
            fi
        fi
    fi

    local total_bytes effective_piece_size piece_bytes expected_pieces
    if [ -n "$torrent_stage_dir" ]; then
        total_bytes=$(get_directory_size_bytes "$torrent_source" "0") || {
            color_echo "31" "错误: 无法计算暂存源体积: $torrent_source" >&2
            remove_temp_path "$torrent_stage_dir"
            show_separator
            pause_and_continue
            return 1
        }
    elif [ "$SOURCE_KIND" = "directory" ] && [ "$INCLUDE_THUMBS" != "y" ]; then
        total_bytes=$(get_directory_size_bytes "$SRC_DIR" "1" "$rel_torrent_dir") || {
            color_echo "31" "错误: 无法计算源目录体积（请检查读取权限）: $SRC_DIR" >&2
            show_separator
            pause_and_continue
            return 1
        }
    elif [ "$SOURCE_KIND" = "directory" ] && [ "$torrent_dir_within_src" = "1" ]; then
        total_bytes=$(get_directory_size_bytes "$SRC_DIR" "0" "$rel_torrent_dir") || {
            color_echo "31" "错误: 无法计算源目录体积（请检查读取权限）: $SRC_DIR" >&2
            show_separator
            pause_and_continue
            return 1
        }
    else
        total_bytes=$(get_directory_size_bytes "$SRC_DIR" "0") || {
            color_echo "31" "错误: 无法计算源路径体积（请检查读取权限）: $SRC_DIR" >&2
            show_separator
            pause_and_continue
            return 1
        }
    fi

    if [ -n "$PIECE_SIZE" ]; then
        effective_piece_size="$PIECE_SIZE"
    else
        calculate_auto_piece_size "$total_bytes"
        effective_piece_size="$AUTO_PIECE_SIZE"
    fi
    if ! validate_piece_size "$effective_piece_size"; then
        color_echo "31" "错误: 无效的分片大小指数: $effective_piece_size" >&2
        [ -n "$torrent_stage_dir" ] && remove_temp_path "$torrent_stage_dir"
        show_separator
        pause_and_continue
        return 1
    fi

    piece_bytes=$((1 << effective_piece_size))
    if (( total_bytes <= 0 )); then
        expected_pieces=0
    else
        expected_pieces=$(( (total_bytes + piece_bytes - 1) / piece_bytes ))
    fi
    local piece_size_label
    if (( piece_bytes >= 1048576 )); then
        piece_size_label="$((piece_bytes / 1048576))MiB"
    else
        piece_size_label="$((piece_bytes / 1024))KiB"
    fi
    echo "分片大小指数: $effective_piece_size（$piece_size_label），预计分片数: $expected_pieces"
    show_separator

    build_mktorrent_args "$effective_piece_size" "$effective_tracker"
    # 仅在未启用暂存副本过滤时追加 -e/--exclude，避免与第 2 层暂存重复排除
    if [ -z "$torrent_stage_dir" ] && [ "$SOURCE_KIND" = "directory" ] && [ "$INCLUDE_THUMBS" != "y" ] && [ -n "$exclude_flag" ]; then
        if [ "$has_thumbs_dir" = "1" ]; then
            local thumbs_name
            thumbs_name=$(basename -- "$THUMBS_DIR")
            MKTORRENT_ARGS+=("$exclude_flag" "$thumbs_name")
            echo "将从种子内容中排除 $thumbs_name"
        fi
        if [ "$has_thumbs_new" = "1" ]; then
            MKTORRENT_ARGS+=("$exclude_flag" "thumbs_new")
            echo "将从种子内容中排除 thumbs_new"
        fi
    fi

    if [ "$INTERACTIVE_MODE" = "1" ] && [ "$NO_CACHE" != "1" ]; then
        record_recent_dir "$SRC_DIR" || true
        save_config_cache
    fi

    # 第 1 层防自包含：若 TORRENT_DIR 位于 SRC_DIR 内，将 .seeder_out.* 置于 SRC_DIR 外部
    local temp_out_dir="" temp_torrent="" err_log=""
    if [ "$torrent_dir_within_src" = "1" ]; then
        if [ "$src_parent" != "/" ] && [ -w "$src_parent" ]; then
            temp_out_dir=$(mktemp -d "${src_parent%/}/.seeder_out.XXXXXX" 2>/dev/null) || temp_out_dir=""
        fi
        if [ -z "$temp_out_dir" ]; then
            temp_out_dir=$(mktemp -d) || {
                color_echo "31" "错误: 无法创建外部临时输出目录" >&2
                [ -n "$torrent_stage_dir" ] && remove_temp_path "$torrent_stage_dir"
                show_separator
                pause_and_continue
                return 1
            }
        fi
    else
        temp_out_dir=$(mktemp -d "${TORRENT_DIR%/}/.seeder_out.XXXXXX") || {
            color_echo "31" "错误: 无法在种子目录创建临时输出目录: $TORRENT_DIR" >&2
            [ -n "$torrent_stage_dir" ] && remove_temp_path "$torrent_stage_dir"
            show_separator
            pause_and_continue
            return 1
        }
    fi
    register_temp_path "$temp_out_dir" || {
        rm -rf -- "$temp_out_dir"
        [ -n "$torrent_stage_dir" ] && remove_temp_path "$torrent_stage_dir"
        show_separator
        pause_and_continue
        return 1
    }
    temp_torrent="$temp_out_dir/output.torrent"
    err_log="$temp_out_dir/mktorrent.err"
    local prog_log="$temp_out_dir/mktorrent.prog"
    local fail_detail_file="$temp_out_dir/torrent.fail"
    : > "$prog_log"
    : > "$err_log"
    : > "$fail_detail_file"

    local mktorrent_status=0 mk_pid="" parsed_pct="" last_pct=-1
    progress_ui_init
    progress_ui_render "$SRC_DIR" "正在制种" 1 1 0

    mktorrent "${MKTORRENT_ARGS[@]}" -o "$temp_torrent" -- "$torrent_source" >"$prog_log" 2>"$err_log" &
    mk_pid=$!
    ACTIVE_BG_PID="$mk_pid"

    while kill -0 "$mk_pid" 2>/dev/null; do
        if parsed_pct=$(parse_mktorrent_progress_pct "$prog_log" "$err_log" 2>/dev/null); then
            if [ "$parsed_pct" != "$last_pct" ]; then
                progress_ui_render "$SRC_DIR" "正在制种" 1 1 "$parsed_pct"
                last_pct="$parsed_pct"
            fi
        fi
        sleep 0.1 2>/dev/null || sleep 1
    done
    wait "$mk_pid"
    mktorrent_status=$?
    ACTIVE_BG_PID=""

    if parsed_pct=$(parse_mktorrent_progress_pct "$prog_log" "$err_log" 2>/dev/null); then
        if [ "$parsed_pct" != "$last_pct" ]; then
            progress_ui_render "$SRC_DIR" "正在制种" 1 1 "$parsed_pct"
        fi
    fi

    # 第 3 层：mktorrent 完全退出后原子发布到最终 .torrent 路径（支持同盘与跨盘）
    if [ "$mktorrent_status" -eq 0 ] && [ -s "$temp_torrent" ] && publish_torrent_atomically "$temp_torrent" "$torrent_file"; then
        progress_ui_render "$SRC_DIR" "正在制种" 1 1 100
        remove_temp_path "$temp_out_dir"
        [ -n "$torrent_stage_dir" ] && remove_temp_path "$torrent_stage_dir"
        progress_ui_clear

        # 显示种子文件信息
        local torrent_size=0
        torrent_size=$(get_file_size "$torrent_file") || torrent_size=0

        # 格式化种子文件大小显示
        local torrent_size_str="" formatted_size=""
        if [ "$torrent_size" -gt 1048576 ]; then
            formatted_size=$(awk -v size="$torrent_size" 'BEGIN {printf "%.1f", size / 1048576}')
            torrent_size_str="${formatted_size}MB"
        else
            formatted_size=$(awk -v size="$torrent_size" 'BEGIN {printf "%.1f", size / 1024}')
            torrent_size_str="${formatted_size}KB"
        fi

        local summary_hint="种子文件: ${torrent_file} (${torrent_size_str})"
        if [ "$IS_PRIVATE" != "1" ]; then
            summary_hint="${summary_hint}"$'\n'"Tracker : ${effective_tracker:-无（纯 DHT 公开种子）}"
            local magnet_rc=0 hex40_re='^[0-9a-f]{40}$' magnet_prefix=""
            extract_torrent_magnet "$torrent_file" || magnet_rc=$?
            magnet_prefix="magnet:?xt=urn:btih:${EXTRACTED_TORRENT_INFOHASH}"
            if [ "$magnet_rc" -eq 0 ] && \
                [[ "$EXTRACTED_TORRENT_INFOHASH" =~ $hex40_re ]] && \
                [[ "$EXTRACTED_TORRENT_MAGNET" == "$magnet_prefix"* ]]; then
                summary_hint="${summary_hint}"$'\n'"InfoHash: ${EXTRACTED_TORRENT_INFOHASH}"$'\n'"磁力链接:"$'\n'"${EXTRACTED_TORRENT_MAGNET}"
            elif [ "$magnet_rc" -eq 127 ]; then
                summary_hint="${summary_hint}"$'\n'"提示: 未检测到 python3 或 perl，已跳过磁力链接自动计算（种子文件已正常生成）"
            elif [ "$magnet_rc" -eq 2 ]; then
                : # BEP 27 私有种子纵深防御触发，不展示磁力链接
            else
                summary_hint="${summary_hint}"$'\n'"提示: 磁力链接解析失败，已跳过显示（种子文件已正常生成）"
            fi
        fi

        progress_ui_summary "制种" 1 0 "" "$summary_hint"
        return 0
    else
        local fail_reason=""
        if [ -s "$err_log" ]; then
            fail_reason=$(LC_ALL=C tr '\r' '\n' < "$err_log" | LC_ALL=C awk 'NF { line=$0 } END { print line }')
        fi
        if [ -z "$fail_reason" ] && [ -s "$prog_log" ]; then
            fail_reason=$(LC_ALL=C tr '\r' '\n' < "$prog_log" | LC_ALL=C awk 'NF && $0 !~ /^Hashed / && $0 !~ /^mktorrent / { line=$0 } END { print line }')
        fi
        [ -n "$fail_reason" ] || fail_reason="mktorrent 执行失败 (退出码 ${mktorrent_status})"
        case "$effective_piece_size" in
            14|29|30)
                fail_reason="${fail_reason}（当前分片大小指数 ${effective_piece_size}；标准 mktorrent 1.1 仅支持 15-28）"
                ;;
        esac
        if [ -z "$effective_tracker" ]; then
            fail_reason="${fail_reason}（当前为无 Tracker 公开种子；部分旧版 mktorrent 强制要求 -a 参数，请联网启用自动公开 Tracker 或手动指定 -a）"
        fi
        progress_ui_record_failure "$fail_detail_file" "$SRC_DIR" "$fail_reason"
        progress_ui_summary "制种" 0 1 "$fail_detail_file"
        remove_temp_path "$temp_out_dir"
        [ -n "$torrent_stage_dir" ] && remove_temp_path "$torrent_stage_dir"
        return 1
    fi
}

# 为 FFmpeg/FFprobe 本地输入路径补齐 './'，避免相对路径含 ':' 被 avio 误判为协议或 '-' 被误判为选项
ffmpeg_safe_input_path() {
    local path="$1"
    case "$path" in
        /*|./*|../*) printf '%s\n' "$path" ;;
        *) printf './%s\n' "$path" ;;
    esac
}

# 安全提取 ffprobe 首行单值，兼容 side_data 尾部逗号并避免 pipefail SIGPIPE
ffprobe_first_value() {
    local raw_out
    raw_out=$(ffprobe -v error "$@" </dev/null 2>/dev/null || true)
    printf '%s\n' "$raw_out" | awk 'NF { gsub(/[,[:space:]]/, "", $0); print; exit }'
}

# 纯 awk 千分位整数格式化（不依赖 LC_NUMERIC）
format_number_commas() {
    local num="$1"
    [[ "$num" =~ ^[0-9]+$ ]] || { printf '%s\n' "$num"; return 0; }
    LC_ALL=C awk -v n="$num" 'BEGIN {
        s = n ""
        out = ""
        while (length(s) > 3) {
            out = "," substr(s, length(s) - 2) out
            s = substr(s, 1, length(s) - 3)
        }
        print s out
    }'
}

# 格式化 Header 用人类可读体积（如 810MB / 1.4GB / 512KB）
format_size_header_human() {
    local bytes="$1"
    if ! [[ "$bytes" =~ ^[0-9]+$ ]]; then
        printf '0B\n'
        return 0
    fi
    LC_ALL=C awk -v b="$bytes" 'BEGIN {
        if (b >= 1073741824) {
            s = sprintf("%.1f", b / 1073741824)
            sub(/\.0$/, "", s)
            printf "%sGB\n", s
        } else if (b >= 104857600) {
            printf "%.0fMB\n", b / 1048576
        } else if (b >= 1048576) {
            s = sprintf("%.1f", b / 1048576)
            sub(/\.0$/, "", s)
            printf "%sMB\n", s
        } else if (b >= 1024) {
            s = sprintf("%.1f", b / 1024)
            sub(/\.0$/, "", s)
            printf "%sKB\n", s
        } else {
            printf "%sB\n", b
        }
    }'
}

# 格式化音视频码率（bps -> kbps/Mbps）
format_bitrate_human() {
    local bps="$1"
    if ! [[ "$bps" =~ ^[0-9]+$ ]] || (( 10#$bps <= 0 )); then
        printf '\n'
        return 0
    fi
    LC_ALL=C awk -v b="$bps" 'BEGIN {
        if (b >= 1000000) {
            s = sprintf("%.1f", b / 1000000)
            sub(/\.0$/, "", s)
            printf "%sMbps\n", s
        } else if (b >= 1000) {
            printf "%.0fkbps\n", b / 1000
        } else {
            printf "%sbps\n", b
        }
    }'
}

# 原子发布临时产物至目标路径（同盘直接 mv -f，跨盘先写目标目录隐藏临时文件再原子 mv -f）
atomic_publish_file() {
    local src_file="$1"
    local dest_path="$2"
    local safe_src="" safe_dest="" dest_dir="" dest_base=""
    local src_dev="" dst_dev="" pub_tmp=""

    [ -n "$src_file" ] && [ -n "$dest_path" ] || return 1
    safe_src=$(safe_path "$src_file")
    safe_dest=$(safe_path "$dest_path")
    [ -s "$safe_src" ] || return 1

    dest_dir=$(dirname -- "$safe_dest")
    dest_base=$(basename -- "$safe_dest")
    mkdir -p -- "$dest_dir" || return 1

    src_dev=$(stat -c '%d' -- "$safe_src" 2>/dev/null || stat -f '%d' -- "$safe_src" 2>/dev/null || printf '')
    dst_dev=$(stat -c '%d' -- "$dest_dir" 2>/dev/null || stat -f '%d' -- "$dest_dir" 2>/dev/null || printf '')
    if [ -n "$src_dev" ] && [ "$src_dev" = "$dst_dev" ]; then
        mv -f -- "$safe_src" "$safe_dest"
        return $?
    fi

    pub_tmp=$(mktemp "${dest_dir%/}/.${dest_base}.pub.XXXXXX" 2>/dev/null) || {
        mv -f -- "$safe_src" "$safe_dest"
        return $?
    }
    register_temp_path "$pub_tmp" || { rm -f -- "$pub_tmp"; return 1; }
    if ! cp -- "$safe_src" "$pub_tmp" 2>/dev/null || [ ! -s "$pub_tmp" ]; then
        remove_temp_path "$pub_tmp"
        return 1
    fi
    chmod 644 -- "$pub_tmp" 2>/dev/null || true
    if ! mv -f -- "$pub_tmp" "$safe_dest" 2>/dev/null; then
        remove_temp_path "$pub_tmp"
        return 1
    fi
    remove_temp_path "$pub_tmp"
    rm -f -- "$safe_src" 2>/dev/null || true
    return 0
}

# 扩展视频信息探测（兼容既有 VIDEO_INFO_FILENAME/SIZE/RESOLUTION/DURATION，并补充 PotPlayer Header 所需全部字段）
get_video_info() {
    local video_file="$1"
    local safe_vid="" probe_path="" filename="" file_size="" size_bytes=0
    local bytes_comma="" size_human=""
    local v_probe="" a_probe="" f_probe="" line="" key="" val=""
    local width="" height="" dar="" avg_fps="" r_fps="" vcodec_raw="" vbitrate_raw="" v_dur="" rot=""
    local acodec_raw="" abitrate_raw="" duration_raw=""
    local disp_w="" disp_h="" resolution="Unknown" dar_out="" fps_out="Unknown"
    local vcodec_out="Unknown" acodec_out="无" vbitrate_out="" abitrate_out=""
    local duration="Unknown" duration_hms="Unknown" duration_int=""
    local total_sec=0 hours=0 minutes=0 seconds=0
    local lower_vc="" lower_ac="" rot_abs=""
    local v_rc=0 v_err_line=""

    VIDEO_INFO_FILENAME=""
    VIDEO_INFO_SIZE=""
    VIDEO_INFO_RESOLUTION="Unknown"
    VIDEO_INFO_DURATION="Unknown"
    VIDEO_INFO_BYTES="0"
    VIDEO_INFO_BYTES_COMMA="0"
    VIDEO_INFO_SIZE_HUMAN="0B"
    VIDEO_INFO_WIDTH=""
    VIDEO_INFO_HEIGHT=""
    VIDEO_INFO_DAR=""
    VIDEO_INFO_FPS="Unknown"
    VIDEO_INFO_VCODEC="Unknown"
    VIDEO_INFO_ACODEC="无"
    VIDEO_INFO_VBITRATE=""
    VIDEO_INFO_ABITRATE=""
    VIDEO_INFO_DURATION_HMS="Unknown"
    VIDEO_INFO_DURATION_SEC=""
    VIDEO_INFO_PROBE_ERROR=""
    VIDEO_INFO_PROBE_COMPAT_ERROR="0"

    safe_vid=$(safe_path "$video_file")
    probe_path=$(ffmpeg_safe_input_path "$video_file")
    filename=$(basename -- "$safe_vid")
    size_bytes=$(get_file_size "$video_file") || size_bytes=0
    if (( size_bytes >= 1073741824 )); then
        file_size=$(LC_ALL=C awk -v size="$size_bytes" 'BEGIN {printf "%.1fGB", size / 1073741824}')
    else
        file_size=$(LC_ALL=C awk -v size="$size_bytes" 'BEGIN {printf "%.1fMB", size / 1048576}')
    fi
    bytes_comma=$(format_number_commas "$size_bytes")
    size_human=$(format_size_header_human "$size_bytes")

    # 探测主视频流（使用 -show_streams 兼容 FFmpeg 4.x-8.x，仅解析流头避免 4.x 参数不兼容或逐包全扫）
    # 逐行 key=value 解析，[ -z "$var" ] 首命中保护，并兼容 side_data 尾逗号防 BUG-023
    v_rc=0
    v_probe=$(ffprobe -v error -select_streams v:0 \
        -show_streams \
        -of default=noprint_wrappers=1 "$probe_path" </dev/null 2>&1) || v_rc=$?
    while IFS= read -r line || [ -n "$line" ]; do
        line="${line%$'\r'}"
        [[ "$line" == *=* ]] || continue
        key="${line%%=*}"
        val="${line#*=}"
        val=$(printf '%s' "$val" | LC_ALL=C tr -d ', \t\r')
        case "$key" in
            width) [ -z "$width" ] && width="$val" ;;
            height) [ -z "$height" ] && height="$val" ;;
            display_aspect_ratio) [ -z "$dar" ] && dar="$val" ;;
            avg_frame_rate) [ -z "$avg_fps" ] && avg_fps="$val" ;;
            r_frame_rate) [ -z "$r_fps" ] && r_fps="$val" ;;
            codec_name) [ -z "$vcodec_raw" ] && vcodec_raw="$val" ;;
            bit_rate) [ -z "$vbitrate_raw" ] && vbitrate_raw="$val" ;;
            duration) [ -z "$v_dur" ] && v_dur="$val" ;;
            TAG:rotate|rotation) [ -z "$rot" ] && rot="$val" ;;
        esac
    done <<< "$v_probe"

    if [ "$v_rc" -ne 0 ] || { [ -z "$width" ] && [ -z "$height" ] && [ -n "$v_probe" ]; }; then
        v_err_line=$(printf '%s\n' "$v_probe" | LC_ALL=C awk '
            { gsub(/\r$/, "", $0) }
            /^[[:space:]]*$/ { next }
            /^[A-Za-z0-9_.:-]+=/ { next }
            /^[0-9a-fA-F]{8}:[[:space:]]/ { next }
            { line = $0 }
            END { print line }
        ')
        if [ -n "$v_err_line" ]; then
            VIDEO_INFO_PROBE_ERROR="$v_err_line"
            if printf '%s\n' "$v_probe" | LC_ALL=C grep -E 'Failed to set value|Invalid argument|No match for section|Unrecognized option|Error setting option' >/dev/null 2>&1; then
                VIDEO_INFO_PROBE_COMPAT_ERROR="1"
            fi
        fi
    fi

    # 探测主音频流
    a_probe=$(ffprobe -v error -select_streams a:0 \
        -show_entries stream=codec_name,bit_rate \
        -of default=noprint_wrappers=1 "$probe_path" </dev/null 2>/dev/null || true)
    while IFS= read -r line || [ -n "$line" ]; do
        line="${line%$'\r'}"
        [[ "$line" == *=* ]] || continue
        key="${line%%=*}"
        val="${line#*=}"
        val=$(printf '%s' "$val" | LC_ALL=C tr -d ', \t\r')
        case "$key" in
            codec_name) [ -z "$acodec_raw" ] && acodec_raw="$val" ;;
            bit_rate) [ -z "$abitrate_raw" ] && abitrate_raw="$val" ;;
        esac
    done <<< "$a_probe"

    # 探测容器时长（优先 format=duration，回退 v:0 stream duration）
    duration_raw=$(ffprobe_first_value -show_entries format=duration -of default=noprint_wrappers=1:nokey=1 "$probe_path")
    if ! [[ "$duration_raw" =~ ^([0-9]+(\.[0-9]+)?|\.[0-9]+)$ ]] && [[ "$v_dur" =~ ^([0-9]+(\.[0-9]+)?|\.[0-9]+)$ ]]; then
        duration_raw="$v_dur"
    fi

    # 分辨率与旋转矩阵校正（90 / -90 / 270 / -270 度交换显示宽高）
    local swapped=0
    if [[ "$rot" =~ ^-?[0-9]+(\.[0-9]+)?$ ]]; then
        rot_abs="${rot#-}"
        rot_abs="${rot_abs%%.*}"
        if [[ "$rot_abs" =~ ^[0-9]+$ ]]; then
            rot_abs=$(( 10#$rot_abs % 360 ))
            if [ "$rot_abs" -eq 90 ] || [ "$rot_abs" -eq 270 ]; then
                swapped=1
            fi
        fi
    fi

    if [[ "$width" =~ ^[0-9]+$ ]] && [[ "$height" =~ ^[0-9]+$ ]] && \
        (( 10#$width > 0 && 10#$height > 0 )); then
        if [ "$swapped" = "1" ]; then
            disp_w="$height"
            disp_h="$width"
        else
            disp_w="$width"
            disp_h="$height"
        fi
        resolution="${disp_w}x${disp_h}"

        # DAR：优先 display_aspect_ratio（排除 N/A 或 0:1），否则欧几里得 GCD 约分
        if [[ "$dar" =~ ^[1-9][0-9]*:[1-9][0-9]*$ ]]; then
            if [ "$swapped" = "1" ]; then
                dar_out="${dar#*:}:${dar%%:*}"
            else
                dar_out="$dar"
            fi
        else
            dar_out=$(LC_ALL=C awk -v w="$disp_w" -v h="$disp_h" '
                function gcd(a, b,    t) {
                    while (b != 0) { t = a % b; a = b; b = t }
                    return a
                }
                BEGIN {
                    g = gcd(w + 0, h + 0)
                    if (g <= 0) g = 1
                    printf "%d:%d\n", int(w / g), int(h / g)
                }')
        fi
    else
        disp_w=""
        disp_h=""
        resolution="Unknown"
        dar_out=""
    fi

    # 帧率：avg_frame_rate 优先，无效时回退 r_frame_rate，去尾零
    local fps_src=""
    for fps_src in "$avg_fps" "$r_fps"; do
        [ -n "$fps_src" ] || continue
        [ "$fps_src" = "N/A" ] && continue
        fps_out=$(LC_ALL=C awk -v f="$fps_src" 'BEGIN {
            val = 0
            if (index(f, "/") > 0) {
                split(f, p, "/")
                if ((p[1] + 0) > 0 && (p[2] + 0) > 0) {
                    val = (p[1] + 0) / (p[2] + 0)
                }
            } else if ((f + 0) > 0) {
                val = f + 0
            }
            if (val > 0 && val < 1000) {
                s = sprintf("%.2f", val)
                sub(/0+$/, "", s)
                sub(/\.$/, "", s)
                print s
            }
        }')
        [ -n "$fps_out" ] && break
    done
    [ -n "$fps_out" ] || fps_out="Unknown"

    # 视频编码器名称规范化
    lower_vc=$(to_lower "$vcodec_raw")
    case "$lower_vc" in
        h264) vcodec_out="AVC1" ;;
        hevc|h265) vcodec_out="HEVC" ;;
        vp9) vcodec_out="VP9" ;;
        av1) vcodec_out="AV1" ;;
        mpeg4) vcodec_out="MPEG4" ;;
        ""|"n/a") vcodec_out="Unknown" ;;
        *) vcodec_out=$(printf '%s' "$vcodec_raw" | LC_ALL=C tr '[:lower:]' '[:upper:]') ;;
    esac

    # 音频编码器名称规范化
    lower_ac=$(to_lower "$acodec_raw")
    case "$lower_ac" in
        aac) acodec_out="AAC" ;;
        ac3) acodec_out="AC3" ;;
        eac3) acodec_out="E-AC3" ;;
        dts) acodec_out="DTS" ;;
        opus) acodec_out="OPUS" ;;
        flac) acodec_out="FLAC" ;;
        mp3) acodec_out="MP3" ;;
        ""|"n/a") acodec_out="无" ;;
        *) acodec_out=$(printf '%s' "$acodec_raw" | LC_ALL=C tr '[:lower:]' '[:upper:]') ;;
    esac

    vbitrate_out=$(format_bitrate_human "$vbitrate_raw")
    abitrate_out=$(format_bitrate_human "$abitrate_raw")

    # 时长格式化（兼容旧中文与新 HH:MM:SS）
    if [[ "$duration_raw" =~ ^\.[0-9]+$ ]]; then
        duration_int="0"
    else
        duration_int="${duration_raw%%.*}"
    fi
    if [[ "$duration_int" =~ ^[0-9]+$ ]]; then
        total_sec=$(( 10#$duration_int ))
        hours=$((total_sec / 3600))
        minutes=$(((total_sec % 3600) / 60))
        seconds=$((total_sec % 60))
        if (( hours > 0 )); then
            duration="${hours}小时${minutes}分${seconds}秒"
        elif (( minutes > 0 )); then
            duration="${minutes}分${seconds}秒"
        else
            duration="${seconds}秒"
        fi
        printf -v duration_hms '%02d:%02d:%02d' "$hours" "$minutes" "$seconds"
    else
        duration="Unknown"
        duration_hms="Unknown"
        duration_raw=""
    fi

    VIDEO_INFO_FILENAME="$filename"
    VIDEO_INFO_SIZE="$file_size"
    VIDEO_INFO_RESOLUTION="$resolution"
    VIDEO_INFO_DURATION="$duration"
    VIDEO_INFO_BYTES="$size_bytes"
    VIDEO_INFO_BYTES_COMMA="$bytes_comma"
    VIDEO_INFO_SIZE_HUMAN="$size_human"
    VIDEO_INFO_WIDTH="$disp_w"
    VIDEO_INFO_HEIGHT="$disp_h"
    VIDEO_INFO_DAR="$dar_out"
    VIDEO_INFO_FPS="$fps_out"
    VIDEO_INFO_VCODEC="$vcodec_out"
    VIDEO_INFO_ACODEC="$acodec_out"
    VIDEO_INFO_VBITRATE="$vbitrate_out"
    VIDEO_INFO_ABITRATE="$abitrate_out"
    VIDEO_INFO_DURATION_HMS="$duration_hms"
    VIDEO_INFO_DURATION_SEC="$duration_raw"
}

# 黑名单检查：严禁向 drawtext 传入纯 CJK 回退字体（如 DroidSansFallbackFull.ttf，缺失 ASCII 致数字变方框）
is_blacklisted_font_path() {
    local font_path="$1"
    local lower_p=""
    [ -n "$font_path" ] || return 1
    lower_p=$(to_lower "$font_path")
    case "$lower_p" in
        *droidsansfallback*) return 0 ;;
        *) return 1 ;;
    esac
}

# 扫描系统完整 CJK+ASCII 字体（严格排除 DroidSansFallback*）
find_system_cjk_ascii_font() {
    local fc_out="" line="" fpath="" lower_f="" safe_f=""
    local best_prio=999 best_path="" prio=999

    command -v fc-list &>/dev/null || return 1
    fc_out=$(fc-list ':lang=zh:lang=en' file 2>/dev/null || true)
    [ -n "$fc_out" ] || return 1

    while IFS= read -r line || [ -n "$line" ]; do
        line="${line%$'\r'}"
        fpath="${line%%:*}"
        fpath="${fpath%"${fpath##*[![:space:]]}"}"
        [ -n "$fpath" ] || continue
        is_blacklisted_font_path "$fpath" && continue
        safe_f=$(safe_path "$fpath")
        [ -f "$safe_f" ] && [ -r "$safe_f" ] && [ -s "$safe_f" ] || continue

        lower_f=$(to_lower "$fpath")
        prio=999
        case "$lower_f" in
            *notosanscjk*|*notoserifcjk*|*noto*cjk*) prio=1 ;;
            *sourcehansans*|*sourcehanserif*) prio=2 ;;
            *wenquanyi*|*wqy*) prio=3 ;;
            *sarasa*) prio=4 ;;
            *lxgwwenkai*) prio=5 ;;
            *pingfang*|*hiraginosansgb*|*stheiti*) prio=6 ;;
            *) continue ;;
        esac
        if [ "$prio" -lt "$best_prio" ]; then
            best_prio="$prio"
            best_path="$fpath"
            [ "$best_prio" -eq 1 ] && break
        fi
    done <<< "$fc_out"

    if [ -n "$best_path" ]; then
        printf '%s\n' "$best_path"
        return 0
    fi
    return 1
}

# 检测系统 fontconfig / 常见字体目录是否存在任意可用中文字体（供 libass 判断是否需缓存字体）
system_has_any_cjk_font() {
    local fc_out="" line="" fpath="" safe_f=""
    local cand_dir="" safe_dir="" found_files=""
    local -a font_dirs=()

    if command -v fc-list &>/dev/null; then
        fc_out=$(fc-list ':lang=zh' file 2>/dev/null || true)
        [ -n "$fc_out" ] || return 1
        while IFS= read -r line || [ -n "$line" ]; do
            line="${line%$'\r'}"
            fpath="${line%%:*}"
            fpath="${fpath#"${fpath%%[![:space:]]*}"}"
            fpath="${fpath%"${fpath##*[![:space:]]}"}"
            [ -n "$fpath" ] || continue
            safe_f=$(safe_path "$fpath")
            if [ -f "$safe_f" ] && [ -r "$safe_f" ] && [ -s "$safe_f" ]; then
                return 0
            fi
        done <<< "$fc_out"
        return 1
    fi

    for cand_dir in \
        "/usr/share/fonts" \
        "/usr/local/share/fonts" \
        "/System/Library/Fonts" \
        "/Library/Fonts"; do
        safe_dir=$(safe_path "$cand_dir")
        if [ -d "$safe_dir" ]; then
            font_dirs+=("$safe_dir")
        fi
    done

    if [ -n "${XDG_DATA_HOME:-}" ]; then
        cand_dir="${XDG_DATA_HOME%/}/fonts"
        safe_dir=$(safe_path "$cand_dir")
        if [ -d "$safe_dir" ]; then
            font_dirs+=("$safe_dir")
        fi
    elif [ -n "${HOME:-}" ]; then
        cand_dir="${HOME%/}/.local/share/fonts"
        safe_dir=$(safe_path "$cand_dir")
        if [ -d "$safe_dir" ]; then
            font_dirs+=("$safe_dir")
        fi
    fi

    if [ -n "${HOME:-}" ]; then
        for cand_dir in "${HOME%/}/.fonts" "${HOME%/}/Library/Fonts"; do
            safe_dir=$(safe_path "$cand_dir")
            if [ -d "$safe_dir" ]; then
                font_dirs+=("$safe_dir")
            fi
        done
    fi

    [ "${#font_dirs[@]}" -gt 0 ] || return 1

    found_files=$(find "${font_dirs[@]}" \( -type f -o -type l \) 2>/dev/null | \
        LC_ALL=C awk '{
            f = $0
            n = split(f, parts, "/")
            lb = tolower(parts[n])
            if (lb ~ /\.(ttf|otf|ttc|otc|dfont)$/ && \
                lb ~ /(noto.*cjk|sourcehan|wenquanyi|wqy|droidsansfallback|sarasa|lxgw|pingfang|stheiti|hiragino.*gb|ar.*pl|ukai|uming)/) {
                print f
            }
        }' || true)
    [ -n "$found_files" ] || return 1

    while IFS= read -r fpath || [ -n "$fpath" ]; do
        [ -n "$fpath" ] || continue
        safe_f=$(safe_path "$fpath")
        if [ -f "$safe_f" ] && [ -r "$safe_f" ] && [ -s "$safe_f" ]; then
            return 0
        fi
    done <<< "$found_files"
    return 1
}

# 解析字体文件字族名（供 libass Style: Default,<Fontname> 使用；自动清理逗号与控制字符）
# 参数: <font_file> [orig_path]
resolve_font_family_name() {
    local font_file="$1"
    local orig_path="${2:-$1}"
    local safe_f="" raw_out="" line="" fam="" fam_head=""
    local base_orig="" base_file="" lower_name=""

    [ -n "$font_file" ] || return 1
    safe_f=$(safe_path "$font_file")
    [ -f "$safe_f" ] && [ -r "$safe_f" ] && [ -s "$safe_f" ] || return 1

    # Priority 1: fc-query（按行输出兼容 .ttc 多面字体，取首个非空字族名）
    if command -v fc-query &>/dev/null; then
        raw_out=$(fc-query --format='%{family[0]}\n' -- "$safe_f" 2>/dev/null || true)
        while IFS= read -r line || [ -n "$line" ]; do
            line="${line%$'\r'}"
            line="${line#"${line%%[![:space:]]*}"}"
            line="${line%"${line##*[![:space:]]}"}"
            if [ -n "$line" ]; then
                fam="$line"
                break
            fi
        done <<< "$raw_out"
        if [ -n "$fam" ]; then
            fam=$(printf '%s' "$fam" | LC_ALL=C tr '\r\n' '  ')
            if [[ "$fam" == *,* ]]; then
                fam_head="${fam%%,*}"
                fam_head="${fam_head#"${fam_head%%[![:space:]]*}"}"
                fam_head="${fam_head%"${fam_head##*[![:space:]]}"}"
                if [ -n "$fam_head" ]; then
                    fam="$fam_head"
                else
                    fam=$(printf '%s' "$fam" | LC_ALL=C tr ',' ' ')
                fi
            fi
            fam="${fam#"${fam%%[![:space:]]*}"}"
            fam="${fam%"${fam##*[![:space:]]}"}"
        fi
    fi

    # Priority 2: 已知缓存字体文件名回退（无 fc-query / python3 依赖）
    if [ -z "$fam" ]; then
        base_orig=$(basename -- "$(safe_path "$orig_path")")
        base_file=$(basename -- "$safe_f")
        lower_name=$(to_lower "${base_orig}|${base_file}")
        case "$lower_name" in
            *lxgwwenkaimono*) fam="LXGW WenKai Mono" ;;
            *lxgwwenkai*) fam="LXGW WenKai" ;;
        esac
    fi

    # Priority 3: python3 解析 OpenType/TrueType/TTC name 表（优先 nameID 16，回退 nameID 1）
    if [ -z "$fam" ] && command -v python3 &>/dev/null; then
        fam=$(python3 -c '
import struct, sys

def parse_family(path):
    with open(path, "rb") as f:
        hdr = f.read(12)
        if len(hdr) < 12:
            return ""
        if hdr[:4] == b"ttcf":
            num_fonts = struct.unpack(">I", hdr[8:12])[0]
            if num_fonts <= 0 or num_fonts > 256:
                return ""
            arr = f.read(4 * num_fonts)
            if len(arr) < 4:
                return ""
            offsets = list(struct.unpack(">" + "I" * (len(arr) // 4), arr))
        else:
            offsets = [0]
        for sfnt_off in offsets:
            f.seek(sfnt_off)
            sfnt = f.read(12)
            if len(sfnt) < 12:
                continue
            ver, num_tables = struct.unpack(">4sH", sfnt[:6])
            if ver not in (b"\x00\x01\x00\x00", b"OTTO", b"true", b"typ1") or num_tables > 1024:
                continue
            name_off = name_len = 0
            for _ in range(num_tables):
                rec = f.read(16)
                if len(rec) < 16:
                    break
                t_tag, _, t_off, t_len = struct.unpack(">4sIII", rec)
                if t_tag == b"name":
                    name_off, name_len = t_off, t_len
                    break
            if not name_off or name_len < 6:
                continue
            f.seek(name_off)
            nhdr = f.read(6)
            if len(nhdr) < 6:
                continue
            _, count, str_off = struct.unpack(">HHH", nhdr)
            if count > 4096:
                count = 4096
            storage = name_off + str_off
            cands = []
            for i in range(count):
                f.seek(name_off + 6 + i * 12)
                nrec = f.read(12)
                if len(nrec) < 12:
                    break
                pid, eid, lid, nid, slen, soff = struct.unpack(">HHHHHH", nrec)
                if nid not in (16, 1) or slen <= 0:
                    continue
                if pid == 3 and eid in (0, 1, 10):
                    enc = "utf-16-be"
                elif pid == 0:
                    enc = "utf-16-be"
                elif pid == 1 and eid == 0:
                    enc = "mac_roman"
                else:
                    continue
                f.seek(storage + soff)
                raw = f.read(slen)
                if not raw:
                    continue
                val = raw.decode(enc, errors="ignore").replace("\x00", "").replace("\r", " ").replace("\n", " ").strip()
                if not val:
                    continue
                is_en = (pid == 3 and lid == 0x0409) or (pid == 1 and lid == 0) or (pid == 0)
                plat_p = 0 if pid == 3 else (1 if pid == 0 else 2)
                cands.append((0 if nid == 16 else 1, 0 if is_en else 1, plat_p, val))
            if cands:
                cands.sort(key=lambda x: (x[0], x[1], x[2]))
                return cands[0][3]
    return ""

try:
    out = parse_family(sys.argv[1])
    if out:
        sys.stdout.write(out + "\n")
except Exception:
    pass
' "$safe_f" 2>/dev/null || true)
        if [ -n "$fam" ]; then
            fam=$(printf '%s' "$fam" | LC_ALL=C tr '\r\n' '  ')
            if [[ "$fam" == *,* ]]; then
                fam_head="${fam%%,*}"
                fam_head="${fam_head#"${fam_head%%[![:space:]]*}"}"
                fam_head="${fam_head%"${fam_head##*[![:space:]]}"}"
                if [ -n "$fam_head" ]; then
                    fam="$fam_head"
                else
                    fam=$(printf '%s' "$fam" | LC_ALL=C tr ',' ' ')
                fi
            fi
            fam="${fam#"${fam%%[![:space:]]*}"}"
            fam="${fam%"${fam##*[![:space:]]}"}"
        fi
    fi

    if [ -n "$fam" ]; then
        printf '%s\n' "$fam"
        return 0
    fi
    return 1
}

# 查找纯 ASCII 安全无衬线字体（供单格时间戳与 drawtext ASCII 降级使用，严格黑名单排除 DroidSansFallback*）
find_ascii_timestamp_font() {
    local cand="" safe_cand="" fc_out="" line="" fpath="" lower_f=""
    local best_prio=999 best_path="" prio=999
    local cache_dir="" cache_font=""

    if [ -n "${SEEDER_FONT_PATH:-}" ]; then
        if [ -e "$SEEDER_FONT_PATH" ] || [ -L "$SEEDER_FONT_PATH" ]; then
            cand="$SEEDER_FONT_PATH"
        else
            cand=$(expand_tilde_path "$SEEDER_FONT_PATH")
        fi
        safe_cand=$(safe_path "$cand")
        if [ -f "$safe_cand" ] && [ -r "$safe_cand" ] && [ -s "$safe_cand" ] && ! is_blacklisted_font_path "$cand"; then
            printf '%s\n' "$cand"
            return 0
        fi
    fi

    if command -v fc-list &>/dev/null; then
        fc_out=$(fc-list ':lang=en' file 2>/dev/null || true)
        while IFS= read -r line || [ -n "$line" ]; do
            line="${line%$'\r'}"
            fpath="${line%%:*}"
            fpath="${fpath%"${fpath##*[![:space:]]}"}"
            [ -n "$fpath" ] || continue
            is_blacklisted_font_path "$fpath" && continue
            safe_cand=$(safe_path "$fpath")
            [ -f "$safe_cand" ] && [ -r "$safe_cand" ] && [ -s "$safe_cand" ] || continue

            lower_f=$(to_lower "$fpath")
            case "$lower_f" in
                *.ttf|*.otf|*.ttc) ;;
                *) continue ;;
            esac
            prio=999
            case "$lower_f" in
                */dejavusans.ttf) prio=1 ;;
                */liberationsans-regular.ttf) prio=2 ;;
                */notosans-regular.ttf) prio=3 ;;
                *dejavusans-bold.ttf|*dejavusans*) prio=4 ;;
                *liberationsans*) prio=5 ;;
                *notosans*) prio=6 ;;
                *ubuntu-r.ttf|*arial.ttf|*helvetica*) prio=7 ;;
                *nimbussans-regular*|*cantarell-regular*) prio=8 ;;
                *) prio=20 ;;
            esac
            if [ "$prio" -lt "$best_prio" ]; then
                best_prio="$prio"
                best_path="$fpath"
                [ "$best_prio" -eq 1 ] && break
            fi
        done <<< "$fc_out"

        if [ -n "$best_path" ]; then
            printf '%s\n' "$best_path"
            return 0
        fi
    fi

    for cand in \
        "/usr/share/fonts/truetype/dejavu/DejaVuSans.ttf" \
        "/usr/share/fonts/truetype/liberation/LiberationSans-Regular.ttf" \
        "/usr/share/fonts/truetype/liberation2/LiberationSans-Regular.ttf" \
        "/usr/share/fonts/truetype/noto/NotoSans-Regular.ttf" \
        "/System/Library/Fonts/Helvetica.ttc" \
        "/System/Library/Fonts/Supplemental/Arial.ttf" \
        "/Library/Fonts/Arial.ttf"; do
        safe_cand=$(safe_path "$cand")
        if [ -f "$safe_cand" ] && [ -r "$safe_cand" ] && [ -s "$safe_cand" ] && ! is_blacklisted_font_path "$cand"; then
            printf '%s\n' "$cand"
            return 0
        fi
    done

    cache_dir=$(font_cache_dir_path 2>/dev/null || true)
    if [ -n "$cache_dir" ]; then
        cache_font="${cache_dir}/LXGWWenKai-Regular.ttf"
        safe_cand=$(safe_path "$cache_font")
        if [ -f "$safe_cand" ] && [ ! -L "$safe_cand" ] && [ -r "$safe_cand" ] && [ -s "$safe_cand" ]; then
            printf '%s\n' "$cache_font"
            return 0
        fi
    fi

    return 1
}

# 获取完整 CJK+ASCII 字体（优先级：SEEDER_FONT_PATH -> 系统完整字体 -> XDG 持久缓存单次原子下载；严禁 DroidSansFallback*）
ensure_thumbnail_font() {
    local cand="" safe_cand="" sys_font=""
    local cache_dir="" safe_dir="" cache_font="" safe_cache_font="" tmp_font=""
    local font_url="${SEEDER_FONT_DOWNLOAD_URL-https://github.com/lxgw/LxgwWenKai/releases/download/v1.520/LXGWWenKai-Regular.ttf}"

    THUMB_FONT_PATH=""

    # 1. 用户显式指定的 SEEDER_FONT_PATH
    if [ -n "${SEEDER_FONT_PATH:-}" ]; then
        if [ -e "$SEEDER_FONT_PATH" ] || [ -L "$SEEDER_FONT_PATH" ]; then
            cand="$SEEDER_FONT_PATH"
        else
            cand=$(expand_tilde_path "$SEEDER_FONT_PATH")
        fi
        safe_cand=$(safe_path "$cand")
        if is_blacklisted_font_path "$cand"; then
            progress_ui_clear
            color_echo "33" "⚠️ SEEDER_FONT_PATH 指向不受支持的纯回退字体（缺失 ASCII），已忽略: $SEEDER_FONT_PATH" >&2
        elif [ -f "$safe_cand" ] && [ -r "$safe_cand" ] && [ -s "$safe_cand" ]; then
            THUMB_FONT_PATH="$cand"
            THUMB_FONT_FAILED="0"
            return 0
        else
            progress_ui_clear
            color_echo "33" "⚠️ SEEDER_FONT_PATH 不可读取，已回退自动字体探测: $SEEDER_FONT_PATH" >&2
        fi
    fi

    # 2. 系统完整 CJK+ASCII 字体（排除 DroidSansFallback*）
    if sys_font=$(find_system_cjk_ascii_font 2>/dev/null) && [ -n "$sys_font" ] && ! is_blacklisted_font_path "$sys_font"; then
        THUMB_FONT_PATH="$sys_font"
        THUMB_FONT_FAILED="0"
        return 0
    fi

    # 3. XDG 持久字体缓存（单次原子下载，永久复用，绝不写入 $THUMBS_DIR）
    cache_dir=$(font_cache_dir_path 2>/dev/null) || {
        THUMB_FONT_FAILED="1"
        return 1
    }
    cache_font="${cache_dir}/LXGWWenKai-Regular.ttf"
    safe_dir=$(safe_path "$cache_dir")
    safe_cache_font=$(safe_path "$cache_font")

    if [ -f "$safe_cache_font" ] && [ ! -L "$safe_cache_font" ] && [ -r "$safe_cache_font" ] && [ -s "$safe_cache_font" ]; then
        THUMB_FONT_PATH="$cache_font"
        THUMB_FONT_FAILED="0"
        return 0
    fi

    if [ "${THUMB_FONT_FAILED:-0}" = "1" ]; then
        return 1
    fi

    if [ -z "$font_url" ]; then
        THUMB_FONT_FAILED="1"
        return 1
    fi

    if [ -L "$safe_dir" ] || { [ -e "$safe_dir" ] && [ ! -d "$safe_dir" ]; }; then
        THUMB_FONT_FAILED="1"
        progress_ui_clear
        color_echo "33" "⚠️ 字体缓存目录路径异常，已跳过下载: $cache_dir" >&2
        return 1
    fi
    if ! ( umask 077 && mkdir -p -- "$safe_dir" ) 2>/dev/null || [ ! -d "$safe_dir" ] || [ -L "$safe_dir" ]; then
        THUMB_FONT_FAILED="1"
        progress_ui_clear
        color_echo "33" "⚠️ 无法创建字体缓存目录: $cache_dir" >&2
        return 1
    fi
    if [ -L "$safe_cache_font" ] || [ -d "$safe_cache_font" ]; then
        THUMB_FONT_FAILED="1"
        progress_ui_clear
        color_echo "33" "⚠️ 字体缓存文件为符号链接或目录，已拒绝覆盖: $cache_font" >&2
        return 1
    fi

    tmp_font=$(mktemp "${safe_dir}/.LXGWWenKai-Regular.ttf.XXXXXX" 2>/dev/null) || {
        THUMB_FONT_FAILED="1"
        return 1
    }
    register_temp_path "$tmp_font" || { rm -f -- "$tmp_font"; THUMB_FONT_FAILED="1"; return 1; }

    progress_ui_clear
    echo "正在下载持久化中文字体至缓存目录: $cache_dir ..." >&2
    if ! download_file \
        "$font_url" \
        "$tmp_font" || [ ! -s "$tmp_font" ]; then
        remove_temp_path "$tmp_font"
        THUMB_FONT_FAILED="1"
        progress_ui_clear
        color_echo "33" "⚠️ 中文字体下载失败，将使用回退方案" >&2
        return 1
    fi

    chmod 644 -- "$tmp_font" 2>/dev/null || true
    if ! mv -f -- "$tmp_font" "$safe_cache_font" 2>/dev/null || [ ! -s "$safe_cache_font" ]; then
        remove_temp_path "$tmp_font"
        THUMB_FONT_FAILED="1"
        return 1
    fi
    remove_temp_path "$tmp_font"
    THUMB_FONT_PATH="$cache_font"
    THUMB_FONT_FAILED="0"
    return 0
}

# ========================================
# REQ-04 统一 PotPlayer 风格 Header + Logo 渲染引擎
# ========================================

# 原始探测 FFmpeg 是否支持指定滤镜（不受 SEEDER_DISABLE_ASS 文字回退测试钩子影响；无 pipefail SIGPIPE）
ffmpeg_has_raw_filter() {
    local filter_name="$1"
    local filters_out=""

    [ -n "$filter_name" ] || return 1
    command -v ffmpeg &>/dev/null || return 1
    filters_out=$(ffmpeg -nostdin -hide_banner -filters </dev/null 2>/dev/null || true)
    grep -E -- "(^|[[:space:]])${filter_name}([[:space:]]|$)" <<< "$filters_out" >/dev/null 2>&1
}

# 探测 FFmpeg 是否支持指定滤镜（无 pipefail SIGPIPE；支持 SEEDER_DISABLE_ASS=1 强制 Header 文字走 drawtext 回退）
ffmpeg_has_filter() {
    local filter_name="$1"

    [ -n "$filter_name" ] || return 1
    if [ "$filter_name" = "ass" ] && [ "${SEEDER_DISABLE_ASS:-0}" = "1" ]; then
        return 1
    fi
    ffmpeg_has_raw_filter "$filter_name"
}

# 输出内置默认 SeederImproved 矢量 Logo（直接内嵌纯 SVG 源码，仅在单次运行临时沙盒中渲染，绝不写入用户目录）
emit_builtin_logo_svg() {
    cat <<'EOF_SEEDER_BUILTIN_LOGO_SVG'
<?xml version="1.0" encoding="UTF-8"?>
<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 512 512" width="512" height="512" role="img" aria-label="SeederImproved Thumbnail Logo">
  <title>SeederImproved</title>
  <rect x="20.00" y="20.00" width="472.00" height="472.00" rx="98.18" ry="98.18" fill="#0F736B"/>
  <path d="M 157.824 212.553 A 26.432 26.432 0 0 1 197.256 189.539 L 367.321 285.606 A 24.544 24.544 0 0 1 367.321 328.346 L 197.256 424.413 A 26.432 26.432 0 0 1 157.824 401.399 Z" fill="#FFFFFF"/>
  <path d="M 243.964 172.928 A 3.776 3.776 0 0 1 247.740 169.152 L 262.372 169.152 A 3.776 3.776 0 0 1 266.148 172.928 L 266.148 234.760 A 3.776 3.776 0 0 1 262.372 238.536 L 247.740 238.536 A 3.776 3.776 0 0 1 243.964 234.760 Z" fill="#FFFFFF"/>
  <path d="M 254.112 184.256 C 200.304 186.144, 176.704 154.992, 177.648 109.680 C 222.016 110.624, 254.112 138.944, 254.112 184.256 Z" fill="#FFFFFF"/>
  <path d="M 254.112 188.032 C 255.056 128.560, 292.816 92.688, 348.512 93.632 C 348.512 152.160, 311.696 190.864, 254.112 188.032 Z" fill="#FFFFFF"/>
  <path d="M 249.248 255.435 A 7.552 7.552 0 0 1 260.864 255.435 L 306.469 310.304 A 6.608 6.608 0 0 1 301.387 321.136 L 282.432 321.136 A 1.888 1.888 0 0 0 280.544 323.024 L 280.544 458.016 L 229.568 458.016 L 229.568 323.024 A 1.888 1.888 0 0 0 227.680 321.136 L 208.725 321.136 A 6.608 6.608 0 0 1 203.643 310.304 Z" fill="#0F736B"/>
</svg>
EOF_SEEDER_BUILTIN_LOGO_SVG
}

# 纯 POSIX awk（兼容 mawk / gawk / BSD awk）将纯几何 SVG 转为 ASS 矢量脚本（\p4，1/8px 精度）
# 支持 viewBox/width/height、<rect x y width height rx ry fill> 与 <path d="M/L/H/V/C/S/Q/T/A/Z" fill>
# 遇不支持的标签或属性（如 <text>/<filter>/渐变/transform/stroke）直接返回非零，避免部分残缺渲染
# 用法: convert_svg_to_ass <svg_file> <ass_file> [raster_w=512] [raster_h=512]
# 成功返回 0 并向 stdout 输出 "<out_w> <out_h>"
convert_svg_to_ass() {
    local svg_file="$1"
    local ass_file="$2"
    local req_w="${3:-512}"
    local req_h="${4:-512}"
    local dims="" out_w="" out_h=""

    [ -f "$svg_file" ] && [ -r "$svg_file" ] && [ -n "$ass_file" ] || return 1
    [[ "$req_w" =~ ^[1-9][0-9]*$ ]] || req_w="512"
    [[ "$req_h" =~ ^[1-9][0-9]*$ ]] || req_h="512"

    if ! LC_ALL=C awk -v raster_w="$req_w" -v raster_h="$req_h" '
    BEGIN {
        PI = 3.14159265358979323846
        KAPPA = 0.5522847498307936
        P_LEVEL = 4
        P_MULT = 8
        xml = ""
    }
    {
        xml = xml $0 "\n"
    }
    function trim(s) {
        sub(/^[ \t\r\n]+/, "", s)
        sub(/[ \t\r\n]+$/, "", s)
        return s
    }
    function get_attr(tag, name,    s, token, idx, k, val) {
        s = tag
        while (match(s, /[A-Za-z_:][A-Za-z0-9_.:-]*[ \t\r\n]*=[ \t\r\n]*("[^"]*"|\047[^\047]*\047)/)) {
            token = substr(s, RSTART, RLENGTH)
            s = substr(s, RSTART + RLENGTH)
            idx = index(token, "=")
            k = trim(substr(token, 1, idx - 1))
            if (tolower(k) == tolower(name)) {
                val = trim(substr(token, idx + 1))
                return substr(val, 2, length(val) - 2)
            }
        }
        return ""
    }
    function parse_num_unit(s) {
        s = trim(s)
        sub(/px$/, "", s)
        if (s ~ /^[+-]?([0-9]+(\.[0-9]*)?|\.[0-9]+)([eE][+-]?[0-9]+)?$/) {
            return s + 0
        }
        return -1
    }
    function hex_to_ass_bgr(col,    c, r, g, b) {
        c = tolower(trim(col))
        if (c == "" || c == "black") return "&H000000&"
        if (c == "white") return "&HFFFFFF&"
        if (c == "none" || c == "transparent") return "NONE"
        if (c ~ /^#[0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f]$/) {
            r = toupper(substr(c, 2, 2))
            g = toupper(substr(c, 4, 2))
            b = toupper(substr(c, 6, 2))
            return "&H" b g r "&"
        }
        if (c ~ /^#[0-9a-f][0-9a-f][0-9a-f]$/) {
            r = toupper(substr(c, 2, 1)) toupper(substr(c, 2, 1))
            g = toupper(substr(c, 3, 1)) toupper(substr(c, 3, 1))
            b = toupper(substr(c, 4, 1)) toupper(substr(c, 4, 1))
            return "&H" b g r "&"
        }
        return "INVALID"
    }
    function round_int(v) {
        return (v >= 0 ? int(v + 0.5) : -int(-v + 0.5))
    }
    function sx(x) {
        return round_int((x - vb_x) * scale_x * P_MULT)
    }
    function sy(y) {
        return round_int((y - vb_y) * scale_y * P_MULT)
    }
    function abs_val(v) {
        return (v < 0 ? -v : v)
    }
    function vec_angle(ux, uy, vx, vy) {
        return atan2(ux * vy - uy * vx, ux * vx + uy * vy)
    }
    function arc_to_beziers(x1, y1, rx, ry, phi_deg, fa, fs, x2, y2,    out, phi, cphi, sphi, dx2, dy2, x1p, y1p, lam, s_lam, rx2, ry2, x1p2, y1p2, num, den, coef, cxp, cyp, cx, cy, ux, uy, vx, vy, th1, dth, segs, delta, t, k, a1, a2, ca1, sa1, ca2, sa2, p1x, p1y, p2x, p2y, p3x, p3y, X1, Y1, X2, Y2, X3, Y3) {
        out = ""
        if (x1 == x2 && y1 == y2) return ""
        rx = abs_val(rx)
        ry = abs_val(ry)
        if (rx == 0 || ry == 0) {
            return " l " sx(x2) " " sy(y2)
        }
        phi = phi_deg * PI / 180.0
        cphi = cos(phi)
        sphi = sin(phi)
        dx2 = (x1 - x2) / 2.0
        dy2 = (y1 - y2) / 2.0
        x1p = cphi * dx2 + sphi * dy2
        y1p = -sphi * dx2 + cphi * dy2

        lam = (x1p * x1p) / (rx * rx) + (y1p * y1p) / (ry * ry)
        if (lam > 1.0) {
            s_lam = sqrt(lam)
            rx = rx * s_lam
            ry = ry * s_lam
        }

        rx2 = rx * rx
        ry2 = ry * ry
        x1p2 = x1p * x1p
        y1p2 = y1p * y1p

        num = rx2 * ry2 - rx2 * y1p2 - ry2 * x1p2
        den = rx2 * y1p2 + ry2 * x1p2
        if (num < 0) num = 0
        if (den == 0) {
            return " l " sx(x2) " " sy(y2)
        }
        coef = sqrt(num / den)
        if (fa == fs) coef = -coef

        cxp = coef * (rx * y1p / ry)
        cyp = -coef * (ry * x1p / rx)

        cx = cphi * cxp - sphi * cyp + (x1 + x2) / 2.0
        cy = sphi * cxp + cphi * cyp + (y1 + y2) / 2.0

        ux = (x1p - cxp) / rx
        uy = (y1p - cyp) / ry
        vx = (-x1p - cxp) / rx
        vy = (-y1p - cyp) / ry

        th1 = vec_angle(1.0, 0.0, ux, uy)
        dth = vec_angle(ux, uy, vx, vy)
        if (fs == 0 && dth > 0) dth -= 2.0 * PI
        if (fs == 1 && dth < 0) dth += 2.0 * PI

        segs = int(abs_val(dth) / (PI / 2.0))
        if (abs_val(dth) - segs * (PI / 2.0) > 1e-9) segs++
        if (segs < 1) segs = 1

        delta = dth / segs
        t = (4.0 / 3.0) * (sin(delta / 4.0) / cos(delta / 4.0))

        for (k = 0; k < segs; k++) {
            a1 = th1 + k * delta
            a2 = a1 + delta
            ca1 = cos(a1); sa1 = sin(a1)
            ca2 = cos(a2); sa2 = sin(a2)

            p1x = ca1 - t * sa1; p1y = sa1 + t * ca1
            p2x = ca2 + t * sa2; p2y = sa2 - t * ca2
            p3x = ca2;           p3y = sa2

            X1 = cx + cphi * (rx * p1x) - sphi * (ry * p1y)
            Y1 = cy + sphi * (rx * p1x) + cphi * (ry * p1y)
            X2 = cx + cphi * (rx * p2x) - sphi * (ry * p2y)
            Y2 = cy + sphi * (rx * p2x) + cphi * (ry * p2y)
            if (k == segs - 1) {
                X3 = x2; Y3 = y2
            } else {
                X3 = cx + cphi * (rx * p3x) - sphi * (ry * p3y)
                Y3 = cy + sphi * (rx * p3x) + cphi * (ry * p3y)
            }
            out = out " b " sx(X1) " " sy(Y1) " " sx(X2) " " sy(Y2) " " sx(X3) " " sy(Y3)
        }
        return out
    }
    function skip_sep(str, pos, len,    ch) {
        while (pos <= len) {
            ch = substr(str, pos, 1)
            if (ch == " " || ch == "\t" || ch == "\r" || ch == "\n" || ch == ",") {
                pos++
            } else {
                break
            }
        }
        return pos
    }
    function read_number(str, pos, len,    sub_s) {
        pos = skip_sep(str, pos, len)
        if (pos > len) return -1
        sub_s = substr(str, pos)
        if (match(sub_s, /^[+-]?([0-9]+(\.[0-9]*)?|\.[0-9]+)([eE][+-]?[0-9]+)?/)) {
            parsed_num = substr(sub_s, 1, RLENGTH) + 0
            return pos + RLENGTH
        }
        return -1
    }
    function read_flag(str, pos, len,    ch) {
        pos = skip_sep(str, pos, len)
        if (pos > len) return -1
        ch = substr(str, pos, 1)
        if (ch == "0" || ch == "1") {
            parsed_flag = ch + 0
            return pos + 1
        }
        return -1
    }
    function convert_path_d(d,    len, pos, ch, cmd, ucmd, rel, cx, cy, start_x, start_y, prev_cmd, cpx, cpy, x1, y1, x2, y2, x, y, rx, ry, rot, fa, fs, out, q1x, q1y, c1x, c1y, c2x, c2y) {
        len = length(d)
        pos = 1
        cmd = ""
        prev_cmd = ""
        cx = 0; cy = 0
        start_x = 0; start_y = 0
        cpx = 0; cpy = 0
        out = ""

        while (1) {
            pos = skip_sep(d, pos, len)
            if (pos > len) break
            ch = substr(d, pos, 1)
            if (ch ~ /^[MmLlHhVvCcSsQqTtAaZz]$/) {
                cmd = ch
                pos++
            } else if (cmd == "") {
                return "ERR"
            }

            if (cmd == "Z" || cmd == "z") {
                if (cx != start_x || cy != start_y) {
                    out = out " l " sx(start_x) " " sy(start_y)
                }
                cx = start_x; cy = start_y
                cpx = cx; cpy = cy
                prev_cmd = cmd
                cmd = ""
                continue
            }

            rel = (cmd ~ /^[a-z]$/)
            ucmd = toupper(cmd)

            if (ucmd == "M") {
                pos = read_number(d, pos, len); if (pos < 0) return "ERR"; x = parsed_num
                pos = read_number(d, pos, len); if (pos < 0) return "ERR"; y = parsed_num
                if (rel) { x += cx; y += cy }
                cx = x; cy = y
                start_x = x; start_y = y
                cpx = cx; cpy = cy
                out = out (out == "" ? "" : " ") "m " sx(cx) " " sy(cy)
                prev_cmd = cmd
                cmd = (rel ? "l" : "L")
            } else if (ucmd == "L") {
                pos = read_number(d, pos, len); if (pos < 0) return "ERR"; x = parsed_num
                pos = read_number(d, pos, len); if (pos < 0) return "ERR"; y = parsed_num
                if (rel) { x += cx; y += cy }
                cx = x; cy = y
                cpx = cx; cpy = cy
                out = out " l " sx(cx) " " sy(cy)
                prev_cmd = cmd
            } else if (ucmd == "H") {
                pos = read_number(d, pos, len); if (pos < 0) return "ERR"; x = parsed_num
                if (rel) x += cx
                cx = x
                cpx = cx; cpy = cy
                out = out " l " sx(cx) " " sy(cy)
                prev_cmd = cmd
            } else if (ucmd == "V") {
                pos = read_number(d, pos, len); if (pos < 0) return "ERR"; y = parsed_num
                if (rel) y += cy
                cy = y
                cpx = cx; cpy = cy
                out = out " l " sx(cx) " " sy(cy)
                prev_cmd = cmd
            } else if (ucmd == "C") {
                pos = read_number(d, pos, len); if (pos < 0) return "ERR"; x1 = parsed_num
                pos = read_number(d, pos, len); if (pos < 0) return "ERR"; y1 = parsed_num
                pos = read_number(d, pos, len); if (pos < 0) return "ERR"; x2 = parsed_num
                pos = read_number(d, pos, len); if (pos < 0) return "ERR"; y2 = parsed_num
                pos = read_number(d, pos, len); if (pos < 0) return "ERR"; x = parsed_num
                pos = read_number(d, pos, len); if (pos < 0) return "ERR"; y = parsed_num
                if (rel) { x1 += cx; y1 += cy; x2 += cx; y2 += cy; x += cx; y += cy }
                out = out " b " sx(x1) " " sy(y1) " " sx(x2) " " sy(y2) " " sx(x) " " sy(y)
                cpx = x2; cpy = y2
                cx = x; cy = y
                prev_cmd = cmd
            } else if (ucmd == "S") {
                if (prev_cmd ~ /^[CcSs]$/) {
                    x1 = 2 * cx - cpx; y1 = 2 * cy - cpy
                } else {
                    x1 = cx; y1 = cy
                }
                pos = read_number(d, pos, len); if (pos < 0) return "ERR"; x2 = parsed_num
                pos = read_number(d, pos, len); if (pos < 0) return "ERR"; y2 = parsed_num
                pos = read_number(d, pos, len); if (pos < 0) return "ERR"; x = parsed_num
                pos = read_number(d, pos, len); if (pos < 0) return "ERR"; y = parsed_num
                if (rel) { x2 += cx; y2 += cy; x += cx; y += cy }
                out = out " b " sx(x1) " " sy(y1) " " sx(x2) " " sy(y2) " " sx(x) " " sy(y)
                cpx = x2; cpy = y2
                cx = x; cy = y
                prev_cmd = cmd
            } else if (ucmd == "Q") {
                pos = read_number(d, pos, len); if (pos < 0) return "ERR"; q1x = parsed_num
                pos = read_number(d, pos, len); if (pos < 0) return "ERR"; q1y = parsed_num
                pos = read_number(d, pos, len); if (pos < 0) return "ERR"; x = parsed_num
                pos = read_number(d, pos, len); if (pos < 0) return "ERR"; y = parsed_num
                if (rel) { q1x += cx; q1y += cy; x += cx; y += cy }
                c1x = cx + (2.0 / 3.0) * (q1x - cx)
                c1y = cy + (2.0 / 3.0) * (q1y - cy)
                c2x = x  + (2.0 / 3.0) * (q1x - x)
                c2y = y  + (2.0 / 3.0) * (q1y - y)
                out = out " b " sx(c1x) " " sy(c1y) " " sx(c2x) " " sy(c2y) " " sx(x) " " sy(y)
                cpx = q1x; cpy = q1y
                cx = x; cy = y
                prev_cmd = cmd
            } else if (ucmd == "T") {
                if (prev_cmd ~ /^[QqTt]$/) {
                    q1x = 2 * cx - cpx; q1y = 2 * cy - cpy
                } else {
                    q1x = cx; q1y = cy
                }
                pos = read_number(d, pos, len); if (pos < 0) return "ERR"; x = parsed_num
                pos = read_number(d, pos, len); if (pos < 0) return "ERR"; y = parsed_num
                if (rel) { x += cx; y += cy }
                c1x = cx + (2.0 / 3.0) * (q1x - cx)
                c1y = cy + (2.0 / 3.0) * (q1y - cy)
                c2x = x  + (2.0 / 3.0) * (q1x - x)
                c2y = y  + (2.0 / 3.0) * (q1y - y)
                out = out " b " sx(c1x) " " sy(c1y) " " sx(c2x) " " sy(c2y) " " sx(x) " " sy(y)
                cpx = q1x; cpy = q1y
                cx = x; cy = y
                prev_cmd = cmd
            } else if (ucmd == "A") {
                pos = read_number(d, pos, len); if (pos < 0) return "ERR"; rx = parsed_num
                pos = read_number(d, pos, len); if (pos < 0) return "ERR"; ry = parsed_num
                pos = read_number(d, pos, len); if (pos < 0) return "ERR"; rot = parsed_num
                pos = read_flag(d, pos, len);   if (pos < 0) return "ERR"; fa = parsed_flag
                pos = read_flag(d, pos, len);   if (pos < 0) return "ERR"; fs = parsed_flag
                pos = read_number(d, pos, len); if (pos < 0) return "ERR"; x = parsed_num
                pos = read_number(d, pos, len); if (pos < 0) return "ERR"; y = parsed_num
                if (rel) { x += cx; y += cy }
                out = out arc_to_beziers(cx, cy, rx, ry, rot, fa, fs, x, y)
                cx = x; cy = y
                cpx = cx; cpy = cy
                prev_cmd = cmd
            } else {
                return "ERR"
            }
        }
        return out
    }
    function convert_rect(tag,    x_s, y_s, x, y, w, h, rx_s, ry_s, rx, ry, x1, y1, kx, ky) {
        x_s = get_attr(tag, "x"); x = (x_s == "" ? 0 : parse_num_unit(x_s))
        y_s = get_attr(tag, "y"); y = (y_s == "" ? 0 : parse_num_unit(y_s))
        w = parse_num_unit(get_attr(tag, "width"))
        h = parse_num_unit(get_attr(tag, "height"))
        if (w <= 0 || h <= 0) return "ERR"
        rx_s = get_attr(tag, "rx")
        ry_s = get_attr(tag, "ry")
        if (rx_s == "" && ry_s == "") {
            rx = 0; ry = 0
        } else if (rx_s != "" && ry_s == "") {
            rx = parse_num_unit(rx_s); ry = rx
        } else if (rx_s == "" && ry_s != "") {
            ry = parse_num_unit(ry_s); rx = ry
        } else {
            rx = parse_num_unit(rx_s); ry = parse_num_unit(ry_s)
        }
        if (rx < 0 || ry < 0) return "ERR"
        if (rx > w / 2.0) rx = w / 2.0
        if (ry > h / 2.0) ry = h / 2.0
        x1 = x + w; y1 = y + h
        if (rx == 0 || ry == 0) {
            return "m " sx(x) " " sy(y) " l " sx(x1) " " sy(y) " l " sx(x1) " " sy(y1) " l " sx(x) " " sy(y1) " l " sx(x) " " sy(y)
        }
        kx = rx * KAPPA
        ky = ry * KAPPA
        return "m " sx(x + rx) " " sy(y) \
            " l " sx(x1 - rx) " " sy(y) \
            " b " sx(x1 - rx + kx) " " sy(y) " " sx(x1) " " sy(y + ry - ky) " " sx(x1) " " sy(y + ry) \
            " l " sx(x1) " " sy(y1 - ry) \
            " b " sx(x1) " " sy(y1 - ry + ky) " " sx(x1 - rx + kx) " " sy(y1) " " sx(x1 - rx) " " sy(y1) \
            " l " sx(x + rx) " " sy(y1) \
            " b " sx(x + rx - kx) " " sy(y1) " " sx(x) " " sy(y1 - ry + ky) " " sx(x) " " sy(y1 - ry) \
            " l " sx(x) " " sy(y + ry) \
            " b " sx(x) " " sy(y + ry - ky) " " sx(x + rx - kx) " " sy(y) " " sx(x + rx) " " sy(y)
    }
    END {
        while (match(xml, /<!--/)) {
            cstart = RSTART
            rest = substr(xml, cstart + 4)
            cend = index(rest, "-->")
            if (cend == 0) exit 1
            xml = substr(xml, 1, cstart - 1) substr(rest, cend + 3)
        }

        has_svg = 0
        shape_count = 0
        s = xml
        while (match(s, /<[^>]+>/)) {
            tag = substr(s, RSTART, RLENGTH)
            s = substr(s, RSTART + RLENGTH)
            if (substr(tag, 1, 2) == "<?" || substr(tag, 1, 2) == "<!") continue
            if (substr(tag, 1, 2) == "</") continue

            inner = substr(tag, 2, length(tag) - 2)
            if (!match(inner, /^[ \t\r\n]*[A-Za-z_][A-Za-z0-9_.:-]*/)) exit 1
            tname = tolower(trim(substr(inner, RSTART, RLENGTH)))

            if (tname == "svg") {
                has_svg = 1
                vb = get_attr(tag, "viewBox")
                if (vb != "") {
                    gsub(/,/, " ", vb)
                    n_vb = split(trim(vb), vba, /[ \t\r\n]+/)
                    if (n_vb != 4) exit 1
                    vb_x = vba[1] + 0; vb_y = vba[2] + 0
                    vb_w = vba[3] + 0; vb_h = vba[4] + 0
                } else {
                    vb_x = 0; vb_y = 0
                    vb_w = parse_num_unit(get_attr(tag, "width"))
                    vb_h = parse_num_unit(get_attr(tag, "height"))
                }
                if (vb_w <= 0 || vb_h <= 0) exit 1
                sx_fit = raster_w / vb_w
                sy_fit = raster_h / vb_h
                fit_s = (sx_fit < sy_fit ? sx_fit : sy_fit)
                out_w = round_int(vb_w * fit_s)
                out_h = round_int(vb_h * fit_s)
                if (out_w < 2) out_w = 2
                if (out_h < 2) out_h = 2
                scale_x = out_w / vb_w
                scale_y = out_h / vb_h
                continue
            }
            if (tname == "title" || tname == "desc" || tname == "metadata") {
                continue
            }
            if (tname != "rect" && tname != "path") {
                exit 1
            }
            if (!has_svg) exit 1

            if (get_attr(tag, "transform") != "") exit 1
            if (get_attr(tag, "style") != "") exit 1
            if (get_attr(tag, "filter") != "") exit 1
            if (get_attr(tag, "clip-path") != "") exit 1
            if (get_attr(tag, "mask") != "") exit 1
            if (tolower(trim(get_attr(tag, "fill-rule"))) == "evenodd") exit 1
            if (get_attr(tag, "opacity") != "" && (get_attr(tag, "opacity") + 0) != 1) exit 1
            if (get_attr(tag, "fill-opacity") != "" && (get_attr(tag, "fill-opacity") + 0) != 1) exit 1
            st = tolower(trim(get_attr(tag, "stroke")))
            if (st != "" && st != "none") exit 1

            fill_col = hex_to_ass_bgr(get_attr(tag, "fill"))
            if (fill_col == "INVALID") exit 1
            if (fill_col == "NONE") continue

            if (tname == "rect") {
                draw = convert_rect(tag)
            } else {
                d_val = get_attr(tag, "d")
                if (d_val == "") exit 1
                draw = convert_path_d(d_val)
            }
            if (draw == "ERR" || draw == "") exit 1
            shape_count++
            shape_col[shape_count] = fill_col
            shape_draw[shape_count] = draw
        }

        if (!has_svg || shape_count == 0) exit 1

        printf "[Script Info]\n"
        printf "ScriptType: v4.00+\n"
        printf "PlayResX: %d\n", out_w
        printf "PlayResY: %d\n", out_h
        printf "ScaledBorderAndShadow: yes\n\n"
        printf "[V4+ Styles]\n"
        printf "Format: Name, Fontname, Fontsize, PrimaryColour, SecondaryColour, OutlineColour, BackColour, Bold, Italic, Underline, StrikeOut, ScaleX, ScaleY, Spacing, Angle, BorderStyle, Outline, Shadow, Alignment, MarginL, MarginR, MarginV, Encoding\n"
        printf "Style: V,Sans,20,&H00FFFFFF,&H00FFFFFF,&H00000000,&H00000000,0,0,0,0,100,100,0,0,1,0,0,7,0,0,0,1\n\n"
        printf "[Events]\n"
        printf "Format: Layer, Start, End, Style, Name, MarginL, MarginR, MarginV, Effect, Text\n"
        for (i = 1; i <= shape_count; i++) {
            printf "Dialogue: %d,0:00:00.00,0:00:01.00,V,,0,0,0,,{\\an7\\pos(0,0)\\bord0\\shad0\\1c%s\\p%d}%s{\\p0}\n", i - 1, shape_col[i], P_LEVEL, shape_draw[i]
        }
    }' "$svg_file" > "$ass_file" 2>/dev/null; then
        rm -f -- "$ass_file"
        return 1
    fi

    dims=$(LC_ALL=C awk '
        /^PlayResX:[[:space:]]*[0-9]+/ { sub(/^PlayResX:[[:space:]]*/, ""); x = $1 }
        /^PlayResY:[[:space:]]*[0-9]+/ { sub(/^PlayResY:[[:space:]]*/, ""); y = $1 }
        END { if (x > 0 && y > 0) printf "%d %d\n", x, y }
    ' "$ass_file" 2>/dev/null || true)
    read -r out_w out_h <<< "$dims"
    if ! [[ "$out_w" =~ ^[1-9][0-9]*$ ]] || ! [[ "$out_h" =~ ^[1-9][0-9]*$ ]]; then
        rm -f -- "$ass_file"
        return 1
    fi
    printf '%s %s\n' "$out_w" "$out_h"
    return 0
}

# 两级纯矢量 SVG 光栅化至透明 RGBA PNG（严格在隔离沙盒 work_dir 内执行，不写入任何用户持久目录）
# Tier 1: rsvg-convert / inkscape / magick / convert(ImageMagick) / cairosvg
# Tier 2: 纯 POSIX awk + FFmpeg libass \p4 矢量直渲（零新增强制依赖，支持 alpha=1 + geq 反预乘输出纯正透明底 RGBA）
# 参数: <work_dir> <svg_rel> <png_rel> <raster_w> <raster_h> <is_builtin:0|1> <orig_label>
render_svg_to_png() {
    local work_dir="$1"
    local svg_rel="$2"
    local png_rel="$3"
    local raster_w="${4:-512}"
    local raster_h="${5:-512}"
    local is_builtin="${6:-0}"
    local orig_label="${7:-$svg_rel}"
    local raster_ok=0 had_ext_tool=0 convert_ver=""
    local ass_dims="" ass_w="" ass_h="" ass_vf=""
    local dim_out="" lw="" lh="" cfg_hint=""

    # Tier 1: 优先调用宿主机已安装的外部 SVG 光栅化器
    if command -v rsvg-convert &>/dev/null; then
        had_ext_tool=1
        if (CDPATH='' cd -- "$work_dir" && \
            rsvg-convert -w "$raster_w" -h "$raster_h" -a -f png -o "$png_rel" "$svg_rel" </dev/null 2>/dev/null) && \
            [ -s "$work_dir/$png_rel" ]; then
            raster_ok=1
        fi
    fi
    if [ "$raster_ok" = "0" ] && command -v inkscape &>/dev/null; then
        had_ext_tool=1
        local ink_w="$raster_w"
        if [ "$is_builtin" = "1" ] && (( 10#$raster_h < 10#$ink_w )); then
            ink_w="$raster_h"
        fi
        if (CDPATH='' cd -- "$work_dir" && \
            inkscape "$svg_rel" --export-type=png --export-filename="$png_rel" -w "$ink_w" </dev/null 2>/dev/null) && \
            [ -s "$work_dir/$png_rel" ]; then
            raster_ok=1
        fi
    fi
    if [ "$raster_ok" = "0" ] && command -v magick &>/dev/null; then
        had_ext_tool=1
        if (CDPATH='' cd -- "$work_dir" && \
            magick -background none "$svg_rel" -resize "${raster_w}x${raster_h}>" "$png_rel" </dev/null 2>/dev/null) && \
            [ -s "$work_dir/$png_rel" ]; then
            raster_ok=1
        fi
    fi
    if [ "$raster_ok" = "0" ] && command -v convert &>/dev/null; then
        convert_ver=$(convert -version </dev/null 2>/dev/null || true)
        if grep -qi 'ImageMagick' <<< "$convert_ver" 2>/dev/null; then
            had_ext_tool=1
            if (CDPATH='' cd -- "$work_dir" && \
                convert -background none "$svg_rel" -resize "${raster_w}x${raster_h}>" "$png_rel" </dev/null 2>/dev/null) && \
                [ -s "$work_dir/$png_rel" ]; then
                raster_ok=1
            fi
        fi
    fi
    if [ "$raster_ok" = "0" ] && command -v cairosvg &>/dev/null; then
        had_ext_tool=1
        if (CDPATH='' cd -- "$work_dir" && \
            cairosvg "$svg_rel" -o "$png_rel" --output-width "$raster_w" --output-height "$raster_h" </dev/null 2>/dev/null) && \
            [ -s "$work_dir/$png_rel" ]; then
            raster_ok=1
        fi
    fi

    # 校验 Tier 1 产物可解码性（若外部工具产出损坏文件，允许继续尝试 Tier 2）
    if [ "$raster_ok" = "1" ]; then
        dim_out=$(CDPATH='' cd -- "$work_dir" && \
            ffprobe -v error -select_streams v:0 -show_entries stream=width,height \
                -of default=noprint_wrappers=1:nokey=1 "$png_rel" </dev/null 2>/dev/null || true)
        lw=$(LC_ALL=C awk 'NR==1 { gsub(/[,[:space:]]/, "", $0); print }' <<< "$dim_out")
        lh=$(LC_ALL=C awk 'NR==2 { gsub(/[,[:space:]]/, "", $0); print }' <<< "$dim_out")
        if ! [[ "$lw" =~ ^[1-9][0-9]*$ ]] || ! [[ "$lh" =~ ^[1-9][0-9]*$ ]]; then
            rm -f -- "$work_dir/$png_rel"
            raster_ok=0
        fi
    fi

    # Tier 2: 纯 POSIX awk + FFmpeg libass \p4 矢量直渲（零额外依赖；独立于 SEEDER_DISABLE_ASS 文字钩子，另支持 SEEDER_DISABLE_ASS_SVG=1 测无 ass 降级）
    if [ "$raster_ok" = "0" ] && [ "${SEEDER_DISABLE_ASS_SVG:-0}" != "1" ] && ffmpeg_has_raw_filter "ass"; then
        if ass_dims=$(convert_svg_to_ass "$work_dir/$svg_rel" "$work_dir/builtin_logo.ass" "$raster_w" "$raster_h") && \
            [ -s "$work_dir/builtin_logo.ass" ]; then
            read -r ass_w ass_h <<< "$ass_dims"
            if [[ "$ass_w" =~ ^[1-9][0-9]*$ ]] && [[ "$ass_h" =~ ^[1-9][0-9]*$ ]]; then
                if ffmpeg_has_raw_filter "geq"; then
                    ass_vf="ass=builtin_logo.ass:alpha=1,format=rgba,geq=r='if(gt(alpha(X,Y),0),min(255,round(r(X,Y)*255/alpha(X,Y))),0)':g='if(gt(alpha(X,Y),0),min(255,round(g(X,Y)*255/alpha(X,Y))),0)':b='if(gt(alpha(X,Y),0),min(255,round(b(X,Y)*255/alpha(X,Y))),0)':a='alpha(X,Y)'"
                else
                    ass_vf="ass=builtin_logo.ass:alpha=1,format=rgba"
                fi
                if (CDPATH='' cd -- "$work_dir" && \
                    ffmpeg -nostdin -loglevel error -y \
                        -f lavfi -i "color=c=black@0.0:s=${ass_w}x${ass_h}:d=1,format=rgba" \
                        -vf "$ass_vf" -frames:v 1 -update 1 "$png_rel" </dev/null 2>/dev/null) && \
                    [ -s "$work_dir/$png_rel" ]; then
                    dim_out=$(CDPATH='' cd -- "$work_dir" && \
                        ffprobe -v error -select_streams v:0 -show_entries stream=width,height \
                            -of default=noprint_wrappers=1:nokey=1 "$png_rel" </dev/null 2>/dev/null || true)
                    lw=$(LC_ALL=C awk 'NR==1 { gsub(/[,[:space:]]/, "", $0); print }' <<< "$dim_out")
                    lh=$(LC_ALL=C awk 'NR==2 { gsub(/[,[:space:]]/, "", $0); print }' <<< "$dim_out")
                    if [[ "$lw" =~ ^[1-9][0-9]*$ ]] && [[ "$lh" =~ ^[1-9][0-9]*$ ]]; then
                        raster_ok=1
                    else
                        rm -f -- "$work_dir/$png_rel"
                    fi
                fi
            fi
        fi
    fi

    # Tier 3: 均不可用时告警并优雅降级无 Logo 宽文本布局
    if [ "$raster_ok" = "0" ]; then
        if [ "$is_builtin" = "1" ]; then
            color_echo "33" "⚠️ 当前 FFmpeg 缺少 libass 且未安装外部 SVG 光栅化器（rsvg-convert/inkscape/magick/cairosvg），内置矢量 Logo 已降级为无 Logo 模式"
        elif [ "$had_ext_tool" = "0" ]; then
            cfg_hint=$(config_dir_path 2>/dev/null || printf '~/.config/seeder_improved')
            color_echo "33" "⚠️ 未安装外部 SVG 光栅化工具（rsvg-convert/inkscape/magick/cairosvg）且该 SVG 含内置矢量引擎暂不支持的特性，建议转为 PNG 或放入 ${cfg_hint}/logo.png；已降级为无 Logo 模式"
        else
            color_echo "33" "⚠️ SVG Logo 转换失败，已降级为无 Logo 模式: $orig_label"
        fi
        return 1
    fi

    return 0
}

# 按优先级解析当前生效 Logo：--no-logo / LOGO_PATH=none > --logo > SEEDER_LOGO_PATH > LOGO_PATH > 用户自放 ~/.config/seeder_improved/logo.png > 默认内置矢量 Logo (builtin:svg)
# 返回: 0 并输出待加载路径或 builtin:svg；1 表示显式禁用（静默降级无告警）
resolve_effective_logo() {
    local cand="" lower_cand="" cfg_dir="" default_logo=""

    if [ "${NO_LOGO:-0}" = "1" ]; then
        return 1
    fi
    if [ -n "${CLI_LOGO_PATH:-}" ]; then
        lower_cand=$(to_lower "$CLI_LOGO_PATH")
        [ "$lower_cand" = "none" ] && return 1
        if [ "$lower_cand" = "builtin" ] || [ "$lower_cand" = "builtin:svg" ]; then
            printf 'builtin:svg\n'
            return 0
        fi
        if [ -e "$CLI_LOGO_PATH" ] || [ -L "$CLI_LOGO_PATH" ]; then
            cand="$CLI_LOGO_PATH"
        else
            cand=$(expand_tilde_path "$CLI_LOGO_PATH")
        fi
        printf '%s\n' "$cand"
        return 0
    fi
    if [ -n "${SEEDER_LOGO_PATH:-}" ]; then
        lower_cand=$(to_lower "$SEEDER_LOGO_PATH")
        [ "$lower_cand" = "none" ] && return 1
        if [ "$lower_cand" = "builtin" ] || [ "$lower_cand" = "builtin:svg" ]; then
            printf 'builtin:svg\n'
            return 0
        fi
        if [ -e "$SEEDER_LOGO_PATH" ] || [ -L "$SEEDER_LOGO_PATH" ]; then
            cand="$SEEDER_LOGO_PATH"
        else
            cand=$(expand_tilde_path "$SEEDER_LOGO_PATH")
        fi
        printf '%s\n' "$cand"
        return 0
    fi
    if [ -n "${LOGO_PATH:-}" ]; then
        lower_cand=$(to_lower "$LOGO_PATH")
        [ "$lower_cand" = "none" ] && return 1
        if [ "$lower_cand" = "builtin" ] || [ "$lower_cand" = "builtin:svg" ]; then
            printf 'builtin:svg\n'
            return 0
        fi
        if [ -e "$LOGO_PATH" ] || [ -L "$LOGO_PATH" ]; then
            cand="$LOGO_PATH"
        else
            cand=$(expand_tilde_path "$LOGO_PATH")
        fi
        printf '%s\n' "$cand"
        return 0
    fi

    # 若用户自行放置了 ~/.config/seeder_improved/logo.png，优先采用（脚本自身绝不创建该目录或写入该文件）
    cfg_dir=$(config_dir_path 2>/dev/null || true)
    if [ -n "$cfg_dir" ]; then
        default_logo="${cfg_dir}/logo.png"
        if [ -e "$default_logo" ] || [ -L "$default_logo" ]; then
            printf '%s\n' "$default_logo"
            return 0
        fi
    fi

    # 默认启用内置 SVG 矢量 Logo（仅在临时沙盒渲染，零持久化落盘）
    printf 'builtin:svg\n'
    return 0
}

# 校验并转换 Logo 为纯净 RGBA PNG 至 output_png（全沙盒隔离免疫路径特殊字符；支持 builtin:svg 零落盘渲染；失败时告警降级返回 1）
prepare_logo_png() {
    local logo_path="$1"
    local output_png="$2"
    local target_w="${3:-512}"
    local target_h="${4:-512}"
    local safe_logo="" base_name="" ext="" lower_ext="" safe_ext="img"
    local logo_work="" raster_w=512 raster_h=512
    local dim_out="" lw="" lh=""

    [ -n "$logo_path" ] && [ -n "$output_png" ] || return 1

    if [[ "$target_w" =~ ^[1-9][0-9]*$ ]] && (( 10#$target_w > raster_w )); then
        raster_w=$(( 10#$target_w ))
    fi
    if [[ "$target_h" =~ ^[1-9][0-9]*$ ]] && (( 10#$target_h > raster_h )); then
        raster_h=$(( 10#$target_h ))
    fi

    if [ "$logo_path" = "builtin:svg" ]; then
        logo_work=$(mktemp -d) || return 1
        logo_work=$(normalize_path "$logo_work") || { rm -rf -- "$logo_work"; return 1; }
        register_temp_path "$logo_work" || { rm -rf -- "$logo_work"; return 1; }

        if ! emit_builtin_logo_svg > "$logo_work/builtin_logo.svg" || [ ! -s "$logo_work/builtin_logo.svg" ]; then
            remove_temp_path "$logo_work"
            color_echo "33" "⚠️ 内置矢量 Logo 初始化失败，已降级为无 Logo 模式"
            return 1
        fi

        if ! render_svg_to_png "$logo_work" "builtin_logo.svg" "logo_conv.png" "$raster_w" "$raster_h" "1" "builtin:svg"; then
            remove_temp_path "$logo_work"
            return 1
        fi

        if ! cp -- "$logo_work/logo_conv.png" "$output_png" 2>/dev/null || [ ! -s "$output_png" ]; then
            remove_temp_path "$logo_work"
            color_echo "33" "⚠️ 内置矢量 Logo 写入临时文件失败，已降级为无 Logo 模式"
            return 1
        fi

        remove_temp_path "$logo_work"
        return 0
    fi

    safe_logo=$(safe_path "$logo_path")
    if [ ! -f "$safe_logo" ] || [ ! -r "$safe_logo" ] || [ ! -s "$safe_logo" ]; then
        color_echo "33" "⚠️ Logo 无效或无法读取，已降级为无 Logo 模式: $logo_path"
        return 1
    fi

    base_name=$(basename -- "$safe_logo")
    case "$base_name" in
        *.*) ext="${base_name##*.}" ;;
        *) ext="" ;;
    esac
    lower_ext=$(to_lower "$ext")
    case "$lower_ext" in
        png|jpg|jpeg|webp|bmp|gif|tif|tiff|svg) safe_ext="$lower_ext" ;;
        *) safe_ext="img" ;;
    esac

    logo_work=$(mktemp -d) || return 1
    logo_work=$(normalize_path "$logo_work") || { rm -rf -- "$logo_work"; return 1; }
    register_temp_path "$logo_work" || { rm -rf -- "$logo_work"; return 1; }

    # 先以纯 ASCII 文件名拷贝入沙盒，彻底规避 %02d/:/'/空格/方括号 被 FFmpeg image2 误解析（BUG-024）
    if ! cp -- "$safe_logo" "$logo_work/logo_raw.${safe_ext}" 2>/dev/null || [ ! -s "$logo_work/logo_raw.${safe_ext}" ]; then
        remove_temp_path "$logo_work"
        color_echo "33" "⚠️ 无法读取 Logo 文件，已降级为无 Logo 模式: $logo_path"
        return 1
    fi

    if [ "$safe_ext" = "svg" ]; then
        if ! render_svg_to_png "$logo_work" "logo_raw.svg" "logo_conv.png" "$raster_w" "$raster_h" "0" "$logo_path"; then
            remove_temp_path "$logo_work"
            return 1
        fi
    else
        # 校验 ffprobe 可解码且具备有效正整数宽高，并用 ffmpeg 规范转为 PNG（保留透明通道）
        dim_out=$(CDPATH='' cd -- "$logo_work" && \
            ffprobe -v error -select_streams v:0 -show_entries stream=width,height \
                -of default=noprint_wrappers=1:nokey=1 "logo_raw.${safe_ext}" </dev/null 2>/dev/null || true)
        lw=$(LC_ALL=C awk 'NR==1 { gsub(/[,[:space:]]/, "", $0); print }' <<< "$dim_out")
        lh=$(LC_ALL=C awk 'NR==2 { gsub(/[,[:space:]]/, "", $0); print }' <<< "$dim_out")
        if ! [[ "$lw" =~ ^[1-9][0-9]*$ ]] || ! [[ "$lh" =~ ^[1-9][0-9]*$ ]]; then
            remove_temp_path "$logo_work"
            color_echo "33" "⚠️ Logo 无效或无法解码，已降级为无 Logo 模式: $logo_path"
            return 1
        fi

        if ! (CDPATH='' cd -- "$logo_work" && \
            ffmpeg -nostdin -loglevel error -y -i "logo_raw.${safe_ext}" \
                -frames:v 1 -update 1 "logo_conv.png" </dev/null) || \
            [ ! -s "$logo_work/logo_conv.png" ]; then
            remove_temp_path "$logo_work"
            color_echo "33" "⚠️ Logo 解码失败，已降级为无 Logo 模式: $logo_path"
            return 1
        fi
    fi

    if ! cp -- "$logo_work/logo_conv.png" "$output_png" 2>/dev/null || [ ! -s "$output_png" ]; then
        remove_temp_path "$logo_work"
        color_echo "33" "⚠️ Logo 写入临时文件失败，已降级为无 Logo 模式: $logo_path"
        return 1
    fi

    remove_temp_path "$logo_work"
    return 0
}

# ASS 文本严格转义：'\' -> '\'+U+200B 防 \N/\n/\h 触发控制码；'{'/' }' -> 全角 '｛'/'｝' 防吞噬覆盖标签
# 通过 stdin 传入，彻底避免 awk -v 对反斜杠的二次转义
escape_ass_text() {
    local input="$1"
    printf '%s' "$input" | LC_ALL=C awk '
    function replace_all(str, pat, rep,    res, pos, plen) {
        res = ""
        plen = length(pat)
        while ((pos = index(str, pat)) > 0) {
            res = res substr(str, 1, pos - 1) rep
            str = substr(str, pos + plen)
        }
        return res str
    }
    {
        buf = (NR == 1 ? $0 : buf " " $0)
    }
    END {
        gsub(/\r/, "", buf)
        buf = replace_all(buf, "\\", "\\\342\200\213")
        buf = replace_all(buf, "{", "\357\275\233")
        buf = replace_all(buf, "}", "\357\275\235")
        printf "%s", buf
    }'
}

# 纯 awk CJK 感知折行与截断（ASCII 0.56*font_px，多字节 UTF-8 1.02*font_px；严格按 UTF-8 完整字符步进不截断半字）
# stdin 格式: wrap_flag<TAB>label<TAB>value（wrap_flag=2 最多折 2 行，1 为单行；超出加 "..."）
# stdout 格式: label<TAB>text（折行第 2 行 label 为空）
wrap_header_lines() {
    local font_px="$1"
    local max_text_px="$2"

    LC_ALL=C awk -F '\t' -v fpx="$font_px" -v maxw="$max_text_px" '
    BEGIN {
        for (b = 0; b < 256; b++) {
            ord[sprintf("%c", b)] = b
        }
        ascii_w = 0.56 * fpx
        mb_w = 1.02 * fpx
        ellipsis_w = 1.80 * fpx
        if (maxw < fpx * 4) {
            maxw = fpx * 4
        }
    }
    function utf8_char_len(str, pos,    c) {
        c = ord[substr(str, pos, 1)]
        if (c < 128) return 1
        if (c >= 240) return 4
        if (c >= 224) return 3
        if (c >= 192) return 2
        return 1
    }
    function char_width(clen) {
        return (clen == 1 ? ascii_w : mb_w)
    }
    function text_width(str,    i, n, clen, w) {
        w = 0
        i = 1
        n = length(str)
        while (i <= n) {
            clen = utf8_char_len(str, i)
            if (i + clen - 1 > n) clen = n - i + 1
            w += char_width(clen)
            i += clen
        }
        return w
    }
    function take_prefix(str, budget,    i, n, clen, cw, acc, out) {
        acc = 0
        out = ""
        i = 1
        n = length(str)
        while (i <= n) {
            clen = utf8_char_len(str, i)
            if (i + clen - 1 > n) clen = n - i + 1
            cw = char_width(clen)
            if (acc + cw > budget) {
                break
            }
            out = out substr(str, i, clen)
            acc += cw
            i += clen
        }
        taken_end = i
        return out
    }
    function truncate_ellipsis(str, budget,    avail, part) {
        if (text_width(str) <= budget) {
            return str
        }
        avail = budget - ellipsis_w
        if (avail <= 0) {
            return "..."
        }
        part = take_prefix(str, avail)
        return part "..."
    }
    {
        wrap_flag = $1 + 0
        label = $2
        val = $3
        if (NF > 3) {
            for (k = 4; k <= NF; k++) {
                val = val " " $k
            }
        }
        lbl_w = text_width(label)
        avail1 = maxw - lbl_w
        if (avail1 < fpx * 2) {
            avail1 = fpx * 2
        }

        if (text_width(val) <= avail1) {
            printf "%s\t%s\n", label, val
            next
        }

        if (wrap_flag >= 2) {
            part1 = take_prefix(val, avail1)
            if (part1 == "" && length(val) > 0) {
                clen1 = utf8_char_len(val, 1)
                part1 = substr(val, 1, clen1)
                rem = substr(val, clen1 + 1)
            } else {
                rem = substr(val, taken_end)
            }
            printf "%s\t%s\n", label, part1
            if (length(rem) > 0) {
                part2 = truncate_ellipsis(rem, maxw)
                printf "\t%s\n", part2
            }
        } else {
            part1 = truncate_ellipsis(val, avail1)
            printf "%s\t%s\n", label, part1
        }
    }'
}

# 按单帧高度 cell_h 计算方案 D 半帧高紧凑顶栏高度（0.50× cell_h，严格偶数对齐，带可读下限 min_h 且不高于 cell_h）
# 用法: compute_compact_header_height <cell_h_even> [min_h_even]
compute_compact_header_height() {
    local cell_h="$1"
    local min_h="${2:-84}"
    local half_h=0 h=0

    if ! [[ "$cell_h" =~ ^[1-9][0-9]*$ ]]; then
        return 1
    fi
    if ! [[ "$min_h" =~ ^[1-9][0-9]*$ ]]; then
        min_h=84
    fi

    # ceil_even(cell_h / 2)：例如 280 -> 140，174 -> 88，270 -> 136，198 -> 100
    half_h=$(( (10#$cell_h / 2 + 1) / 2 * 2 ))
    h="$half_h"
    if (( h < 10#$min_h )); then
        h=$(( (10#$min_h + 1) / 2 * 2 ))
    fi
    # 任何场景下顶栏高度绝不高于当前单帧高度（严格偶数对齐）
    if (( h > 10#$cell_h )); then
        h=$(( (10#$cell_h / 2) * 2 ))
    fi
    if (( h < 32 )); then
        h=32
    fi
    printf '%d\n' "$h"
}

# 按固定顶栏高度 H（方案 D 紧凑半帧高）、画布宽 W 与折后行数 L 计算居中排版指标：font_px line_h pad_y
compute_fixed_header_typography() {
    local w="$1"
    local h="$2"
    local lines="$3"

    LC_ALL=C awk -v W="$w" -v H="$h" -v L="$lines" 'BEGIN {
        if (L < 1) L = 1
        min_pad = int(H * 0.05 + 0.5)
        if (min_pad < 3) min_pad = 3
        if (min_pad > 16) min_pad = 16
        if (min_pad * 2 >= H - L * 7) min_pad = int((H - L * 7) / 2)
        if (min_pad < 2) min_pad = 2

        if (L <= 3) {
            fill = 0.78
            lh_ratio = 1.24
        } else if (L == 4) {
            fill = 0.81
            lh_ratio = 1.22
        } else {
            fill = 0.86
            lh_ratio = 1.20
        }
        if (H <= 84) lh_ratio = (L >= 5 ? 1.16 : 1.18)
        if (H <= 64) lh_ratio = 1.14

        f_h = int((H * fill) / ((L - 1) * lh_ratio + 1) + 0.5)

        max_f = 46
        if (W > 2400) {
            max_f = int(W * 0.020 + 0.5)
            if (max_f > 72) max_f = 72
        }
        f_w = int(W * 0.032 + 0.5)
        if (f_w < 12) f_w = 12
        if (f_w > max_f) f_w = max_f

        f = (f_h < f_w ? f_h : f_w)
        if (f > max_f) f = max_f
        if (f < 8) f = 8

        lh = int(f * lh_ratio + 0.5)
        if (lh < f + 2) lh = f + 2

        usable_h = H - 2 * min_pad
        while (f > 7 && ((L - 1) * lh + f > usable_h)) {
            if (lh > f + 2) {
                lh--
            } else {
                f--
                lh = int(f * lh_ratio + 0.5)
                if (lh < f + 2) lh = f + 2
            }
        }
        while (f > 6 && ((L - 1) * lh + f > H - 4)) {
            if (lh > f + 1) {
                lh--
            } else {
                f--
                lh = f + 1
            }
        }

        vh = (L - 1) * lh + f
        py = int((H - vh) / 2)
        if (py < 2) py = 2
        if (py + vh > H) {
            py = int((H - vh) / 2)
            if (py < 0) py = 0
        }
        printf "%d %d %d\n", f, lh, py
    }'
}

# 统一 PotPlayer 风格顶部白底 Header + 右侧 Logo 渲染器（服务静态 4x4、合并缩略图、Phase 3 动图 RxC 拼图）
# 用法:
#   render_header_strip <width_even> <output_png> <mode> [target_h_even] [args...]
#     target_h_even : 可选固定顶栏高度（正整数，内部偶数对齐；调用方传入 compute_compact_header_height 算得的方案 D 紧凑半帧高；传入 "" 或 "0" 时回退自适应高度）
#     mode="video"   : [target_h_even]，使用当前 get_video_info 填充的 VIDEO_INFO_* 变量（精简 4 项：文件名/大小/分辨率/时长）
#     mode="combined": [target_h_even] <dir_name> <video_count> <total_size_human> [total_bytes_comma]（精简 3 项：目录/视频数/总大小；传 5 参首参为 target_h_even，传 4 参兼容旧签名，total_bytes_comma 仅作兼容保留不再渲染）
#     mode="lines"   : [target_h_even] 若干条 "wrap_flag|zh_label|ascii_label|value"
# 返回:
#   0 = 渲染成功（设置 RENDERED_HEADER_HEIGHT / RENDERED_HEADER_HAS_LOGO / RENDERED_HEADER_ENGINE）
#   2 = 因 NO_HEADER=1 跳过渲染
#   1 = 渲染失败
render_header_strip() {
    local target_w="$1"
    local output_png="$2"
    local mode="${3:-video}"
    shift 3 2>/dev/null || return 1

    RENDERED_HEADER_HEIGHT="0"
    RENDERED_HEADER_HAS_LOGO="0"
    RENDERED_HEADER_ENGINE=""

    if [ "${NO_HEADER:-0}" = "1" ]; then
        return 2
    fi
    if ! [[ "$target_w" =~ ^[1-9][0-9]*$ ]] || [ -z "$output_png" ]; then
        return 1
    fi

    local target_h="" use_fixed_h=0 fixed_H=0
    case "$mode" in
        video)
            if [ $# -ge 1 ]; then
                target_h="$1"
                shift
            fi
            ;;
        combined)
            if [ $# -ge 5 ]; then
                target_h="$1"
                shift
            fi
            ;;
        lines)
            if [ $# -ge 1 ] && [[ "$1" != *"|"* ]]; then
                if [ -z "$1" ] || [[ "$1" =~ ^[0-9]+$ ]]; then
                    target_h="$1"
                    shift
                fi
            fi
            ;;
    esac

    if [ -n "$target_h" ] && [ "$target_h" != "0" ]; then
        if ! [[ "$target_h" =~ ^[1-9][0-9]*$ ]]; then
            return 1
        fi
        fixed_H=$(( (10#$target_h + 1) / 2 * 2 ))
        use_fixed_h=1
    fi

    local W=0
    W=$(( (10#$target_w + 1) / 2 * 2 ))
    local engine="" use_ascii=0 dt_font="" ass_font_file="" ass_font_name="Sans" ass_fontsdir_opt=""
    local cand="" safe_cand="" queried_fam="" sys_has_cjk=""

    # 1. 决定文字渲染引擎与 CJK 字体可用性（须早于 raw_records 组装，确保折行前 use_ascii 精确）：
    #    Level 1 libass 优先；Level 2 drawtext 回退（严禁 DroidSansFallbackFull 作为单字体）
    if ffmpeg_has_filter "ass"; then
        engine="libass"
        use_ascii=0

        # Case A: 用户显式指定了有效且非黑名单的 SEEDER_FONT_PATH
        if [ -n "${SEEDER_FONT_PATH:-}" ]; then
            if [ -e "$SEEDER_FONT_PATH" ] || [ -L "$SEEDER_FONT_PATH" ]; then
                cand="$SEEDER_FONT_PATH"
            else
                cand=$(expand_tilde_path "$SEEDER_FONT_PATH")
            fi
            safe_cand=$(safe_path "$cand")
            if ! is_blacklisted_font_path "$cand" && [ -f "$safe_cand" ] && [ -r "$safe_cand" ] && [ -s "$safe_cand" ]; then
                ass_font_file="$cand"
            fi
        fi

        # Case B / C: 未采用自定义字体时，检查系统是否已有中文字体；无则复用/缓存 LXGWWenKai-Regular.ttf
        if [ -z "$ass_font_file" ]; then
            if system_has_any_cjk_font; then
                sys_has_cjk="1"
                if [ -n "${SEEDER_FONT_PATH:-}" ]; then
                    if is_blacklisted_font_path "$cand"; then
                        progress_ui_clear
                        color_echo "33" "⚠️ SEEDER_FONT_PATH 指向不受支持的纯回退字体（缺失 ASCII），已忽略: $SEEDER_FONT_PATH" >&2
                    else
                        progress_ui_clear
                        color_echo "33" "⚠️ SEEDER_FONT_PATH 不可读取，已回退自动字体探测: $SEEDER_FONT_PATH" >&2
                    fi
                fi
                ass_font_name="Sans"
                ass_fontsdir_opt=""
                use_ascii=0
            else
                sys_has_cjk="0"
                if ensure_thumbnail_font && [ -n "$THUMB_FONT_PATH" ] && [ -s "$THUMB_FONT_PATH" ] && \
                    ! is_blacklisted_font_path "$THUMB_FONT_PATH"; then
                    ass_font_file="$THUMB_FONT_PATH"
                    use_ascii=0
                else
                    use_ascii=1
                    if [ "${HEADER_ASCII_WARNED:-0}" != "1" ]; then
                        HEADER_ASCII_WARNED="1"
                        progress_ui_clear
                        color_echo "33" "⚠️ 未检测到系统中文字体且无法获取缓存字体，顶部信息栏已自动切换为英文 ASCII 标签（避免中文方框乱码）。可安装系统字体（如 sudo apt install -y fonts-wqy-zenhei 或 fonts-noto-cjk），或联网运行一次以自动缓存 LXGWWenKai-Regular.ttf。" >&2
                    fi
                fi
            fi
        fi

        # 若指定/缓存了独立字体文件，解析其字族名并注入 :fontsdir=.；无法解析时无缝回退 drawtext 或 ASCII
        if [ -n "$ass_font_file" ]; then
            queried_fam=$(resolve_font_family_name "$ass_font_file" "$ass_font_file" 2>/dev/null || true)
            if [ -n "$queried_fam" ]; then
                ass_font_name="$queried_fam"
                ass_fontsdir_opt=":fontsdir=."
                use_ascii=0
            elif ffmpeg_has_filter "drawtext"; then
                engine="drawtext"
                dt_font="$ass_font_file"
                ass_font_file=""
                use_ascii=0
            else
                ass_font_file=""
                ass_font_name="Sans"
                ass_fontsdir_opt=""
                if [ "$sys_has_cjk" = "0" ] || { [ -z "$sys_has_cjk" ] && ! system_has_any_cjk_font; }; then
                    use_ascii=1
                    if [ "${HEADER_ASCII_WARNED:-0}" != "1" ]; then
                        HEADER_ASCII_WARNED="1"
                        progress_ui_clear
                        color_echo "33" "⚠️ 无法解析字体字族且缺少系统中文字体与 drawtext 滤镜，顶部信息栏已自动切换为英文 ASCII 标签。可安装系统字体（如 sudo apt install -y fonts-wqy-zenhei 或 fonts-noto-cjk），或联网运行一次以自动缓存 LXGWWenKai-Regular.ttf。" >&2
                    fi
                fi
            fi
        fi
    elif ffmpeg_has_filter "drawtext"; then
        engine="drawtext"
        if ensure_thumbnail_font && [ -n "$THUMB_FONT_PATH" ] && [ -s "$THUMB_FONT_PATH" ] && \
            ! is_blacklisted_font_path "$THUMB_FONT_PATH"; then
            dt_font="$THUMB_FONT_PATH"
            use_ascii=0
        else
            use_ascii=1
            if [ "${HEADER_ASCII_WARNED:-0}" != "1" ]; then
                HEADER_ASCII_WARNED="1"
                progress_ui_clear
                color_echo "33" "⚠️ 未找到完整 CJK+ASCII 字体，顶部信息栏（drawtext 回退模式）已自动切换为英文 ASCII 标签。可安装系统字体（如 sudo apt install -y fonts-wqy-zenhei 或 fonts-noto-cjk），或联网运行一次以自动缓存 LXGWWenKai-Regular.ttf。" >&2
            fi
            dt_font=$(find_ascii_timestamp_font 2>/dev/null || true)
            if [ -n "$dt_font" ] && is_blacklisted_font_path "$dt_font"; then
                dt_font=""
            fi
        fi
    else
        color_echo "31" "✗ 当前 FFmpeg 同时缺少 ass 与 drawtext 滤镜，无法渲染顶部信息栏（可使用 --no-header 关闭）" >&2
        return 1
    fi

    # 2. 组装精简文本行记录（wrap_flag<TAB>label<TAB>value；不再输出解码器与备注行）
    local -a raw_records=()
    local res_str="" dur_str=""
    local clean_val="" item="" wflag="" zlbl="" albl="" lval="" lbl=""

    if [ "$mode" = "video" ]; then
        clean_val=$(printf '%s' "${VIDEO_INFO_FILENAME:-Unknown}" | LC_ALL=C tr '\t\r\n' '   ')
        if [ "$use_ascii" = "1" ]; then
            raw_records+=("2	File: 	${clean_val}")
            raw_records+=("1	Size: 	${VIDEO_INFO_SIZE_HUMAN:-0B}")
        else
            raw_records+=("2	文件名: 	${clean_val}")
            raw_records+=("1	大小: 	${VIDEO_INFO_SIZE_HUMAN:-0B}")
        fi

        if [ -n "${VIDEO_INFO_WIDTH:-}" ] && [ -n "${VIDEO_INFO_HEIGHT:-}" ]; then
            if [ "$use_ascii" = "1" ]; then
                res_str="${VIDEO_INFO_WIDTH}x${VIDEO_INFO_HEIGHT}"
            else
                res_str="${VIDEO_INFO_WIDTH}×${VIDEO_INFO_HEIGHT}"
            fi
            [ -n "${VIDEO_INFO_DAR:-}" ] && res_str="${res_str} (${VIDEO_INFO_DAR})"
            if [ -n "${VIDEO_INFO_FPS:-}" ] && [ "${VIDEO_INFO_FPS}" != "Unknown" ]; then
                res_str="${res_str}, fps: ${VIDEO_INFO_FPS}"
            fi
        else
            res_str="${VIDEO_INFO_RESOLUTION:-Unknown}"
        fi
        if [ "$use_ascii" = "1" ]; then
            raw_records+=("1	Resolution: 	${res_str}")
        else
            raw_records+=("1	分辨率: 	${res_str}")
        fi

        dur_str="${VIDEO_INFO_DURATION_HMS:-Unknown}"
        [ "$dur_str" = "Unknown" ] && [ -n "${VIDEO_INFO_DURATION:-}" ] && dur_str="$VIDEO_INFO_DURATION"
        if [ "$use_ascii" = "1" ]; then
            raw_records+=("1	Duration: 	${dur_str}")
        else
            raw_records+=("1	时长: 	${dur_str}")
        fi
    elif [ "$mode" = "combined" ]; then
        local c_dir="${1:-}" c_count="${2:-0}" c_size_human="${3:-0B}" c_bytes_comma="${4:-0}"
        # c_bytes_comma 保留用于向后兼容 5 参/4 参签名分派（不再渲染字节数标注）
        : "$c_bytes_comma"
        clean_val=$(printf '%s' "$c_dir" | LC_ALL=C tr '\t\r\n' '   ')
        if [ "$use_ascii" = "1" ]; then
            raw_records+=("2	Directory: 	${clean_val}")
            raw_records+=("1	Videos: 	${c_count}")
            raw_records+=("1	Total Size: 	${c_size_human}")
        else
            raw_records+=("2	目录: 	${clean_val}")
            raw_records+=("1	视频数: 	${c_count}")
            raw_records+=("1	总大小: 	${c_size_human}")
        fi
    elif [ "$mode" = "lines" ]; then
        for item in "$@"; do
            wflag="${item%%|*}"
            item="${item#*|}"
            zlbl="${item%%|*}"
            item="${item#*|}"
            albl="${item%%|*}"
            lval="${item#*|}"
            clean_val=$(printf '%s' "$lval" | LC_ALL=C tr '\t\r\n' '   ')
            if [ "$use_ascii" = "1" ]; then
                lbl="$albl"
            else
                lbl="$zlbl"
            fi
            raw_records+=("${wflag}	${lbl}	${clean_val}")
        done
    else
        return 1
    fi

    local base_lines="${#raw_records[@]}"
    (( base_lines > 0 )) || return 1

    # 3. 建立沙盒并计算水平边距 / Logo 尺寸 / 响应式垂直居中排版指标
    local hdr_dir=""
    hdr_dir=$(mktemp -d) || return 1
    hdr_dir=$(normalize_path "$hdr_dir") || { rm -rf -- "$hdr_dir"; return 1; }
    register_temp_path "$hdr_dir" || { rm -rf -- "$hdr_dir"; return 1; }

    local metrics="" font_px=24 line_h=29 pad_y=14 margin_x=16 logo_gap=16
    local has_logo=0 logo_cand="" H=0 logo_max_h=0 logo_max_w=0
    local max_text_px=0 max_text_x=0 wrap_w=0 wrapped_block="" line_count=0 line_count2=0
    local f1=0 f2=0 f_cap=0 best_f=0 best_lines=0 lo=0 hi=0 mid=0 try_wrap_w=0 try_wrapped="" try_lines=0 best_wrapped=""
    local raw_block="" rec=""
    for rec in "${raw_records[@]}"; do
        raw_block="${raw_block}${rec}"$'\n'
    done

    if [ "$use_fixed_h" = "1" ]; then
        # 固定顶栏高度模式（方案 D 紧凑半帧高）：H 锁定为 fixed_H，按 (W, H, L) 反算居中字号/行距/内边距与 Logo 盒
        H="$fixed_H"
        metrics=$(LC_ALL=C awk -v W="$W" -v H="$H" 'BEGIN {
            mx = int(W * 0.022 + 0.5)
            if (mx < 12) mx = 12
            lg = int(W * 0.020 + 0.5)
            if (lg < 14) lg = 14
            lmh = int(H * 0.84 + 0.5)
            if (lmh < 16) lmh = 16
            if (H > 4 && lmh > H - 4) lmh = H - 4
            a = int(W * 0.22 + 0.5)
            b = int(H * 2.2 + 0.5)
            lmw = (a < b ? a : b)
            if (lmw < 16) lmw = 16
            printf "%d %d %d %d\n", mx, lg, lmh, lmw
        }')
        read -r margin_x logo_gap logo_max_h logo_max_w <<< "$metrics"

        if logo_cand=$(resolve_effective_logo 2>/dev/null) && [ -n "$logo_cand" ]; then
            if prepare_logo_png "$logo_cand" "$hdr_dir/logo_in.png" "$logo_max_w" "$logo_max_h" && \
                [ -s "$hdr_dir/logo_in.png" ]; then
                has_logo=1
            fi
        fi

        if [ "$has_logo" = "1" ]; then
            max_text_x=$(( W - margin_x - logo_max_w - logo_gap ))
        else
            max_text_x=$(( W - margin_x ))
        fi
        max_text_x=$(( (max_text_x / 2) * 2 ))
        if (( max_text_x < margin_x + 32 )); then
            max_text_x=$(( (W / 2) * 2 ))
        fi
        if (( max_text_x > W )); then
            max_text_x="$W"
        fi
        max_text_px=$(( max_text_x - margin_x ))
        if (( max_text_px < 32 )); then
            max_text_px=32
        fi

        # Pass 1：按基础行数（video=4, combined=3）计算字号并折行
        metrics=$(compute_fixed_header_typography "$W" "$H" "$base_lines")
        read -r font_px line_h pad_y <<< "$metrics"
        f1="$font_px"
        wrap_w="$max_text_px"
        if (( 10#$wrap_w < 10#$font_px * 4 )); then
            wrap_w=$(( 10#$font_px * 4 ))
        fi
        wrapped_block=$(printf '%s' "$raw_block" | wrap_header_lines "$font_px" "$wrap_w")
        line_count=$(LC_ALL=C awk 'END { print NR }' <<< "$wrapped_block")
        (( line_count > 0 )) || line_count="$base_lines"

        # Pass 2：若折行导致总行数增加（如文件名/目录名折为 2 行），按新行数收缩字号并重算折行，保持 H 严格不变
        if [ "$line_count" -ne "$base_lines" ]; then
            metrics=$(compute_fixed_header_typography "$W" "$H" "$line_count")
            read -r font_px line_h pad_y <<< "$metrics"
            f2="$font_px"
            wrap_w="$max_text_px"
            if (( 10#$wrap_w < 10#$font_px * 4 )); then
                wrap_w=$(( 10#$font_px * 4 ))
            fi
            wrapped_block=$(printf '%s' "$raw_block" | wrap_header_lines "$font_px" "$wrap_w")
            line_count2=$(LC_ALL=C awk 'END { print NR }' <<< "$wrapped_block")
            (( line_count2 > 0 )) || line_count2="$line_count"
            if (( 10#$line_count2 < 10#$line_count )); then
                # 临界长度在收缩字号后回退至更少行数：在 [f2, hi] 上二分查找保持折后行数 <= line_count2 的最大字号，零震荡
                best_f="$f2"
                best_wrapped="$wrapped_block"
                best_lines="$line_count2"
                f_cap=$(( 10#$f1 - 1 ))
                if (( 10#$line_count2 > 10#$base_lines )); then
                    metrics=$(compute_fixed_header_typography "$W" "$H" "$line_count2")
                    read -r hi _ _ <<< "$metrics"
                    if (( 10#$hi < 10#$f_cap )); then
                        f_cap="$hi"
                    fi
                fi
                if (( 10#$f2 < 10#$f_cap )); then
                    lo=$(( 10#$f2 + 1 ))
                    hi=$(( 10#$f_cap ))
                    while (( lo <= hi )); do
                        mid=$(( (lo + hi) / 2 ))
                        try_wrap_w="$max_text_px"
                        if (( 10#$try_wrap_w < mid * 4 )); then
                            try_wrap_w=$(( mid * 4 ))
                        fi
                        try_wrapped=$(printf '%s' "$raw_block" | wrap_header_lines "$mid" "$try_wrap_w")
                        try_lines=$(LC_ALL=C awk 'END { print NR }' <<< "$try_wrapped")
                        (( try_lines > 0 )) || try_lines="$line_count"
                        if (( 10#$try_lines <= 10#$line_count2 )); then
                            best_f="$mid"
                            best_wrapped="$try_wrapped"
                            best_lines="$try_lines"
                            lo=$(( mid + 1 ))
                        else
                            hi=$(( mid - 1 ))
                        fi
                    done
                fi
                font_px="$best_f"
                line_count="$best_lines"
                wrapped_block="$best_wrapped"
                metrics=$(LC_ALL=C awk -v H="$H" -v L="$line_count" -v f="$font_px" 'BEGIN {
                    if (L < 1) L = 1
                    min_pad = int(H * 0.05 + 0.5)
                    if (min_pad < 3) min_pad = 3
                    if (min_pad > 16) min_pad = 16
                    if (min_pad * 2 >= H - L * 7) min_pad = int((H - L * 7) / 2)
                    if (min_pad < 2) min_pad = 2

                    if (L <= 3) lh_ratio = 1.24
                    else if (L == 4) lh_ratio = 1.22
                    else lh_ratio = 1.20
                    if (H <= 84) lh_ratio = (L >= 5 ? 1.16 : 1.18)
                    if (H <= 64) lh_ratio = 1.14

                    lh = int(f * lh_ratio + 0.5)
                    if (lh < f + 2) lh = f + 2

                    usable_h = H - 2 * min_pad
                    while (lh > f + 2 && ((L - 1) * lh + f > usable_h)) {
                        lh--
                    }
                    while (lh > f + 1 && ((L - 1) * lh + f > H - 4)) {
                        lh--
                    }

                    vh = (L - 1) * lh + f
                    py = int((H - vh) / 2)
                    if (py < 2) py = 2
                    if (py + vh > H) {
                        py = int((H - vh) / 2)
                        if (py < 0) py = 0
                    }
                    printf "%d %d\n", lh, py
                }')
                read -r line_h pad_y <<< "$metrics"
            elif [ "$line_count2" -ne "$line_count" ]; then
                line_count="$line_count2"
                pad_y=$(LC_ALL=C awk -v H="$H" -v L="$line_count" -v f="$font_px" -v lh="$line_h" 'BEGIN {
                    vh = (L - 1) * lh + f
                    py = int((H - vh) / 2)
                    if (py < 2) py = 2
                    if (py + vh > H) {
                        py = int((H - vh) / 2)
                        if (py < 0) py = 0
                    }
                    print py
                }')
            fi
        fi
    else
        # 兼容回退模式（未传 target_h 时）：按画布宽 W 与折后行数自适应计算偶数高度 H
        local est_H=0 est_logo_h=0 est_logo_w=0 prev_logo_w=0 pass=0
        metrics=$(LC_ALL=C awk -v W="$W" 'BEGIN {
            f = int(W * 0.020 + 0.5)
            if (f < 13) f = 13
            if (f > 46) f = 46
            lh = int(f * 1.38 + 0.5)
            py = int(f * 0.85 + 0.5)
            mx = int(W * 0.022 + 0.5)
            if (mx < 12) mx = 12
            lg = int(W * 0.020 + 0.5)
            if (lg < 14) lg = 14
            printf "%d %d %d %d %d\n", f, lh, py, mx, lg
        }')
        read -r font_px line_h pad_y margin_x logo_gap <<< "$metrics"

        est_H=$(LC_ALL=C awk -v py="$pad_y" -v lh="$line_h" -v f="$font_px" -v L="$base_lines" 'BEGIN {
            h = py * 2 + (L - 1) * lh + f
            if (h % 2 != 0) h++
            print h
        }')
        est_logo_h=$(LC_ALL=C awk -v h="$est_H" 'BEGIN { v = int(h * 0.84 + 0.5); if (v < 16) v = 16; if (h > 4 && v > h - 4) v = h - 4; print v }')
        est_logo_w=$(LC_ALL=C awk -v W="$W" -v h="$est_H" 'BEGIN {
            a = int(W * 0.22 + 0.5); b = int(h * 2.2 + 0.5)
            v = (a < b ? a : b); print (v < 16 ? 16 : v)
        }')

        if logo_cand=$(resolve_effective_logo 2>/dev/null) && [ -n "$logo_cand" ]; then
            if prepare_logo_png "$logo_cand" "$hdr_dir/logo_in.png" "$est_logo_w" "$est_logo_h" && \
                [ -s "$hdr_dir/logo_in.png" ]; then
                has_logo=1
            fi
        fi

        H="$est_H"
        logo_max_h="$est_logo_h"
        logo_max_w="$est_logo_w"
        prev_logo_w="$est_logo_w"

        for pass in 1 2; do
            if [ "$has_logo" = "1" ]; then
                max_text_px=$(( W - margin_x - logo_max_w - logo_gap - margin_x ))
            else
                max_text_px=$(( W - margin_x - margin_x ))
            fi
            if (( max_text_px < font_px * 4 )); then
                max_text_px=$(( font_px * 4 ))
            fi

            wrapped_block=$(printf '%s' "$raw_block" | wrap_header_lines "$font_px" "$max_text_px")
            line_count=$(LC_ALL=C awk 'END { print NR }' <<< "$wrapped_block")
            (( line_count > 0 )) || line_count="$base_lines"

            H=$(LC_ALL=C awk -v py="$pad_y" -v lh="$line_h" -v f="$font_px" -v L="$line_count" 'BEGIN {
                h = py * 2 + (L - 1) * lh + f
                if (h % 2 != 0) h++
                print h
            }')
            logo_max_h=$(LC_ALL=C awk -v h="$H" 'BEGIN { v = int(h * 0.84 + 0.5); if (v < 16) v = 16; if (h > 4 && v > h - 4) v = h - 4; print v }')
            logo_max_w=$(LC_ALL=C awk -v W="$W" -v h="$H" 'BEGIN {
                a = int(W * 0.22 + 0.5); b = int(h * 2.2 + 0.5)
                v = (a < b ? a : b); print (v < 16 ? 16 : v)
            }')

            if [ "$has_logo" != "1" ] || [ "$logo_max_w" -le "$prev_logo_w" ]; then
                break
            fi
            prev_logo_w="$logo_max_w"
        done

        if [ "$has_logo" = "1" ]; then
            max_text_x=$(( W - margin_x - logo_max_w - logo_gap ))
        else
            max_text_x=$(( W - margin_x ))
        fi
        max_text_x=$(( (max_text_x / 2) * 2 ))
        if (( max_text_x < margin_x + 32 )); then
            max_text_x=$(( (W / 2) * 2 ))
        fi
        if (( max_text_x > W )); then
            max_text_x="$W"
        fi
    fi

    # 4. 在隔离沙盒 temp_dir 内执行 FFmpeg 渲染（全相对 ASCII 文件名 + -nostdin + </dev/null）
    local render_rc=0 font_ext="ttf" lower_ff="" safe_ff=""
    if [ "$engine" = "libass" ]; then
        # 若选用独立字体（SEEDER_FONT_PATH 或 XDG 缓存字体），保留原扩展名拷入沙盒以供 libass :fontsdir=. 扫描
        if [ -n "$ass_font_file" ] && [ -n "$ass_fontsdir_opt" ]; then
            safe_ff=$(safe_path "$ass_font_file")
            lower_ff=$(to_lower "$ass_font_file")
            case "$lower_ff" in
                *.otf) font_ext="otf" ;;
                *.ttc) font_ext="ttc" ;;
                *.otc) font_ext="otc" ;;
                *) font_ext="ttf" ;;
            esac
            if ! cp -- "$safe_ff" "$hdr_dir/header_font.${font_ext}" 2>/dev/null || [ ! -s "$hdr_dir/header_font.${font_ext}" ]; then
                ass_font_name="Sans"
                ass_fontsdir_opt=""
            fi
        fi

        {
            printf '[Script Info]\n'
            printf 'ScriptType: v4.00+\n'
            printf 'PlayResX: %d\n' "$W"
            printf 'PlayResY: %d\n' "$H"
            printf 'WrapStyle: 2\n'
            printf 'ScaledBorderAndShadow: yes\n\n'
            printf '[V4+ Styles]\n'
            printf 'Format: Name, Fontname, Fontsize, PrimaryColour, SecondaryColour, OutlineColour, BackColour, Bold, Italic, Underline, StrikeOut, ScaleX, ScaleY, Spacing, Angle, BorderStyle, Outline, Shadow, Alignment, MarginL, MarginR, MarginV, Encoding\n'
            printf 'Style: Default,%s,%d,&H001A1A1A,&H001A1A1A,&H00FFFFFF,&H00FFFFFF,0,0,0,0,100,100,0,0,1,0,0,7,0,0,0,1\n\n' \
                "$ass_font_name" "$font_px"
            printf '[Events]\n'
            printf 'Format: Layer, Start, End, Style, Name, MarginL, MarginR, MarginV, Effect, Text\n'
        } > "$hdr_dir/header.ass"

        local line_idx=0 y_pos=0 w_line="" w_lbl="" w_val="" esc_lbl="" esc_val=""
        while IFS= read -r w_line || [ -n "$w_line" ]; do
            [ -n "$w_line" ] || continue
            if [[ "$w_line" == *$'\t'* ]]; then
                w_lbl="${w_line%%$'\t'*}"
                w_val="${w_line#*$'\t'}"
            else
                w_lbl=""
                w_val="$w_line"
            fi
            y_pos=$(( pad_y + line_idx * line_h ))
            esc_lbl=$(escape_ass_text "$w_lbl")
            esc_val=$(escape_ass_text "$w_val")
            if [ -n "$esc_lbl" ]; then
                printf 'Dialogue: 0,0:00:00.00,0:00:01.00,Default,,0,0,0,,{\\pos(%d,%d)\\clip(0,0,%d,%d)}{\\b1}%s{\\b0}%s\n' \
                    "$margin_x" "$y_pos" "$max_text_x" "$H" "$esc_lbl" "$esc_val" >> "$hdr_dir/header.ass"
            else
                printf 'Dialogue: 0,0:00:00.00,0:00:01.00,Default,,0,0,0,,{\\pos(%d,%d)\\clip(0,0,%d,%d)}%s\n' \
                    "$margin_x" "$y_pos" "$max_text_x" "$H" "$esc_val" >> "$hdr_dir/header.ass"
            fi
            line_idx=$((line_idx + 1))
        done <<< "$wrapped_block"

        local ass_filter="ass=header.ass${ass_fontsdir_opt}"
        if [ "$has_logo" = "1" ]; then
            (CDPATH='' cd -- "$hdr_dir" && \
                ffmpeg -nostdin -loglevel error -y \
                    -f lavfi -i "color=c=white:s=${W}x${H}:d=1" \
                    -i "logo_in.png" \
                    -filter_complex "[0:v]format=rgb24,${ass_filter}[bg];[1:v]scale=w=${logo_max_w}:h=${logo_max_h}:force_original_aspect_ratio=decrease:flags=lanczos[lg];[bg][lg]overlay=x=W-w-${margin_x}:y=(H-h)/2:format=auto" \
                    -frames:v 1 -update 1 "header_out.png" </dev/null 2>"$hdr_dir/ffmpeg.err") || render_rc=$?
        else
            (CDPATH='' cd -- "$hdr_dir" && \
                ffmpeg -nostdin -loglevel error -y \
                    -f lavfi -i "color=c=white:s=${W}x${H}:d=1" \
                    -vf "format=rgb24,${ass_filter}" \
                    -frames:v 1 -update 1 "header_out.png" </dev/null 2>"$hdr_dir/ffmpeg.err") || render_rc=$?
        fi
    else
        # Level 2 drawtext 回退（严禁 DroidSansFallbackFull；先在 max_text_x 宽白底绘制并按 (h-text_h)/2 精确居中，再 pad 至 W 物理零重叠）
        local dt_font_opt="" line_sp=4 w_line="" w_lbl="" w_val=""
        if [ -n "$dt_font" ] && ! is_blacklisted_font_path "$dt_font"; then
            safe_ff=$(safe_path "$dt_font")
            lower_ff=$(to_lower "$dt_font")
            case "$lower_ff" in
                *.otf) font_ext="otf" ;;
                *.ttc) font_ext="ttc" ;;
                *.otc) font_ext="otc" ;;
                *) font_ext="ttf" ;;
            esac
            if cp -- "$safe_ff" "$hdr_dir/header_font.${font_ext}" 2>/dev/null && [ -s "$hdr_dir/header_font.${font_ext}" ]; then
                dt_font_opt="fontfile='header_font.${font_ext}':"
            fi
        fi

        : > "$hdr_dir/header.txt"
        while IFS= read -r w_line || [ -n "$w_line" ]; do
            [ -n "$w_line" ] || continue
            if [[ "$w_line" == *$'\t'* ]]; then
                w_lbl="${w_line%%$'\t'*}"
                w_val="${w_line#*$'\t'}"
            else
                w_lbl=""
                w_val="$w_line"
            fi
            printf '%s%s\n' "$w_lbl" "$w_val" >> "$hdr_dir/header.txt"
        done <<< "$wrapped_block"

        line_sp=$(LC_ALL=C awk -v f="$font_px" -v lh="$line_h" -v H="$H" -v L="$line_count" 'BEGIN {
            diff = lh - f
            v = int(diff * 0.60 + 0.5)
            gaps = (L > 1 ? L - 1 : 1)
            cap = int((H - 4 - L * f * 1.15) / gaps)
            if (v > cap) v = cap
            min_sp = (H <= 64 && L >= 5 ? 0 : 1)
            if (v < min_sp) v = min_sp
            print v
        }')

        if [ "$has_logo" = "1" ]; then
            (CDPATH='' cd -- "$hdr_dir" && \
                ffmpeg -nostdin -loglevel error -y \
                    -f lavfi -i "color=c=white:s=${max_text_x}x${H}:d=1" \
                    -i "logo_in.png" \
                    -filter_complex "[0:v]format=rgb24,drawtext=${dt_font_opt}textfile='header.txt':expansion=none:fontcolor=0x1A1A1A:fontsize=${font_px}:line_spacing=${line_sp}:x=${margin_x}:y=(h-text_h)/2,pad=${W}:${H}:0:0:color=white[bg];[1:v]scale=w=${logo_max_w}:h=${logo_max_h}:force_original_aspect_ratio=decrease:flags=lanczos[lg];[bg][lg]overlay=x=W-w-${margin_x}:y=(H-h)/2:format=auto" \
                    -frames:v 1 -update 1 "header_out.png" </dev/null 2>"$hdr_dir/ffmpeg.err") || render_rc=$?
        else
            (CDPATH='' cd -- "$hdr_dir" && \
                ffmpeg -nostdin -loglevel error -y \
                    -f lavfi -i "color=c=white:s=${max_text_x}x${H}:d=1" \
                    -vf "format=rgb24,drawtext=${dt_font_opt}textfile='header.txt':expansion=none:fontcolor=0x1A1A1A:fontsize=${font_px}:line_spacing=${line_sp}:x=${margin_x}:y=(h-text_h)/2,pad=${W}:${H}:0:0:color=white" \
                    -frames:v 1 -update 1 "header_out.png" </dev/null 2>"$hdr_dir/ffmpeg.err") || render_rc=$?
        fi
    fi

    if [ "$render_rc" -ne 0 ] || [ ! -s "$hdr_dir/header_out.png" ]; then
        if [ -s "$hdr_dir/ffmpeg.err" ] && [ "${PROGRESS_UI_SUPPRESS_LOGS:-0}" != "1" ]; then
            cat -- "$hdr_dir/ffmpeg.err" >&2
        fi
        remove_temp_path "$hdr_dir"
        return 1
    fi

    if ! atomic_publish_file "$hdr_dir/header_out.png" "$output_png" || [ ! -s "$(safe_path "$output_png")" ]; then
        remove_temp_path "$hdr_dir"
        return 1
    fi

    remove_temp_path "$hdr_dir"
    RENDERED_HEADER_HEIGHT="$H"
    RENDERED_HEADER_HAS_LOGO="$has_logo"
    RENDERED_HEADER_ENGINE="$engine"
    return 0
}

set_thumbnail_relative_path() {
    local video_file="$1"
    local prefix="${SRC_DIR%/}/"
    local safe_prefix

    THUMB_RELATIVE_PATH="${video_file#"$prefix"}"
    if [ "$THUMB_RELATIVE_PATH" = "$video_file" ]; then
        safe_prefix="$(safe_path "${SRC_DIR%/}")/"
        THUMB_RELATIVE_PATH="${video_file#"$safe_prefix"}"
    fi
    if [ "$THUMB_RELATIVE_PATH" = "$video_file" ]; then
        THUMB_RELATIVE_PATH="${video_file##*/}"
    fi
    return 0
}

create_thumbnail_markers() {
    local mode="$1"
    local video_file relative_path marker_path

    for video_file in "${video_files[@]}"; do
        set_thumbnail_relative_path "$video_file"
        relative_path="$THUMB_RELATIVE_PATH"
        marker_path="$THUMB_MARKER_DIR/$mode/$relative_path"
        mkdir -p -- "${marker_path%/*}" || return 1
        : > "$marker_path" || return 1
    done
}

has_pending_thumbnail_markers() {
    local marker_root="$1"
    local safe_root marker

    [ -n "$marker_root" ] && [ -d "$marker_root" ] || return 1
    safe_root=$(safe_path "$marker_root")
    while IFS= read -r -d '' marker; do
        return 0
    done < <(find "$safe_root" -type f -print0 2>/dev/null)
    return 1
}

remove_thumbnail_marker() {
    local mode="$1"
    local video_file="$2"
    local relative_path

    set_thumbnail_relative_path "$video_file"
    relative_path="$THUMB_RELATIVE_PATH"
    rm -f -- "$THUMB_MARKER_DIR/$mode/$relative_path"
}

# 生成单个视频的详细 4x4 缩略图（PotPlayer 风格顶部白底 Header + 右侧 Logo + 每格暗底衬时间戳）
# 返回: 0=成功, 1=失败, 2=短于10秒主动跳过
generate_single_video_thumbnail() {
    local video_file="$1"
    local output_path="$2"
    local safe_vid="" probe_path="" abs_video="" filename=""
    local duration="" duration_int="" temp_dir=""
    local target_w="${THUMB_CANVAS_WIDTH:-2048}"
    local cols=4 rows=4 border=1 gutter=6 outer=8
    local dar_num=16 dar_den=9 cell_w=500 cell_h=282 geom=""
    local ts_pos="${TIMESTAMP_POS:-bottom-center}" use_ts=0 ts_font="" ts_font_opt=""
    local ts_px=18 ts_margin=8 ts_margin_x=10 ts_box_pad=3 ts_xy=""
    local i=0 idx=0 offset="" ts_hms="" frame_name="" cell_vf=""
    local grid_w=0 grid_h=0 header_h=0 grid_pad_vf=""
    local quiet_logs=0 sub_pct=0 ff_err_line=""

    LAST_TASK_ERROR=""
    if [ "${PROGRESS_UI_SUPPRESS_LOGS:-0}" = "1" ] || [ "${PROGRESS_UI_ACTIVE:-0}" = "1" ]; then
        quiet_logs=1
    fi

    safe_vid=$(safe_path "$video_file")
    probe_path=$(ffmpeg_safe_input_path "$video_file")
    abs_video=$(normalize_path "$safe_vid" 2>/dev/null) || abs_video="$probe_path"
    filename=$(basename -- "$safe_vid")
    rm -f -- "$output_path"

    duration=$(ffprobe_first_value -show_entries format=duration -of default=noprint_wrappers=1:nokey=1 "$probe_path")
    if ! [[ "$duration" =~ ^([0-9]+(\.[0-9]+)?|\.[0-9]+)$ ]]; then
        duration=$(ffprobe_first_value -select_streams v:0 -show_entries stream=duration -of default=noprint_wrappers=1:nokey=1 "$probe_path")
    fi
    if [[ "$duration" =~ ^\.[0-9]+$ ]]; then
        duration_int="0"
    else
        duration_int="${duration%%.*}"
    fi
    if ! [[ "$duration_int" =~ ^[0-9]+$ ]]; then
        LAST_TASK_ERROR="无法读取视频时长"
        [ "$quiet_logs" = "0" ] && color_echo "31" "✗ 无法读取视频时长: $filename"
        return 1
    fi
    if (( 10#$duration_int < 10 )); then
        LAST_TASK_ERROR="视频短于10秒已跳过"
        [ "$quiet_logs" = "0" ] && color_echo "33" "⚠️ 跳过短视频（短于10秒）: $filename"
        return 2
    fi

    validate_thumb_canvas_width "$target_w" || target_w="2048"
    validate_timestamp_pos "$ts_pos" || ts_pos="bottom-center"

    temp_dir=$(mktemp -d) || { LAST_TASK_ERROR="无法创建临时目录"; return 1; }
    temp_dir=$(normalize_path "$temp_dir") || { rm -rf -- "$temp_dir"; LAST_TASK_ERROR="无法规范化临时目录"; return 1; }
    register_temp_path "$temp_dir" || { rm -rf -- "$temp_dir"; LAST_TASK_ERROR="无法注册临时目录"; return 1; }

    get_video_info "$video_file"

    # 解析显示宽高比并计算偶对齐单格尺寸（含竖屏最大高度保护，防 9:16 巨图爆炸）
    if [[ "${VIDEO_INFO_DAR:-}" =~ ^[1-9][0-9]*:[1-9][0-9]*$ ]]; then
        dar_num="${VIDEO_INFO_DAR%%:*}"
        dar_den="${VIDEO_INFO_DAR#*:}"
    elif [[ "${VIDEO_INFO_WIDTH:-}" =~ ^[1-9][0-9]*$ ]] && [[ "${VIDEO_INFO_HEIGHT:-}" =~ ^[1-9][0-9]*$ ]]; then
        dar_num="$VIDEO_INFO_WIDTH"
        dar_den="$VIDEO_INFO_HEIGHT"
    fi

    if (( 10#$target_w >= 1600 )); then
        gutter=6
        outer=8
    else
        gutter=4
        outer=6
    fi

    geom=$(LC_ALL=C awk \
        -v tw="$target_w" -v cols="$cols" -v rows="$rows" \
        -v border="$border" -v gutter="$gutter" -v outer="$outer" \
        -v dn="$dar_num" -v dd="$dar_den" 'BEGIN {
            dar = (dn + 0) / (dd + 0)
            if (dar <= 0.1 || dar >= 10) dar = 16 / 9

            cw = int((tw - outer * 2 - (cols - 1) * gutter - cols * border * 2) / cols)
            cw = int(cw / 2) * 2
            if (cw < 160) cw = 160
            ch = int(cw / dar + 0.5)
            ch = int(ch / 2) * 2
            if (ch < 90) ch = 90

            max_gh = int(tw * 1.40 + 0.5)
            if (max_gh > 3840) max_gh = 3840
            gh = rows * (ch + border * 2) + (rows - 1) * gutter + outer * 2
            if (gh > max_gh) {
                ch = int((max_gh - outer * 2 - (rows - 1) * gutter - rows * border * 2) / rows)
                ch = int(ch / 2) * 2
                if (ch < 160) ch = 160
                cw = int(ch * dar + 0.5)
                cw = int(cw / 2) * 2
                if (cw < 160) cw = 160
            }
            printf "%d %d\n", cw, ch
        }')
    read -r cell_w cell_h <<< "$geom"

    # 准备每格时间戳绘制参数（使用 ASCII 安全字体，严禁 DroidSansFallbackFull）
    if [ "$ts_pos" != "off" ] && ffmpeg_has_filter "drawtext"; then
        use_ts=1
        ts_font=$(find_ascii_timestamp_font 2>/dev/null || true)
        if [ -n "$ts_font" ] && ! is_blacklisted_font_path "$ts_font"; then
            if cp -- "$(safe_path "$ts_font")" "$temp_dir/ts_font.ttf" 2>/dev/null && [ -s "$temp_dir/ts_font.ttf" ]; then
                ts_font_opt="fontfile='ts_font.ttf':"
            fi
        fi
        ts_px=$(LC_ALL=C awk -v cw="$cell_w" -v ch="$cell_h" 'BEGIN {
            m = (cw < ch ? cw : ch)
            p = int(m * 0.085 + 0.5)
            if (p < 11) p = 11
            if (p > 24) p = 24
            print p
        }')
        ts_margin=$(LC_ALL=C awk -v p="$ts_px" 'BEGIN { v = int(p * 0.35 + 0.5); print (v < 6 ? 6 : v) }')
        ts_margin_x=$(LC_ALL=C awk -v p="$ts_px" 'BEGIN { v = int(p * 0.45 + 0.5); print (v < 8 ? 8 : v) }')
        ts_box_pad=$(LC_ALL=C awk -v p="$ts_px" 'BEGIN { v = int(p * 0.18 + 0.5); print (v < 2 ? 2 : v) }')
        case "$ts_pos" in
            bottom-right) ts_xy="x=w-text_w-${ts_margin_x}:y=h-text_h-${ts_margin}" ;;
            *) ts_xy="x=(w-text_w)/2:y=h-text_h-${ts_margin}" ;;
        esac
    fi

    # 避首尾精确采样：t_i = D * i / (N + 1)（i = 1..16，即 D * i / 17）
    for (( i = 0; i < 16; i++ )); do
        idx=$((i + 1))
        offset=$(LC_ALL=C awk -v d="$duration" -v k="$idx" 'BEGIN { printf "%.3f", d * k / 17 }')
        printf -v frame_name 'frame_%02d.jpg' "$i"

        cell_vf="scale=${cell_w}:${cell_h}:force_original_aspect_ratio=decrease:flags=lanczos,pad=${cell_w}:${cell_h}:(ow-iw)/2:(oh-ih)/2:color=black"
        if [ "$use_ts" = "1" ]; then
            ts_hms=$(LC_ALL=C awk -v t="$offset" 'BEGIN {
                sec = int(t)
                if (sec < 0) sec = 0
                printf "%02d:%02d:%02d", int(sec / 3600), int((sec % 3600) / 60), sec % 60
            }')
            printf '%s' "$ts_hms" > "$temp_dir/ts.txt"
            cell_vf="${cell_vf},drawtext=${ts_font_opt}textfile='ts.txt':expansion=none:fontcolor=white:fontsize=${ts_px}:box=1:boxcolor=black@0.55:boxborderw=${ts_box_pad}:${ts_xy}"
        fi
        cell_vf="${cell_vf},pad=iw+$((border * 2)):ih+$((border * 2)):${border}:${border}:color=0x333333"

        if ! (CDPATH='' cd -- "$temp_dir" && \
            ffmpeg -nostdin -loglevel error -y -ss "$offset" -i "$abs_video" \
                -frames:v 1 -update 1 -vf "$cell_vf" -q:v 2 "$frame_name" </dev/null 2>"$temp_dir/ffmpeg.err") || \
            [ ! -s "$temp_dir/$frame_name" ]; then
            ff_err_line=$(awk 'NF { line=$0 } END { print line }' "$temp_dir/ffmpeg.err" 2>/dev/null || true)
            LAST_TASK_ERROR="抽取第 ${idx} 帧失败${ff_err_line:+: $ff_err_line}"
            [ "$quiet_logs" = "0" ] && color_echo "31" "✗ 抽取第 $idx 帧失败: $filename"
            remove_temp_path "$temp_dir"
            return 1
        fi
        if [ "$PROGRESS_UI_ACTIVE" = "1" ] && (( PROGRESS_UI_BATCH_TOTAL > 0 )); then
            sub_pct=$(( (idx * 90) / 16 ))
            progress_ui_render "$video_file" "正在作图" "${PROGRESS_UI_BATCH_CUR:-1}" "${PROGRESS_UI_BATCH_TOTAL:-1}" "$sub_pct"
        fi
    done

    if ! (CDPATH='' cd -- "$temp_dir" && \
        ffmpeg -nostdin -loglevel error -y -framerate 1 -start_number 0 \
            -i "frame_%02d.jpg" \
            -vf "tile=4x4:padding=${gutter}:margin=${outer}:color=white,pad=iw+mod(iw\,2):ih+mod(ih\,2):0:0:color=white" \
            -frames:v 1 -update 1 -q:v 2 "grid.jpg" </dev/null 2>"$temp_dir/ffmpeg.err") || [ ! -s "$temp_dir/grid.jpg" ]; then
        ff_err_line=$(awk 'NF { line=$0 } END { print line }' "$temp_dir/ffmpeg.err" 2>/dev/null || true)
        LAST_TASK_ERROR="网格拼接失败${ff_err_line:+: $ff_err_line}"
        [ "$quiet_logs" = "0" ] && color_echo "31" "✗ 网格生成失败: $filename"
        remove_temp_path "$temp_dir"
        return 1
    fi

    if [ "${NO_HEADER:-0}" = "1" ]; then
        if ! atomic_publish_file "$temp_dir/grid.jpg" "$output_path"; then
            LAST_TASK_ERROR="保存详细缩略图失败"
            [ "$quiet_logs" = "0" ] && color_echo "31" "✗ 保存详细缩略图失败: $output_path"
            rm -f -- "$output_path"
            remove_temp_path "$temp_dir"
            return 1
        fi
        remove_temp_path "$temp_dir"
        [ "$quiet_logs" = "0" ] && color_echo "32" "✓ 已生成详细缩略图（无顶部信息栏）: $output_path"
        return 0
    fi

    grid_w=$(CDPATH='' cd -- "$temp_dir" && \
        ffprobe_first_value -select_streams v:0 -show_entries stream=width -of default=noprint_wrappers=1:nokey=1 "grid.jpg")
    if ! [[ "$grid_w" =~ ^[1-9][0-9]*$ ]]; then
        grid_w=$(( cols * (cell_w + border * 2) + (cols - 1) * gutter + outer * 2 ))
    fi

    header_h=$(compute_compact_header_height "$cell_h" 84) || header_h="$cell_h"
    if ! render_header_strip "$grid_w" "$temp_dir/header.png" "video" "$header_h" >/dev/null || [ ! -s "$temp_dir/header.png" ]; then
        LAST_TASK_ERROR="渲染顶部信息栏失败"
        [ "$quiet_logs" = "0" ] && color_echo "31" "✗ 渲染顶部信息栏失败: $filename"
        rm -f -- "$output_path"
        remove_temp_path "$temp_dir"
        return 1
    fi

    if ! (CDPATH='' cd -- "$temp_dir" && \
        ffmpeg -nostdin -loglevel error -y -i "header.png" -i "grid.jpg" \
            -filter_complex "[0:v][1:v]vstack=inputs=2" \
            -frames:v 1 -update 1 -q:v 2 "final.jpg" </dev/null 2>"$temp_dir/ffmpeg.err") || [ ! -s "$temp_dir/final.jpg" ]; then
        ff_err_line=$(awk 'NF { line=$0 } END { print line }' "$temp_dir/ffmpeg.err" 2>/dev/null || true)
        LAST_TASK_ERROR="合成详细缩略图失败${ff_err_line:+: $ff_err_line}"
        [ "$quiet_logs" = "0" ] && color_echo "31" "✗ 合成详细缩略图失败: $filename"
        rm -f -- "$output_path"
        remove_temp_path "$temp_dir"
        return 1
    fi

    if ! atomic_publish_file "$temp_dir/final.jpg" "$output_path"; then
        LAST_TASK_ERROR="保存详细缩略图失败"
        [ "$quiet_logs" = "0" ] && color_echo "31" "✗ 保存详细缩略图失败: $output_path"
        rm -f -- "$output_path"
        remove_temp_path "$temp_dir"
        return 1
    fi

    remove_temp_path "$temp_dir"
    [ "$quiet_logs" = "0" ] && color_echo "32" "✓ 已生成详细缩略图: $output_path"
    return 0
}

generate_combined_thumbnails() {
    create_thumbnail_markers "combined" || return 1

    local temp_dir="" idx=0 cur=0 video="" safe_vid="" probe_path="" abs_video="" video_name=""
    local duration="" duration_int="" mid_sec=0 frame_name=""
    local count=0 cols=1 rows=1 montage="" extract_w=480 extract_h=270
    local tile_cell_w=320 tile_cell_h=180 montage_w=0 header_h=0
    local failed_count=0 total_bytes=0 fsize=0 ff_err_line=""
    local dir_label="" total_size_human="" total_bytes_comma=""
    local own_fail_file="" fail_file="${THUMB_BATCH_FAIL_FILE:-}"
    local -a successful_videos=()
    local -a skipped_videos=()

    THUMB_STEP_OK=0
    THUMB_STEP_FAIL=0
    THUMB_STEP_SKIP=0

    if [ "${THUMB_BATCH_MANAGED:-0}" != "1" ]; then
        own_fail_file=$(mktemp) || return 1
        register_temp_path "$own_fail_file" || { rm -f -- "$own_fail_file"; return 1; }
        fail_file="$own_fail_file"
        progress_ui_init
    fi

    temp_dir=$(mktemp -d) || { [ -n "$own_fail_file" ] && remove_temp_path "$own_fail_file"; return 1; }
    temp_dir=$(normalize_path "$temp_dir") || { rm -rf -- "$temp_dir"; [ -n "$own_fail_file" ] && remove_temp_path "$own_fail_file"; return 1; }
    register_temp_path "$temp_dir" || { rm -rf -- "$temp_dir"; [ -n "$own_fail_file" ] && remove_temp_path "$own_fail_file"; return 1; }

    if (( total_videos <= 1 )); then
        extract_w=640
        extract_h=360
    elif (( total_videos <= 4 )); then
        extract_w=480
        extract_h=270
    else
        extract_w=320
        extract_h=180
    fi

    for video in "${video_files[@]}"; do
        cur=$((cur + 1))
        safe_vid=$(safe_path "$video")
        probe_path=$(ffmpeg_safe_input_path "$video")
        abs_video=$(normalize_path "$safe_vid" 2>/dev/null) || abs_video="$probe_path"
        video_name=$(basename -- "$safe_vid")

        progress_ui_render "$video" "正在作图" "$cur" "$total_videos" 40

        duration=$(ffprobe_first_value -show_entries format=duration -of default=noprint_wrappers=1:nokey=1 "$probe_path")
        if ! [[ "$duration" =~ ^([0-9]+(\.[0-9]+)?|\.[0-9]+)$ ]]; then
            duration=$(ffprobe_first_value -select_streams v:0 -show_entries stream=duration -of default=noprint_wrappers=1:nokey=1 "$probe_path")
        fi
        if [[ "$duration" =~ ^\.[0-9]+$ ]]; then
            duration_int="0"
        else
            duration_int="${duration%%.*}"
        fi
        if ! [[ "$duration_int" =~ ^[0-9]+$ ]]; then
            progress_ui_record_failure "$fail_file" "$video" "无法读取视频时长"
            failed_count=$((failed_count + 1))
            continue
        fi
        if (( 10#$duration_int < 10 )); then
            skipped_videos+=("$video")
            continue
        fi

        mid_sec=$(( 10#$duration_int / 2 ))
        printf -v frame_name 't_%06d.jpg' "$idx"
        if (CDPATH='' cd -- "$temp_dir" && \
            ffmpeg -nostdin -y -ss "$mid_sec" -i "$abs_video" \
                -vf "scale=${extract_w}:${extract_h}:force_original_aspect_ratio=decrease:flags=lanczos,pad=${extract_w}:${extract_h}:(ow-iw)/2:(oh-ih)/2:color=black" \
                -frames:v 1 -update 1 -q:v 2 -loglevel error "$frame_name" </dev/null 2>"$temp_dir/ffmpeg.err") && \
            [ -s "$temp_dir/$frame_name" ]; then
            successful_videos+=("$video")
            fsize=$(get_file_size "$video" 2>/dev/null) || fsize=0
            total_bytes=$((total_bytes + fsize))
            idx=$((idx + 1))
            progress_ui_render "$video" "正在作图" "$cur" "$total_videos" 90
        else
            ff_err_line=$(awk 'NF { line=$0 } END { print line }' "$temp_dir/ffmpeg.err" 2>/dev/null || true)
            progress_ui_record_failure "$fail_file" "$video" "无法抽取中间帧${ff_err_line:+: $ff_err_line}"
            failed_count=$((failed_count + 1))
        fi
    done

    count=${#successful_videos[@]}
    THUMB_STEP_SKIP="${#skipped_videos[@]}"
    if (( count == 0 )); then
        for video in "${skipped_videos[@]}"; do
            remove_thumbnail_marker "combined" "$video"
        done
        if (( failed_count == 0 )) && [ "${#skipped_videos[@]}" -gt 0 ]; then
            progress_ui_record_failure "$fail_file" "$SRC_DIR" "所有视频均短于10秒，未生成合并缩略图"
            THUMB_STEP_FAIL=1
        else
            THUMB_STEP_FAIL="$failed_count"
        fi
        THUMB_STEP_OK=0
        remove_temp_path "$temp_dir"
        if [ -n "$own_fail_file" ]; then
            progress_ui_summary "合并缩略图" 0 "$THUMB_STEP_FAIL" "$own_fail_file"
            remove_temp_path "$own_fail_file"
        fi
        return 1
    fi

    cols=$(LC_ALL=C awk -v n="$count" 'BEGIN {c=int(sqrt(n)); if (c*c<n) c++; print c}')
    rows=$(((count + cols - 1) / cols))
    montage="$THUMBS_DIR/combined_thumbnails.jpg"
    rm -f -- "$montage"

    progress_ui_render "$montage" "正在作图" "$total_videos" "$total_videos" 95

    if (( cols == 1 )); then
        tile_cell_w=640
        tile_cell_h=360
    elif (( cols == 2 )); then
        tile_cell_w=480
        tile_cell_h=270
    else
        tile_cell_w=320
        tile_cell_h=180
    fi

    if ! (CDPATH='' cd -- "$temp_dir" && \
        ffmpeg -nostdin -y -framerate 1 -start_number 0 -i "t_%06d.jpg" \
            -vf "scale=${tile_cell_w}:${tile_cell_h}:flags=lanczos,pad=iw+2:ih+2:1:1:color=0x333333,tile=${cols}x${rows}:nb_frames=${count}:padding=6:margin=6:color=white,pad=iw+mod(iw\,2):ih+mod(ih\,2):0:0:color=white" \
            -frames:v 1 -update 1 -q:v 2 -loglevel error "montage.jpg" </dev/null 2>"$temp_dir/ffmpeg.err") || \
        [ ! -s "$temp_dir/montage.jpg" ]; then
        ff_err_line=$(awk 'NF { line=$0 } END { print line }' "$temp_dir/ffmpeg.err" 2>/dev/null || true)
        progress_ui_record_failure "$fail_file" "$montage" "合并缩略图拼接失败${ff_err_line:+: $ff_err_line}"
        THUMB_STEP_OK=0
        THUMB_STEP_FAIL=$((failed_count + 1))
        remove_temp_path "$temp_dir"
        if [ -n "$own_fail_file" ]; then
            progress_ui_summary "合并缩略图" 0 "$THUMB_STEP_FAIL" "$own_fail_file"
            remove_temp_path "$own_fail_file"
        fi
        return 1
    fi

    if [ "${NO_HEADER:-0}" = "1" ]; then
        if ! atomic_publish_file "$temp_dir/montage.jpg" "$montage"; then
            progress_ui_record_failure "$fail_file" "$montage" "保存合并缩略图失败"
            THUMB_STEP_OK=0
            THUMB_STEP_FAIL=$((failed_count + 1))
            remove_temp_path "$temp_dir"
            if [ -n "$own_fail_file" ]; then
                progress_ui_summary "合并缩略图" 0 "$THUMB_STEP_FAIL" "$own_fail_file"
                remove_temp_path "$own_fail_file"
            fi
            return 1
        fi
    else
        montage_w=$(CDPATH='' cd -- "$temp_dir" && \
            ffprobe_first_value -select_streams v:0 -show_entries stream=width -of default=noprint_wrappers=1:nokey=1 "montage.jpg")
        if ! [[ "$montage_w" =~ ^[1-9][0-9]*$ ]]; then
            montage_w=$(( cols * (tile_cell_w + 2) + (cols - 1) * 6 + 12 ))
        fi
        dir_label=$(basename -- "$(safe_path "$SRC_DIR")")
        total_size_human=$(format_size_header_human "$total_bytes")
        total_bytes_comma=$(format_number_commas "$total_bytes")

        header_h=$(compute_compact_header_height "$tile_cell_h" 108) || header_h="$tile_cell_h"
        if ! render_header_strip "$montage_w" "$temp_dir/header.png" "combined" "$header_h" \
            "$dir_label" "$count" "$total_size_human" "$total_bytes_comma" >/dev/null || \
            [ ! -s "$temp_dir/header.png" ]; then
            progress_ui_record_failure "$fail_file" "$montage" "渲染合并图信息栏失败"
            THUMB_STEP_OK=0
            THUMB_STEP_FAIL=$((failed_count + 1))
            remove_temp_path "$temp_dir"
            if [ -n "$own_fail_file" ]; then
                progress_ui_summary "合并缩略图" 0 "$THUMB_STEP_FAIL" "$own_fail_file"
                remove_temp_path "$own_fail_file"
            fi
            return 1
        fi

        if ! (CDPATH='' cd -- "$temp_dir" && \
            ffmpeg -nostdin -y -i "header.png" -i "montage.jpg" \
                -filter_complex "[0:v][1:v]vstack=inputs=2" \
                -frames:v 1 -update 1 -q:v 2 -loglevel error "combined_with_info.jpg" </dev/null 2>"$temp_dir/ffmpeg.err") || \
            [ ! -s "$temp_dir/combined_with_info.jpg" ]; then
            ff_err_line=$(awk 'NF { line=$0 } END { print line }' "$temp_dir/ffmpeg.err" 2>/dev/null || true)
            progress_ui_record_failure "$fail_file" "$montage" "合成合并图信息栏失败${ff_err_line:+: $ff_err_line}"
            THUMB_STEP_OK=0
            THUMB_STEP_FAIL=$((failed_count + 1))
            remove_temp_path "$temp_dir"
            if [ -n "$own_fail_file" ]; then
                progress_ui_summary "合并缩略图" 0 "$THUMB_STEP_FAIL" "$own_fail_file"
                remove_temp_path "$own_fail_file"
            fi
            return 1
        fi

        if ! atomic_publish_file "$temp_dir/combined_with_info.jpg" "$montage"; then
            progress_ui_record_failure "$fail_file" "$montage" "保存合并缩略图失败"
            THUMB_STEP_OK=0
            THUMB_STEP_FAIL=$((failed_count + 1))
            remove_temp_path "$temp_dir"
            if [ -n "$own_fail_file" ]; then
                progress_ui_summary "合并缩略图" 0 "$THUMB_STEP_FAIL" "$own_fail_file"
                remove_temp_path "$own_fail_file"
            fi
            return 1
        fi
    fi

    progress_ui_render "$montage" "正在作图" "$total_videos" "$total_videos" 100
    remove_temp_path "$temp_dir"

    for video in "${successful_videos[@]}"; do
        remove_thumbnail_marker "combined" "$video"
    done
    for video in "${skipped_videos[@]}"; do
        remove_thumbnail_marker "combined" "$video"
    done

    THUMB_STEP_OK="$count"
    THUMB_STEP_FAIL="$failed_count"

    if [ -n "$own_fail_file" ]; then
        progress_ui_summary "合并缩略图" "$count" "$failed_count" "$own_fail_file" "输出文件: $montage"
        remove_temp_path "$own_fail_file"
    fi

    if (( failed_count > 0 )); then
        return 1
    fi
    return 0
}

# 生成详细缩略图（输出路径保留源视频完整文件名与扩展名，避免同名不同格式碰撞）
generate_detailed_thumbnails() {
    create_thumbnail_markers "detailed" || return 1

    local current=0 failed=0 skipped=0 generated=0 rc=0
    local video="" relative_path="" output_path=""
    local own_fail_file="" fail_file="${THUMB_BATCH_FAIL_FILE:-}"

    THUMB_STEP_OK=0
    THUMB_STEP_FAIL=0
    THUMB_STEP_SKIP=0

    if [ "${THUMB_BATCH_MANAGED:-0}" != "1" ]; then
        own_fail_file=$(mktemp) || return 1
        register_temp_path "$own_fail_file" || { rm -f -- "$own_fail_file"; return 1; }
        fail_file="$own_fail_file"
        progress_ui_init
    fi

    local prev_suppress="${PROGRESS_UI_SUPPRESS_LOGS:-0}"
    PROGRESS_UI_SUPPRESS_LOGS="1"
    for video in "${video_files[@]}"; do
        current=$((current + 1))
        PROGRESS_UI_BATCH_CUR="$current"
        PROGRESS_UI_BATCH_TOTAL="$total_videos"
        progress_ui_render "$video" "正在作图" "$current" "$total_videos" 5

        set_thumbnail_relative_path "$video"
        relative_path="$THUMB_RELATIVE_PATH"
        output_path="$THUMBS_DIR/detailed/${relative_path}_4x4_thumb.jpg"

        rc=0
        generate_single_video_thumbnail "$video" "$output_path" || rc=$?
        if [ "$rc" -eq 0 ]; then
            generated=$((generated + 1))
            remove_thumbnail_marker "detailed" "$video"
            progress_ui_render "$video" "正在作图" "$current" "$total_videos" 100
        elif [ "$rc" -eq 2 ]; then
            skipped=$((skipped + 1))
            remove_thumbnail_marker "detailed" "$video"
        else
            failed=$((failed + 1))
            progress_ui_record_failure "$fail_file" "$video" "${LAST_TASK_ERROR:-生成详细缩略图失败}"
        fi
    done

    PROGRESS_UI_SUPPRESS_LOGS="$prev_suppress"
    PROGRESS_UI_BATCH_CUR="0"
    PROGRESS_UI_BATCH_TOTAL="0"
    THUMB_STEP_OK="$generated"
    THUMB_STEP_FAIL="$failed"
    THUMB_STEP_SKIP="$skipped"

    if (( generated == 0 )) && (( skipped > 0 )) && (( failed == 0 )); then
        progress_ui_record_failure "$fail_file" "$SRC_DIR" "所有视频均短于10秒，未生成详细缩略图（已跳过 ${skipped} 个）"
        failed=1
        THUMB_STEP_FAIL=1
    fi

    if [ -n "$own_fail_file" ]; then
        local hint=""
        [ "$generated" -gt 0 ] && hint="详细缩略图目录: $THUMBS_DIR/detailed"
        progress_ui_summary "详细缩略图" "$generated" "$failed" "$own_fail_file" "$hint"
        remove_temp_path "$own_fail_file"
    fi

    if (( failed > 0 )); then
        return 1
    fi
    return 0
}

# ========================================
# REQ-01 视频动图制作模块（单段精彩动图 + 4x4/RxC 动图拼图）
# ========================================

# 解析时间戳为非负浮点秒（纯 Bash + awk；支持 SS(.ms) / MM:SS(.ms) / HH:MM:SS(.ms)，无八进制误判）
parse_timestamp_to_seconds() {
    local raw="$1"
    local re_sec='^[0-9]+(\.[0-9]+)?$'
    local re_ms='^[0-9]+:[0-9]{1,2}(\.[0-9]+)?$'
    local re_hms='^[0-9]+:[0-9]{1,2}:[0-9]{1,2}(\.[0-9]+)?$'
    local p1="" p2="" p3="" rest="" out=""

    [ -n "$raw" ] || return 1
    case "$raw" in
        -*|*[[:space:]]*) return 1 ;;
    esac

    if [[ "$raw" =~ $re_sec ]]; then
        out=$(LC_ALL=C awk -v s="$raw" 'BEGIN { printf "%.3f\n", s + 0 }')
        printf '%s\n' "$out"
        return 0
    elif [[ "$raw" =~ $re_ms ]]; then
        p1="${raw%%:*}"
        p2="${raw#*:}"
        if ! LC_ALL=C awk -v s="$p2" 'BEGIN { exit ((s + 0) < 60 ? 0 : 1) }'; then
            return 1
        fi
        out=$(LC_ALL=C awk -v m="$p1" -v s="$p2" 'BEGIN { printf "%.3f\n", (m + 0) * 60 + (s + 0) }')
        printf '%s\n' "$out"
        return 0
    elif [[ "$raw" =~ $re_hms ]]; then
        p1="${raw%%:*}"
        rest="${raw#*:}"
        p2="${rest%%:*}"
        p3="${rest#*:}"
        if ! LC_ALL=C awk -v m="$p2" -v s="$p3" 'BEGIN { exit ((m + 0) < 60 && (s + 0) < 60 ? 0 : 1) }'; then
            return 1
        fi
        out=$(LC_ALL=C awk -v h="$p1" -v m="$p2" -v s="$p3" 'BEGIN { printf "%.3f\n", (h + 0) * 3600 + (m + 0) * 60 + (s + 0) }')
        printf '%s\n' "$out"
        return 0
    fi
    return 1
}

# 将秒数格式化为 HH:MM:SS
format_seconds_hms() {
    local sec="$1"
    LC_ALL=C awk -v s="$sec" 'BEGIN {
        v = int(s + 0)
        if (v < 0) v = 0
        printf "%02d:%02d:%02d\n", int(v / 3600), int((v % 3600) / 60), v % 60
    }'
}

# 将起始秒数格式化为不含冒号的文件名安全标签（如 00m15s / 01m02s / 01h01m05s / 00m15.5s，遵循 BUG-022）
format_seconds_tag() {
    local sec="$1"
    LC_ALL=C awk -v s="$sec" 'BEGIN {
        v = s + 0
        if (v < 0) v = 0
        whole = int(v + 0.0005)
        frac = v - int(v)
        if (frac < 0.005 || frac > 0.995) {
            h = int(whole / 3600)
            m = int((whole % 3600) / 60)
            r = whole % 60
            if (h > 0) {
                printf "%02dh%02dm%02ds\n", h, m, r
            } else {
                printf "%02dm%02ds\n", m, r
            }
        } else {
            iv = int(v)
            h = int(iv / 3600)
            m = int((iv % 3600) / 60)
            rf = v - h * 3600 - m * 60
            fs = sprintf("%.2f", rf)
            sub(/0+$/, "", fs)
            sub(/\.$/, "", fs)
            if (rf < 10) fs = "0" fs
            if (h > 0) {
                printf "%02dh%02dm%ss\n", h, m, fs
            } else {
                printf "%02dm%ss\n", m, fs
            }
        }
    }'
}

# 将时长秒数格式化为简洁文件名标签（如 5s / 2.5s，不含冒号）
format_duration_tag() {
    local sec="$1"
    LC_ALL=C awk -v s="$sec" 'BEGIN {
        v = s + 0
        if (v < 0) v = 0
        fs = sprintf("%.2f", v)
        sub(/0+$/, "", fs)
        sub(/\.$/, "", fs)
        printf "%ss\n", fs
    }'
}

# 探测 FFmpeg 是否支持指定编码器（无 pipefail SIGPIPE，带 -nostdin 与 </dev/null）
ffmpeg_has_encoder() {
    local enc="$1"
    local enc_out=""

    [ -n "$enc" ] || return 1
    command -v ffmpeg &>/dev/null || return 1
    enc_out=$(ffmpeg -nostdin -hide_banner -encoders </dev/null 2>/dev/null || true)
    grep -E -- "^[[:space:]]*[VA][A-Z.]{5}[[:space:]]+${enc}([[:space:]]|$)" <<< "$enc_out" >/dev/null 2>&1
}

# 校验动图输出格式与对应编码器（结果写入 EFFECTIVE_GIF_FORMAT）
check_gif_format_encoder() {
    local req_fmt="$1"
    local lower_fmt="" ans="" parsed=""

    EFFECTIVE_GIF_FORMAT=""
    lower_fmt=$(to_lower "$req_fmt")
    if ! validate_gif_format "$lower_fmt"; then
        color_echo "31" "错误: 无效的动图格式 '$req_fmt'（仅支持 gif 或 webp）" >&2
        return 1
    fi

    if [ "$lower_fmt" = "webp" ]; then
        if ! ffmpeg_has_encoder "libwebp_anim"; then
            color_echo "33" "⚠️ 当前 FFmpeg 不支持 libwebp_anim 编码器，无法生成 Animated WebP" >&2
            if [ "${INTERACTIVE_MODE:-0}" = "1" ] && [ "${AUTO_YES:-0}" != "1" ]; then
                if IFS= read -rp "是否改为输出 GIF 格式继续？(y/n，默认 y): " ans && \
                    parsed=$(parse_yes_no "$ans" "y") && [ "$parsed" = "y" ]; then
                    EFFECTIVE_GIF_FORMAT="gif"
                    return 0
                fi
                return 1
            else
                color_echo "31" "错误: 请安装支持 libwebp 的 FFmpeg 或改用 --gif-format gif" >&2
                return 1
            fi
        fi
    fi

    EFFECTIVE_GIF_FORMAT="$lower_fmt"
    return 0
}

# 解析单段/单视频动图的目标视频文件（优先 CLI_GIF_VIDEO，其次单文件模式 SRC_DIR）
resolve_gif_target_video() {
    local cand="" safe_cand="" joined="" safe_joined="" norm_vid=""

    RESOLVED_GIF_VIDEO=""
    if [ -n "${CLI_GIF_VIDEO:-}" ]; then
        cand="$CLI_GIF_VIDEO"
        safe_cand=$(safe_path "$cand")
        if [ -f "$safe_cand" ]; then
            norm_vid=$(normalize_path "$safe_cand") || return 1
            RESOLVED_GIF_VIDEO="$norm_vid"
            return 0
        fi
        if [ "$SOURCE_KIND" = "directory" ] && [ -n "$SRC_DIR" ]; then
            joined="${SRC_DIR%/}/${cand}"
            safe_joined=$(safe_path "$joined")
            if [ -f "$safe_joined" ]; then
                norm_vid=$(normalize_path "$safe_joined") || return 1
                RESOLVED_GIF_VIDEO="$norm_vid"
                return 0
            fi
        fi
        color_echo "31" "错误: 指定的视频文件不存在: $CLI_GIF_VIDEO" >&2
        return 1
    fi

    if [ "$SOURCE_KIND" = "file" ] && [ -n "$SRC_DIR" ] && [ -f "$(safe_path "$SRC_DIR")" ]; then
        RESOLVED_GIF_VIDEO="$SRC_DIR"
        return 0
    fi

    color_echo "31" "错误: 请通过 --gif-video <视频路径> 或 -d <单个视频文件> 指定目标视频" >&2
    return 1
}

# 生成单段精彩动图（GIF / Animated WebP，支持横竖屏长边缩放、3 轮确定性体积收敛与可选 gifsicle）
# 参数: video_file [start_str] [end_str] [dur_str] [fmt] [fps] [max_edge] [max_mb]
generate_single_gif() {
    local video_file="$1"
    local start_str="${2:-0}"
    local end_str="${3:-}"
    local dur_str="${4:-}"
    local req_fmt="${5:-${GIF_FORMAT:-$DEFAULT_GIF_FORMAT}}"
    local req_fps="${6:-${CLI_GIF_FPS:-$DEFAULT_GIF_SINGLE_FPS}}"
    local req_edge="${7:-${CLI_GIF_WIDTH:-$DEFAULT_GIF_SINGLE_WIDTH}}"
    local req_max_mb="${8:-${GIF_MAX_MB:-$DEFAULT_GIF_SINGLE_MAX_MB}}"

    local safe_vid="" probe_path="" abs_video="" filename=""
    local fmt="" start_sec="" end_sec="" clip_dur="" duration_raw=""
    local vid_w="" vid_h="" max_edge=480 fps=12 target_bytes=0
    local start_tag="" dur_tag="" relative_path="" output_path=""
    local parent_dir="" temp_dir="" has_gifsicle=0
    local round=0 cur_edge=480 cur_fps=12 colors=256 stats_mode="diff"
    local dither="sierra2_4a" dither_extra="" webp_q=75
    local base_vf="" full_vf="" enc_rc=0 attempt_size=0 best_size=0 opt_size=0
    local best_mb="" cap_mb="" attempt_mb=""

    # 1. 前置依赖校验（缺失时不创建任何空目录）
    if ! command -v ffmpeg &>/dev/null || ! command -v ffprobe &>/dev/null; then
        color_echo "31" "错误: 缺少 ffmpeg 或 ffprobe，无法制作单段动图" >&2
        return 1
    fi

    if [ -z "$video_file" ]; then
        color_echo "31" "错误: 未指定目标视频文件" >&2
        return 1
    fi
    safe_vid=$(safe_path "$video_file")
    if [ ! -f "$safe_vid" ] || [ ! -r "$safe_vid" ]; then
        color_echo "31" "错误: 视频文件不存在或不可读: $video_file" >&2
        return 1
    fi

    # 2. 校验格式与编码器
    check_gif_format_encoder "$req_fmt" || return 1
    fmt="$EFFECTIVE_GIF_FORMAT"

    # 3. 校验时间与编码参数（互斥参数前置拦截）
    if [ -n "$end_str" ] && [ -n "$dur_str" ]; then
        color_echo "31" "错误: --gif-end 与 --gif-duration 不能同时指定，请二选一" >&2
        return 1
    fi
    [ -n "$start_str" ] || start_str="0"
    if ! start_sec=$(parse_timestamp_to_seconds "$start_str"); then
        color_echo "31" "错误: 无效的起始时间 '$start_str'（支持秒数、MM:SS 或 HH:MM:SS(.ms)，不可为负）" >&2
        return 1
    fi
    if [ -n "$end_str" ]; then
        if ! end_sec=$(parse_timestamp_to_seconds "$end_str"); then
            color_echo "31" "错误: 无效的结束时间 '$end_str'（支持秒数、MM:SS 或 HH:MM:SS(.ms)，不可为负）" >&2
            return 1
        fi
        if ! LC_ALL=C awk -v s="$start_sec" -v e="$end_sec" 'BEGIN { exit ((e + 0) > (s + 0) ? 0 : 1) }'; then
            color_echo "31" "错误: 结束时间（${end_str}）必须大于起始时间（${start_str}）" >&2
            return 1
        fi
    else
        local dur_input="${dur_str:-$DEFAULT_GIF_SINGLE_DURATION}"
        if ! clip_dur=$(parse_timestamp_to_seconds "$dur_input"); then
            color_echo "31" "错误: 无效的截取时长 '$dur_input'（必须为正数秒）" >&2
            return 1
        fi
        if ! LC_ALL=C awk -v d="$clip_dur" 'BEGIN { exit ((d + 0) > 0 ? 0 : 1) }'; then
            color_echo "31" "错误: 截取时长必须大于 0（当前: $dur_input）" >&2
            return 1
        fi
    fi

    if ! validate_gif_fps "$req_fps"; then
        color_echo "31" "错误: 无效的动图帧率 '$req_fps'（允许范围 4-24）" >&2
        return 1
    fi
    fps=$(( 10#$req_fps ))

    if ! validate_gif_width "$req_edge"; then
        color_echo "31" "错误: 无效的动图宽度 '$req_edge'（允许范围 240-1920）" >&2
        return 1
    fi
    max_edge=$(( (10#$req_edge / 2) * 2 ))

    if ! validate_gif_max_mb "$req_max_mb"; then
        color_echo "31" "错误: 无效的动图体积上限 '$req_max_mb'（必须为非负数字，0 表示不限制）" >&2
        return 1
    fi
    target_bytes=$(LC_ALL=C awk -v mb="$req_max_mb" 'BEGIN {
        v = mb + 0
        if (v <= 0) printf "0\n"
        else printf "%.0f\n", v * 1048576
    }')

    # 4. 探测视频流与时长（单段动图允许 <10s 短视频）
    probe_path=$(ffmpeg_safe_input_path "$video_file")
    abs_video=$(normalize_path "$safe_vid" 2>/dev/null) || abs_video="$probe_path"
    filename=$(basename -- "$safe_vid")

    vid_w=$(ffprobe_first_value -select_streams v:0 -show_entries stream=width -of default=noprint_wrappers=1:nokey=1 "$probe_path")
    vid_h=$(ffprobe_first_value -select_streams v:0 -show_entries stream=height -of default=noprint_wrappers=1:nokey=1 "$probe_path")
    if ! [[ "$vid_w" =~ ^[1-9][0-9]*$ ]] || ! [[ "$vid_h" =~ ^[1-9][0-9]*$ ]]; then
        color_echo "31" "错误: 未检测到有效视频流或文件已损坏: $filename" >&2
        return 1
    fi

    duration_raw=$(ffprobe_first_value -show_entries format=duration -of default=noprint_wrappers=1:nokey=1 "$probe_path")
    if ! [[ "$duration_raw" =~ ^([0-9]+(\.[0-9]+)?|\.[0-9]+)$ ]]; then
        duration_raw=$(ffprobe_first_value -select_streams v:0 -show_entries stream=duration -of default=noprint_wrappers=1:nokey=1 "$probe_path")
    fi
    if ! [[ "$duration_raw" =~ ^([0-9]+(\.[0-9]+)?|\.[0-9]+)$ ]] || \
        ! LC_ALL=C awk -v d="$duration_raw" 'BEGIN { exit ((d + 0) > 0 ? 0 : 1) }'; then
        color_echo "31" "错误: 无法读取视频时长: $filename" >&2
        return 1
    fi

    if ! LC_ALL=C awk -v s="$start_sec" -v d="$duration_raw" 'BEGIN { exit ((s + 0) < (d + 0) ? 0 : 1) }'; then
        color_echo "31" "错误: 起始时间（${start_sec}s）超出或等于视频总时长（${duration_raw}s）" >&2
        return 1
    fi

    if [ -n "$end_str" ]; then
        if LC_ALL=C awk -v e="$end_sec" -v d="$duration_raw" 'BEGIN { exit ((e + 0) > (d + 0) ? 0 : 1) }'; then
            color_echo "33" "⚠️ 结束时间（${end_sec}s）超出视频时长（${duration_raw}s），已自动截断至视频末尾"
            end_sec="$duration_raw"
        fi
        clip_dur=$(LC_ALL=C awk -v s="$start_sec" -v e="$end_sec" 'BEGIN { printf "%.3f\n", (e + 0) - (s + 0) }')
    else
        if LC_ALL=C awk -v s="$start_sec" -v c="$clip_dur" -v d="$duration_raw" 'BEGIN { exit ((s + 0) + (c + 0) > (d + 0) ? 0 : 1) }'; then
            clip_dur=$(LC_ALL=C awk -v s="$start_sec" -v d="$duration_raw" 'BEGIN { printf "%.3f\n", (d + 0) - (s + 0) }')
            color_echo "33" "⚠️ 截取区间超出视频总时长（${duration_raw}s），已自动截断至视频末尾（实际时长 ${clip_dur}s）"
        fi
    fi

    if ! LC_ALL=C awk -v c="$clip_dur" 'BEGIN { exit ((c + 0) >= 0.05 ? 0 : 1) }'; then
        color_echo "31" "错误: 有效截取时长过短（${clip_dur}s）" >&2
        return 1
    fi

    # 5. 解析 OD-02 统一输出路径（GIF 与 WebP 均存放在 $THUMBS_DIR/gif/clips/）
    if [ -z "${THUMBS_DIR:-}" ]; then
        analyze_source_path || true
    fi
    if [ -z "${THUMBS_DIR:-}" ]; then
        parent_dir=$(dirname -- "$abs_video")
        if [ "$parent_dir" = "/" ]; then
            THUMBS_DIR="/thumbs_${filename}"
        else
            THUMBS_DIR="${parent_dir}/thumbs_${filename}"
        fi
    fi

    set_thumbnail_relative_path "$abs_video"
    relative_path="$THUMB_RELATIVE_PATH"
    start_tag=$(format_seconds_tag "$start_sec")
    dur_tag=$(format_duration_tag "$clip_dur")
    output_path="${THUMBS_DIR}/gif/clips/${relative_path}_${start_tag}_${dur_tag}.${fmt}"

    # 6. 沙盒编码与 3 轮确定性体积收敛
    temp_dir=$(mktemp -d) || return 1
    temp_dir=$(normalize_path "$temp_dir") || { rm -rf -- "$temp_dir"; return 1; }
    register_temp_path "$temp_dir" || { rm -rf -- "$temp_dir"; return 1; }

    local fail_detail_file="$temp_dir/gif.fail"
    local ff_err_line="" round_pct=25
    : > "$fail_detail_file"
    LAST_TASK_ERROR=""

    command -v gifsicle &>/dev/null && has_gifsicle=1
    best_size=0

    if [ "${PROGRESS_UI_MANAGED:-0}" != "1" ]; then
        progress_ui_init
    fi

    for round in 0 1 2 3; do
        case "$round" in
            0) round_pct=25 ;;
            1) round_pct=55 ;;
            2) round_pct=75 ;;
            3) round_pct=90 ;;
        esac
        progress_ui_render "$video_file" "正在作图" 1 1 "$round_pct"

        if [ "$fmt" = "gif" ]; then
            case "$round" in
                0)
                    cur_edge="$max_edge"
                    cur_fps="$fps"
                    colors=256
                    stats_mode="diff"
                    dither="sierra2_4a"
                    dither_extra=""
                    ;;
                1)
                    cur_edge="$max_edge"
                    cur_fps=$(LC_ALL=C awk -v f="$fps" 'BEGIN { v = int(f * 0.8 + 0.5); if (v < 6) v = 6; if (v > f) v = f; print v }')
                    colors=128
                    stats_mode="diff"
                    dither="bayer"
                    dither_extra=":bayer_scale=3"
                    ;;
                2)
                    cur_edge=$(LC_ALL=C awk -v e="$max_edge" 'BEGIN { v = int(e * 0.8 + 0.5); v = int(v / 2) * 2; if (v < 160) v = 160; print v }')
                    cur_fps=$(LC_ALL=C awk -v f="$fps" 'BEGIN { v = int(f * 0.7 + 0.5); if (v < 6) v = 6; if (v > f) v = f; print v }')
                    colors=96
                    stats_mode="diff"
                    dither="bayer"
                    dither_extra=":bayer_scale=3"
                    ;;
                3)
                    cur_edge=$(LC_ALL=C awk -v e="$max_edge" 'BEGIN { v = int(e * 0.65 + 0.5); v = int(v / 2) * 2; if (v < 160) v = 160; print v }')
                    cur_fps=$(LC_ALL=C awk -v f="$fps" 'BEGIN { v = int(f * 0.7 + 0.5); if (v < 6) v = 6; if (v > f) v = f; print v }')
                    colors=64
                    stats_mode="diff"
                    dither="bayer"
                    dither_extra=":bayer_scale=3"
                    ;;
            esac
        else
            case "$round" in
                0)
                    cur_edge="$max_edge"
                    cur_fps="$fps"
                    webp_q=75
                    ;;
                1)
                    cur_edge="$max_edge"
                    cur_fps="$fps"
                    webp_q=60
                    ;;
                2)
                    cur_edge="$max_edge"
                    cur_fps=$(LC_ALL=C awk -v f="$fps" 'BEGIN { v = int(f * 0.8 + 0.5); if (v < 6) v = 6; if (v > f) v = f; print v }')
                    webp_q=48
                    ;;
                3)
                    cur_edge=$(LC_ALL=C awk -v e="$max_edge" 'BEGIN { v = int(e * 0.8 + 0.5); v = int(v / 2) * 2; if (v < 160) v = 160; print v }')
                    cur_fps=$(LC_ALL=C awk -v f="$fps" 'BEGIN { v = int(f * 0.8 + 0.5); if (v < 6) v = 6; if (v > f) v = f; print v }')
                    webp_q=42
                    ;;
            esac
        fi

        base_vf="fps=${cur_fps},scale='if(gte(iw,ih),min(${cur_edge},iw),-2)':'if(gte(iw,ih),-2,min(${cur_edge},ih))':flags=lanczos,scale=trunc(iw/2)*2:trunc(ih/2)*2"
        rm -f -- "$temp_dir/attempt.${fmt}" "$temp_dir/opt.${fmt}"
        enc_rc=0

        if [ "$fmt" = "gif" ]; then
            full_vf="${base_vf},split[s0][s1];[s0]palettegen=max_colors=${colors}:stats_mode=${stats_mode}:reserve_transparent=0[p];[s1][p]paletteuse=dither=${dither}${dither_extra}:diff_mode=rectangle"
            (CDPATH='' cd -- "$temp_dir" && \
                ffmpeg -nostdin -loglevel error -y -ss "$start_sec" -t "$clip_dur" -i "$abs_video" \
                    -vf "$full_vf" -loop 0 -an -sn -dn "attempt.gif" </dev/null 2>"$temp_dir/ffmpeg.err") || enc_rc=$?
        else
            full_vf="${base_vf},format=yuv420p"
            (CDPATH='' cd -- "$temp_dir" && \
                ffmpeg -nostdin -loglevel error -y -ss "$start_sec" -t "$clip_dur" -i "$abs_video" \
                    -vf "$full_vf" -c:v libwebp_anim -lossless 0 -quality "$webp_q" -compression_level 4 -loop 0 -an -sn -dn "attempt.webp" </dev/null 2>"$temp_dir/ffmpeg.err") || enc_rc=$?
        fi

        if [ "$enc_rc" -ne 0 ] || [ ! -s "$temp_dir/attempt.${fmt}" ]; then
            if [ "$round" -eq 0 ]; then
                ff_err_line=$(awk 'NF { line=$0 } END { print line }' "$temp_dir/ffmpeg.err" 2>/dev/null || true)
                LAST_TASK_ERROR="单段动图编码失败${ff_err_line:+: $ff_err_line}"
                progress_ui_record_failure "$fail_detail_file" "$video_file" "$LAST_TASK_ERROR"
                if [ "${PROGRESS_UI_MANAGED:-0}" != "1" ]; then
                    progress_ui_summary "单段动图" 0 1 "$fail_detail_file"
                fi
                remove_temp_path "$temp_dir"
                return 1
            fi
            break
        fi

        attempt_size=$(get_file_size "$temp_dir/attempt.${fmt}") || attempt_size=0
        if [ "$best_size" -eq 0 ] || (( attempt_size > 0 && attempt_size < best_size )); then
            cp -- "$temp_dir/attempt.${fmt}" "$temp_dir/best.${fmt}" 2>/dev/null || true
            best_size="$attempt_size"
        fi

        if (( target_bytes <= 0 )) || (( best_size <= target_bytes )); then
            break
        fi

        # 首轮超限时，若已安装 gifsicle 先尝试无损/轻损二次压缩
        if [ "$fmt" = "gif" ] && [ "$round" -eq 0 ] && [ "$has_gifsicle" = "1" ]; then
            if (CDPATH='' cd -- "$temp_dir" && \
                gifsicle -O3 --lossy=80 "attempt.gif" -o "opt.gif" </dev/null 2>/dev/null) && \
                [ -s "$temp_dir/opt.gif" ]; then
                opt_size=$(get_file_size "$temp_dir/opt.gif") || opt_size=0
                if (( opt_size > 0 && opt_size < best_size )); then
                    cp -- "$temp_dir/opt.gif" "$temp_dir/best.gif" 2>/dev/null || true
                    best_size="$opt_size"
                fi
                if (( best_size <= target_bytes )); then
                    break
                fi
            fi
        fi

        # 第 3 轮仍超限时，若已安装 gifsicle 追加 --lossy=100
        if [ "$fmt" = "gif" ] && [ "$round" -eq 3 ] && [ "$has_gifsicle" = "1" ]; then
            if (CDPATH='' cd -- "$temp_dir" && \
                gifsicle -O3 --lossy=100 "attempt.gif" -o "opt.gif" </dev/null 2>/dev/null) && \
                [ -s "$temp_dir/opt.gif" ]; then
                opt_size=$(get_file_size "$temp_dir/opt.gif") || opt_size=0
                if (( opt_size > 0 && opt_size < best_size )); then
                    cp -- "$temp_dir/opt.gif" "$temp_dir/best.gif" 2>/dev/null || true
                    best_size="$opt_size"
                fi
            fi
        fi
    done

    if [ ! -s "$temp_dir/best.${fmt}" ]; then
        LAST_TASK_ERROR="单段动图生成失败（无有效输出）"
        progress_ui_record_failure "$fail_detail_file" "$video_file" "$LAST_TASK_ERROR"
        if [ "${PROGRESS_UI_MANAGED:-0}" != "1" ]; then
            progress_ui_summary "单段动图" 0 1 "$fail_detail_file"
        fi
        remove_temp_path "$temp_dir"
        return 1
    fi

    if ! atomic_publish_file "$temp_dir/best.${fmt}" "$output_path"; then
        LAST_TASK_ERROR="保存单段动图失败: $output_path"
        progress_ui_record_failure "$fail_detail_file" "$video_file" "$LAST_TASK_ERROR"
        if [ "${PROGRESS_UI_MANAGED:-0}" != "1" ]; then
            progress_ui_summary "单段动图" 0 1 "$fail_detail_file"
        fi
        remove_temp_path "$temp_dir"
        return 1
    fi

    progress_ui_render "$video_file" "正在作图" 1 1 100
    remove_temp_path "$temp_dir"
    best_mb=$(LC_ALL=C awk -v s="$best_size" 'BEGIN { printf "%.2f", s / 1048576 }')
    local gif_hint="输出文件: ${output_path} (${best_mb}MB)"
    if (( target_bytes > 0 )) && (( best_size > target_bytes )); then
        gif_hint="${gif_hint}（注: 经 3 轮收敛后仍超上限 ${req_max_mb}MB，已保留最小版本）"
    fi
    if [ "${PROGRESS_UI_MANAGED:-0}" != "1" ]; then
        progress_ui_summary "单段动图" 1 0 "" "$gif_hint"
    fi
    return 0
}

# CLI 入口：--generate-gif
run_single_gif_cli() {
    analyze_source_path || true
    resolve_gif_target_video || return 1
    generate_single_gif \
        "$RESOLVED_GIF_VIDEO" \
        "${CLI_GIF_START:-0}" \
        "${CLI_GIF_END:-}" \
        "${CLI_GIF_DURATION:-}" \
        "${GIF_FORMAT:-$DEFAULT_GIF_FORMAT}" \
        "${CLI_GIF_FPS:-$DEFAULT_GIF_SINGLE_FPS}" \
        "${CLI_GIF_WIDTH:-$DEFAULT_GIF_SINGLE_WIDTH}" \
        "${GIF_MAX_MB:-$DEFAULT_GIF_SINGLE_MAX_MB}"
    return $?
}

# 生成单个视频的 R×C（默认 4×4）动图拼图（16 路独立 -ss seek + 显式 xstack + 复用 REQ-04 Header + 3 轮体积收敛）
# 参数: video_file output_path [grid_spec] [clip_sec] [fmt] [fps] [target_w] [max_mb]
generate_video_gif_grid() {
    local video_file="$1"
    local output_path="$2"
    local grid_spec="${3:-${GIF_GRID_SPEC:-$DEFAULT_GIF_GRID_SPEC}}"
    local req_clip_sec="${4:-${GIF_CLIP_SEC:-$DEFAULT_GIF_GRID_CLIP_SEC}}"
    local req_fmt="${5:-${GIF_FORMAT:-$DEFAULT_GIF_FORMAT}}"
    local req_fps="${6:-${CLI_GIF_FPS:-$DEFAULT_GIF_GRID_FPS}}"
    local req_tw="${7:-${CLI_GIF_WIDTH:-$DEFAULT_GIF_GRID_WIDTH}}"
    local req_max_mb="${8:-${GIF_MAX_MB:-$DEFAULT_GIF_GRID_MAX_MB}}"

    local lower_grid="" rows=4 cols=4 cell_count=16
    local fmt="" fps=8 target_w=720 target_bytes=0
    local safe_vid="" probe_path="" abs_video="" filename=""
    local duration_raw="" eff_clip="" is_short_fallback=0
    local dar_num=16 dar_den=9
    local temp_dir="" ts_pos="${TIMESTAMP_POS:-bottom-center}"
    local use_ts=0 ts_font="" ts_font_opt=""
    local use_header=1 has_gifsicle=0
    local idx=0 r=0 c=0 t_val="" ts_hms=""
    local round=0 scale_factor="1.0" cur_fps=8 cur_tw=720 cur_mh=960
    local border=1 gutter=2 outer=4 cell_w=174 cell_h=98
    local cell_outer_w=176 cell_outer_h=100 grid_total_w=720 grid_total_h=416
    local geom="" header_h=0 header_rendered_key="" header_has_logo=0
    local colors=128 stats_mode="diff" dither="bayer" dither_extra=":bayer_scale=3" webp_q=75
    local ts_px=12 ts_margin=5 ts_margin_x=6 ts_box_pad=2 ts_xy=""
    local fc="" x_off=0 y_off=0 layout_str="" inputs_str="" cell_chain="" composed_lbl=""
    local enc_rc=0 attempt_size=0 best_size=0 opt_size=0 best_mb="" attempt_mb=""
    local -a timestamps=()
    local -a ff_inputs=()

    # 1. 前置依赖与参数校验
    if ! command -v ffmpeg &>/dev/null || ! command -v ffprobe &>/dev/null; then
        color_echo "31" "错误: 缺少 ffmpeg 或 ffprobe，无法生成动图拼图" >&2
        return 1
    fi

    lower_grid=$(to_lower "$grid_spec")
    if is_gif_grid_1x1 "$lower_grid"; then
        color_echo "31" "错误: 动图拼图不支持 1x1 网格（FFmpeg xstack 要求至少 2 格），请改用单段动图（--generate-gif）" >&2
        return 1
    fi
    if ! validate_gif_grid_spec "$lower_grid"; then
        color_echo "31" "错误: 无效的动图拼图网格 '$grid_spec'（仅支持 RxC，1<=R<=6, 1<=C<=6 且 2<=R*C<=25）" >&2
        return 1
    fi
    rows=$(( 10#${lower_grid%x*} ))
    cols=$(( 10#${lower_grid#*x} ))
    cell_count=$(( rows * cols ))

    if ! validate_gif_clip_sec "$req_clip_sec"; then
        color_echo "31" "错误: 无效的每格片段时长 '$req_clip_sec'（允许范围 0.5-5.0 秒）" >&2
        return 1
    fi

    check_gif_format_encoder "$req_fmt" || return 1
    fmt="$EFFECTIVE_GIF_FORMAT"

    if ! validate_gif_fps "$req_fps"; then
        color_echo "31" "错误: 无效的动图帧率 '$req_fps'（允许范围 4-24）" >&2
        return 1
    fi
    fps=$(( 10#$req_fps ))

    if ! validate_gif_width "$req_tw"; then
        color_echo "31" "错误: 无效的动图拼图宽度 '$req_tw'（允许范围 240-1920）" >&2
        return 1
    fi
    target_w=$(( (10#$req_tw / 2) * 2 ))

    if ! validate_gif_max_mb "$req_max_mb"; then
        color_echo "31" "错误: 无效的动图体积上限 '$req_max_mb'（必须为非负数字，0 表示不限制）" >&2
        return 1
    fi
    target_bytes=$(LC_ALL=C awk -v mb="$req_max_mb" 'BEGIN {
        v = mb + 0
        if (v <= 0) printf "0\n"
        else printf "%.0f\n", v * 1048576
    }')

    if [ -z "$video_file" ] || [ -z "$output_path" ]; then
        color_echo "31" "错误: 动图拼图缺少视频路径或输出路径" >&2
        return 1
    fi
    safe_vid=$(safe_path "$video_file")
    if [ ! -f "$safe_vid" ] || [ ! -r "$safe_vid" ]; then
        color_echo "31" "错误: 视频文件不存在或不可读: $video_file" >&2
        return 1
    fi

    probe_path=$(ffmpeg_safe_input_path "$video_file")
    abs_video=$(normalize_path "$safe_vid" 2>/dev/null) || abs_video="$probe_path"
    filename=$(basename -- "$safe_vid")
    rm -f -- "$output_path"

    # 2. 探测视频元数据（填充 VIDEO_INFO_* 供 render_header_strip 复用）
    LAST_TASK_ERROR=""
    local quiet_logs=0
    if [ "${PROGRESS_UI_SUPPRESS_LOGS:-0}" = "1" ] || [ "${PROGRESS_UI_ACTIVE:-0}" = "1" ]; then
        quiet_logs=1
    fi
    get_video_info "$video_file"
    if ! [[ "${VIDEO_INFO_WIDTH:-}" =~ ^[1-9][0-9]*$ ]] || ! [[ "${VIDEO_INFO_HEIGHT:-}" =~ ^[1-9][0-9]*$ ]]; then
        if [ "${VIDEO_INFO_PROBE_COMPAT_ERROR:-0}" = "1" ] && [ -n "${VIDEO_INFO_PROBE_ERROR:-}" ]; then
            LAST_TASK_ERROR="ffprobe 探测参数不兼容（请检查 FFmpeg 版本）: ${VIDEO_INFO_PROBE_ERROR}"
        elif [ -n "${VIDEO_INFO_PROBE_ERROR:-}" ]; then
            LAST_TASK_ERROR="无法读取有效视频流（可能损坏或纯音频）: ${VIDEO_INFO_PROBE_ERROR}"
        else
            LAST_TASK_ERROR="无法读取有效视频流（可能损坏或纯音频）"
        fi
        [ "$quiet_logs" = "0" ] && color_echo "31" "✗ ${LAST_TASK_ERROR}: $filename" >&2
        return 1
    fi

    duration_raw="${VIDEO_INFO_DURATION_SEC:-}"
    if ! [[ "$duration_raw" =~ ^([0-9]+(\.[0-9]+)?|\.[0-9]+)$ ]] || \
        ! LC_ALL=C awk -v d="$duration_raw" 'BEGIN { exit ((d + 0) >= 1.0 ? 0 : 1) }'; then
        LAST_TASK_ERROR="视频时长短于 1.0 秒或无法读取时长"
        [ "$quiet_logs" = "0" ] && color_echo "31" "✗ 视频时长短于 1.0 秒或无法读取时长，无法生成动图拼图: $filename" >&2
        return 1
    fi

    if [[ "${VIDEO_INFO_DAR:-}" =~ ^[1-9][0-9]*:[1-9][0-9]*$ ]]; then
        dar_num="${VIDEO_INFO_DAR%%:*}"
        dar_den="${VIDEO_INFO_DAR#*:}"
    else
        dar_num="$VIDEO_INFO_WIDTH"
        dar_den="$VIDEO_INFO_HEIGHT"
    fi

    # 3. 计算避首尾采样起点（及 1.0 <= D <= clip_dur * 2 短视频优雅降级）
    if LC_ALL=C awk -v d="$duration_raw" -v c="$req_clip_sec" 'BEGIN { exit ((d + 0) > (c + 0) * 2 ? 0 : 1) }'; then
        eff_clip="$req_clip_sec"
        is_short_fallback=0
    else
        eff_clip=$(LC_ALL=C awk -v d="$duration_raw" -v c="$req_clip_sec" 'BEGIN {
            e = (d + 0) * 0.45
            if (e < 0.5) e = 0.5
            if (e > (c + 0)) e = (c + 0)
            if (e > (d + 0) * 0.9) e = (d + 0) * 0.9
            printf "%.3f\n", e
        }')
        is_short_fallback=1
        [ "$quiet_logs" = "0" ] && color_echo "33" "⚠️ 短视频（${duration_raw}s）启用动图拼图降级模式（单格 ${eff_clip}s，均分采样）"
    fi

    timestamps=()
    for (( idx = 1; idx <= cell_count; idx++ )); do
        if [ "$is_short_fallback" = "0" ]; then
            t_val=$(LC_ALL=C awk -v d="$duration_raw" -v c="$eff_clip" -v i="$idx" -v n="$cell_count" 'BEGIN {
                t = ((d + 0) - (c + 0)) * i / (n + 1)
                if (t < 0) t = 0
                printf "%.3f\n", t
            }')
        else
            t_val=$(LC_ALL=C awk -v d="$duration_raw" -v c="$eff_clip" -v i="$idx" -v n="$cell_count" 'BEGIN {
                denom = (n > 1 ? n - 1 : 1)
                t = ((d + 0) - (c + 0)) * (i - 1) / denom
                if (t < 0) t = 0
                printf "%.3f\n", t
            }')
        fi
        timestamps+=("$t_val")
    done

    # 4. 建立隔离沙盒，准备 ASCII 时间戳字体与每格时间戳文件
    temp_dir=$(mktemp -d) || return 1
    temp_dir=$(normalize_path "$temp_dir") || { rm -rf -- "$temp_dir"; return 1; }
    register_temp_path "$temp_dir" || { rm -rf -- "$temp_dir"; return 1; }

    validate_timestamp_pos "$ts_pos" || ts_pos="bottom-center"
    if [ "$ts_pos" != "off" ] && ffmpeg_has_filter "drawtext"; then
        use_ts=1
        ts_font=$(find_ascii_timestamp_font 2>/dev/null || true)
        if [ -n "$ts_font" ] && ! is_blacklisted_font_path "$ts_font"; then
            if cp -- "$(safe_path "$ts_font")" "$temp_dir/ts_font.ttf" 2>/dev/null && [ -s "$temp_dir/ts_font.ttf" ]; then
                ts_font_opt="fontfile='ts_font.ttf':"
            fi
        fi
        for (( idx = 0; idx < cell_count; idx++ )); do
            ts_hms=$(format_seconds_hms "${timestamps[idx]}")
            printf '%s' "$ts_hms" > "$temp_dir/ts_${idx}.txt"
        done
    fi

    if [ "${NO_HEADER:-0}" = "1" ] || [ "${GIF_NO_HEADER:-0}" = "1" ]; then
        use_header=0
    else
        use_header=1
    fi

    command -v gifsicle &>/dev/null && has_gifsicle=1
    best_size=0
    header_rendered_key=""
    header_has_logo=0

    local fail_detail_file="$temp_dir/grid.fail"
    local ff_err_line="" round_pct=20 ui_cur=1 ui_tot=1
    : > "$fail_detail_file"
    if [ "${PROGRESS_UI_MANAGED:-0}" != "1" ]; then
        progress_ui_init
        ui_cur=1
        ui_tot=1
    else
        ui_cur="${PROGRESS_UI_BATCH_CUR:-1}"
        ui_tot="${PROGRESS_UI_BATCH_TOTAL:-1}"
    fi

    # 5. 编码与最多 3 轮确定性体积收敛
    for round in 0 1 2 3; do
        case "$round" in
            0) round_pct=20 ;;
            1) round_pct=50 ;;
            2) round_pct=75 ;;
            3) round_pct=90 ;;
        esac
        progress_ui_render "$video_file" "正在作图" "$ui_cur" "$ui_tot" "$round_pct"

        if [ "$fmt" = "gif" ]; then
            case "$round" in
                0)
                    scale_factor="1.0"
                    cur_fps="$fps"
                    ;;
                1)
                    scale_factor="1.0"
                    cur_fps=$(LC_ALL=C awk -v f="$fps" 'BEGIN { v = int(f * 0.8 + 0.5); if (v < 6) v = 6; if (v > f) v = f; print v }')
                    colors=128
                    stats_mode="diff"
                    dither="bayer"
                    dither_extra=":bayer_scale=3"
                    ;;
                2)
                    scale_factor="0.8"
                    cur_fps=$(LC_ALL=C awk -v f="$fps" 'BEGIN { v = int(f * 0.7 + 0.5); if (v < 6) v = 6; if (v > f) v = f; print v }')
                    colors=96
                    stats_mode="diff"
                    dither="bayer"
                    dither_extra=":bayer_scale=3"
                    ;;
                3)
                    scale_factor="0.65"
                    cur_fps=$(LC_ALL=C awk -v f="$fps" 'BEGIN { v = int(f * 0.7 + 0.5); if (v < 6) v = 6; if (v > f) v = f; print v }')
                    colors=64
                    stats_mode="diff"
                    dither="bayer"
                    dither_extra=":bayer_scale=3"
                    ;;
            esac
        else
            case "$round" in
                0)
                    scale_factor="1.0"
                    cur_fps="$fps"
                    webp_q=75
                    ;;
                1)
                    scale_factor="1.0"
                    cur_fps="$fps"
                    webp_q=60
                    ;;
                2)
                    scale_factor="1.0"
                    cur_fps=$(LC_ALL=C awk -v f="$fps" 'BEGIN { v = int(f * 0.8 + 0.5); if (v < 6) v = 6; if (v > f) v = f; print v }')
                    webp_q=48
                    ;;
                3)
                    scale_factor="0.8"
                    cur_fps=$(LC_ALL=C awk -v f="$fps" 'BEGIN { v = int(f * 0.8 + 0.5); if (v < 6) v = 6; if (v > f) v = f; print v }')
                    webp_q=42
                    ;;
            esac
        fi

        # 计算严格偶对齐的网格几何尺寸（保障 xstack + vstack 像素级等宽与 yuv420p 偶宽高）
        geom=$(LC_ALL=C awk \
            -v tw="$target_w" -v mh="$DEFAULT_GIF_GRID_MAX_HEIGHT" -v sf="$scale_factor" \
            -v rows="$rows" -v cols="$cols" -v dn="$dar_num" -v dd="$dar_den" 'BEGIN {
                dar = (dn + 0) / (dd + 0)
                if (dar <= 0.1 || dar >= 10) dar = 16 / 9

                ctw = int(tw * (sf + 0) + 0.5)
                ctw = int(ctw / 2) * 2
                if (ctw < 320) ctw = 320

                cmh = int(mh * (sf + 0) + 0.5)
                cmh = int(cmh / 2) * 2
                if (cmh < 320) cmh = 320

                border = 1
                gutter = (ctw >= 960 ? 4 : 2)
                outer = 4
                min_cw = ((sf + 0) >= 0.99 && cols <= 4 ? 96 : 64)

                cw = int((ctw - outer * 2 - (cols - 1) * gutter - cols * border * 2) / cols)
                cw = int(cw / 2) * 2
                if (cw < min_cw) cw = min_cw

                ch = int(cw / dar + 0.5)
                ch = int(ch / 2) * 2
                if (ch < 48) ch = 48

                gh = rows * (ch + border * 2) + (rows - 1) * gutter + outer * 2
                if (gh > cmh) {
                    ch = int((cmh - outer * 2 - (rows - 1) * gutter - rows * border * 2) / rows)
                    ch = int(ch / 2) * 2
                    if (ch < 48) ch = 48
                    cw = int(ch * dar + 0.5)
                    cw = int(cw / 2) * 2
                    if (cw < 48) cw = 48
                }

                cow = cw + border * 2
                coh = ch + border * 2
                gtw = cols * cow + (cols - 1) * gutter + outer * 2
                gth = rows * coh + (rows - 1) * gutter + outer * 2
                printf "%d %d %d %d %d %d %d %d %d\n", cw, ch, border, gutter, outer, cow, coh, gtw, gth
            }')
        read -r cell_w cell_h border gutter outer cell_outer_w cell_outer_h grid_total_w grid_total_h <<< "$geom"

        # 复用 REQ-04 render_header_strip 在精确偶数尺寸 grid_total_w x header_h 上渲染方案 D 紧凑半帧高 Header + Logo
        if [ "$use_header" = "1" ]; then
            header_h=$(compute_compact_header_height "$cell_h" 84) || header_h="$cell_h"
            if [ "$header_rendered_key" != "${grid_total_w}x${header_h}" ]; then
                if ! render_header_strip "$grid_total_w" "$temp_dir/header.png" "video" "$header_h" >/dev/null || [ ! -s "$temp_dir/header.png" ]; then
                    LAST_TASK_ERROR="渲染动图拼图顶部信息栏失败"
                    progress_ui_record_failure "$fail_detail_file" "$video_file" "$LAST_TASK_ERROR"
                    if [ "${PROGRESS_UI_MANAGED:-0}" != "1" ]; then
                        progress_ui_summary "动图拼图" 0 1 "$fail_detail_file"
                    fi
                    remove_temp_path "$temp_dir"
                    return 1
                fi
                header_rendered_key="${grid_total_w}x${header_h}"
                header_has_logo="${RENDERED_HEADER_HAS_LOGO:-0}"
            fi
        fi

        # Round 0 GIF 调色板策略：有 Logo 时 192 色 full 兼顾色彩还原；无 Logo 时 128 色 diff + bayer_scale=3
        if [ "$fmt" = "gif" ] && [ "$round" -eq 0 ]; then
            if [ "$use_header" = "1" ] && [ "$header_has_logo" = "1" ]; then
                colors=192
                stats_mode="full"
                dither="sierra2_4a"
                dither_extra=""
            else
                colors=128
                stats_mode="diff"
                dither="bayer"
                dither_extra=":bayer_scale=3"
            fi
        fi

        # 时间戳字号与定位
        if [ "$use_ts" = "1" ]; then
            ts_px=$(LC_ALL=C awk -v cw="$cell_w" -v ch="$cell_h" 'BEGIN {
                m = (cw < ch ? cw : ch)
                p = int(m * 0.12 + 0.5)
                if (p < 10) p = 10
                if (p > 20) p = 20
                print p
            }')
            ts_margin=$(LC_ALL=C awk -v p="$ts_px" 'BEGIN { v = int(p * 0.35 + 0.5); print (v < 4 ? 4 : v) }')
            ts_margin_x=$(LC_ALL=C awk -v p="$ts_px" 'BEGIN { v = int(p * 0.45 + 0.5); print (v < 5 ? 5 : v) }')
            ts_box_pad=$(LC_ALL=C awk -v p="$ts_px" 'BEGIN { v = int(p * 0.18 + 0.5); print (v < 2 ? 2 : v) }')
            case "$ts_pos" in
                bottom-right) ts_xy="x=w-text_w-${ts_margin_x}:y=h-text_h-${ts_margin}" ;;
                *) ts_xy="x=(w-text_w)/2:y=h-text_h-${ts_margin}" ;;
            esac
        fi

        # 构造 N 路独立输入前 -ss 快速 seek（绝不使用单输入 trim）
        ff_inputs=()
        for (( idx = 0; idx < cell_count; idx++ )); do
            ff_inputs+=("-ss" "${timestamps[idx]}" "-t" "$eff_clip" "-i" "$abs_video")
        done
        if [ "$use_header" = "1" ]; then
            ff_inputs+=("-loop" "1" "-framerate" "$cur_fps" "-i" "header.png")
        fi

        # 构造 filter_complex（显式 xstack layout=...:shortest=1:fill=white，禁止 FFmpeg 6+ grid=）
        fc=""
        inputs_str=""
        layout_str=""
        for (( idx = 0; idx < cell_count; idx++ )); do
            r=$(( idx / cols ))
            c=$(( idx % cols ))
            x_off=$(( c * (cell_outer_w + gutter) ))
            y_off=$(( r * (cell_outer_h + gutter) ))
            if [ -n "$layout_str" ]; then
                layout_str="${layout_str}|${x_off}_${y_off}"
            else
                layout_str="${x_off}_${y_off}"
            fi
            inputs_str="${inputs_str}[c${idx}]"

            cell_chain="[${idx}:v]setpts=PTS-STARTPTS,fps=${cur_fps},scale=${cell_w}:${cell_h}:force_original_aspect_ratio=decrease:flags=lanczos,pad=${cell_w}:${cell_h}:(ow-iw)/2:(oh-ih)/2:color=black,setpts=PTS-STARTPTS"
            if [ "$use_ts" = "1" ]; then
                cell_chain="${cell_chain},drawtext=${ts_font_opt}textfile='ts_${idx}.txt':expansion=none:fontcolor=white:fontsize=${ts_px}:box=1:boxcolor=black@0.55:boxborderw=${ts_box_pad}:${ts_xy}"
            fi
            cell_chain="${cell_chain},pad=iw+$((border * 2)):ih+$((border * 2)):${border}:${border}:color=0x333333[c${idx}];"
            fc="${fc}${cell_chain}"
        done

        fc="${fc}${inputs_str}xstack=inputs=${cell_count}:layout=${layout_str}:shortest=1:fill=white,pad=iw+$((outer * 2)):ih+$((outer * 2)):${outer}:${outer}:color=white[grid]"

        if [ "$use_header" = "1" ]; then
            fc="${fc};[${cell_count}:v]setpts=PTS-STARTPTS[hdr];[hdr][grid]vstack=inputs=2:shortest=1[composed]"
            composed_lbl="composed"
        else
            composed_lbl="grid"
        fi

        if [ "$fmt" = "gif" ]; then
            fc="${fc};[${composed_lbl}]split[s0][s1];[s0]palettegen=max_colors=${colors}:stats_mode=${stats_mode}:reserve_transparent=0[p];[s1][p]paletteuse=dither=${dither}${dither_extra}:diff_mode=rectangle[out]"
        else
            fc="${fc};[${composed_lbl}]format=yuv420p[out]"
        fi

        rm -f -- "$temp_dir/attempt.${fmt}" "$temp_dir/opt.${fmt}"
        enc_rc=0

        if [ "$fmt" = "gif" ]; then
            (CDPATH='' cd -- "$temp_dir" && \
                ffmpeg -nostdin -loglevel error -y "${ff_inputs[@]}" \
                    -filter_complex "$fc" -map "[out]" -t "$eff_clip" \
                    -loop 0 -an -sn -dn "attempt.gif" </dev/null 2>"$temp_dir/ffmpeg.err") || enc_rc=$?
        else
            (CDPATH='' cd -- "$temp_dir" && \
                ffmpeg -nostdin -loglevel error -y "${ff_inputs[@]}" \
                    -filter_complex "$fc" -map "[out]" -t "$eff_clip" \
                    -c:v libwebp_anim -lossless 0 -quality "$webp_q" -compression_level 4 -loop 0 -an -sn -dn "attempt.webp" </dev/null 2>"$temp_dir/ffmpeg.err") || enc_rc=$?
        fi

        if [ "$enc_rc" -ne 0 ] || [ ! -s "$temp_dir/attempt.${fmt}" ]; then
            if [ "$round" -eq 0 ]; then
                ff_err_line=$(awk 'NF { line=$0 } END { print line }' "$temp_dir/ffmpeg.err" 2>/dev/null || true)
                LAST_TASK_ERROR="动图拼图编码失败${ff_err_line:+: $ff_err_line}"
                progress_ui_record_failure "$fail_detail_file" "$video_file" "$LAST_TASK_ERROR"
                if [ "${PROGRESS_UI_MANAGED:-0}" != "1" ]; then
                    progress_ui_summary "动图拼图" 0 1 "$fail_detail_file"
                fi
                remove_temp_path "$temp_dir"
                return 1
            fi
            break
        fi

        attempt_size=$(get_file_size "$temp_dir/attempt.${fmt}") || attempt_size=0
        if [ "$best_size" -eq 0 ] || (( attempt_size > 0 && attempt_size < best_size )); then
            cp -- "$temp_dir/attempt.${fmt}" "$temp_dir/best.${fmt}" 2>/dev/null || true
            best_size="$attempt_size"
        fi

        if (( target_bytes <= 0 )) || (( best_size <= target_bytes )); then
            break
        fi

        if [ "$fmt" = "gif" ] && [ "$round" -eq 0 ] && [ "$has_gifsicle" = "1" ]; then
            if (CDPATH='' cd -- "$temp_dir" && \
                gifsicle -O3 --lossy=80 "attempt.gif" -o "opt.gif" </dev/null 2>/dev/null) && \
                [ -s "$temp_dir/opt.gif" ]; then
                opt_size=$(get_file_size "$temp_dir/opt.gif") || opt_size=0
                if (( opt_size > 0 && opt_size < best_size )); then
                    cp -- "$temp_dir/opt.gif" "$temp_dir/best.gif" 2>/dev/null || true
                    best_size="$opt_size"
                fi
                if (( best_size <= target_bytes )); then
                    break
                fi
            fi
        fi

        if [ "$fmt" = "gif" ] && [ "$round" -eq 3 ] && [ "$has_gifsicle" = "1" ]; then
            if (CDPATH='' cd -- "$temp_dir" && \
                gifsicle -O3 --lossy=100 "attempt.gif" -o "opt.gif" </dev/null 2>/dev/null) && \
                [ -s "$temp_dir/opt.gif" ]; then
                opt_size=$(get_file_size "$temp_dir/opt.gif") || opt_size=0
                if (( opt_size > 0 && opt_size < best_size )); then
                    cp -- "$temp_dir/opt.gif" "$temp_dir/best.gif" 2>/dev/null || true
                    best_size="$opt_size"
                fi
            fi
        fi
    done

    if [ ! -s "$temp_dir/best.${fmt}" ]; then
        LAST_TASK_ERROR="动图拼图生成失败（无有效输出）"
        progress_ui_record_failure "$fail_detail_file" "$video_file" "$LAST_TASK_ERROR"
        if [ "${PROGRESS_UI_MANAGED:-0}" != "1" ]; then
            progress_ui_summary "动图拼图" 0 1 "$fail_detail_file"
        fi
        remove_temp_path "$temp_dir"
        return 1
    fi

    if ! atomic_publish_file "$temp_dir/best.${fmt}" "$output_path"; then
        LAST_TASK_ERROR="保存动图拼图失败: $output_path"
        progress_ui_record_failure "$fail_detail_file" "$video_file" "$LAST_TASK_ERROR"
        if [ "${PROGRESS_UI_MANAGED:-0}" != "1" ]; then
            progress_ui_summary "动图拼图" 0 1 "$fail_detail_file"
        fi
        remove_temp_path "$temp_dir"
        return 1
    fi

    progress_ui_render "$video_file" "正在作图" "$ui_cur" "$ui_tot" 100
    remove_temp_path "$temp_dir"
    best_mb=$(LC_ALL=C awk -v s="$best_size" 'BEGIN { printf "%.2f", s / 1048576 }')
    local grid_hint="输出文件: ${output_path} (${best_mb}MB)"
    if (( target_bytes > 0 )) && (( best_size > target_bytes )); then
        grid_hint="${grid_hint}（注: 经 3 轮收敛后仍超上限 ${req_max_mb}MB，已保留最小版本）"
    fi
    if [ "${PROGRESS_UI_MANAGED:-0}" != "1" ]; then
        progress_ui_summary "动图拼图" 1 0 "" "$grid_hint"
    fi
    return 0
}

# 批量（或单视频）生成 R×C 动图拼图（仅清理 $THUMBS_DIR/gif/grid/ 与 $THUMB_MARKER_DIR/anim_grid/，绝不触碰静态图与 gif/clips/）
run_gif_grid_batch() {
    local grid_spec="${GIF_GRID_SPEC:-$DEFAULT_GIF_GRID_SPEC}"
    local lower_grid="" rows=4 cols=4 fmt=""
    local safe_src="" escaped_thumbs="" f="" video="" safe_vid=""
    local filename="" relative_path="" output_path=""
    local current=0 failed=0 generated=0 progress_percent=0 rc=0

    clear_screen
    echo "====== 生成视频动图拼图 ======"

    # 前置依赖与参数校验（失败时不创建空目录、不清理已有产物）
    if ! command -v ffmpeg &>/dev/null || ! command -v ffprobe &>/dev/null; then
        color_echo "31" "错误: 缺少 ffmpeg 或 ffprobe，无法生成动图拼图" >&2
        show_separator
        pause_and_continue
        return 1
    fi

    lower_grid=$(to_lower "$grid_spec")
    if is_gif_grid_1x1 "$lower_grid"; then
        color_echo "31" "错误: 动图拼图不支持 1x1 网格（FFmpeg xstack 要求至少 2 格），请改用单段动图（--generate-gif）" >&2
        show_separator
        pause_and_continue
        return 1
    fi
    if ! validate_gif_grid_spec "$lower_grid"; then
        color_echo "31" "错误: 无效的动图拼图网格 '$grid_spec'（仅支持 RxC，1<=R<=6, 1<=C<=6 且 2<=R*C<=25）" >&2
        show_separator
        pause_and_continue
        return 1
    fi
    rows=$(( 10#${lower_grid%x*} ))
    cols=$(( 10#${lower_grid#*x} ))

    if ! check_gif_format_encoder "${GIF_FORMAT:-$DEFAULT_GIF_FORMAT}"; then
        show_separator
        pause_and_continue
        return 1
    fi
    fmt="$EFFECTIVE_GIF_FORMAT"

    analyze_source_path || true

    # 若通过 --gif-video 显式指定了单个目标视频，仅生成该视频的动图拼图，不清空已有批量产物
    if [ -n "${CLI_GIF_VIDEO:-}" ]; then
        if ! resolve_gif_target_video; then
            show_separator
            pause_and_continue
            return 1
        fi
        local target_vid="$RESOLVED_GIF_VIDEO"
        local target_parent=""
        if [ -z "${THUMBS_DIR:-}" ]; then
            target_parent=$(dirname -- "$target_vid")
            if [ "$target_parent" = "/" ]; then
                THUMBS_DIR="/thumbs_$(basename -- "$(safe_path "$target_vid")")"
            else
                THUMBS_DIR="${target_parent}/thumbs_$(basename -- "$(safe_path "$target_vid")")"
            fi
        fi
        set_thumbnail_relative_path "$target_vid"
        relative_path="$THUMB_RELATIVE_PATH"
        output_path="${THUMBS_DIR}/gif/grid/${relative_path}_${rows}x${cols}_anim.${fmt}"
        THUMB_FONT_FAILED="0"
        PROGRESS_UI_SUMMARY_SHOWN="0"
        rc=0
        generate_video_gif_grid \
            "$target_vid" \
            "$output_path" \
            "$lower_grid" \
            "${GIF_CLIP_SEC:-$DEFAULT_GIF_GRID_CLIP_SEC}" \
            "$fmt" \
            "${CLI_GIF_FPS:-$DEFAULT_GIF_GRID_FPS}" \
            "${CLI_GIF_WIDTH:-$DEFAULT_GIF_GRID_WIDTH}" \
            "${GIF_MAX_MB:-$DEFAULT_GIF_GRID_MAX_MB}" || rc=$?
        if [ "${PROGRESS_UI_SUMMARY_SHOWN:-0}" != "1" ]; then
            show_separator
            pause_and_continue
        fi
        return "$rc"
    fi

    if [ "$SOURCE_KIND" = "unknown" ]; then
        color_echo "31" "错误: 源路径不存在或无效: $SRC_DIR" >&2
        show_separator
        pause_and_continue
        return 1
    fi
    if [ "$SOURCE_KIND" = "file" ] && ! is_video_file "$SRC_DIR"; then
        color_echo "31" "错误: 源文件不是受支持的视频格式: $SRC_DIR" >&2
        show_separator
        pause_and_continue
        return 1
    fi

    echo "正在扫描视频文件..."
    total_videos=0
    video_files=()

    if [ "$SOURCE_KIND" = "file" ]; then
        video_files=("$SRC_DIR")
        total_videos=1
    else
        safe_src=$(safe_path "$SRC_DIR")
        escaped_thumbs=$(escape_find_pattern "$(safe_path "$THUMBS_DIR")")
        while IFS= read -r -d '' f; do
            total_videos=$((total_videos + 1))
            video_files+=("$f")
        done < <(find -L "$safe_src" -path "$escaped_thumbs" -prune -o -type f \
            \( -iname '*.mp4' -o -iname '*.avi' -o -iname '*.mkv' -o -iname '*.mov' \
            -o -iname '*.wmv' -o -iname '*.flv' -o -iname '*.webm' -o -iname '*.m4v' \
            -o -iname '*.3gp' -o -iname '*.ts' \) -print0 2>/dev/null)
    fi

    if [ "$total_videos" -eq 0 ]; then
        color_echo "31" "未找到支持的视频文件" >&2
        echo "请检查源路径: $SRC_DIR"
        show_separator
        pause_and_continue
        return 1
    fi

    echo "找到 $total_videos 个视频文件（网格: ${rows}×${cols}, 格式: ${fmt}）"
    show_separator

    if [ -z "$THUMB_MARKER_DIR" ]; then
        THUMB_MARKER_DIR="${THUMBS_DIR%/}/.pending"
    fi
    THUMB_FONT_FAILED="0"

    if ! mkdir -p -- "$THUMBS_DIR/gif/grid" || ! mkdir -p -- "$THUMB_MARKER_DIR"; then
        color_echo "31" "错误: 无法创建动图拼图目录或标识目录: $THUMBS_DIR" >&2
        show_separator
        pause_and_continue
        return 1
    fi

    # 严格隔离清理：仅清理 gif/grid/ 与 .pending/anim_grid/，绝不触碰静态缩略图或 gif/clips/
    rm -rf -- "$THUMBS_DIR/gif/grid" "$THUMB_MARKER_DIR/anim_grid"
    mkdir -p -- "$THUMBS_DIR/gif/grid" || {
        color_echo "31" "错误: 无法重建动图拼图输出目录: $THUMBS_DIR/gif/grid" >&2
        show_separator
        pause_and_continue
        return 1
    }

    create_thumbnail_markers "anim_grid" || {
        color_echo "31" "错误: 无法创建动图拼图完成度标识" >&2
        show_separator
        pause_and_continue
        return 1
    }

    local fail_detail_file=""
    fail_detail_file=$(mktemp) || return 1
    register_temp_path "$fail_detail_file" || { rm -f -- "$fail_detail_file"; return 1; }

    local prev_managed="${PROGRESS_UI_MANAGED:-0}"
    local prev_suppress="${PROGRESS_UI_SUPPRESS_LOGS:-0}"
    PROGRESS_UI_MANAGED="1"
    PROGRESS_UI_SUPPRESS_LOGS="1"
    progress_ui_init
    for video in "${video_files[@]}"; do
        current=$((current + 1))
        PROGRESS_UI_BATCH_CUR="$current"
        PROGRESS_UI_BATCH_TOTAL="$total_videos"
        progress_ui_render "$video" "正在作图" "$current" "$total_videos" 5

        set_thumbnail_relative_path "$video"
        relative_path="$THUMB_RELATIVE_PATH"
        output_path="${THUMBS_DIR}/gif/grid/${relative_path}_${rows}x${cols}_anim.${fmt}"

        rc=0
        generate_video_gif_grid \
            "$video" \
            "$output_path" \
            "$lower_grid" \
            "${GIF_CLIP_SEC:-$DEFAULT_GIF_GRID_CLIP_SEC}" \
            "$fmt" \
            "${CLI_GIF_FPS:-$DEFAULT_GIF_GRID_FPS}" \
            "${CLI_GIF_WIDTH:-$DEFAULT_GIF_GRID_WIDTH}" \
            "${GIF_MAX_MB:-$DEFAULT_GIF_GRID_MAX_MB}" || rc=$?
        if [ "$rc" -eq 0 ]; then
            generated=$((generated + 1))
            remove_thumbnail_marker "anim_grid" "$video"
            progress_ui_render "$video" "正在作图" "$current" "$total_videos" 100
        else
            failed=$((failed + 1))
            progress_ui_record_failure "$fail_detail_file" "$video" "${LAST_TASK_ERROR:-动图拼图生成失败}"
        fi
    done

    PROGRESS_UI_MANAGED="$prev_managed"
    PROGRESS_UI_SUPPRESS_LOGS="$prev_suppress"
    PROGRESS_UI_BATCH_CUR="0"
    PROGRESS_UI_BATCH_TOTAL="0"

    if ! has_pending_thumbnail_markers "$THUMB_MARKER_DIR/anim_grid"; then
        rm -rf -- "$THUMB_MARKER_DIR/anim_grid"
    fi
    if ! has_pending_thumbnail_markers "$THUMB_MARKER_DIR"; then
        if [ -n "$THUMB_MARKER_DIR" ] && [ "$THUMB_MARKER_DIR" = "${THUMBS_DIR%/}/.pending" ] && [ -d "$THUMB_MARKER_DIR" ]; then
            rm -rf -- "$THUMB_MARKER_DIR"
        fi
    fi

    local batch_hint=""
    [ "$generated" -gt 0 ] && batch_hint="输出目录: $THUMBS_DIR/gif/grid"
    progress_ui_summary "动图拼图" "$generated" "$failed" "$fail_detail_file" "$batch_hint"
    remove_temp_path "$fail_detail_file"

    if (( failed > 0 )); then
        return 1
    fi
    return 0
}

# 交互式动图制作子菜单（方案 B 主菜单 [4]）
generate_animated_media_menu() {
    local sub_choice="" target_vid="" start_in="" mode_in="" end_in="" dur_in=""
    local fmt_in="" fps_in="" width_in="" mb_in="" grid_in="" clip_in="" lower_grid=""
    local rows=4 cols=4 relative_path="" output_path="" fmt=""

    while true; do
        clear_screen
        analyze_source_path || true
        show_separator
        printf '  制作视频动图\n'
        show_separator
        echo "当前任务路径: ${SRC_DIR:-未设置} [$(format_source_kind)]"
        echo "当前默认配置: 格式=${GIF_FORMAT} | 上限=$([ "$GIF_MAX_MB" = "0" ] && printf '不限制' || printf '%sMB' "$GIF_MAX_MB") | 拼图=${GIF_GRID_SPEC} (${GIF_CLIP_SEC}s/格)"
        show_thin_separator
        echo "  1. 制作单段精彩动图"
        echo "  2. 制作 4x4 动图拼图（单个视频）"
        echo "  3. 批量制作目录 4x4 动图拼图"
        echo "  4. 动图默认参数设置"
        echo "  0. 返回主菜单"
        show_separator

        if ! IFS= read -rp "请选择动图功能 [0-4]: " sub_choice; then
            printf '\n'
            return 0
        fi

        case "$sub_choice" in
            1)
                if ! command -v ffmpeg &>/dev/null || ! command -v ffprobe &>/dev/null; then
                    color_echo "31" "错误: 缺少 ffmpeg 或 ffprobe，无法制作单段动图"
                    pause_and_continue
                    continue
                fi
                if [ "$SOURCE_KIND" = "file" ] && is_video_file "$SRC_DIR"; then
                    target_vid="$SRC_DIR"
                    echo "目标视频: $target_vid"
                else
                    if ! select_video_from_current_dir; then
                        pause_and_continue
                        continue
                    fi
                    target_vid="$SELECTED_VIDEO_PATH"
                fi
                get_video_info "$target_vid"
                echo "已选视频: ${VIDEO_INFO_FILENAME}（分辨率 ${VIDEO_INFO_RESOLUTION}，时长 ${VIDEO_INFO_DURATION_HMS}）"
                show_separator

                if ! IFS= read -rp "起始时间（秒 / MM:SS / HH:MM:SS，默认 0）: " start_in; then
                    printf '\n'
                    return 0
                fi
                [ -n "$start_in" ] || start_in="0"

                echo "时间范围指定方式: 1) 起点 + 时长（默认 ${DEFAULT_GIF_SINGLE_DURATION}s）  2) 起点 ~ 终点"
                if ! IFS= read -rp "请选择方式 (1/2，默认 1): " mode_in; then
                    printf '\n'
                    return 0
                fi
                end_in=""
                dur_in=""
                if [ "$mode_in" = "2" ]; then
                    if ! IFS= read -rp "结束时间（秒 / MM:SS / HH:MM:SS）: " end_in; then
                        printf '\n'
                        return 0
                    fi
                else
                    if ! IFS= read -rp "截取时长秒数（默认 ${DEFAULT_GIF_SINGLE_DURATION}）: " dur_in; then
                        printf '\n'
                        return 0
                    fi
                    [ -n "$dur_in" ] || dur_in="$DEFAULT_GIF_SINGLE_DURATION"
                fi

                if ! IFS= read -rp "输出格式（gif/webp，默认 ${GIF_FORMAT}）: " fmt_in; then
                    printf '\n'
                    return 0
                fi
                [ -n "$fmt_in" ] || fmt_in="$GIF_FORMAT"

                if ! IFS= read -rp "长边最大像素（默认 ${DEFAULT_GIF_SINGLE_WIDTH}）: " width_in; then
                    printf '\n'
                    return 0
                fi
                [ -n "$width_in" ] || width_in="$DEFAULT_GIF_SINGLE_WIDTH"

                if ! IFS= read -rp "帧率 fps（4-24，默认 ${DEFAULT_GIF_SINGLE_FPS}）: " fps_in; then
                    printf '\n'
                    return 0
                fi
                [ -n "$fps_in" ] || fps_in="$DEFAULT_GIF_SINGLE_FPS"

                if ! IFS= read -rp "体积上限 MB（0 为不限制，默认 ${GIF_MAX_MB}）: " mb_in; then
                    printf '\n'
                    return 0
                fi
                [ -n "$mb_in" ] || mb_in="$GIF_MAX_MB"

                THUMB_FONT_FAILED="0"
                PROGRESS_UI_SUMMARY_SHOWN="0"
                generate_single_gif "$target_vid" "$start_in" "$end_in" "$dur_in" "$fmt_in" "$fps_in" "$width_in" "$mb_in" || true
                if [ "${PROGRESS_UI_SUMMARY_SHOWN:-0}" != "1" ]; then
                    show_separator
                    pause_and_continue
                fi
                ;;
            2)
                if ! command -v ffmpeg &>/dev/null || ! command -v ffprobe &>/dev/null; then
                    color_echo "31" "错误: 缺少 ffmpeg 或 ffprobe，无法制作动图拼图"
                    pause_and_continue
                    continue
                fi
                if [ "$SOURCE_KIND" = "file" ] && is_video_file "$SRC_DIR"; then
                    target_vid="$SRC_DIR"
                    echo "目标视频: $target_vid"
                else
                    if ! select_video_from_current_dir; then
                        pause_and_continue
                        continue
                    fi
                    target_vid="$SELECTED_VIDEO_PATH"
                fi
                get_video_info "$target_vid"
                echo "已选视频: ${VIDEO_INFO_FILENAME}（分辨率 ${VIDEO_INFO_RESOLUTION}，时长 ${VIDEO_INFO_DURATION_HMS}）"
                show_separator

                if ! IFS= read -rp "网格行列 RxC（默认 ${GIF_GRID_SPEC}，如 4x4/3x3/2x2）: " grid_in; then
                    printf '\n'
                    return 0
                fi
                [ -n "$grid_in" ] || grid_in="$GIF_GRID_SPEC"
                lower_grid=$(to_lower "$grid_in")
                if is_gif_grid_1x1 "$lower_grid"; then
                    color_echo "31" "错误: 动图拼图不支持 1x1 网格，请改用菜单 [1] 制作单段精彩动图"
                    pause_and_continue
                    continue
                fi
                if ! validate_gif_grid_spec "$lower_grid"; then
                    color_echo "31" "错误: 无效网格 '$grid_in'（仅支持 1<=R,C<=6 且 2<=R*C<=25）"
                    pause_and_continue
                    continue
                fi
                rows=$(( 10#${lower_grid%x*} ))
                cols=$(( 10#${lower_grid#*x} ))

                if ! IFS= read -rp "每格片段时长秒数（0.5-5.0，默认 ${GIF_CLIP_SEC}）: " clip_in; then
                    printf '\n'
                    return 0
                fi
                [ -n "$clip_in" ] || clip_in="$GIF_CLIP_SEC"

                if ! IFS= read -rp "输出格式（gif/webp，默认 ${GIF_FORMAT}）: " fmt_in; then
                    printf '\n'
                    return 0
                fi
                [ -n "$fmt_in" ] || fmt_in="$GIF_FORMAT"
                if ! check_gif_format_encoder "$fmt_in"; then
                    pause_and_continue
                    continue
                fi
                fmt="$EFFECTIVE_GIF_FORMAT"

                if ! IFS= read -rp "目标画布总宽像素（默认 ${DEFAULT_GIF_GRID_WIDTH}）: " width_in; then
                    printf '\n'
                    return 0
                fi
                [ -n "$width_in" ] || width_in="$DEFAULT_GIF_GRID_WIDTH"

                if ! IFS= read -rp "帧率 fps（4-24，默认 ${DEFAULT_GIF_GRID_FPS}）: " fps_in; then
                    printf '\n'
                    return 0
                fi
                [ -n "$fps_in" ] || fps_in="$DEFAULT_GIF_GRID_FPS"

                if ! IFS= read -rp "体积上限 MB（0 为不限制，默认 ${GIF_MAX_MB}）: " mb_in; then
                    printf '\n'
                    return 0
                fi
                [ -n "$mb_in" ] || mb_in="$GIF_MAX_MB"

                set_thumbnail_relative_path "$target_vid"
                relative_path="$THUMB_RELATIVE_PATH"
                output_path="${THUMBS_DIR}/gif/grid/${relative_path}_${rows}x${cols}_anim.${fmt}"
                THUMB_FONT_FAILED="0"
                PROGRESS_UI_SUMMARY_SHOWN="0"
                generate_video_gif_grid "$target_vid" "$output_path" "$lower_grid" "$clip_in" "$fmt" "$fps_in" "$width_in" "$mb_in" || true
                if [ "${PROGRESS_UI_SUMMARY_SHOWN:-0}" != "1" ]; then
                    show_separator
                    pause_and_continue
                fi
                ;;
            3)
                run_gif_grid_batch || true
                ;;
            4)
                configure_gif_settings
                ;;
            0)
                return 0
                ;;
            *)
                echo "无效选择，请重新输入"
                pause_and_continue
                ;;
        esac
    done
}

# 生成高熵随机短链前缀（96-bit 十六进制），替代可枚举时间戳
generate_random_slug() {
    local slug=""
    if command -v openssl &>/dev/null; then
        slug=$(openssl rand -hex 12 2>/dev/null || true)
    fi
    if [ -z "$slug" ] && [ -r /dev/urandom ]; then
        slug=$(LC_ALL=C od -An -tx1 -N12 /dev/urandom 2>/dev/null | tr -d ' \t\r\n' || true)
    fi
    if [ -z "$slug" ]; then
        slug=$(printf '%04x%04x%04x%04x%04x%04x' \
            "$RANDOM" "$RANDOM" "$RANDOM" "$RANDOM" "$RANDOM" "$RANDOM")
    fi
    printf '%s\n' "$slug"
}

# 从上传响应 JSON 中严格提取并反转义 "url" 字段（仅接受单行无空白 https:// 地址）
extract_json_url() {
    local json_file="$1"
    local extracted=""

    if command -v jq &>/dev/null; then
        if jq -e 'type == "object"' "$json_file" >/dev/null 2>&1; then
            extracted=$(jq -r 'if (.url | type) == "string" then .url else empty end' "$json_file" 2>/dev/null || true)
        else
            return 1
        fi
    elif command -v python3 &>/dev/null; then
        extracted=$(python3 -c '
import json, sys
try:
    with open(sys.argv[1], "r", encoding="utf-8") as fh:
        data = json.load(fh)
except Exception:
    sys.exit(1)
if isinstance(data, dict) and isinstance(data.get("url"), str):
    sys.stdout.write(data["url"])
' "$json_file" 2>/dev/null) || return 1
    else
        extracted=$(awk '
            { buf = buf $0 }
            END {
                if (match(buf, /"url"[[:space:]]*:[[:space:]]*"([^"\\]|\\.)*"/)) {
                    s = substr(buf, RSTART, RLENGTH)
                    sub(/^"url"[[:space:]]*:[[:space:]]*"/, "", s)
                    sub(/"$/, "", s)
                    gsub(/\\\//, "/", s)
                    print s
                }
            }
        ' "$json_file" 2>/dev/null || true)
    fi

    case "$extracted" in
        *$'\n'*|*$'\r'*|*[[:space:]]*) return 1 ;;
        https://?*) printf '%s\n' "$extracted"; return 0 ;;
        *) return 1 ;;
    esac
}

# 上传thumbs文件夹
upload_thumbs() {
    clear_screen
    echo "====== 上传缩略图文件夹 ======"

    analyze_source_path
    if [ "$SOURCE_KIND" = "unknown" ] || [ -z "$THUMBS_DIR" ]; then
        color_echo "31" "错误: 源路径不存在或无效: $SRC_DIR"
        show_separator
        pause_and_continue
        return 1
    fi

    local thumbs_dir="$THUMBS_DIR"
    local safe_thumbs marker_dir
    safe_thumbs=$(safe_path "$thumbs_dir")
    if [ ! -d "$safe_thumbs" ]; then
        color_echo "31" "错误: 无法找到缩略图目录: $thumbs_dir"
        show_separator
        pause_and_continue
        return 1
    fi

    marker_dir="${THUMB_MARKER_DIR:-${thumbs_dir%/}/.pending}"
    if [ -d "$marker_dir" ] && has_pending_thumbnail_markers "$marker_dir"; then
        color_echo "31" "错误: 检测到未删除的缩略图标识，生成流程尚未全部成功"
        echo "标识目录: $marker_dir"
        show_separator
        pause_and_continue
        return 1
    fi
    if ! command -v curl &>/dev/null; then
        color_echo "31" "错误: curl未安装，无法上传文件"
        show_separator
        pause_and_continue
        return 1
    fi
    if ! command -v 7z &>/dev/null; then
        color_echo "31" "错误: 7z未安装，无法压缩缩略图"
        show_separator
        pause_and_continue
        return 1
    fi

    local abs_thumbs_dir thumbs_parent thumbs_base
    abs_thumbs_dir=$(CDPATH='' cd -- "$safe_thumbs" 2>/dev/null && pwd) || {
        color_echo "31" "错误: 无法访问缩略图目录: $thumbs_dir"
        show_separator
        pause_and_continue
        return 1
    }
    thumbs_parent=$(CDPATH='' cd -- "$(dirname -- "$safe_thumbs")" 2>/dev/null && pwd) || {
        color_echo "31" "错误: 无法访问缩略图父目录: $thumbs_dir"
        show_separator
        pause_and_continue
        return 1
    }
    thumbs_base=$(basename -- "$safe_thumbs")

    # 分别统计静态缩略图（排除 ./.pending 与顶层 ./gif）与顶层 ./gif/ 动图子目录（含 GIF 与 WebP）
    local static_size=0 static_count=0 gif_size=0 gif_count=0
    local folder_size=0 file_count=0 file_size=0 rel_file="" file=""
    while IFS= read -r -d '' rel_file; do
        file="$abs_thumbs_dir/${rel_file#./}"
        file_size=$(get_file_size "$file") || continue
        static_size=$((static_size + file_size))
        static_count=$((static_count + 1))
    done < <(CDPATH='' cd -- "$abs_thumbs_dir" && find -L . \( -path './.pending' -o -path './gif' \) -prune -o -type f -print0 2>/dev/null)

    if [ -d "$abs_thumbs_dir/gif" ]; then
        while IFS= read -r -d '' rel_file; do
            file="$abs_thumbs_dir/${rel_file#./}"
            file_size=$(get_file_size "$file") || continue
            gif_size=$((gif_size + file_size))
            gif_count=$((gif_count + 1))
        done < <(CDPATH='' cd -- "$abs_thumbs_dir" && find -L ./gif -type f -print0 2>/dev/null)
    fi

    folder_size=$((static_size + gif_size))
    file_count=$((static_count + gif_count))

    if (( file_count == 0 )); then
        color_echo "31" "错误: 缩略图目录中没有可上传文件"
        show_separator
        pause_and_continue
        return 1
    fi

    local max_size=26214400 volume_size=25000000
    echo "thumbs文件夹统计:"
    echo "  总文件数量: $file_count"
    LC_ALL=C awk -v size="$folder_size" 'BEGIN {printf "  总大小: %.1fMB\n", size / 1048576}'
    if (( gif_count > 0 )); then
        LC_ALL=C awk -v sc="$static_count" -v ss="$static_size" 'BEGIN {printf "    - 静态缩略图: %d 个 (%.1fMB)\n", sc, ss / 1048576}'
        LC_ALL=C awk -v gc="$gif_count" -v gs="$gif_size" 'BEGIN {printf "    - 动图目录 gif/: %d 个 (%.1fMB)\n", gc, gs / 1048576}'
    fi

    # 决定是否包含顶层 gif/ 动图子目录（CLI 默认包含，--upload-exclude-gif 排除；交互模式默认 y 确认）
    local include_gif_upload="y" gif_confirm="" parsed_gif_confirm=""
    if (( gif_count > 0 )); then
        if [ "${CLI_UPLOAD_INCLUDE_GIF:-}" = "n" ]; then
            include_gif_upload="n"
        elif [ "${CLI_UPLOAD_INCLUDE_GIF:-}" = "y" ]; then
            include_gif_upload="y"
        elif [ "${INTERACTIVE_MODE:-0}" = "1" ] && [ "${AUTO_YES:-0}" != "1" ]; then
            if (( folder_size > max_size )); then
                if IFS= read -rp "是否将 gif/ 动图一并打包上传？（含动图将触发 7z 25MB 分卷，默认 y）(y/n): " gif_confirm; then
                    if parsed_gif_confirm=$(parse_yes_no "$gif_confirm" "y"); then
                        include_gif_upload="$parsed_gif_confirm"
                    else
                        color_echo "33" "⚠️ 无效输入 '$gif_confirm'，默认包含 gif/"
                    fi
                fi
            else
                if IFS= read -rp "是否将 gif/ 动图一并打包上传？(y/n，默认 y): " gif_confirm; then
                    if parsed_gif_confirm=$(parse_yes_no "$gif_confirm" "y"); then
                        include_gif_upload="$parsed_gif_confirm"
                    else
                        color_echo "33" "⚠️ 无效输入 '$gif_confirm'，默认包含 gif/"
                    fi
                fi
            fi
        else
            include_gif_upload="y"
        fi
    fi

    local -a sevenz_excludes=("-xr!.pending")
    if (( gif_count > 0 )) && [ "$include_gif_upload" = "n" ]; then
        if (( static_count == 0 )); then
            color_echo "31" "错误: 排除 gif/ 后缩略图目录中没有可上传文件"
            show_separator
            pause_and_continue
            return 1
        fi
        # 精准排除顶层 gif/ 动图子目录（禁止递归 -xr!gif，避免误排 detailed/ 下同名子目录）
        sevenz_excludes+=("-x!${thumbs_base}/gif" "-x!${thumbs_base}/gif/*")
        LC_ALL=C awk -v sc="$static_count" -v ss="$static_size" \
            'BEGIN {printf "已排除顶层 gif/ 动图目录，本次打包静态缩略图: %d 个 (%.1fMB)\n", sc, ss / 1048576}'
    fi

    local temp_dir archive
    local actual_size upload_failed=0 vol_name
    local -a upload_files=()
    temp_dir=$(mktemp -d) || {
        color_echo "31" "✗ 无法创建临时目录"
        show_separator
        pause_and_continue
        return 1
    }
    temp_dir=$(CDPATH='' cd -- "$temp_dir" 2>/dev/null && pwd) || {
        color_echo "31" "✗ 无法解析临时目录路径"
        show_separator
        pause_and_continue
        return 1
    }
    register_temp_path "$temp_dir" || {
        rm -rf -- "$temp_dir"
        show_separator
        pause_and_continue
        return 1
    }
    archive="$temp_dir/thumbs.7z"

    echo "正在压缩..."
    if ! (CDPATH='' cd -- "$thumbs_parent" && \
        7z a -t7z -m0=lzma2 -mx=9 -l "${sevenz_excludes[@]}" -- "$archive" "$thumbs_base" >/dev/null); then
        color_echo "31" "✗ 压缩失败"
        remove_temp_path "$temp_dir"
        show_separator
        pause_and_continue
        return 1
    fi

    actual_size=$(get_file_size "$archive") || {
        color_echo "31" "✗ 无法读取压缩包大小"
        remove_temp_path "$temp_dir"
        show_separator
        pause_and_continue
        return 1
    }
    if (( actual_size > max_size )); then
        echo "压缩文件超过25MB，正在重新创建分卷..."
        rm -f -- "$archive"
        if ! (CDPATH='' cd -- "$thumbs_parent" && \
            7z a -t7z -m0=lzma2 -mx=9 -l "${sevenz_excludes[@]}" -v"${volume_size}b" -- "$archive" "$thumbs_base" >/dev/null); then
            color_echo "31" "✗ 分卷压缩失败"
            remove_temp_path "$temp_dir"
            show_separator
            pause_and_continue
            return 1
        fi
        while IFS= read -r vol_name; do
            vol_name="${vol_name#./}"
            [ -n "$vol_name" ] || continue
            upload_files+=("$temp_dir/$vol_name")
        done < <(CDPATH='' cd -- "$temp_dir" && find . -maxdepth 1 -type f -name 'thumbs.7z.*' | LC_ALL=C sort)
    else
        upload_files+=("$archive")
    fi

    if (( ${#upload_files[@]} == 0 )); then
        color_echo "31" "✗ 未找到压缩产物"
        remove_temp_path "$temp_dir"
        show_separator
        pause_and_continue
        return 1
    fi

    local current=0
    for file in "${upload_files[@]}"; do
        current=$((current + 1))
        echo "正在上传 [$current/${#upload_files[@]}]: $(basename -- "$(safe_path "$file")")"
        upload_single_file "$file" || upload_failed=$((upload_failed + 1))
    done
    remove_temp_path "$temp_dir"

    show_separator
    if (( upload_failed > 0 )); then
        color_echo "31" "✗ 上传结束，失败 $upload_failed 个文件"
        show_separator
        pause_and_continue
        return 1
    fi

    color_echo "32" "✓ thumbs文件夹上传完成"
    show_separator
    pause_and_continue
    return 0
}

# 上传种子文件
upload_torrent() {
    clear_screen
    echo "====== 上传种子文件 ======"

    if ! command -v curl &>/dev/null; then
        color_echo "31" "错误: curl未安装，无法上传文件"
        show_separator
        pause_and_continue
        return 1
    fi

    analyze_source_path
    if [ "$SOURCE_KIND" = "unknown" ]; then
        color_echo "31" "错误: 源路径不存在或无效: $SRC_DIR"
        show_separator
        pause_and_continue
        return 1
    fi

    local dir_name safe_tdir norm_tdir torrent_file
    if [ "$SOURCE_KIND" = "file" ]; then
        dir_name="$SOURCE_STEM"
    else
        dir_name="$SOURCE_BASENAME"
    fi
    safe_tdir=$(safe_path "$TORRENT_DIR")
    norm_tdir=$(normalize_path "$safe_tdir" 2>/dev/null) || norm_tdir="$TORRENT_DIR"
    torrent_file="${norm_tdir%/}/${dir_name}.torrent"

    if [ ! -f "$torrent_file" ]; then
        color_echo "31" "错误: 种子文件不存在，请先生成种子文件"
        echo "种子文件路径: $torrent_file"
        show_separator
        pause_and_continue
        return 1
    fi

    local upload_service="${SEEDER_UPLOAD_URL:-https://pb.o1o.zip}"
    color_echo "33" "⚠️ 隐私安全警告: .torrent 种子文件可能包含您的私有 PT Tracker Passkey！"
    color_echo "33" "   将种子上传至公开第三方暂存服务（$upload_service）存在 Passkey 泄露与账号风控风险。"

    if [ "${ALLOW_PUBLIC_TORRENT_UPLOAD:-0}" != "1" ] && [ "${SEEDER_ALLOW_PUBLIC_UPLOAD:-0}" != "1" ]; then
        if [ "${AUTO_YES:-0}" = "1" ]; then
            color_echo "31" "✗ 已取消上传：为防止 Passkey 泄露，非交互模式上传 .torrent 需显式指定 --allow-public-upload"
            show_separator
            pause_and_continue
            return 1
        fi
        local confirm_upload="" parsed_confirm=""
        if ! IFS= read -rp "确认仍要将种子文件上传到公开临时服务器？(y/n，默认n): " confirm_upload; then
            printf '\n'
            color_echo "31" "✗ 已取消上传（非交互环境请显式指定 --allow-public-upload）"
            show_separator
            pause_and_continue
            return 1
        fi
        if ! parsed_confirm=$(parse_yes_no "$confirm_upload" "n") || [ "$parsed_confirm" != "y" ]; then
            echo "已取消上传种子文件"
            show_separator
            pause_and_continue
            return 1
        fi
    fi

    echo "正在上传种子文件: $(basename -- "$(safe_path "$torrent_file")")"
    local upload_status=0
    upload_single_file "$torrent_file" || upload_status=$?
    show_separator
    pause_and_continue
    return "$upload_status"
}

# 上传单个文件
upload_single_file() {
    local file_path="$1"
    local safe_file filename file_size size_str="" gb_size mb_size

    if ! command -v curl &>/dev/null; then
        color_echo "31" "✗ curl未安装，无法上传文件"
        return 1
    fi

    safe_file=$(safe_path "$file_path")
    filename=$(basename -- "$safe_file")
    echo "正在上传: $filename"

    if [ ! -f "$safe_file" ]; then
        color_echo "31" "✗ 文件不存在: $file_path"
        return 1
    fi

    if ! file_size=$(get_file_size "$safe_file"); then
        color_echo "31" "✗ 无法读取文件大小: $file_path"
        return 1
    fi

    if [ "$file_size" -gt 1073741824 ]; then
        gb_size=$(awk -v s="$file_size" 'BEGIN {printf "%.1f", s / 1073741824}')
        size_str="${gb_size}GB"
    else
        mb_size=$(awk -v s="$file_size" 'BEGIN {printf "%.1f", s / 1048576}')
        size_str="${mb_size}MB"
    fi
    echo "文件大小: $size_str"

    local max_size=26214400
    if [ "$file_size" -gt "$max_size" ]; then
        color_echo "33" "⚠️ 警告: 文件超过25MB，可能上传失败"
        if [ "${AUTO_YES:-0}" != "1" ]; then
            local continue_upload="" parsed_continue=""
            if ! IFS= read -rp "是否继续上传？(y/n): " continue_upload; then
                printf '\n'
                echo "取消上传"
                return 1
            fi
            if ! parsed_continue=$(parse_yes_no "$continue_upload") || [ "$parsed_continue" != "y" ]; then
                echo "取消上传"
                return 1
            fi
        fi
    fi

    local upload_url="${SEEDER_UPLOAD_URL:-https://pb.o1o.zip}"
    case "$upload_url" in
        https://*) ;;
        *)
            color_echo "31" "✗ 不安全的上传地址（仅允许 https://）: $upload_url"
            return 1
            ;;
    esac

    echo "正在上传到暂存服务器..."
    local safe_filename random_slug upload_slug
    safe_filename=$(printf '%s' "$filename" | LC_ALL=C tr -c 'A-Za-z0-9_-' '_' | cut -c1-32)
    [ -n "$safe_filename" ] || safe_filename="file"
    random_slug=$(generate_random_slug)
    upload_slug="${random_slug}_${safe_filename}"

    local body_file err_file http_code="" curl_status=0
    body_file=$(mktemp) || return 1
    register_temp_path "$body_file" || { rm -f -- "$body_file"; return 1; }
    err_file=$(mktemp) || { remove_temp_path "$body_file"; return 1; }
    register_temp_path "$err_file" || { rm -f -- "$err_file"; remove_temp_path "$body_file"; return 1; }

    # 通过 stdin 传入文件内容并配合 --form-string，彻底阻断 curl -F 路径/头注入
    http_code=$(curl --silent --show-error \
        --proto '=https' --tlsv1.2 \
        --connect-timeout 15 --max-time 300 \
        --output "$body_file" \
        --write-out '%{http_code}' \
        -F "c=@-;filename=upload.bin" \
        --form-string "n=${upload_slug}" \
        --form-string "e=600" \
        -- "$upload_url" < "$safe_file" 2>"$err_file") || curl_status=$?

    local url="" resp_preview="" err_preview=""
    if [ "$curl_status" -eq 0 ] && [[ "$http_code" =~ ^2[0-9][0-9]$ ]] && [ -s "$body_file" ]; then
        if url=$(extract_json_url "$body_file"); then
            remove_temp_path "$body_file"
            remove_temp_path "$err_file"
            color_echo "32" "✓ $filename 上传成功"
            echo "文件临时地址：$url"
            color_echo "31" "⚠️ 文件仅保存10分钟！请尽快下载！"
            return 0
        else
            resp_preview=$(cat -- "$body_file" 2>/dev/null || true)
            remove_temp_path "$body_file"
            remove_temp_path "$err_file"
            color_echo "31" "✗ 服务器响应中没有可用的URL"
            if [ -n "$resp_preview" ]; then
                echo "服务器响应: $resp_preview"
            fi
            return 1
        fi
    else
        resp_preview=$(cat -- "$body_file" 2>/dev/null || true)
        err_preview=$(cat -- "$err_file" 2>/dev/null || true)
        remove_temp_path "$body_file"
        remove_temp_path "$err_file"
        color_echo "31" "✗ 上传失败"
        echo "curl错误代码: $curl_status"
        if [ -n "$http_code" ] && [ "$http_code" != "000" ]; then
            echo "HTTP状态码: $http_code"
        fi
        if [ -n "$err_preview" ]; then
            echo "错误信息: $err_preview"
        fi
        if [ -n "$resp_preview" ]; then
            echo "服务器响应: $resp_preview"
        fi
        return 1
    fi
}

# ========================================
# 其他功能
# ========================================

extract_script_version() {
    local script_file="$1"
    local safe_file

    [ -n "$script_file" ] || return 1
    safe_file=$(safe_path "$script_file")
    [ -r "$safe_file" ] || return 1
    sed -nE "s/^[[:space:]]*SCRIPT_VERSION=['\"]?([0-9]+\.[0-9]+\.[0-9]+(-[0-9A-Za-z.-]+)?(\+[0-9A-Za-z.-]+)?)['\"]?[[:space:]]*(#.*)?$/\1/p" "$safe_file" 2>/dev/null | sed -n '1p'
}

resolve_script_path() {
    local target="${1:-}"
    local safe_target="" resolved=""

    if [ -z "$target" ]; then
        if [ -n "${SCRIPT_REAL_PATH:-}" ] && [ -e "$SCRIPT_REAL_PATH" ]; then
            printf '%s\n' "$SCRIPT_REAL_PATH"
            return 0
        fi
        target="${BASH_SOURCE[0]:-$0}"
    fi
    [ -n "$target" ] || return 1
    safe_target=$(safe_path "$target")
    if [ ! -e "$safe_target" ] && [ ! -L "$safe_target" ]; then
        target="$SCRIPT_DIR/$(basename -- "$safe_target")"
        safe_target=$(safe_path "$target")
    fi
    if resolved=$(canonicalize_path "$safe_target"); then
        printf '%s\n' "$resolved"
        return 0
    fi
    return 1
}

# 纯 Bash/POSIX SemVer 版本比较（跨平台兼容，支持预发布版本如 1.0.4-rc1 < 1.0.4）
# 输出: -1 (v1 < v2), 0 (v1 == v2), 1 (v1 > v2)
compare_semver() {
    local v1="$1"
    local v2="$2"
    local core1 core2 pre1="" pre2=""
    local i max_len n1 n2 p1_len p2_len id1 id2
    local -a c1=() c2=() p1=() p2=()

    v1="${v1#[vV]}"
    v2="${v2#[vV]}"
    v1="${v1%%+*}"
    v2="${v2%%+*}"

    case "$v1" in
        *-*) core1="${v1%%-*}"; pre1="${v1#*-}" ;;
        *) core1="$v1"; pre1="" ;;
    esac
    case "$v2" in
        *-*) core2="${v2%%-*}"; pre2="${v2#*-}" ;;
        *) core2="$v2"; pre2="" ;;
    esac

    IFS='.' read -ra c1 <<< "$core1"
    IFS='.' read -ra c2 <<< "$core2"
    max_len="${#c1[@]}"
    if [ "${#c2[@]}" -gt "$max_len" ]; then
        max_len="${#c2[@]}"
    fi

    for (( i = 0; i < max_len; i++ )); do
        n1="${c1[i]:-0}"
        n2="${c2[i]:-0}"
        if [[ "$n1" =~ ^[0-9]+$ ]] && [[ "$n2" =~ ^[0-9]+$ ]]; then
            if (( 10#$n1 < 10#$n2 )); then
                printf '%s\n' "-1"
                return 0
            elif (( 10#$n1 > 10#$n2 )); then
                printf '%s\n' "1"
                return 0
            fi
        elif [ "$n1" != "$n2" ]; then
            if LC_ALL=C awk -v a="$n1" -v b="$n2" 'BEGIN { exit (a < b ? 0 : 1) }'; then
                printf '%s\n' "-1"
            else
                printf '%s\n' "1"
            fi
            return 0
        fi
    done

    if [ -z "$pre1" ] && [ -z "$pre2" ]; then
        printf '%s\n' "0"
        return 0
    elif [ -z "$pre1" ]; then
        printf '%s\n' "1"
        return 0
    elif [ -z "$pre2" ]; then
        printf '%s\n' "-1"
        return 0
    fi

    IFS='.' read -ra p1 <<< "$pre1"
    IFS='.' read -ra p2 <<< "$pre2"
    p1_len="${#p1[@]}"
    p2_len="${#p2[@]}"
    max_len="$p1_len"
    if [ "$p2_len" -lt "$max_len" ]; then
        max_len="$p2_len"
    fi

    for (( i = 0; i < max_len; i++ )); do
        id1="${p1[i]}"
        id2="${p2[i]}"
        [ "$id1" = "$id2" ] && continue
        if [[ "$id1" =~ ^[0-9]+$ ]] && [[ "$id2" =~ ^[0-9]+$ ]]; then
            if (( 10#$id1 < 10#$id2 )); then
                printf '%s\n' "-1"
                return 0
            elif (( 10#$id1 > 10#$id2 )); then
                printf '%s\n' "1"
                return 0
            fi
            continue
        elif [[ "$id1" =~ ^[0-9]+$ ]]; then
            printf '%s\n' "-1"
            return 0
        elif [[ "$id2" =~ ^[0-9]+$ ]]; then
            printf '%s\n' "1"
            return 0
        else
            if LC_ALL=C awk -v a="$id1" -v b="$id2" 'BEGIN { exit (a < b ? 0 : 1) }'; then
                printf '%s\n' "-1"
            else
                printf '%s\n' "1"
            fi
            return 0
        fi
    done

    if [ "$p1_len" -lt "$p2_len" ]; then
        printf '%s\n' "-1"
    elif [ "$p1_len" -gt "$p2_len" ]; then
        printf '%s\n' "1"
    else
        printf '%s\n' "0"
    fi
    return 0
}

verify_remote_checksum() {
    local script_file="$1"
    local expected="${TRUSTED_UPDATE_SHA256:-}"
    local checksum_file="" actual="" actual_lower="" expected_lower=""
    local checksum_downloaded=0 used_short_sha=0
    local clean_short="" fallback_sha_url=""

    if [ -n "$expected" ]; then
        [[ "$expected" =~ ^[A-Fa-f0-9]{64}$ ]] || return 1
    elif [ -n "$GITHUB_SHA256_URL" ]; then
        checksum_file=$(mktemp) || return 1
        register_temp_path "$checksum_file" || { rm -f -- "$checksum_file"; return 1; }
        # 配置了 GITHUB_SHA256_URL 时严格失败关闭，下载或解析失败必须返回 1 而非 2
        if download_file "$GITHUB_SHA256_URL" "$checksum_file" && [ -s "$checksum_file" ]; then
            checksum_downloaded=1
        elif [ "${REMOTE_SCRIPT_USED_SHORT_DOMAIN:-0}" = "1" ] && \
            [ "${SEEDER_GITHUB_SHA256_URL_CUSTOM:-0}" = "0" ] && \
            [ -n "${SHORT_DOMAIN_URL:-}" ]; then
            clean_short="$SHORT_DOMAIN_URL"
            while [ -n "$clean_short" ] && [[ "$clean_short" == */ ]]; do
                clean_short="${clean_short%/}"
            done
            if [ -n "$clean_short" ]; then
                fallback_sha_url="${clean_short}/seeder_improved.sh.sha256"
                if download_file "$fallback_sha_url" "$checksum_file" && [ -s "$checksum_file" ]; then
                    checksum_downloaded=1
                    used_short_sha=1
                fi
            fi
        fi
        if [ "$checksum_downloaded" != "1" ]; then
            remove_temp_path "$checksum_file"
            return 1
        fi

        local target_name="" line="" trimmed="" tok="" rest="" fname=""
        local first_hash="" matched_hash="" hash_count=0
        local bsd_re='^SHA256[[:space:]]*\(([^)]+)\)[[:space:]]*=[[:space:]]*([A-Fa-f0-9]{64})[[:space:]]*$'
        if [ "$used_short_sha" = "1" ]; then
            target_name="seeder_improved.sh"
        else
            target_name="${GITHUB_RAW_URL%%\?*}"
            target_name="${target_name##*/}"
        fi

        while IFS= read -r line || [ -n "$line" ]; do
            line="${line%$'\r'}"
            trimmed="${line#"${line%%[![:space:]]*}"}"
            [ -n "$trimmed" ] || continue
            case "$trimmed" in
                \#*) continue ;;
            esac
            tok="${trimmed%%[[:space:]]*}"
            if [[ "$tok" =~ ^[A-Fa-f0-9]{64}$ ]]; then
                hash_count=$((hash_count + 1))
                [ -z "$first_hash" ] && first_hash="$tok"
                if [ "$tok" != "$trimmed" ]; then
                    rest="${trimmed#"$tok"}"
                    rest="${rest#"${rest%%[![:space:]]*}"}"
                    rest="${rest#\*}"
                    rest="${rest#./}"
                    fname="${rest##*/}"
                    if [ -n "$target_name" ] && [ "$fname" = "$target_name" ]; then
                        matched_hash="$tok"
                        break
                    fi
                fi
            elif [[ "$trimmed" =~ $bsd_re ]]; then
                fname="${BASH_REMATCH[1]##*/}"
                tok="${BASH_REMATCH[2]}"
                hash_count=$((hash_count + 1))
                [ -z "$first_hash" ] && first_hash="$tok"
                if [ -n "$target_name" ] && [ "$fname" = "$target_name" ]; then
                    matched_hash="$tok"
                    break
                fi
            fi
        done < "$checksum_file"
        remove_temp_path "$checksum_file"

        if [ -n "$matched_hash" ]; then
            expected="$matched_hash"
        elif [ "$hash_count" -eq 1 ]; then
            expected="$first_hash"
        else
            return 1
        fi
    else
        return 2
    fi

    actual=$(calculate_sha256 "$script_file") || return 1
    [[ "$actual" =~ ^[A-Fa-f0-9]{64}$ ]] || return 1
    actual_lower=$(to_lower "$actual")
    expected_lower=$(to_lower "$expected")
    if [ "$actual_lower" = "$expected_lower" ]; then
        return 0
    fi
    return 1
}

# 下载远程脚本（优先 GITHUB_RAW_URL；仅在未显式自定义 SEEDER_GITHUB_RAW_URL 且 SHORT_DOMAIN_URL 非空时回退短域名镜像）
download_remote_script_with_fallback() {
    local dest_file="$1"
    local fallback_url="" safe_dest=""

    REMOTE_SCRIPT_USED_SHORT_DOMAIN="0"
    [ -n "$dest_file" ] || return 1
    safe_dest=$(safe_path "$dest_file")

    if download_file "$GITHUB_RAW_URL" "$dest_file" && [ -s "$safe_dest" ]; then
        REMOTE_SCRIPT_USED_SHORT_DOMAIN="0"
        return 0
    fi
    rm -f -- "$safe_dest"

    if [ "${SEEDER_GITHUB_RAW_URL_CUSTOM:-0}" = "0" ] && [ -n "${SHORT_DOMAIN_URL:-}" ]; then
        local clean_short="$SHORT_DOMAIN_URL"
        while [ -n "$clean_short" ] && [[ "$clean_short" == */ ]]; do
            clean_short="${clean_short%/}"
        done
        if [ -n "$clean_short" ]; then
            fallback_url="${clean_short}/seeder_improved.sh"
            color_echo "33" "⚠️ 主更新源下载失败，尝试回退至短域名镜像: $fallback_url"
            if download_file "$fallback_url" "$dest_file" && [ -s "$safe_dest" ]; then
                REMOTE_SCRIPT_USED_SHORT_DOMAIN="1"
                return 0
            fi
            rm -f -- "$safe_dest"
        fi
    fi

    return 1
}

# 检查更新功能
check_update() {
    clear_screen
    echo "====== 检查更新 ======"
    echo "当前版本: $SCRIPT_VERSION"

    local installed_target="" local_version="$SCRIPT_VERSION"
    if [ "$SEEDER_LAUNCH_MODE" = "ephemeral" ]; then
        installed_target=$(resolve_installed_seeder_target "seeder" 2>/dev/null || true)
        if [ -z "$installed_target" ]; then
            detect_install_status "seeder"
            color_echo "32" "✓ 当前正通过短域名在线临时运行最新版本（v$SCRIPT_VERSION），临时副本退出后将自动清理，不覆盖临时文件。"
            if [ "$INSTALL_STATUS_USER_STATE" = "foreign" ]; then
                color_echo "33" "⚠️ 检测到用户目录存在第三方同名文件（已安全忽略，不会覆盖）: $INSTALL_STATUS_USER_PATH"
            elif [ "$INSTALL_STATUS_SYSTEM_STATE" = "foreign" ]; then
                color_echo "33" "⚠️ 检测到系统目录存在第三方同名文件（已安全忽略，不会覆盖）: $INSTALL_STATUS_SYSTEM_PATH"
            fi
            echo "如需持久化到本机，请返回主菜单按 [12] 安装 seeder 命令（或启动时附加 --install）。"
            show_separator
            pause_and_continue
            return 0
        fi
        local_version=$(extract_script_version "$installed_target" 2>/dev/null || true)
        [ -n "$local_version" ] || local_version="$SCRIPT_VERSION"
        echo "检测到本机已安装命令: $installed_target"
        echo "本机已安装版本: $local_version"
    fi

    echo "正在检查更新..."

    if ! command -v curl &>/dev/null && ! command -v wget &>/dev/null; then
        color_echo "31" "错误: 未安装curl或wget，无法检查更新"
        echo "请安装网络工具后重试"
        show_separator
        pause_and_continue
        return 1
    fi

    local temp_file
    temp_file=$(mktemp) || {
        color_echo "31" "错误: 无法创建临时文件"
        show_separator
        pause_and_continue
        return 1
    }
    register_temp_path "$temp_file" || {
        rm -f -- "$temp_file"
        show_separator
        pause_and_continue
        return 1
    }

    echo "正在通过HTTPS下载远程脚本..."
    if ! download_remote_script_with_fallback "$temp_file"; then
        color_echo "31" "错误: 无法下载远程脚本文件"
        echo "请检查网络连接或稍后重试"
        remove_temp_path "$temp_file"
        show_separator
        pause_and_continue
        return 1
    fi

    if [ ! -s "$temp_file" ]; then
        color_echo "31" "错误: 下载的文件为空"
        remove_temp_path "$temp_file"
        show_separator
        pause_and_continue
        return 1
    fi

    if ! bash -n "$temp_file"; then
        color_echo "31" "错误: 远程脚本未通过Bash语法校验，拒绝更新"
        remove_temp_path "$temp_file"
        show_separator
        pause_and_continue
        return 1
    fi

    local remote_version=""
    remote_version=$(extract_script_version "$temp_file")

    if [ -z "$remote_version" ]; then
        color_echo "31" "错误: 无法从远程脚本中提取版本号"
        echo "请手动访问 ${GITHUB_REPO_URL%/}/releases/latest 检查更新"
        remove_temp_path "$temp_file"
        show_separator
        pause_and_continue
        return 1
    fi

    echo "远程版本: $remote_version"
    show_separator

    local update_verified=0 checksum_status=0
    verify_remote_checksum "$temp_file" || checksum_status=$?
    if [ "$checksum_status" -eq 0 ]; then
        update_verified=1
        color_echo "32" "✓ 远程脚本SHA-256校验通过"
    elif [ "$checksum_status" -eq 1 ]; then
        color_echo "31" "✗ 远程脚本SHA-256校验失败，禁止自动更新"
    else
        color_echo "33" "⚠️ 未提供远程SHA-256，更新前需要用户明确确认"
    fi

    local cmp status=0
    cmp=$(compare_semver "$local_version" "$remote_version")

    if [ "$cmp" = "0" ]; then
        color_echo "32" "✓ 当前已是最新版本"
        echo "您的脚本版本 $local_version 是最新的"
        show_separator
        pause_and_continue
    elif [ "$cmp" = "-1" ]; then
        color_echo "33" "⚠️ 发现新版本可用"
        echo "当前版本: $local_version"
        echo "最新版本: $remote_version"
        if [ -n "$installed_target" ]; then
            echo "更新目标: $installed_target"
        fi
        echo ""

        if [ "${AUTO_YES:-0}" = "1" ]; then
            if [ "$update_verified" = "1" ]; then
                echo "正在在线更新脚本..."
                update_script "$temp_file" "$installed_target" || status=$?
            elif [ "$checksum_status" -eq 2 ]; then
                color_echo "33" "⚠️ 未提供远程SHA-256，因指定 --yes 将在备份后继续更新..."
                update_script "$temp_file" "$installed_target" || status=$?
            else
                color_echo "31" "无法自动更新：远程脚本哈希校验失败"
                status=1
            fi
        else
            echo "更新选项:"
            echo "1. 在线更新脚本（校验通过后直接更新）"
            echo "2. 手动下载新版本"
            echo "3. 查看更新日志"
            echo "0. 取消更新"
            show_separator
            local update_choice=""
            if ! IFS= read -rp "请选择操作: " update_choice; then
                printf '\n'
                echo "已取消更新"
                status=1
            else
                case "$update_choice" in
                    1)
                        if [ "$update_verified" = "1" ]; then
                            echo "正在在线更新脚本..."
                            update_script "$temp_file" "$installed_target" || status=$?
                        elif [ "$checksum_status" -eq 2 ]; then
                            color_echo "33" "远程脚本未提供可验证的SHA-256。"
                            local unsafe_update="" parsed_unsafe="" confirm_prompt=""
                            if [ -n "$installed_target" ]; then
                                confirm_prompt="仍要在备份后覆盖已安装脚本 ( ${installed_target} ) 吗？(y/n): "
                            else
                                confirm_prompt="仍要在备份后覆盖当前脚本吗？(y/n): "
                            fi
                            if ! IFS= read -rp "$confirm_prompt" unsafe_update; then
                                printf '\n'
                                echo "已取消更新"
                                status=1
                            elif parsed_unsafe=$(parse_yes_no "$unsafe_update") && [ "$parsed_unsafe" = "y" ]; then
                                update_script "$temp_file" "$installed_target" || status=$?
                            else
                                echo "已取消更新"
                                pause_and_continue
                            fi
                        else
                            color_echo "31" "无法自动更新：远程脚本哈希校验失败"
                            show_separator
                            pause_and_continue
                            status=1
                        fi
                        ;;
                    2)
                        echo "请访问以下地址手动下载最新版本:"
                        echo "${GITHUB_REPO_URL%/}/releases/latest"
                        echo "直链下载: $GITHUB_RAW_URL"
                        if [ -n "$GITHUB_SHA256_URL" ]; then
                            echo "校验文件: $GITHUB_SHA256_URL"
                        fi
                        echo ""
                        echo "下载并校验后请替换当前脚本文件"
                        show_separator
                        pause_and_continue
                        ;;
                    3)
                        echo "请访问以下地址查看发布说明与更新日志:"
                        echo "${GITHUB_REPO_URL%/}/releases"
                        echo "${GITHUB_REPO_URL%/}/blob/main/CHANGELOG.md"
                        echo ""
                        echo "或查看GitHub项目的提交历史: $GITHUB_REPO_URL"
                        show_separator
                        pause_and_continue
                        ;;
                    0)
                        echo "取消更新"
                        pause_and_continue
                        ;;
                    *)
                        echo "无效选择，取消更新"
                        pause_and_continue
                        status=1
                        ;;
                esac
            fi
        fi
    else
        color_echo "33" "⚠️ 远程版本早于当前版本，不执行降级"
        echo "当前版本: $local_version"
        echo "远程版本: $remote_version"
        show_separator
        pause_and_continue
    fi

    remove_temp_path "$temp_file"
    return "$status"
}

# 自动更新脚本（前置权限检查、解析符号链接真实目标、保留权限、同目录原子 mv 替换并保留命令启动方式）
update_script() {
    local temp_file="$1"
    local explicit_target="${2:-}"
    local script_path="" script_dir="" script_name="" ts="" backup_path="" staged_file="" orig_mode=""
    local restart_cmd="" resolved_invoked="" safe_explicit="" updated_ver=""

    if [ -n "$explicit_target" ]; then
        safe_explicit=$(safe_path "$explicit_target")
        if [ ! -e "$safe_explicit" ] && [ ! -L "$safe_explicit" ]; then
            color_echo "31" "✗ 无法定位目标脚本文件: $explicit_target"
            show_separator
            pause_and_continue
            return 1
        fi
        if ! is_seeder_script_file "$safe_explicit"; then
            color_echo "31" "✗ 目标文件不属于 Seeder Improved，拒绝覆盖保护第三方程序: $explicit_target"
            show_separator
            pause_and_continue
            return 1
        fi
        if ! script_path=$(resolve_script_path "$explicit_target") || [ ! -f "$script_path" ]; then
            color_echo "31" "✗ 无法定位目标脚本文件: ${script_path:-$explicit_target}"
            show_separator
            pause_and_continue
            return 1
        fi
    else
        if [ "$SEEDER_LAUNCH_MODE" = "ephemeral" ]; then
            color_echo "31" "✗ 在线临时启动模式下禁止覆盖临时脚本，请先安装 seeder 命令或显式指定已安装目标路径"
            show_separator
            pause_and_continue
            return 1
        fi
        if ! script_path=$(resolve_script_path) || [ ! -f "$script_path" ]; then
            color_echo "31" "✗ 无法定位当前脚本文件: ${script_path:-$0}"
            show_separator
            pause_and_continue
            return 1
        fi
    fi
    script_dir=$(dirname -- "$script_path")
    script_name=$(basename -- "$script_path")

    # NEW-005: 写权限校验前置至创建备份之前，避免只读目标脚本留下冗余 .backup.* 文件
    if [ ! -w "$script_path" ]; then
        color_echo "31" "✗ 脚本更新失败：目标脚本不可写: $script_path"
        if [ "$SEEDER_LAUNCH_MODE" = "command" ] && [ -n "${SEEDER_INVOKED_CMD:-}" ]; then
            echo "如为系统级只读安装，请审阅后使用具备写权限的账号执行: sudo ${SEEDER_INVOKED_CMD} --update"
        elif [ -n "$explicit_target" ]; then
            echo "如为系统级只读安装，请审阅后使用具备写权限的账号执行: sudo \"${explicit_target}\" --update"
        else
            echo "请检查文件权限或手动下载更新"
        fi
        show_separator
        pause_and_continue
        return 1
    fi
    if [ ! -w "$script_dir" ]; then
        color_echo "31" "✗ 脚本更新失败：目标脚本所在目录不可写: $script_dir"
        if [ "$SEEDER_LAUNCH_MODE" = "command" ] && [ -n "${SEEDER_INVOKED_CMD:-}" ]; then
            echo "如为系统级只读安装，请审阅后使用具备写权限的账号执行: sudo ${SEEDER_INVOKED_CMD} --update"
        elif [ -n "$explicit_target" ]; then
            echo "如为系统级只读安装，请审阅后使用具备写权限的账号执行: sudo \"${explicit_target}\" --update"
        else
            echo "请检查目录权限或手动下载更新"
        fi
        show_separator
        pause_and_continue
        return 1
    fi

    echo "正在备份当前脚本..."
    ts=$(date +%Y%m%d_%H%M%S)
    backup_path=$(mktemp "${script_dir}/${script_name}.backup.${ts}.XXXXXX" 2>/dev/null) || {
        color_echo "31" "✗ 无法创建备份，已取消更新"
        show_separator
        pause_and_continue
        return 1
    }
    if cp -p -- "$script_path" "$backup_path" 2>/dev/null; then
        color_echo "32" "✓ 备份已创建: $backup_path"
    else
        rm -f -- "$backup_path"
        color_echo "31" "✗ 无法创建备份，已取消更新"
        show_separator
        pause_and_continue
        return 1
    fi

    echo "正在更新脚本..."
    staged_file=$(mktemp "${script_dir}/.${script_name}.new.XXXXXX" 2>/dev/null) || {
        color_echo "31" "✗ 脚本更新失败：无法创建临时更新文件"
        echo "备份文件位置: $backup_path"
        show_separator
        pause_and_continue
        return 1
    }
    register_temp_path "$staged_file" || {
        rm -f -- "$staged_file"
        show_separator
        pause_and_continue
        return 1
    }

    orig_mode=$(stat -c '%a' -- "$script_path" 2>/dev/null || stat -f '%Lp' "$script_path" 2>/dev/null || printf '')
    if ! cp -- "$temp_file" "$staged_file" 2>/dev/null; then
        remove_temp_path "$staged_file"
        color_echo "31" "✗ 脚本更新失败"
        echo "请检查文件权限或手动下载更新"
        echo "备份文件位置: $backup_path"
        show_separator
        pause_and_continue
        return 1
    fi

    if [[ "$orig_mode" =~ ^[0-7]{3,4}$ ]]; then
        chmod "$orig_mode" -- "$staged_file" 2>/dev/null || true
        chmod u+x -- "$staged_file" 2>/dev/null || true
    else
        chmod 755 -- "$staged_file" 2>/dev/null || true
    fi

    if mv -f -- "$staged_file" "$script_path" 2>/dev/null; then
        remove_temp_path "$staged_file"

        updated_ver=$(extract_script_version "$script_path" 2>/dev/null || true)
        color_echo "32" "✓ 脚本更新成功！"
        echo "新版本已安装到: $script_path${updated_ver:+ (v$updated_ver)}"
        echo ""

        if [ "$SEEDER_LAUNCH_MODE" = "ephemeral" ] || [ -n "$explicit_target" ]; then
            echo "已定向更新本机目标脚本，当前临时会话不重启至临时副本；退出后可直接运行已更新的命令"
            echo "如需恢复旧版本，请使用备份文件: $backup_path"
            if [ "${UPDATE_ONLY:-0}" = "1" ] || [ "${AUTO_YES:-0}" = "1" ]; then
                return 0
            fi
            show_separator
            pause_and_continue
            return 0
        fi

        echo "请重新运行脚本以使用新版本"
        echo "如需恢复旧版本，请使用备份文件: $backup_path"

        if [ "${UPDATE_ONLY:-0}" = "1" ] || [ "${AUTO_YES:-0}" = "1" ]; then
            return 0
        fi

        local restart_choice="" parsed_restart=""
        if IFS= read -rp "是否立即重启脚本？(y/n): " restart_choice && \
            parsed_restart=$(parse_yes_no "$restart_choice") && [ "$parsed_restart" = "y" ]; then
            local -a restart_args=()
            local arg=""
            for arg in "${ORIGINAL_ARGS[@]}"; do
                [ "$arg" = "--update" ] && continue
                restart_args+=("$arg")
            done
            echo "正在重启脚本..."
            # exec 不会触发 EXIT 陷阱，重启前显式清理所有已注册临时路径
            cleanup_temp_paths
            if [ "$SEEDER_LAUNCH_MODE" = "command" ] && [ -n "${SEEDER_INVOKED_CMD:-}" ]; then
                restart_cmd=$(command -v -- "$SEEDER_INVOKED_CMD" 2>/dev/null || true)
                if [ -n "$restart_cmd" ]; then
                    resolved_invoked=$(resolve_script_path "$restart_cmd" 2>/dev/null || true)
                    if [ "$resolved_invoked" = "$script_path" ] && [ -x "$restart_cmd" ]; then
                        exec "$restart_cmd" "${restart_args[@]}"
                    fi
                fi
            fi
            if [ -x "$script_path" ]; then
                exec "$script_path" "${restart_args[@]}"
            else
                exec bash "$script_path" "${restart_args[@]}"
            fi
        else
            echo "请手动重新运行脚本"
            show_separator
            pause_and_continue
            return 0
        fi
    else
        remove_temp_path "$staged_file"
        color_echo "31" "✗ 脚本更新失败"
        echo "请检查文件权限或手动下载更新"
        echo "备份文件位置: $backup_path"
        show_separator
        pause_and_continue
        return 1
    fi
}

# ========================================
# REQ-02: 全局命令安装与卸载管理模块
# ========================================

validate_install_name() {
    local name="$1"
    local re='^[A-Za-z0-9][A-Za-z0-9._-]{0,63}$'
    [ -n "$name" ] || return 1
    [[ "$name" =~ $re ]] || return 1
    return 0
}

resolve_install_target_path() {
    local scope="${1:-user}"
    local custom_dir="${2:-}"
    local cmd_name="${3:-seeder}"
    local dir=""

    RESOLVED_INSTALL_DIR=""
    RESOLVED_INSTALL_PATH=""

    if ! validate_install_name "$cmd_name"; then
        color_echo "31" "错误: 非法的命令名称 '$cmd_name'（仅允许字母/数字开头，含字母/数字/._-，最长 64 字符）" >&2
        return 1
    fi

    if [ -n "$custom_dir" ]; then
        dir=$(expand_tilde_path "$custom_dir")
    elif [ "$scope" = "system" ]; then
        dir="/usr/local/bin"
    elif [ "$scope" = "user" ]; then
        if [ -n "${XDG_BIN_HOME:-}" ]; then
            dir="${XDG_BIN_HOME%/}"
        elif [ -n "${HOME:-}" ]; then
            dir="${HOME%/}/.local/bin"
        else
            color_echo "31" "错误: 未设置 HOME 环境变量，无法确定用户级安装目录（请设置 HOME 或使用 --install-dir 指定）" >&2
            return 1
        fi
    else
        color_echo "31" "错误: 无效的安装作用域 '$scope'（仅支持 user 或 system）" >&2
        return 1
    fi

    while [ "$dir" != "/" ] && [[ "$dir" == */ ]]; do
        dir="${dir%/}"
    done
    [ -n "$dir" ] || dir="/"

    RESOLVED_INSTALL_DIR="$dir"
    if [ "$dir" = "/" ]; then
        RESOLVED_INSTALL_PATH="/${cmd_name}"
    else
        RESOLVED_INSTALL_PATH="${dir}/${cmd_name}"
    fi
    return 0
}

# 校验目标文件（自动解引用软链）是否为 Seeder Improved 脚本，防止覆写或误删第三方同名命令
is_seeder_script_file() {
    local target="$1"
    local real_file="" safe_file="" first_line=""

    [ -n "$target" ] || return 1
    real_file=$(canonicalize_path "$target" 2>/dev/null) || return 1
    safe_file=$(safe_path "$real_file")
    [ -f "$safe_file" ] && [ -r "$safe_file" ] || return 1

    IFS= read -r first_line < "$safe_file" || return 1
    first_line="${first_line%$'\r'}"
    [ "$first_line" = "#!/bin/bash" ] || return 1

    if grep -E '^[[:space:]]*SCRIPT_APP_ID="seeder_improved"[[:space:]]*(#.*)?$' -- "$safe_file" >/dev/null 2>&1; then
        return 0
    fi
    # 向后兼容 v1.0.4 及更早版本手工部署副本
    if grep -E '^[[:space:]]*GITHUB_REPO_URL=.*Lord2333/seeder_improved' -- "$safe_file" >/dev/null 2>&1 && \
        grep -E '^[[:space:]]*SCRIPT_VERSION=' -- "$safe_file" >/dev/null 2>&1; then
        return 0
    fi
    return 1
}

# 探测命令在用户级、系统级及当前 PATH 中的安装状态
detect_install_status() {
    local cmd_name="${1:-seeder}"
    local sys_dir="${2:-/usr/local/bin}"
    local user_dir="" user_path="" sys_path="${sys_dir%/}/${cmd_name}"
    local link_dest=""

    INSTALL_STATUS_USER_PATH=""
    INSTALL_STATUS_USER_STATE="none"
    INSTALL_STATUS_SYSTEM_PATH="$sys_path"
    INSTALL_STATUS_SYSTEM_STATE="none"
    INSTALL_STATUS_CMD_PATH=""
    INSTALL_STATUS_SUMMARY="未安装"

    if [ -n "${XDG_BIN_HOME:-}" ]; then
        user_dir="${XDG_BIN_HOME%/}"
    elif [ -n "${HOME:-}" ]; then
        user_dir="${HOME%/}/.local/bin"
    fi
    if [ -n "$user_dir" ]; then
        user_path="${user_dir%/}/${cmd_name}"
        INSTALL_STATUS_USER_PATH="$user_path"
        if [ -e "$user_path" ] || [ -L "$user_path" ]; then
            if is_seeder_script_file "$user_path"; then
                if [ -L "$user_path" ]; then
                    INSTALL_STATUS_USER_STATE="symlink"
                else
                    INSTALL_STATUS_USER_STATE="copy"
                fi
            else
                INSTALL_STATUS_USER_STATE="foreign"
            fi
        fi
    fi

    if [ -e "$sys_path" ] || [ -L "$sys_path" ]; then
        if is_seeder_script_file "$sys_path"; then
            if [ -L "$sys_path" ]; then
                INSTALL_STATUS_SYSTEM_STATE="symlink"
            else
                INSTALL_STATUS_SYSTEM_STATE="copy"
            fi
        else
            INSTALL_STATUS_SYSTEM_STATE="foreign"
        fi
    fi

    INSTALL_STATUS_CMD_PATH=$(command -v -- "$cmd_name" 2>/dev/null || true)

    local user_desc="" sys_desc=""
    if [ "$INSTALL_STATUS_USER_STATE" = "copy" ]; then
        user_desc="用户级（复制）: $INSTALL_STATUS_USER_PATH"
    elif [ "$INSTALL_STATUS_USER_STATE" = "symlink" ]; then
        link_dest=$(readlink "$INSTALL_STATUS_USER_PATH" 2>/dev/null || printf '?')
        user_desc="用户级（软链 -> $link_dest ）: $INSTALL_STATUS_USER_PATH"
    elif [ "$INSTALL_STATUS_USER_STATE" = "foreign" ]; then
        user_desc="用户级冲突（第三方文件）: $INSTALL_STATUS_USER_PATH"
    fi

    if [ "$INSTALL_STATUS_SYSTEM_STATE" = "copy" ]; then
        sys_desc="系统级（复制）: $INSTALL_STATUS_SYSTEM_PATH"
    elif [ "$INSTALL_STATUS_SYSTEM_STATE" = "symlink" ]; then
        link_dest=$(readlink "$INSTALL_STATUS_SYSTEM_PATH" 2>/dev/null || printf '?')
        sys_desc="系统级（软链 -> $link_dest ）: $INSTALL_STATUS_SYSTEM_PATH"
    elif [ "$INSTALL_STATUS_SYSTEM_STATE" = "foreign" ]; then
        sys_desc="系统级冲突（第三方文件）: $INSTALL_STATUS_SYSTEM_PATH"
    fi

    if [ -n "$user_desc" ] && [ -n "$sys_desc" ]; then
        INSTALL_STATUS_SUMMARY="已同时检测到多处安装 -> ${user_desc} | ${sys_desc}"
    elif [ -n "$user_desc" ]; then
        if [ "$INSTALL_STATUS_USER_STATE" = "foreign" ]; then
            INSTALL_STATUS_SUMMARY="用户目录存在第三方同名文件: $INSTALL_STATUS_USER_PATH"
        else
            INSTALL_STATUS_SUMMARY="已${user_desc}"
        fi
    elif [ -n "$sys_desc" ]; then
        if [ "$INSTALL_STATUS_SYSTEM_STATE" = "foreign" ]; then
            INSTALL_STATUS_SUMMARY="系统目录存在第三方同名文件: $INSTALL_STATUS_SYSTEM_PATH"
        else
            INSTALL_STATUS_SUMMARY="已${sys_desc}"
        fi
    else
        INSTALL_STATUS_SUMMARY="未安装"
    fi
    return 0
}

# 解析本机已安装的真实 Seeder Improved 命令路径（优先返回命中 $PATH 的真实安装，严格忽略第三方同名 foreign）
resolve_installed_seeder_target() {
    local cmd_name="${1:-seeder}"
    local user_ok=0 sys_ok=0 user_in_path=0 sys_in_path=0

    detect_install_status "$cmd_name" || return 1

    if [ -n "${INSTALL_STATUS_CMD_PATH:-}" ] && is_seeder_script_file "$INSTALL_STATUS_CMD_PATH"; then
        printf '%s\n' "$INSTALL_STATUS_CMD_PATH"
        return 0
    fi

    if [ "$INSTALL_STATUS_USER_STATE" = "copy" ] || [ "$INSTALL_STATUS_USER_STATE" = "symlink" ]; then
        [ -n "$INSTALL_STATUS_USER_PATH" ] && user_ok=1
    fi
    if [ "$INSTALL_STATUS_SYSTEM_STATE" = "copy" ] || [ "$INSTALL_STATUS_SYSTEM_STATE" = "symlink" ]; then
        [ -n "$INSTALL_STATUS_SYSTEM_PATH" ] && sys_ok=1
    fi

    if [ "$user_ok" = "1" ] && is_dir_in_path "$(dirname -- "$INSTALL_STATUS_USER_PATH")"; then
        user_in_path=1
    fi
    if [ "$sys_ok" = "1" ] && is_dir_in_path "$(dirname -- "$INSTALL_STATUS_SYSTEM_PATH")"; then
        sys_in_path=1
    fi

    if [ "$user_ok" = "1" ] && [ "$user_in_path" = "1" ]; then
        printf '%s\n' "$INSTALL_STATUS_USER_PATH"
        return 0
    fi
    if [ "$sys_ok" = "1" ] && [ "$sys_in_path" = "1" ]; then
        printf '%s\n' "$INSTALL_STATUS_SYSTEM_PATH"
        return 0
    fi
    if [ "$user_ok" = "1" ]; then
        printf '%s\n' "$INSTALL_STATUS_USER_PATH"
        return 0
    fi
    if [ "$sys_ok" = "1" ]; then
        printf '%s\n' "$INSTALL_STATUS_SYSTEM_PATH"
        return 0
    fi

    return 1
}

# 按当前 Shell 解析对应的配置文件路径与待追加 PATH 行
resolve_shell_rc_file() {
    local install_dir="$1"
    local shell_name="${SHELL##*/}"
    local home_dir="${HOME:-}"
    local uname_s=""

    SHELL_RC_FILE=""
    SHELL_RC_LINE=""
    SHELL_RC_KIND="posix"

    [ -n "$home_dir" ] || return 1
    home_dir="${home_dir%/}"
    uname_s=$(to_lower "$(uname -s 2>/dev/null || printf 'linux')")

    case "$shell_name" in
        zsh)
            SHELL_RC_FILE="${home_dir}/.zshrc"
            SHELL_RC_LINE="export PATH=\"${install_dir}:\$PATH\" # Added by SeederImproved"
            ;;
        bash)
            if [ "$uname_s" = "darwin" ]; then
                SHELL_RC_FILE="${home_dir}/.bash_profile"
            else
                SHELL_RC_FILE="${home_dir}/.bashrc"
            fi
            SHELL_RC_LINE="export PATH=\"${install_dir}:\$PATH\" # Added by SeederImproved"
            ;;
        fish)
            SHELL_RC_KIND="fish"
            SHELL_RC_FILE="${home_dir}/.config/fish/config.fish"
            SHELL_RC_LINE="fish_add_path \"${install_dir}\" # Added by SeederImproved"
            ;;
        *)
            SHELL_RC_FILE="${home_dir}/.profile"
            SHELL_RC_LINE="export PATH=\"${install_dir}:\$PATH\" # Added by SeederImproved"
            ;;
    esac
    return 0
}

# 交互模式下经用户明确确认后，幂等、安全地将安装目录追加写入 Shell 配置文件（CLI 非交互严格只读）
offer_add_dir_to_shell_rc() {
    local install_dir="$1"
    local cmd_name="${2:-seeder}"
    local safe_rc="" real_rc="" rc_parent="" rc_choice="" parsed_rc="" last_char=""

    [ -n "$install_dir" ] || return 0
    is_dir_in_path "$install_dir" && return 0
    [ "${INTERACTIVE_MODE:-0}" = "1" ] && [ "${AUTO_YES:-0}" != "1" ] || return 0

    if is_root_user && [ -n "${HOME:-}" ] && [ "$install_dir" = "${HOME%/}/.local/bin" ]; then
        color_echo "33" "提示: 当前为 root 账号，推荐改用系统级安装 ( /usr/local/bin/${cmd_name} )，无需手动修改 PATH。"
    fi

    resolve_shell_rc_file "$install_dir" || return 0
    safe_rc=$(safe_path "$SHELL_RC_FILE")

    if [ -d "$safe_rc" ] && [ ! -L "$safe_rc" ]; then
        color_echo "33" "⚠️ 目标配置路径为目录，已跳过写入: $SHELL_RC_FILE"
        return 1
    fi
    if [ -L "$safe_rc" ]; then
        if ! real_rc=$(canonicalize_path "$safe_rc" 2>/dev/null) || [ ! -f "$real_rc" ] || ! get_owned_path_mode "$real_rc" >/dev/null 2>&1; then
            color_echo "33" "⚠️ 检测到 $SHELL_RC_FILE 为异常符号链接（悬空、非常规文件或非本人所有），已跳过自动写入"
            return 1
        fi
    fi

    if [ -f "$safe_rc" ] && [ -r "$safe_rc" ]; then
        if grep -F -- "$SHELL_RC_LINE" "$safe_rc" >/dev/null 2>&1 || \
            (grep -F -- "$install_dir" "$safe_rc" 2>/dev/null | grep -E '(PATH|fish_add_path|# Added by SeederImproved)' >/dev/null 2>&1); then
            color_echo "32" "✓ 检测到 $SHELL_RC_FILE 已包含目录 $install_dir 的 PATH 配置，无需重复写入"
            echo "  退出后请执行 source \"$SHELL_RC_FILE\" 或新开终端即可直接输入 \"$cmd_name\""
            return 0
        fi
    fi

    echo ""
    echo "是否自动将安装目录追加写入您的 Shell 配置文件？"
    echo "  目标文件: $SHELL_RC_FILE"
    echo "  追加内容: $SHELL_RC_LINE"
    if ! IFS= read -rp "确认追加写入上述配置文件？(y/n，默认n): " rc_choice; then
        printf '\n'
        return 0
    fi
    if ! parsed_rc=$(parse_yes_no "$rc_choice" "n") || [ "$parsed_rc" != "y" ]; then
        echo "已取消写入，您可以按上方提示随时手动配置。"
        return 0
    fi

    rc_parent=$(dirname -- "$SHELL_RC_FILE")
    if [ ! -d "$rc_parent" ]; then
        if ! mkdir -p -- "$rc_parent" 2>/dev/null; then
            color_echo "31" "✗ 无法创建配置目录: $rc_parent" >&2
            return 1
        fi
    fi
    if [ -e "$safe_rc" ] && [ ! -w "$safe_rc" ]; then
        color_echo "31" "✗ 配置文件不可写: $SHELL_RC_FILE" >&2
        return 1
    fi

    if [ -s "$safe_rc" ]; then
        last_char=$(tail -c 1 "$safe_rc" 2>/dev/null || true)
        if [ -n "$last_char" ]; then
            printf '\n' >> "$safe_rc" || { color_echo "31" "✗ 写入配置文件失败: $SHELL_RC_FILE" >&2; return 1; }
        fi
    fi
    if ! printf '%s\n' "$SHELL_RC_LINE" >> "$safe_rc"; then
        color_echo "31" "✗ 写入配置文件失败: $SHELL_RC_FILE" >&2
        return 1
    fi

    color_echo "32" "✓ 已将 PATH 配置追加写入: $SHELL_RC_FILE"
    echo "注意: 子进程无法直接改写外层终端当前的 PATH，退出后请执行:"
    echo "  source \"$SHELL_RC_FILE\"  （或重新打开终端后再输入 \"$cmd_name\"）"
    return 0
}

# 检测安装目录是否位于 PATH 中，未包含时按当前 Shell 输出手动配置指引（只读不改文件）
print_path_setup_hint() {
    local install_dir="$1"
    local cmd_name="${2:-seeder}"
    local shell_name=""

    [ -n "$install_dir" ] || return 0

    if is_dir_in_path "$install_dir"; then
        color_echo "32" "✓ 目录 $install_dir 已在 PATH 中，现在可在任意目录直接运行: $cmd_name"
        return 0
    fi

    shell_name="${SHELL##*/}"
    color_echo "33" "⚠️ 目录 $install_dir 尚未加入您的 PATH 环境变量"
    case "$shell_name" in
        bash)
            echo "请将以下配置添加到 ~/.bashrc （macOS 登录 Shell 可添加至 ~/.bash_profile ）:"
            echo "  export PATH=\"${install_dir}:\$PATH\""
            echo "执行以下命令立即生效:"
            echo "  source ~/.bashrc"
            ;;
        zsh)
            echo "请将以下配置添加到 ~/.zshrc:"
            echo "  export PATH=\"${install_dir}:\$PATH\""
            echo "执行以下命令立即生效:"
            echo "  source ~/.zshrc"
            ;;
        fish)
            echo "请在 fish 中运行以下命令（将自动持久化到 fish_user_paths）:"
            echo "  fish_add_path \"${install_dir}\""
            ;;
        *)
            echo "请将以下配置添加到 ~/.profile （或当前 Shell 配置文件）:"
            echo "  export PATH=\"${install_dir}:\$PATH\""
            ;;
    esac
    if [ "${INTERACTIVE_MODE:-0}" != "1" ]; then
        echo "（非交互模式下不会修改您的 Shell 配置文件）"
    fi
    return 0
}

# 注册全局命令（默认用户级 ~/.local/bin/seeder，默认原子复制模式，禁止静默 sudo）
install_command() {
    local scope="${1:-$INSTALL_SCOPE}"
    local mode="${2:-$INSTALL_MODE}"
    local custom_dir="${3:-$INSTALL_DIR}"
    local cmd_name="${4:-$INSTALL_NAME}"
    local install_dir="" target_path="" safe_dir="" safe_target=""
    local src_script="" norm_target="" old_ver="" link_target=""
    local tmp_bin="" tmp_link="" manual_cmd="" cfg_dir="" cache_dir=""

    case "$mode" in
        copy|symlink) ;;
        *)
            color_echo "31" "错误: 无效的安装模式 '$mode'（仅支持 copy 或 symlink）" >&2
            return 1
            ;;
    esac

    if [ "$SEEDER_LAUNCH_MODE" = "ephemeral" ] && [ "$mode" = "symlink" ]; then
        color_echo "31" "错误: 当前处于在线临时启动模式，临时脚本将在退出后自动清理，禁止使用 symlink 软链模式（避免产生悬空断链）" >&2
        echo "请改用 copy 复制模式安装（例如: --install --install-mode copy，或在安装菜单选择复制模式）" >&2
        return 1
    fi

    resolve_install_target_path "$scope" "$custom_dir" "$cmd_name" || return 1
    install_dir="$RESOLVED_INSTALL_DIR"
    target_path="$RESOLVED_INSTALL_PATH"

    src_script=$(resolve_script_path) || {
        color_echo "31" "错误: 无法解析当前脚本的真实路径" >&2
        return 1
    }
    if [ ! -f "$src_script" ] || [ ! -r "$src_script" ]; then
        color_echo "31" "错误: 当前脚本不可读: $src_script" >&2
        return 1
    fi

    if [ "$SEEDER_LAUNCH_MODE" = "ephemeral" ]; then
        local origin_url="${SEEDER_LAUNCH_ORIGIN:-${SHORT_DOMAIN_URL:-https://si.j8.pics}}"
        origin_url="${origin_url%/}"
        manual_cmd="sudo bash -c 'bash <(curl -sL ${origin_url}) --install"
        [ "$scope" = "system" ] && manual_cmd="$manual_cmd --system"
        [ -n "$custom_dir" ] && manual_cmd="$manual_cmd --install-dir \"$install_dir\""
        [ "$cmd_name" != "seeder" ] && manual_cmd="$manual_cmd --install-name $cmd_name"
        manual_cmd="${manual_cmd}'"
    else
        manual_cmd="sudo bash \"$src_script\" --install"
        [ "$scope" = "system" ] && manual_cmd="$manual_cmd --system"
        [ -n "$custom_dir" ] && manual_cmd="$manual_cmd --install-dir \"$install_dir\""
        [ "$mode" != "copy" ] && manual_cmd="$manual_cmd --install-mode $mode"
        [ "$cmd_name" != "seeder" ] && manual_cmd="$manual_cmd --install-name $cmd_name"
    fi

    safe_dir=$(safe_path "$install_dir")
    if [ -e "$safe_dir" ] && [ ! -d "$safe_dir" ]; then
        color_echo "31" "错误: 安装路径已存在且不是目录: $install_dir" >&2
        return 1
    fi
    if [ ! -d "$safe_dir" ]; then
        if ! mkdir -p -- "$safe_dir" 2>/dev/null; then
            color_echo "31" "错误: 无法创建安装目录（权限不足或路径无效）: $install_dir" >&2
            if [ "$scope" = "system" ]; then
                echo "脚本不会自动调用 sudo；如需系统级安装，请审阅后手动执行:" >&2
                echo "  $manual_cmd" >&2
            fi
            return 1
        fi
    fi

    install_dir=$(normalize_path "$safe_dir" 2>/dev/null) || install_dir="${install_dir%/}"
    if [ "$install_dir" = "/" ]; then
        target_path="/${cmd_name}"
    else
        target_path="${install_dir}/${cmd_name}"
    fi

    if [ ! -w "$install_dir" ]; then
        color_echo "31" "错误: 对安装目录无写权限: $install_dir" >&2
        echo "脚本不会自动调用 sudo；如需提权安装，请审阅后手动执行:" >&2
        echo "  $manual_cmd" >&2
        return 1
    fi

    safe_target=$(safe_path "$target_path")
    if [ -e "$safe_target" ] || [ -L "$safe_target" ]; then
        if [ -d "$safe_target" ] && [ ! -L "$safe_target" ]; then
            color_echo "31" "错误: 目标路径已存在且为目录，拒绝覆盖: $target_path" >&2
            return 1
        fi
        if ! is_seeder_script_file "$safe_target"; then
            color_echo "31" "错误: 目标路径已存在且不属于 Seeder Improved，拒绝覆盖保护第三方程序: $target_path" >&2
            if [ -L "$safe_target" ]; then
                link_target=$(readlink "$safe_target" 2>/dev/null || printf '未知')
                echo "已有符号链接指向: $link_target" >&2
            fi
            echo "提示: 可使用 --install-name <自定义名称> 指定其他命令名" >&2
            return 1
        fi
        old_ver=$(extract_script_version "$safe_target" 2>/dev/null || true)
        echo "检测到已有 Seeder Improved 命令（版本: ${old_ver:-未知}），将执行原子覆盖升级..."
    fi

    if [ "$mode" = "copy" ]; then
        tmp_bin=$(mktemp "${install_dir%/}/.${cmd_name}.install.XXXXXX" 2>/dev/null) || {
            color_echo "31" "错误: 无法在 $install_dir 创建临时安装文件" >&2
            return 1
        }
        register_temp_path "$tmp_bin" || { rm -f -- "$tmp_bin"; return 1; }
        if ! cp -- "$src_script" "$tmp_bin" 2>/dev/null || ! chmod 755 -- "$tmp_bin" 2>/dev/null; then
            remove_temp_path "$tmp_bin"
            color_echo "31" "错误: 复制脚本或设置可执行权限失败" >&2
            return 1
        fi
        if ! mv -f -- "$tmp_bin" "$target_path" 2>/dev/null; then
            remove_temp_path "$tmp_bin"
            color_echo "31" "错误: 原子安装命令失败: $target_path" >&2
            return 1
        fi
        remove_temp_path "$tmp_bin"
    else
        norm_target=$(normalize_path "$safe_target" 2>/dev/null) || norm_target="$target_path"
        if [ "$norm_target" = "$src_script" ]; then
            color_echo "31" "错误: 目标路径与当前真实脚本相同，拒绝创建指向自身的符号链接: $target_path" >&2
            return 1
        fi
        tmp_link=$(mktemp "${install_dir%/}/.${cmd_name}.link.XXXXXX" 2>/dev/null) || {
            color_echo "31" "错误: 无法在 $install_dir 创建临时软链占位文件" >&2
            return 1
        }
        rm -f -- "$tmp_link"
        register_temp_path "$tmp_link" || return 1
        if ! ln -s -- "$src_script" "$tmp_link" 2>/dev/null; then
            remove_temp_path "$tmp_link"
            color_echo "31" "错误: 创建符号链接失败: $tmp_link -> $src_script" >&2
            return 1
        fi
        if ! mv -f -- "$tmp_link" "$target_path" 2>/dev/null; then
            remove_temp_path "$tmp_link"
            color_echo "31" "错误: 原子替换符号链接失败: $target_path" >&2
            return 1
        fi
        remove_temp_path "$tmp_link"
    fi

    LAST_INSTALLED_TARGET_PATH="$target_path"
    color_echo "32" "✓ 全局命令安装成功: $target_path"
    if [ "$mode" = "symlink" ]; then
        echo "安装模式: 软链模式（ $target_path -> $src_script ）"
    else
        echo "安装模式: 复制模式（0755，独立副本，原下载脚本移动或删除不影响运行）"
    fi
    if [ "$SEEDER_LAUNCH_MODE" = "ephemeral" ]; then
        if is_dir_in_path "$install_dir"; then
            color_echo "32" "✓ 目录已在 PATH 中，退出当前会话后可在任意目录直接输入 \"${cmd_name}\" 启动"
        else
            color_echo "33" "提示: 目录 $install_dir 暂不在当前 PATH 中，完成下方 PATH 配置后即可直接输入 \"${cmd_name}\" 启动"
        fi
    fi
    echo "脚本版本: v$SCRIPT_VERSION"
    cfg_dir=$(config_dir_path 2>/dev/null || printf '未定义')
    cache_dir=$(cache_dir_path 2>/dev/null || printf '未定义')
    echo "配置与 Logo 目录: $cfg_dir"
    echo "缓存与字体目录  : $cache_dir"
    echo ""
    print_path_setup_hint "$install_dir" "$cmd_name"
    if ! is_dir_in_path "$install_dir" && [ "${INTERACTIVE_MODE:-0}" = "1" ]; then
        offer_add_dir_to_shell_rc "$install_dir" "$cmd_name" || true
    fi
    return 0
}

# 安全卸载全局命令（归属指纹校验，默认保留 XDG 配置与缓存目录，--purge-data 可选清理）
uninstall_command() {
    local scope="${1:-$INSTALL_SCOPE}"
    local custom_dir="${2:-$INSTALL_DIR}"
    local cmd_name="${3:-$INSTALL_NAME}"
    local purge="${4:-$PURGE_DATA}"
    local install_dir="" target_path="" safe_target="" link_target=""
    local manual_cmd="" cfg_dir="" cache_dir=""
    local confirm_purge="" parsed_purge="" removed_cmd=0

    resolve_install_target_path "$scope" "$custom_dir" "$cmd_name" || return 1
    install_dir="$RESOLVED_INSTALL_DIR"
    target_path="$RESOLVED_INSTALL_PATH"
    safe_target=$(safe_path "$target_path")

    if [ ! -e "$safe_target" ] && [ ! -L "$safe_target" ]; then
        color_echo "33" "⚠️ 未在 $target_path 检测到已安装的命令 $cmd_name"
        if [ "$scope" = "user" ] && [ -z "$custom_dir" ] && is_seeder_script_file "/usr/local/bin/${cmd_name}"; then
            echo "提示: 检测到系统级安装位于 /usr/local/bin/${cmd_name}，如需卸载请使用: --uninstall --system"
        fi
    else
        if [ -d "$safe_target" ] && [ ! -L "$safe_target" ]; then
            color_echo "31" "错误: 目标路径为目录，拒绝卸载: $target_path" >&2
            return 1
        fi
        if ! is_seeder_script_file "$safe_target"; then
            color_echo "31" "错误: 目标路径不属于 Seeder Improved，拒绝卸载保护第三方程序: $target_path" >&2
            if [ -L "$safe_target" ]; then
                link_target=$(readlink "$safe_target" 2>/dev/null || printf '未知')
                echo "已有符号链接指向: $link_target" >&2
            fi
            return 1
        fi
        if [ ! -w "$install_dir" ]; then
            color_echo "31" "错误: 对目录无写权限，无法卸载: $target_path" >&2
            if [ "$SEEDER_LAUNCH_MODE" = "ephemeral" ]; then
                local origin_url="${SEEDER_LAUNCH_ORIGIN:-${SHORT_DOMAIN_URL:-https://si.j8.pics}}"
                origin_url="${origin_url%/}"
                manual_cmd="sudo bash -c 'bash <(curl -sL ${origin_url}) --uninstall"
                [ "$scope" = "system" ] && manual_cmd="$manual_cmd --system"
                [ -n "$custom_dir" ] && manual_cmd="$manual_cmd --install-dir \"$install_dir\""
                [ "$cmd_name" != "seeder" ] && manual_cmd="$manual_cmd --install-name $cmd_name"
                manual_cmd="${manual_cmd}'"
            else
                manual_cmd="sudo bash \"$SCRIPT_REAL_PATH\" --uninstall"
                [ "$scope" = "system" ] && manual_cmd="$manual_cmd --system"
                [ -n "$custom_dir" ] && manual_cmd="$manual_cmd --install-dir \"$install_dir\""
                [ "$cmd_name" != "seeder" ] && manual_cmd="$manual_cmd --install-name $cmd_name"
            fi
            echo "脚本不会自动调用 sudo；请审阅后手动执行:" >&2
            echo "  $manual_cmd" >&2
            return 1
        fi
        if ! rm -f -- "$safe_target" 2>/dev/null; then
            color_echo "31" "错误: 移除命令失败: $target_path" >&2
            return 1
        fi
        removed_cmd=1
        color_echo "32" "✓ 已卸载全局命令: $target_path"
    fi

    cfg_dir=$(config_dir_path 2>/dev/null || true)
    cache_dir=$(cache_dir_path 2>/dev/null || true)

    if [ "$purge" = "1" ]; then
        local do_purge=0
        echo "待清理的 XDG 用户数据目录:"
        [ -n "$cfg_dir" ] && echo "  配置与 Logo 目录: $cfg_dir"
        [ -n "$cache_dir" ] && echo "  缓存与字体目录  : $cache_dir"
        if [ "${AUTO_YES:-0}" = "1" ]; then
            do_purge=1
        else
            if ! IFS= read -rp "确认永久删除上述配置、Logo 与缓存目录？(y/n，默认n): " confirm_purge; then
                printf '\n'
                color_echo "33" "⚠️ 未读取到确认输入，已保留用户数据目录（非交互清理请同时传入 --purge-data -y）"
            elif parsed_purge=$(parse_yes_no "$confirm_purge" "n") && [ "$parsed_purge" = "y" ]; then
                do_purge=1
            else
                echo "已取消清理，保留用户数据目录"
            fi
        fi

        if [ "$do_purge" = "1" ]; then
            local d="" norm_d=""
            for d in "$cfg_dir" "$cache_dir"; do
                [ -n "$d" ] || continue
                [ -e "$d" ] || [ -L "$d" ] || continue
                norm_d=$(normalize_path "$(safe_path "$d")" 2>/dev/null) || norm_d="$d"
                if is_safe_temp_path "$norm_d" && [[ "$norm_d" == */seeder_improved ]]; then
                    rm -rf -- "$norm_d"
                fi
            done
            color_echo "32" "✓ 已清理 XDG 配置与缓存目录"
        fi
    else
        if [ "$removed_cmd" = "1" ]; then
            echo "已保留用户数据目录（如需彻底清除可手工删除或附加 --purge-data）:"
            [ -n "$cfg_dir" ] && echo "  配置与 Logo 目录: $cfg_dir"
            [ -n "$cache_dir" ] && echo "  缓存与字体目录  : $cache_dir"
        fi
    fi
    return 0
}

# 在线临时启动模式下安装成功后，交互询问是否立即切换运行本地已安装的 seeder
offer_switch_after_ephemeral_install() {
    local target_path="$1"
    local switch_in="" parsed_switch=""

    [ "$SEEDER_LAUNCH_MODE" = "ephemeral" ] || return 0
    is_tty_interactive || return 0
    [ "${AUTO_YES:-0}" != "1" ] || return 0
    [ -n "$target_path" ] && [ -f "$(safe_path "$target_path")" ] && [ -x "$(safe_path "$target_path")" ] || return 0

    echo ""
    if ! IFS= read -rp "是否立即切换运行本地已安装的 seeder ( ${target_path} )？(Y/n，默认y): " switch_in; then
        printf '\n'
        return 0
    fi
    if parsed_switch=$(parse_yes_no "$switch_in" "y") && [ "$parsed_switch" = "y" ]; then
        switch_to_installed_seeder "$target_path" || return 1
    fi
    return 0
}

# 交互式安装/卸载管理子菜单（方案 B 主菜单 [12]；智能感知 root/非 root 与临时启动模式）
manage_command_install_menu() {
    local choice="" launch_badge="" root_mode=0 installed_target="" install_ok=0
    while true; do
        clear_screen
        detect_install_status "seeder"
        launch_badge=$(format_launch_mode_badge)
        root_mode=0
        is_root_user && root_mode=1
        installed_target=""
        if [ "$SEEDER_LAUNCH_MODE" = "ephemeral" ]; then
            installed_target=$(resolve_installed_seeder_target "seeder" 2>/dev/null || true)
        fi

        show_separator
        printf '  全局命令安装/卸载管理 (seeder)\n'
        show_separator
        echo "当前启动模式: $launch_badge"
        echo "当前真实脚本: $SCRIPT_REAL_PATH"
        echo "命令安装状态: $INSTALL_STATUS_SUMMARY"
        echo "PATH 探测结果: $([ -n "$INSTALL_STATUS_CMD_PATH" ] && printf '%s' "$INSTALL_STATUS_CMD_PATH" || printf '未在 PATH 中找到 seeder')"
        show_thin_separator

        if [ "$SEEDER_LAUNCH_MODE" = "ephemeral" ]; then
            color_echo "33" "提示: 当前为在线临时启动，临时文件退出即毁，已隐藏软链模式，仅提供独立复制安装"
            if [ "$root_mode" = "1" ]; then
                echo "  1. 系统级安装（复制模式: /usr/local/bin/seeder ）[默认推荐: root 无需 sudo 且在 PATH 中]"
                echo "  2. 用户级安装（复制模式: ~/.local/bin/seeder ）[注意: root 默认 PATH 通常不含 ~/.local/bin]"
            else
                echo "  1. 用户级安装（复制模式: ~/.local/bin/seeder ）[默认推荐]"
                echo "  2. 系统级安装（复制模式: /usr/local/bin/seeder ，需写权限）"
            fi
            echo "  3. 卸载用户级 seeder 命令（保留配置与 Logo）"
            echo "  4. 卸载系统级 seeder 命令（保留配置与 Logo）"
            if [ -n "$installed_target" ]; then
                echo "  5. 立即切换运行本地已安装的 seeder: ${installed_target}"
            fi
            echo "  0. 返回主菜单"
            show_separator
            if ! IFS= read -rp "请选择操作: " choice; then
                printf '\n'
                break
            fi
            install_ok=0
            LAST_INSTALLED_TARGET_PATH=""
            case "$choice" in
                1)
                    if [ "$root_mode" = "1" ]; then
                        install_command "system" "copy" "" "seeder" && install_ok=1
                    else
                        install_command "user" "copy" "" "seeder" && install_ok=1
                    fi
                    if [ "$install_ok" = "1" ] && [ -n "$LAST_INSTALLED_TARGET_PATH" ]; then
                        offer_switch_after_ephemeral_install "$LAST_INSTALLED_TARGET_PATH" || true
                    fi
                    pause_and_continue
                    ;;
                2)
                    if [ "$root_mode" = "1" ]; then
                        install_command "user" "copy" "" "seeder" && install_ok=1
                    else
                        install_command "system" "copy" "" "seeder" && install_ok=1
                    fi
                    if [ "$install_ok" = "1" ] && [ -n "$LAST_INSTALLED_TARGET_PATH" ]; then
                        offer_switch_after_ephemeral_install "$LAST_INSTALLED_TARGET_PATH" || true
                    fi
                    pause_and_continue
                    ;;
                3)
                    uninstall_command "user" "" "seeder" "0" || true
                    pause_and_continue
                    ;;
                4)
                    uninstall_command "system" "" "seeder" "0" || true
                    pause_and_continue
                    ;;
                5)
                    if [ -n "$installed_target" ]; then
                        switch_to_installed_seeder "$installed_target" || true
                        pause_and_continue
                    else
                        echo "无效选择，请重新输入"
                        pause_and_continue
                    fi
                    ;;
                0) break ;;
                *)
                    echo "无效选择，请重新输入"
                    pause_and_continue
                    ;;
            esac
        else
            if [ "$root_mode" = "1" ]; then
                echo "  1. 系统级安装（复制模式: /usr/local/bin/seeder ）[默认推荐: root 无需 sudo 且在 PATH 中]"
                echo "  2. 系统级安装（软链模式: /usr/local/bin/seeder ）"
                echo "  3. 用户级安装（复制模式: ~/.local/bin/seeder ）[注意: root 默认 PATH 通常不含 ~/.local/bin]"
                echo "  4. 用户级安装（软链模式，适合仓库开发: ~/.local/bin/seeder ）"
            else
                echo "  1. 用户级安装（复制模式: ~/.local/bin/seeder ）[默认推荐]"
                echo "  2. 用户级安装（软链模式，适合仓库开发: ~/.local/bin/seeder ）"
                echo "  3. 系统级安装（复制模式: /usr/local/bin/seeder ，需写权限）"
                echo "  4. 系统级安装（软链模式: /usr/local/bin/seeder ，需写权限）"
            fi
            echo "  5. 卸载用户级 seeder 命令（保留配置与 Logo）"
            echo "  6. 卸载系统级 seeder 命令（保留配置与 Logo）"
            echo "  0. 返回主菜单"
            show_separator
            if ! IFS= read -rp "请选择操作: " choice; then
                printf '\n'
                break
            fi
            case "$choice" in
                1)
                    if [ "$root_mode" = "1" ]; then
                        install_command "system" "copy" "" "seeder" || true
                    else
                        install_command "user" "copy" "" "seeder" || true
                    fi
                    pause_and_continue
                    ;;
                2)
                    if [ "$root_mode" = "1" ]; then
                        install_command "system" "symlink" "" "seeder" || true
                    else
                        install_command "user" "symlink" "" "seeder" || true
                    fi
                    pause_and_continue
                    ;;
                3)
                    if [ "$root_mode" = "1" ]; then
                        install_command "user" "copy" "" "seeder" || true
                    else
                        install_command "system" "copy" "" "seeder" || true
                    fi
                    pause_and_continue
                    ;;
                4)
                    if [ "$root_mode" = "1" ]; then
                        install_command "user" "symlink" "" "seeder" || true
                    else
                        install_command "system" "symlink" "" "seeder" || true
                    fi
                    pause_and_continue
                    ;;
                5)
                    uninstall_command "user" "" "seeder" "0" || true
                    pause_and_continue
                    ;;
                6)
                    uninstall_command "system" "" "seeder" "0" || true
                    pause_and_continue
                    ;;
                0) break ;;
                *)
                    echo "无效选择，请重新输入"
                    pause_and_continue
                    ;;
            esac
        fi
    done
}

# 显示版本信息（非 TTY 与 CLI -v/--version 下不清屏不阻塞）
show_version_info() {
    local resolved_path="" cfg_dir="" cache_dir="" cmd_path="" launch_desc=""
    resolved_path=$(resolve_script_path 2>/dev/null) || resolved_path="$0"
    cfg_dir=$(config_dir_path 2>/dev/null || printf '未定义')
    cache_dir=$(cache_dir_path 2>/dev/null || printf '未定义')
    cmd_path=$(command -v seeder 2>/dev/null || true)
    launch_desc=$(format_launch_mode_badge)

    clear_screen
    show_separator
    printf '  版本与系统信息\n'
    show_separator
    echo "脚本名称: Seeder Improved"
    echo "当前版本: $SCRIPT_VERSION"
    echo "启动模式: $launch_desc"
    if [ "$SEEDER_LAUNCH_MODE" = "ephemeral" ] && [ -n "${SEEDER_LAUNCH_ORIGIN:-}" ]; then
        echo "启动来源: $SEEDER_LAUNCH_ORIGIN"
    fi
    echo "真实路径: $resolved_path"
    echo "脚本目录: $SCRIPT_REAL_DIR"
    echo "命令状态: $([ -n "$cmd_path" ] && printf 'seeder 已注册: %s' "$cmd_path" || printf '未在 PATH 中检测到 seeder')"
    echo "配置目录: $cfg_dir"
    echo "缓存目录: $cache_dir"
    echo ""
    echo "GitHub项目地址:"
    echo "$GITHUB_REPO_URL"
    echo ""
    echo "功能特性:"
    echo "- 自动生成种子文件（PT/BT 配置、3层防同目录自包含、极简进度条）"
    echo "- PotPlayer 风格静态缩略图拼图与内置矢量 Logo"
    echo "- 视频动图制作（单段动图与 4x4 动图拼图）"
    echo "- 跨发行版一键安装依赖（必要 / 全部，严格提权门禁）"
    echo "- 全局 seeder 命令智能安装/卸载与在线无缝切换"
    echo "- 上传文件到临时服务器与自动检查更新"
    echo ""
    echo "系统信息:"
    echo "操作系统: $(uname -s)"
    echo "架构: $(uname -m)"
    echo "内核版本: $(uname -r)"
    show_separator
    pause_and_continue
}

# 解析命令行参数
parse_arguments() {
    local lower_val="" is_first_arg=1 parsed_gdur="" parsed_gstart="" parsed_gend=""
    while [[ $# -gt 0 ]]; do
        if [ "$is_first_arg" = "1" ]; then
            is_first_arg=0
            case "$1" in
                install)
                    INSTALL_COMMAND_ONLY="1"
                    shift
                    continue
                    ;;
                uninstall)
                    UNINSTALL_COMMAND_ONLY="1"
                    shift
                    continue
                    ;;
            esac
        fi

        case "$1" in
            -d|--dir)
                if [ $# -lt 2 ] || [ -z "$2" ]; then
                    echo "错误: $1 缺少或为空的路径参数" >&2
                    return 1
                fi
                if [ "$CLI_SRC_VIA_POS" = "1" ]; then
                    echo "错误: 不能同时指定位置路径参数和 $1" >&2
                    return 1
                fi
                CLI_SRC_VIA_FLAG="1"
                CLI_SRC_DIR_SET="1"
                if [ -e "$2" ]; then
                    SRC_DIR="$2"
                else
                    SRC_DIR=$(expand_tilde_path "$2")
                fi
                shift 2
                ;;
            -t|--torrent-dir)
                if [ $# -lt 2 ] || [ -z "$2" ]; then
                    echo "错误: $1 缺少或为空的目录参数" >&2
                    return 1
                fi
                CLI_TORRENT_DIR_SET="1"
                CLI_TORRENT_DIR_AUTO="0"
                TORRENT_DIR_MODE="fixed"
                if [ -e "$2" ]; then
                    TORRENT_DIR="$2"
                else
                    TORRENT_DIR=$(expand_tilde_path "$2")
                fi
                shift 2
                ;;
            --torrent-dir-auto)
                CLI_TORRENT_DIR_AUTO="1"
                CLI_TORRENT_DIR_SET="0"
                TORRENT_DIR_MODE="follow_src"
                TORRENT_DIR=""
                shift
                ;;
            --use-cached-dir)
                USE_CACHED_DIR="1"
                shift
                ;;
            -a|--announce)
                if [ $# -lt 2 ] || [ -z "$2" ]; then
                    echo "错误: $1 缺少或为空的Tracker参数" >&2
                    return 1
                fi
                CLI_TRACKER_SET="1"
                TRACKER_URL="$2"
                shift 2
                ;;
            -l|--piece-length|--piece-size)
                if [ $# -lt 2 ] || [ -z "$2" ]; then
                    echo "错误: $1 缺少或为空的分片大小参数" >&2
                    return 1
                fi
                lower_val=$(to_lower "$2")
                if [ "$lower_val" = "auto" ]; then
                    PIECE_SIZE=""
                elif validate_piece_size "$2"; then
                    PIECE_SIZE="$2"
                else
                    echo "错误: 分片大小指数必须是14到30之间的十进制整数（不含前导零；标准 mktorrent 1.1 支持 15-28）或 auto" >&2
                    return 1
                fi
                shift 2
                ;;
            -p|--private)
                IS_PRIVATE="1"
                shift
                ;;
            -P|--public)
                IS_PRIVATE="0"
                shift
                ;;
            --auto-public-tracker)
                CLI_AUTO_PUBLIC_TRACKER="1"
                shift
                ;;
            --allow-trackerless-fallback)
                ALLOW_TRACKERLESS_FALLBACK="1"
                shift
                ;;
            --progress)
                SHOW_PROGRESS="1"
                shift
                ;;
            --no-progress)
                SHOW_PROGRESS="0"
                shift
                ;;
            --include-thumbs)
                CLI_INCLUDE_THUMBS="y"
                INCLUDE_THUMBS="y"
                shift
                ;;
            --exclude-thumbs)
                CLI_INCLUDE_THUMBS="n"
                INCLUDE_THUMBS="n"
                shift
                ;;
            --thumb-mode)
                if [ $# -lt 2 ] || [ -z "$2" ]; then
                    echo "错误: $1 缺少或为空的缩略图模式参数（可选: combined|detailed|both 或 1|2|3）" >&2
                    return 1
                fi
                lower_val=$(to_lower "$2")
                case "$lower_val" in
                    1|combined) CLI_THUMB_MODE="1" ;;
                    2|detailed) CLI_THUMB_MODE="2" ;;
                    3|both|all) CLI_THUMB_MODE="3" ;;
                    *)
                        echo "错误: 无效的缩略图模式 '$2'（可选: combined|detailed|both 或 1|2|3）" >&2
                        return 1
                        ;;
                esac
                shift 2
                ;;
            --logo)
                if [ $# -lt 2 ] || [ -z "$2" ]; then
                    echo "错误: $1 缺少或为空的 Logo 路径参数" >&2
                    return 1
                fi
                if [[ "$2" == *$'\n'* ]] || [[ "$2" == *$'\r'* ]]; then
                    echo "错误: $1 路径不能包含换行符" >&2
                    return 1
                fi
                lower_val=$(to_lower "$2")
                if [ "$lower_val" = "none" ]; then
                    CLI_LOGO_PATH="none"
                    LOGO_PATH="none"
                    NO_LOGO="0"
                elif [ "$lower_val" = "builtin" ] || [ "$lower_val" = "builtin:svg" ]; then
                    CLI_LOGO_PATH="builtin:svg"
                    LOGO_PATH="builtin:svg"
                    NO_LOGO="0"
                else
                    if [ -e "$2" ] || [ -L "$2" ]; then
                        CLI_LOGO_PATH="$2"
                    else
                        CLI_LOGO_PATH=$(expand_tilde_path "$2")
                    fi
                    LOGO_PATH="$CLI_LOGO_PATH"
                    NO_LOGO="0"
                fi
                shift 2
                ;;
            --no-logo)
                NO_LOGO="1"
                CLI_LOGO_PATH=""
                shift
                ;;
            --header-note)
                if [ $# -lt 2 ] || [ -z "$2" ]; then
                    echo "错误: $1 缺少或为空的参数" >&2
                    return 1
                fi
                if [[ "$2" == *$'\n'* ]] || [[ "$2" == *$'\r'* ]]; then
                    echo "错误: $1 不能包含换行符" >&2
                    return 1
                fi
                color_echo "33" "⚠️ --header-note 已弃用，顶部信息栏不再渲染备注行，已忽略" >&2
                shift 2
                ;;
            --no-header)
                NO_HEADER="1"
                shift
                ;;
            --timestamp-pos)
                if [ $# -lt 2 ] || [ -z "$2" ]; then
                    echo "错误: $1 缺少或为空的时间戳位置参数（可选: bottom-center|bottom-right|off）" >&2
                    return 1
                fi
                lower_val=$(to_lower "$2")
                if ! validate_timestamp_pos "$lower_val"; then
                    echo "错误: 无效的时间戳位置 '$2'（可选: bottom-center|bottom-right|off）" >&2
                    return 1
                fi
                TIMESTAMP_POS="$lower_val"
                shift 2
                ;;
            --thumb-width)
                if [ $# -lt 2 ] || [ -z "$2" ]; then
                    echo "错误: $1 缺少或为空的画布宽度参数（960-4096 偶数）" >&2
                    return 1
                fi
                if ! validate_thumb_canvas_width "$2"; then
                    echo "错误: 无效的拼图画布宽度 '$2'（必须是 960 到 4096 之间的偶数，不含前导零）" >&2
                    return 1
                fi
                THUMB_CANVAS_WIDTH="$2"
                shift 2
                ;;
            --install)
                INSTALL_COMMAND_ONLY="1"
                shift
                ;;
            --uninstall)
                UNINSTALL_COMMAND_ONLY="1"
                shift
                ;;
            --install-scope)
                if [ $# -lt 2 ] || [ -z "$2" ]; then
                    echo "错误: $1 缺少作用域参数（可选: user|system）" >&2
                    return 1
                fi
                lower_val=$(to_lower "$2")
                case "$lower_val" in
                    user|system)
                        INSTALL_SCOPE="$lower_val"
                        INSTALL_SCOPE_EXPLICIT="1"
                        ;;
                    *)
                        echo "错误: 无效的安装作用域 '$2'（可选: user|system）" >&2
                        return 1
                        ;;
                esac
                shift 2
                ;;
            --user)
                INSTALL_SCOPE="user"
                INSTALL_SCOPE_EXPLICIT="1"
                shift
                ;;
            --system)
                INSTALL_SCOPE="system"
                INSTALL_SCOPE_EXPLICIT="1"
                shift
                ;;
            --install-mode)
                if [ $# -lt 2 ] || [ -z "$2" ]; then
                    echo "错误: $1 缺少模式参数（可选: copy|symlink）" >&2
                    return 1
                fi
                lower_val=$(to_lower "$2")
                case "$lower_val" in
                    copy|symlink) INSTALL_MODE="$lower_val" ;;
                    *)
                        echo "错误: 无效的安装模式 '$2'（可选: copy|symlink）" >&2
                        return 1
                        ;;
                esac
                shift 2
                ;;
            --install-dir)
                if [ $# -lt 2 ] || [ -z "$2" ]; then
                    echo "错误: $1 缺少或为空的安装目录参数" >&2
                    return 1
                fi
                INSTALL_DIR="$2"
                INSTALL_SCOPE_EXPLICIT="1"
                shift 2
                ;;
            --install-name)
                if [ $# -lt 2 ] || [ -z "$2" ]; then
                    echo "错误: $1 缺少或为空的命令名参数" >&2
                    return 1
                fi
                if ! validate_install_name "$2"; then
                    echo "错误: 非法的命令名称 '$2'（仅允许字母/数字开头，含字母/数字/._-，最长 64 字符）" >&2
                    return 1
                fi
                INSTALL_NAME="$2"
                shift 2
                ;;
            --purge-data)
                PURGE_DATA="1"
                shift
                ;;
            -y|--yes)
                AUTO_YES="1"
                shift
                ;;
            --allow-public-upload)
                ALLOW_PUBLIC_TORRENT_UPLOAD="1"
                shift
                ;;
            --no-cache)
                NO_CACHE="1"
                shift
                ;;
            --save-config)
                SAVE_CONFIG="1"
                shift
                ;;
            --generate-torrent)
                GENERATE_TORRENT_ONLY="1"
                shift
                ;;
            --generate-thumbnails)
                GENERATE_THUMBNAILS_ONLY="1"
                shift
                ;;
            --generate-gif)
                GENERATE_GIF_ONLY="1"
                shift
                ;;
            --generate-gif-grid)
                GENERATE_GIF_GRID_ONLY="1"
                shift
                ;;
            --gif-video)
                if [ $# -lt 2 ] || [ -z "$2" ]; then
                    echo "错误: $1 缺少或为空的视频路径参数" >&2
                    return 1
                fi
                if [ -e "$2" ] || [ -L "$2" ]; then
                    CLI_GIF_VIDEO="$2"
                else
                    CLI_GIF_VIDEO=$(expand_tilde_path "$2")
                fi
                shift 2
                ;;
            --gif-start)
                if [ $# -lt 2 ] || [ -z "$2" ]; then
                    echo "错误: $1 缺少或为空的起始时间参数" >&2
                    return 1
                fi
                if ! parse_timestamp_to_seconds "$2" >/dev/null; then
                    echo "错误: 无效的起始时间 '$2'（支持秒数、MM:SS 或 HH:MM:SS(.ms)，不可为负）" >&2
                    return 1
                fi
                CLI_GIF_START="$2"
                shift 2
                ;;
            --gif-end)
                if [ $# -lt 2 ] || [ -z "$2" ]; then
                    echo "错误: $1 缺少或为空的结束时间参数" >&2
                    return 1
                fi
                if ! parse_timestamp_to_seconds "$2" >/dev/null; then
                    echo "错误: 无效的结束时间 '$2'（支持秒数、MM:SS 或 HH:MM:SS(.ms)，不可为负）" >&2
                    return 1
                fi
                CLI_GIF_END="$2"
                shift 2
                ;;
            --gif-duration)
                if [ $# -lt 2 ] || [ -z "$2" ]; then
                    echo "错误: $1 缺少或为空的时长参数" >&2
                    return 1
                fi
                if ! parsed_gdur=$(parse_timestamp_to_seconds "$2") || \
                    ! LC_ALL=C awk -v d="$parsed_gdur" 'BEGIN { exit ((d + 0) > 0 ? 0 : 1) }'; then
                    echo "错误: 无效的单段动图时长 '$2'（必须为大于 0 的秒数）" >&2
                    return 1
                fi
                CLI_GIF_DURATION="$2"
                shift 2
                ;;
            --gif-format)
                if [ $# -lt 2 ] || [ -z "$2" ]; then
                    echo "错误: $1 缺少或为空的格式参数（可选: gif|webp）" >&2
                    return 1
                fi
                lower_val=$(to_lower "$2")
                if ! validate_gif_format "$lower_val"; then
                    echo "错误: 无效的动图格式 '$2'（可选: gif|webp）" >&2
                    return 1
                fi
                GIF_FORMAT="$lower_val"
                shift 2
                ;;
            --gif-fps)
                if [ $# -lt 2 ] || [ -z "$2" ]; then
                    echo "错误: $1 缺少或为空的帧率参数（允许范围 4-24）" >&2
                    return 1
                fi
                if ! validate_gif_fps "$2"; then
                    echo "错误: 无效的动图帧率 '$2'（必须是 4 到 24 之间的整数）" >&2
                    return 1
                fi
                CLI_GIF_FPS="$2"
                shift 2
                ;;
            --gif-width)
                if [ $# -lt 2 ] || [ -z "$2" ]; then
                    echo "错误: $1 缺少或为空的宽度像素参数（允许范围 240-1920）" >&2
                    return 1
                fi
                if ! validate_gif_width "$2"; then
                    echo "错误: 无效的动图宽度 '$2'（必须是 240 到 1920 之间的整数）" >&2
                    return 1
                fi
                CLI_GIF_WIDTH="$2"
                shift 2
                ;;
            --gif-max-mb)
                if [ $# -lt 2 ] || [ -z "$2" ]; then
                    echo "错误: $1 缺少或为空的体积上限参数（单位 MB，0 表示不限制）" >&2
                    return 1
                fi
                if ! validate_gif_max_mb "$2"; then
                    echo "错误: 无效的动图体积上限 '$2'（必须为非负数字，如 5、4.5 或 0）" >&2
                    return 1
                fi
                GIF_MAX_MB="$2"
                shift 2
                ;;
            --gif-grid)
                if [ $# -lt 2 ] || [ -z "$2" ]; then
                    echo "错误: $1 缺少或为空的网格参数（如 4x4/3x3/2x2）" >&2
                    return 1
                fi
                lower_val=$(to_lower "$2")
                if is_gif_grid_1x1 "$lower_val"; then
                    echo "错误: 动图拼图不支持 1x1 网格（FFmpeg xstack 要求至少 2 格），请改用单段动图（--generate-gif）" >&2
                    return 1
                fi
                if ! validate_gif_grid_spec "$lower_val"; then
                    echo "错误: 无效的动图拼图网格 '$2'（仅支持 RxC，1<=R<=6, 1<=C<=6 且 2<=R*C<=25）" >&2
                    return 1
                fi
                GIF_GRID_SPEC="$lower_val"
                shift 2
                ;;
            --gif-clip-sec)
                if [ $# -lt 2 ] || [ -z "$2" ]; then
                    echo "错误: $1 缺少或为空的每格时长参数（允许范围 0.5-5.0 秒）" >&2
                    return 1
                fi
                if ! validate_gif_clip_sec "$2"; then
                    echo "错误: 无效的每格片段时长 '$2'（必须在 0.5 到 5.0 秒之间）" >&2
                    return 1
                fi
                GIF_CLIP_SEC="$2"
                shift 2
                ;;
            --gif-no-header)
                GIF_NO_HEADER="1"
                shift
                ;;
            --upload-exclude-gif)
                CLI_UPLOAD_INCLUDE_GIF="n"
                shift
                ;;
            --upload-include-gif)
                CLI_UPLOAD_INCLUDE_GIF="y"
                shift
                ;;
            --upload-thumbs)
                UPLOAD_THUMBS_ONLY="1"
                shift
                ;;
            --upload-torrent)
                UPLOAD_TORRENT_ONLY="1"
                shift
                ;;
            --update)
                UPDATE_ONLY="1"
                shift
                ;;
            -v|--version)
                SHOW_VERSION_ONLY="1"
                shift
                ;;
            -h|--help)
                SHOW_HELP_ONLY="1"
                shift
                ;;
            -*)
                echo "错误: 未知参数: $1" >&2
                echo "使用 --help 查看可用选项" >&2
                return 1
                ;;
            "")
                echo "错误: 路径参数不能为空" >&2
                return 1
                ;;
            *)
                if [ "$CLI_SRC_VIA_FLAG" = "1" ]; then
                    echo "错误: 不能同时指定 -d/--dir 和位置路径参数: $1" >&2
                    return 1
                fi
                if [ "$CLI_SRC_VIA_POS" = "1" ]; then
                    echo "错误: 仅支持指定一个位置路径参数，多余参数: $1" >&2
                    return 1
                fi
                CLI_SRC_VIA_POS="1"
                CLI_SRC_DIR_SET="1"
                if [ -e "$1" ]; then
                    SRC_DIR="$1"
                else
                    SRC_DIR=$(expand_tilde_path "$1")
                fi
                shift
                ;;
        esac
    done

    if [ -n "$CLI_GIF_END" ] && [ -n "$CLI_GIF_DURATION" ]; then
        echo "错误: --gif-end 与 --gif-duration 不能同时指定，请二选一" >&2
        return 1
    fi
    if [ -n "$CLI_GIF_END" ]; then
        parsed_gstart=$(parse_timestamp_to_seconds "${CLI_GIF_START:-0}") || return 1
        parsed_gend=$(parse_timestamp_to_seconds "$CLI_GIF_END") || return 1
        if ! LC_ALL=C awk -v s="$parsed_gstart" -v e="$parsed_gend" 'BEGIN { exit ((e + 0) > (s + 0) ? 0 : 1) }'; then
            echo "错误: 结束时间（${CLI_GIF_END}）必须大于起始时间（${CLI_GIF_START:-0}）" >&2
            return 1
        fi
    fi

    if [ "${CLI_AUTO_PUBLIC_TRACKER:-0}" = "1" ] && [ "$IS_PRIVATE" = "1" ]; then
        echo "错误: --auto-public-tracker 仅适用于 BT 公开种子，不能用于私人 PT 种子（请显式配合 -P/--public 使用）" >&2
        return 1
    fi
    if [ "${CLI_AUTO_PUBLIC_TRACKER:-0}" = "1" ] && [ "${CLI_TRACKER_SET:-0}" = "1" ]; then
        echo "错误: --auto-public-tracker 与 -a/--announce 互斥，请二选一" >&2
        return 1
    fi

    build_mktorrent_args
    return 0
}

# 按 REQ-03 优先级解析最终任务目录与种子输出目录：CLI(-d/位置参数) > --use-cached-dir > $PWD
resolve_effective_paths() {
    if [ "$CLI_SRC_DIR_SET" != "1" ]; then
        if [ "$USE_CACHED_DIR" = "1" ]; then
            if [ -n "$LAST_SRC_DIR" ]; then
                SRC_DIR="$LAST_SRC_DIR"
            else
                SRC_DIR=$(resolve_current_pwd)
                color_echo "33" "⚠️ 未找到已缓存的历史任务目录（LAST_SRC_DIR），已回退使用当前目录: $SRC_DIR" >&2
            fi
        else
            SRC_DIR=$(resolve_current_pwd)
        fi
    fi

    analyze_source_path || true
    sync_torrent_dir_with_src
    return 0
}

# 显示帮助信息
show_help() {
    local cmd_display="$0" origin_host=""
    if [ "$SEEDER_LAUNCH_MODE" = "command" ] && [ -n "${SEEDER_INVOKED_CMD:-}" ]; then
        cmd_display="$SEEDER_INVOKED_CMD"
    elif [ "$SEEDER_LAUNCH_MODE" = "ephemeral" ]; then
        origin_host="${SEEDER_LAUNCH_ORIGIN:-${SHORT_DOMAIN_URL:-https://si.j8.pics}}"
        origin_host="${origin_host#https://}"
        origin_host="${origin_host#http://}"
        origin_host="${origin_host%%/*}"
        cmd_display="bash <(curl -sL ${origin_host:-si.j8.pics})"
    fi

    echo "====== Seeder Improved v$SCRIPT_VERSION - 帮助信息 ======"
    echo ""
    echo "用法: $cmd_display [PATH] [选项]"
    echo "      $cmd_display install|uninstall [安装选项]"
    echo ""
    echo "目录与路径选项:"
    echo "  [PATH]                          位置参数：设置任务目录或单个视频文件（与 -d 互斥；若目录名为 install/uninstall 请用 ./install 或 -d install）"
    echo "  -d, --dir PATH                  设置源文件或源目录（未指定时默认使用当前工作目录 \$PWD）"
    echo "  --use-cached-dir                使用上次缓存的历史目录（LAST_SRC_DIR）替代默认 \$PWD"
    echo "  -t, --torrent-dir DIR           设置固定种子文件存放目录（默认跟随当前任务目录）"
    echo "  --torrent-dir-auto              重置种子输出为跟随当前任务目录（单文件跟随其父目录）"
    echo ""
    echo "种子与运行选项:"
    echo "  -a, --announce URL              设置Tracker地址"
    echo "  -l, --piece-length, --piece-size SIZE|auto"
    echo "                                  设置分片大小指数（14-30，不含前导零）或 auto 恢复自动优化"
    echo "                                  注: 标准 mktorrent 1.1 支持 15-28（32KiB-256MiB），扩展分支支持 14-30"
    echo "                                  默认自动，目标约2万片，范围256KiB-64MiB"
    echo "  -p, --private                   设置为私人种子（默认）"
    echo "  -P, --public                    设置为公开种子（制种支持自动获取最佳公开 Tracker 与自动显示磁力链接）"
    echo "  --auto-public-tracker           BT 公开制种自动获取 1 条最佳公开 Tracker（需配合 -P/--public，与 -a 互斥，不修改缓存）"
    echo "  --allow-trackerless-fallback    配合 --auto-public-tracker：拉取失败时降级生成无 Tracker（纯 DHT）公开种子"
    echo "  --progress                      开启进度显示"
    echo "  --no-progress                   关闭进度显示"
    echo "  --include-thumbs                制种时包含缩略图目录（非交互指定）"
    echo "  --exclude-thumbs                制种时排除缩略图目录（非交互指定）"
    echo "  --thumb-mode MODE               非交互指定缩略图模式（combined|detailed|both 或 1|2|3）"
    echo ""
    echo "拼图样式与 Logo 选项 (顶部信息栏采用紧凑半帧高 0.50×，带可读最小高度下限):"
    echo "  --logo PATH                     指定拼图右侧 Logo 路径（支持 PNG/WebP/JPG/SVG；传 builtin 强制内置 SVG；传 none 禁用）"
    echo "                                  默认自带内置矢量 Logo (SVG)，仅在临时沙盒渲染，不在用户系统写入任何 Logo 文件；"
    echo "                                  若自行放置 \${XDG_CONFIG_HOME:-\$HOME/.config}/seeder_improved/logo.png 则优先采用"
    echo "  --no-logo                       本次运行禁用拼图右侧 Logo（含内置矢量 Logo 与自定义 Logo）"
    echo "  --header-note TEXT              [已弃用] 向后兼容保留并忽略，顶部信息栏不再渲染备注行（单视频显示文件名/大小/分辨率/时长，合并图显示目录/视频数/总大小）"
    echo "  --no-header                     禁用拼图顶部留白信息栏（仅输出纯网格）"
    echo "  --timestamp-pos POS             设置单格时间戳位置（bottom-center|bottom-right|off，默认 bottom-center）"
    echo "  --thumb-width PX                设置静态 4×4 详图目标画布宽度（960-4096 偶数，默认 2048；实际画布宽度按单格偶数像素向下对齐至不超过该值，如默认 2048px 对应 2042px）"
    echo ""
    echo "动图制作选项 (单段精彩动图与 4×4 动图拼图):"
    echo "  --gif-video PATH                指定单段或单视频动图拼图的目标视频文件"
    echo "  --gif-start TIME                单段动图起始时间（秒 / MM:SS / HH:MM:SS(.ms)，默认 0）"
    echo "  --gif-end TIME                  单段动图结束时间（与 --gif-duration 互斥）"
    echo "  --gif-duration SEC              单段动图截取时长秒数（默认 ${DEFAULT_GIF_SINGLE_DURATION}，与 --gif-end 互斥）"
    echo "  --gif-format gif|webp           动图输出格式（默认 ${DEFAULT_GIF_FORMAT}；GIF 与 WebP 均存放于 \$THUMBS_DIR/gif/）"
    echo "  --gif-fps N                     动图帧率（4-24；单段默认 ${DEFAULT_GIF_SINGLE_FPS}，拼图默认 ${DEFAULT_GIF_GRID_FPS}）"
    echo "  --gif-width PX                  单段动图长边上限（默认 ${DEFAULT_GIF_SINGLE_WIDTH}）或动图拼图目标总宽（默认 ${DEFAULT_GIF_GRID_WIDTH}）"
    echo "  --gif-max-mb N                  单张动图体积上限 MB（默认 ${DEFAULT_GIF_SINGLE_MAX_MB}，0 为不限制，超限自动最多 3 轮收敛）"
    echo "  --gif-grid RxC                  动图拼图行列数（默认 ${DEFAULT_GIF_GRID_SPEC}，1<=R,C<=6 且 2<=R*C<=25，拒绝 1x1）"
    echo "  --gif-clip-sec SEC              动图拼图每格片段时长（0.5-5.0 秒，默认 ${DEFAULT_GIF_GRID_CLIP_SEC}）"
    echo "  --gif-no-header                 动图拼图关闭顶部 PotPlayer 元数据栏与 Logo"
    echo "  --upload-exclude-gif            upload_thumbs 打包上传时排除顶层 gif/ 动图子目录"
    echo "  --upload-include-gif            upload_thumbs 打包上传时包含顶层 gif/ 动图子目录（CLI 默认）"
    echo ""
    echo "运行与缓存控制选项:"
    echo "  -y, --yes                       非交互模式下自动确认提示"
    echo "  --allow-public-upload           允许在非交互模式下将 .torrent 上传至公开暂存服务"
    echo "  --no-cache                      本次运行不读取也不写入配置缓存"
    echo "  --save-config                   将当前命令行配置写入持久化缓存"
    echo ""
    echo "流水线动作选项 (固定执行序: update -> thumbnails -> gif -> gif-grid -> torrent -> upload-thumbs -> upload-torrent):"
    echo "  --generate-thumbnails           生成静态缩略图（合并 / 4×4 详图）"
    echo "  --generate-gif                  生成单段精彩动图（需配合 --gif-video 或 -d <单个视频>）"
    echo "  --generate-gif-grid             生成 4×4（或自定义 RxC）动图拼图"
    echo "  --generate-torrent              生成种子文件（可与其他动作标志组合按流水线依次执行）"
    echo "  --upload-thumbs                 上传thumbs文件夹"
    echo "  --upload-torrent                上传种子文件"
    echo "  --update                        检查 GitHub Releases 最新版本并在线更新（默认自动校验 SHA-256）"
    echo ""
    echo "全局命令安装与卸载选项:"
    echo "  --install / install             注册全局命令（默认 ~/.local/bin/seeder，复制模式）"
    echo "  --uninstall / uninstall         卸载全局命令（默认保留 XDG 配置与缓存）"
    echo "  --install-scope user|system     安装/卸载作用域（默认 user；可用 --user / --system 简写）"
    echo "  --user / --system               --install-scope 的简写选项"
    echo "  --install-mode copy|symlink     安装方式：copy 复制（默认）或 symlink 软链"
    echo "  --install-dir DIR               自定义命令安装目录（覆盖默认作用域目录）"
    echo "  --install-name NAME             自定义命令名（默认 seeder）"
    echo "  --purge-data                    仅配合 --uninstall 使用：确认后一并清理 XDG 配置与缓存目录"
    echo ""
    echo "信息选项:"
    echo "  -v, --version                   显示版本、启动模式与路径信息"
    echo "  -h, --help                      显示此帮助信息"
    echo ""
    echo "更新与校验环境变量 (可选):"
    echo "  SEEDER_GITHUB_RAW_URL           自定义更新脚本 HTTPS 地址（未同时设 SEEDER_GITHUB_SHA256_URL 时将清空默认校验地址）"
    echo "  SEEDER_GITHUB_SHA256_URL        自定义远程 .sha256 地址（默认自动指向 GitHub Releases；设为空串 \"\" 可禁用远程拉取）"
    echo "  SEEDER_TRUSTED_UPDATE_SHA256    固定可信 SHA-256（64 位十六进制），设置后优先直接比对"
    echo "  SEEDER_SHORT_DOMAIN_URL         短域名回退镜像前缀（默认 https://si.j8.pics；设为空串 \"\" 可禁用回退）"
    echo ""
    echo "字体与渲染环境变量 (可选):"
    echo "  SEEDER_FONT_PATH                手动指定顶部信息栏中文字体文件路径（支持 .ttf/.otf/.ttc）"
    echo "  SEEDER_FONT_DOWNLOAD_URL        自定义无系统中文字体时的缓存字体 HTTPS 下载地址（默认 LXGWWenKai-Regular.ttf；设为空串 \"\" 可禁用自动下载）"
    echo ""
    echo "公开种子（BT）环境变量 (可选):"
    echo "  SEEDER_PUBLIC_TRACKER_LIST_URL      自定义公开 Tracker 列表 HTTPS 主源（默认 ngosang/trackerslist trackers_best.txt；自定义时禁用默认镜像回退）"
    echo "  SEEDER_PUBLIC_TRACKER_FALLBACK_URL  主源失败时的 HTTPS 镜像回退地址（默认 jsDelivr 镜像；设为空串 \"\" 可禁用回退）"
    echo "  SEEDER_ALLOW_TRACKERLESS_FALLBACK   设为 1 时等效 --allow-trackerless-fallback（拉取失败时降级生成纯 DHT 公开种子）"
    echo ""
    echo "示例:"
    echo "  $cmd_display --install"
    echo "  $cmd_display /path/to/videos -a http://tracker.example.com/announce --generate-torrent"
    echo "  $cmd_display -d /videos -P --auto-public-tracker --generate-torrent"
    echo "  $cmd_display -d /videos --generate-gif --gif-video movie.mp4 --gif-start 00:15 --gif-duration 5 --gif-format gif"
    echo "  $cmd_display -d /videos --generate-gif-grid --gif-grid 4x4 --gif-format webp"
    echo "  $cmd_display -d /videos -a http://tracker.example.com/announce --generate-thumbnails --thumb-mode combined --generate-torrent --exclude-thumbs"
    echo ""
    show_separator
}

main() {
    ORIGINAL_ARGS=("$@")
    trap cleanup_temp_paths EXIT
    trap 'exit 129' HUP
    trap 'exit 130' INT
    trap 'exit 143' TERM

    # 若由在线临时启动无缝切换（exec）而来，先校验并安全清理前序临时目录
    cleanup_ephemeral_handoff_dir

    check_color_support

    # 预扫描参数：-h/-v 早退；--no-cache / --install / --uninstall（含裸首参 install/uninstall）跳过配置缓存读取
    local arg="" pre_no_cache=0 pre_help=0 pre_version=0 skip_next=0 is_first_pre=1
    for arg in "$@"; do
        if [ "$skip_next" = "1" ]; then
            skip_next=0
            is_first_pre=0
            continue
        fi
        if [ "$is_first_pre" = "1" ]; then
            is_first_pre=0
            case "$arg" in
                install|uninstall)
                    pre_no_cache=1
                    continue
                    ;;
            esac
        fi
        case "$arg" in
            -d|--dir|-t|--torrent-dir|-a|--announce|-l|--piece-length|--piece-size|--thumb-mode|--logo|--header-note|--timestamp-pos|--thumb-width|--install-scope|--install-mode|--install-dir|--install-name|--gif-video|--gif-start|--gif-end|--gif-duration|--gif-format|--gif-fps|--gif-width|--gif-max-mb|--gif-grid|--gif-clip-sec)
                skip_next=1
                ;;
            --no-cache|--install|--uninstall)
                pre_no_cache=1
                ;;
            -h|--help)
                pre_help=1
                ;;
            -v|--version)
                pre_version=1
                ;;
        esac
    done

    if [ "$pre_help" = "1" ]; then
        show_help
        exit 0
    fi
    if [ "$pre_version" = "1" ]; then
        show_version_info
        exit 0
    fi

    if [ "$pre_no_cache" = "0" ]; then
        load_config_cache || true
    fi

    parse_arguments "$@" || exit 1

    if [ "$SHOW_HELP_ONLY" = "1" ]; then
        show_help
        exit 0
    fi
    if [ "$SHOW_VERSION_ONLY" = "1" ]; then
        show_version_info
        exit 0
    fi

    # 命令安装/卸载早退分发：早于 detect_os 与 check_dependencies，确保无依赖全新环境可直接注册/卸载
    if [ "$INSTALL_COMMAND_ONLY" = "1" ] && [ "$UNINSTALL_COMMAND_ONLY" = "1" ]; then
        color_echo "31" "错误: 不能同时指定 --install 和 --uninstall" >&2
        exit 1
    fi
    if [ "$INSTALL_COMMAND_ONLY" = "1" ]; then
        if [ "$INSTALL_SCOPE_EXPLICIT" != "1" ] && [ -z "$INSTALL_DIR" ] && [ -z "${XDG_BIN_HOME:-}" ] && is_root_user; then
            INSTALL_SCOPE="system"
        fi
        install_command "$INSTALL_SCOPE" "$INSTALL_MODE" "$INSTALL_DIR" "$INSTALL_NAME"
        exit $?
    fi
    if [ "$UNINSTALL_COMMAND_ONLY" = "1" ]; then
        uninstall_command "$INSTALL_SCOPE" "$INSTALL_DIR" "$INSTALL_NAME" "$PURGE_DATA"
        exit $?
    fi

    # 统一按 REQ-03 优先级解析任务目录与种子输出目录
    resolve_effective_paths

    if [ "$SAVE_CONFIG" = "1" ] && [ "$NO_CACHE" != "1" ]; then
        record_recent_dir "$SRC_DIR" || true
        if ! save_config_cache; then
            color_echo "31" "错误: 保存配置缓存失败" >&2
            exit 1
        fi
    fi

    local has_pipeline_action=0
    if [ "$GENERATE_THUMBNAILS_ONLY" = "1" ] || \
        [ "$GENERATE_GIF_ONLY" = "1" ] || \
        [ "$GENERATE_GIF_GRID_ONLY" = "1" ] || \
        [ "$GENERATE_TORRENT_ONLY" = "1" ] || \
        [ "$UPLOAD_THUMBS_ONLY" = "1" ] || \
        [ "$UPLOAD_TORRENT_ONLY" = "1" ]; then
        has_pipeline_action=1
    fi

    if [ "$UPDATE_ONLY" = "1" ]; then
        check_update || exit $?
        if [ "$has_pipeline_action" = "0" ]; then
            exit 0
        fi
    fi

    detect_os
    check_dependencies

    if [ "$has_pipeline_action" = "1" ]; then
        if [ "$GENERATE_THUMBNAILS_ONLY" = "1" ]; then
            echo "正在执行: 生成缩略图..."
            generate_thumbnails || exit $?
        fi
        if [ "$GENERATE_GIF_ONLY" = "1" ]; then
            echo "正在执行: 生成单段动图..."
            run_single_gif_cli || exit $?
        fi
        if [ "$GENERATE_GIF_GRID_ONLY" = "1" ]; then
            echo "正在执行: 生成动图拼图..."
            run_gif_grid_batch || exit $?
        fi
        if [ "$GENERATE_TORRENT_ONLY" = "1" ]; then
            echo "正在执行: 生成种子文件..."
            generate_torrent || exit $?
        fi
        if [ "$UPLOAD_THUMBS_ONLY" = "1" ]; then
            echo "正在执行: 上传缩略图..."
            upload_thumbs || exit $?
        fi
        if [ "$UPLOAD_TORRENT_ONLY" = "1" ]; then
            echo "正在执行: 上传种子文件..."
            upload_torrent || exit $?
        fi
        exit 0
    fi

    # 进入交互主菜单；交互 TTY 下缺核心依赖时引导进入「一键安装依赖」菜单（不静默自动装包）
    INTERACTIVE_MODE="1"
    if [ "$MISSING_DEPENDENCIES" -gt 0 ] 2>/dev/null; then
        if is_tty_interactive; then
            local dep_boot_choice="" dep_boot_parsed=""
            printf '\n'
            if IFS= read -rp "检测到缺少核心依赖，是否立即进入「一键安装依赖」菜单？(Y/n): " dep_boot_choice; then
                dep_boot_parsed=$(parse_yes_no "$dep_boot_choice" "y" 2>/dev/null || printf 'n')
                if [ "$dep_boot_parsed" = "y" ]; then
                    manage_dependencies_menu
                fi
            fi
        else
            pause_and_continue
        fi
    fi
    main_menu
}

if [[ "${BASH_SOURCE[0]}" == "$0" ]]; then
    main "$@"
fi
