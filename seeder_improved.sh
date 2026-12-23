#!/bin/bash
set -o pipefail

SCRIPT_DIR="$(CDPATH='' cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"

# ========================================
# 版本信息
# ========================================
SCRIPT_VERSION="1.0.4"
GITHUB_RAW_URL="${SEEDER_GITHUB_RAW_URL:-https://raw.githubusercontent.com/Lord2333/seeder_improved/main/seeder_improved.sh}"
GITHUB_REPO_URL="${SEEDER_GITHUB_REPO_URL:-https://github.com/Lord2333/seeder_improved}"
# 可选的远程 SHA-256 文件地址。发布到 GitHub 后可配置为同目录下的 .sha256 文件。
GITHUB_SHA256_URL="${SEEDER_GITHUB_SHA256_URL:-}"
# 发布新版本时由维护者在本地版本中写入；留空时禁止自动覆盖脚本。
TRUSTED_UPDATE_SHA256="${SEEDER_TRUSTED_UPDATE_SHA256:-}"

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

# 显示分隔线
show_separator() {
    printf '%s\n' "=========================================="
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

# 安全 HTTPS 下载（校验协议、防选项注入、带超时、兼容 GNU/BusyBox wget 且无不安全降级）
download_file() {
    local url="$1"
    local output_path="$2"
    local safe_out rc=0 wget_help=""
    local -a wget_args=()

    case "$url" in
        https://*) ;;
        *) return 1 ;;
    esac
    [ -n "$output_path" ] || return 1
    safe_out=$(safe_path "$output_path")

    if command -v curl &>/dev/null; then
        curl --fail --location --silent --show-error \
            --proto '=https' --tlsv1.2 \
            --connect-timeout 15 --max-time 300 \
            --output "$safe_out" -- "$url"
        rc=$?
        if [ "$rc" -ne 0 ]; then
            rm -f -- "$safe_out"
            return "$rc"
        fi
        return 0
    elif command -v wget &>/dev/null; then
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
                wget_args+=(--timeout=15)
                ;;
            *"-T "*)
                wget_args+=(-T 15)
                ;;
        esac
        case "$wget_help" in
            *--tries*)
                wget_args+=(--tries=2)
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
    for path in "${TEMP_PATHS[@]}"; do
        if is_safe_temp_path "$path"; then
            rm -rf -- "$path"
        fi
    done
    TEMP_PATHS=()
}

cache_file_path() {
    local cache_base
    if [ -n "${XDG_CACHE_HOME:-}" ]; then
        cache_base="${XDG_CACHE_HOME%/}"
    elif [ -n "${HOME:-}" ]; then
        cache_base="${HOME%/}/.cache"
    else
        return 1
    fi
    printf '%s/seeder_improved/config.conf\n' "$cache_base"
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

    while IFS= read -r line || [ -n "$line" ]; do
        line="${line%$'\r'}"
        [[ "$line" == *=* ]] || continue
        key="${line%%=*}"
        value="${line#*=}"
        case "$key" in
            SRC_DIR) SRC_DIR="$value" ;;
            TORRENT_DIR) TORRENT_DIR="$value" ;;
            TRACKER_URL) TRACKER_URL="$value" ;;
            PIECE_SIZE)
                if [ -z "$value" ] || validate_piece_size "$value"; then
                    PIECE_SIZE="$value"
                fi
                ;;
            IS_PRIVATE) [[ "$value" =~ ^[01]$ ]] && IS_PRIVATE="$value" ;;
            SHOW_PROGRESS) [[ "$value" =~ ^[01]$ ]] && SHOW_PROGRESS="$value" ;;
            INCLUDE_THUMBS)
                lower_val=$(to_lower "$value")
                case "$lower_val" in
                    y) INCLUDE_THUMBS="y" ;;
                    n) INCLUDE_THUMBS="n" ;;
                esac
                ;;
        esac
    done < "$safe_cache"
}

save_config_cache() {
    local cache_file cache_dir safe_cache safe_dir temp_cache
    local dir_mode dir_perm safe_piece_size="" val

    for val in "$SRC_DIR" "$TORRENT_DIR" "$TRACKER_URL" "$PIECE_SIZE" "$IS_PRIVATE" "$SHOW_PROGRESS" "$INCLUDE_THUMBS"; do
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
            printf 'SRC_DIR=%s\n' "$SRC_DIR"
            printf 'TORRENT_DIR=%s\n' "$TORRENT_DIR"
            printf 'TRACKER_URL=%s\n' "$TRACKER_URL"
            printf 'PIECE_SIZE=%s\n' "$safe_piece_size"
            printf 'IS_PRIVATE=%s\n' "$IS_PRIVATE"
            printf 'SHOW_PROGRESS=%s\n' "$SHOW_PROGRESS"
            printf 'INCLUDE_THUMBS=%s\n' "$INCLUDE_THUMBS"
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
    SRC_DIR="$SCRIPT_DIR"
    TORRENT_DIR="$SCRIPT_DIR"
    TRACKER_URL=""
    PIECE_SIZE=""
    IS_PRIVATE="1"
    SHOW_PROGRESS="1"
    INCLUDE_THUMBS="n"
    MKTORRENT_ARGS=()
    SOURCE_KIND="unknown"
    SOURCE_FILE=""
    SOURCE_BASENAME=""
    SOURCE_STEM=""
    THUMBS_DIR=""
    THUMB_MARKER_DIR=""
}

clear_config_cache() {
    local cache_file safe_cache had_cache=0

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

# 计算文件或目录体积（字节）；第二个参数为 1 时排除顶层 thumbs 与 thumbs_new
get_directory_size_bytes() {
    local source_dir="$1"
    local exclude_thumbs="${2:-0}"
    local safe_src abs_src file file_size total=0 find_failed=0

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
        file_size=$(get_file_size "$abs_src/${file#./}") || {
            find_failed=1
            continue
        }
        total=$((total + file_size))
    done < <(
        CDPATH='' cd -- "$abs_src" || { printf '\0'; exit 1; }
        if [ "$exclude_thumbs" = "1" ]; then
            find -L . \( -path './thumbs' -o -path './thumbs_new' \) -prune -o \
                -type f -print0 2>/dev/null || printf '\0'
        else
            find -L . -type f -print0 2>/dev/null || printf '\0'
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
    MKTORRENT_ARGS=(-a "$TRACKER_URL")
    if [ -n "$effective_piece_size" ] && validate_piece_size "$effective_piece_size"; then
        MKTORRENT_ARGS+=(-l "$effective_piece_size")
    fi
    [ "$IS_PRIVATE" = "1" ] && MKTORRENT_ARGS+=(-p)
    return 0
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

prepare_filtered_torrent_source() {
    local source_dir="$1"
    local stage_root="$2"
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
        destination="$stage_root/$relative_path"
        if ! stage_file_entry "$abs_src/$relative_path" "$destination"; then
            return 1
        fi
    done < <(
        CDPATH='' cd -- "$abs_src" || { printf '\0'; exit 1; }
        find -L . \( -path './thumbs' -o -path './thumbs_new' \) -prune -o \
            -type f -print0 2>/dev/null || printf '\0'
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

# ========================================
# 主菜单函数
# ========================================

# 主菜单
main_menu() {
    local choice=""
    INTERACTIVE_MODE="1"
    while true; do
        clear_screen
        echo "====== Seeder Improved v$SCRIPT_VERSION ======"
        echo "1. 基础设置"
        echo "2. 生成种子文件"
        echo "3. 快捷功能"
        echo "4. 检查更新"
        echo "5. 显示版本信息"
        echo "0. 退出"
        show_separator
        if ! IFS= read -rp "请选择功能: " choice; then
            printf '\n'
            exit 0
        fi
        case "$choice" in
            1) settings_menu ;;
            2) generate_torrent ;;
            3) quick_functions ;;
            4) check_update ;;
            5) show_version_info ;;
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

# 快捷功能菜单
quick_functions() {
    local quick_choice=""
    while true; do
        clear_screen
        echo "====== 快捷功能菜单 ======"
        echo "1. 生成视频缩略图"
        echo "2. 上传文件"
        echo "3. 获取体积最大视频的mediainfo"
        echo "0. 返回主菜单"
        show_separator
        if ! IFS= read -rp "请选择快捷功能: " quick_choice; then
            printf '\n'
            break
        fi
        case "$quick_choice" in
            1) generate_thumbnails ;;
            2) upload_files ;;
            3) get_largest_mediainfo ;;
            0) break ;;
            *)
                echo "无效选择，请重新输入"
                pause_and_continue
                ;;
        esac
    done
}

# 设置子菜单
settings_menu() {
    local setting_choice=""
    while true; do
        clear_screen
        echo "====== 设置菜单 ======"
        echo "1. 选择待做种文件或目录/种子存放目录"
        echo "2. 设置种子相关信息"
        echo "3. 设置进度显示选项"
        echo "4. 显示当前设置"
        echo "5. 清除临时配置缓存"
        echo "0. 返回主菜单"
        show_separator
        if ! IFS= read -rp "请选择设置选项: " setting_choice; then
            printf '\n'
            break
        fi
        case "$setting_choice" in
            1) choose_dir ;;
            2) set_torrent_info ;;
            3) set_progress_option ;;
            4) show_current_settings ;;
            5) clear_config_cache ;;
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

SRC_DIR="$SCRIPT_DIR"
TORRENT_DIR="$SCRIPT_DIR"
TRACKER_URL=""
PIECE_SIZE="" # 留空时根据目录大小自动选择分片大小
MKTORRENT_ARGS=()
IS_PRIVATE="1"  # 默认是私人种子
SHOW_PROGRESS="1"  # 默认显示进度
INCLUDE_THUMBS="n"  # 默认不将缩略图加入种子
COLOR_SUPPORT="0"
OS="unknown"
OS_LIKE=""
INTERACTIVE_MODE="0"
MISSING_DEPENDENCIES="0"
NO_CACHE="0"
SAVE_CONFIG="0"
AUTO_YES="0"
CLI_THUMB_MODE=""
CLI_INCLUDE_THUMBS=""
ALLOW_PUBLIC_TORRENT_UPLOAD="0"
GENERATE_TORRENT_ONLY="0"
GENERATE_THUMBNAILS_ONLY="0"
UPLOAD_THUMBS_ONLY="0"
UPLOAD_TORRENT_ONLY="0"
UPDATE_ONLY="0"
SHOW_HELP_ONLY="0"
SHOW_VERSION_ONLY="0"
THUMBS_DIR=""
THUMB_MARKER_DIR=""
THUMB_FONT_PATH=""
SOURCE_KIND="unknown"
SOURCE_FILE=""
SOURCE_BASENAME=""
SOURCE_STEM=""
ORIGINAL_ARGS=("$@")

# ========================================
# 基础设置相关函数
# ========================================

# 选择目录
choose_dir() {
    local input="" new_src="$SRC_DIR" new_torrent="$TORRENT_DIR"
    local safe_new_src norm_new_src safe_new_torrent norm_new_torrent

    clear_screen
    echo "====== 设置目录 ======"
    echo "当前源目录: $SRC_DIR"
    echo "当前种子目录: $TORRENT_DIR"
    show_separator

    if ! IFS= read -rp "请输入待做种文件或目录（默认$SRC_DIR）: " input; then
        printf '\n'
        return 1
    fi
    if [ -n "$input" ]; then
        new_src=$(expand_tilde_path "$input")
    fi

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

    input=""
    if ! IFS= read -rp "请输入种子文件存放目录（默认$TORRENT_DIR）: " input; then
        printf '\n'
        return 1
    fi
    if [ -n "$input" ]; then
        new_torrent=$(expand_tilde_path "$input")
    fi
    safe_new_torrent=$(safe_path "$new_torrent")
    if [ -e "$safe_new_torrent" ] && [ ! -d "$safe_new_torrent" ]; then
        color_echo "31" "错误: 种子存放路径已存在且不是目录: $new_torrent"
        show_separator
        pause_and_continue
        return 1
    fi
    norm_new_torrent=$(normalize_path "$safe_new_torrent") || norm_new_torrent="$new_torrent"

    SRC_DIR="$norm_new_src"
    TORRENT_DIR="$norm_new_torrent"
    analyze_source_path
    [ "$NO_CACHE" != "1" ] && save_config_cache

    echo ""
    color_echo "32" "✓ 目录设置已更新"
    echo "源目录: $SRC_DIR"
    echo "源类型: $(format_source_kind)"
    echo "种子目录: $TORRENT_DIR"
    show_separator
    pause_and_continue
}

# 设置种子参数
set_torrent_info() {
    local new_tracker="$TRACKER_URL"
    local new_piece_size="$PIECE_SIZE"
    local new_is_private="$IS_PRIVATE"
    local input_tracker="" input_piece_size="" input_private=""
    local lower_piece="" default_private="" parsed_private=""

    clear_screen
    echo "====== 设置种子参数 ======"
    echo "当前Tracker: $([ -n "$TRACKER_URL" ] && printf '%s' "$TRACKER_URL" || printf '未设置')"
    echo "当前分片大小: $([ -n "$PIECE_SIZE" ] && printf '%s' "$PIECE_SIZE" || printf '自动')"
    echo "当前种子类型: $([ "$IS_PRIVATE" = "1" ] && printf '私人种子' || printf '公开种子')"
    show_separator

    if ! IFS= read -rp "请输入Tracker地址（默认$([ -n "$TRACKER_URL" ] && printf '%s' "$TRACKER_URL" || printf '留空')）: " input_tracker; then
        printf '\n'
        return 1
    fi
    [ -n "$input_tracker" ] && new_tracker="$input_tracker"

    if ! IFS= read -rp "请输入分片大小指数（14-30，如18=256KiB，20=1MiB，留空或输入auto自动）: " input_piece_size; then
        printf '\n'
        return 1
    fi
    lower_piece=$(to_lower "$input_piece_size")
    if [ -z "$input_piece_size" ] || [ "$lower_piece" = "auto" ]; then
        new_piece_size=""
    elif validate_piece_size "$input_piece_size"; then
        new_piece_size="$input_piece_size"
    else
        color_echo "31" "错误: 分片大小指数必须是14到30之间的十进制整数（不允许前导零）"
        pause_and_continue
        return 1
    fi

    default_private=$([ "$IS_PRIVATE" = "1" ] && printf 'y' || printf 'n')
    if ! IFS= read -rp "是否为私人种子？(y/n，默认${default_private}): " input_private; then
        printf '\n'
        return 1
    fi
    if ! parsed_private=$(parse_yes_no "$input_private" "$default_private"); then
        color_echo "31" "错误: 无效输入 '$input_private'，请输入 y/yes 或 n/no（未修改现有设置）"
        pause_and_continue
        return 1
    fi
    if [ "$parsed_private" = "y" ]; then
        new_is_private="1"
    else
        new_is_private="0"
    fi

    TRACKER_URL="$new_tracker"
    PIECE_SIZE="$new_piece_size"
    IS_PRIVATE="$new_is_private"

    if [ "$IS_PRIVATE" = "1" ]; then
        color_echo "32" "✓ 设置为私人种子"
    else
        color_echo "33" "✓ 设置为公开种子"
    fi

    build_mktorrent_args
    [ "$NO_CACHE" != "1" ] && save_config_cache

    echo ""
    color_echo "32" "✓ 种子参数设置已更新"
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
    clear_screen
    echo "====== 当前设置 ======"
    analyze_source_path
    echo "源目录: $SRC_DIR"
    echo "源类型: $(format_source_kind)"
    [ "$SOURCE_KIND" != "unknown" ] && echo "缩略图目录: $THUMBS_DIR"
    echo "种子目录: $TORRENT_DIR"
    echo "Tracker: $([ -n "$TRACKER_URL" ] && printf '%s' "$TRACKER_URL" || printf '未设置')"
    echo "分片大小指数: $([ -n "$PIECE_SIZE" ] && printf '%s' "$PIECE_SIZE" || printf '自动（按目录大小计算）')"
    echo "私人种子: $([ "$IS_PRIVATE" = "1" ] && printf '是' || printf '否')"
    echo "进度显示: $([ "$SHOW_PROGRESS" = "1" ] && printf '开启' || printf '关闭')"
    echo "缩略图加入种子: $([ "$INCLUDE_THUMBS" = "y" ] && printf '是' || printf '否')"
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

# 上传功能
upload_files() {
    local upload_choice=""
    clear_screen
    echo "====== 上传功能 ======"
    echo "1. 上传thumbs文件夹（自动压缩）"
    echo "2. 上传种子文件"
    echo "0. 返回主菜单"
    show_separator
    if ! IFS= read -rp "请选择上传选项: " upload_choice; then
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
}

# 生成缩略图并合并
generate_thumbnails() {
    clear_screen
    echo "====== 生成视频缩略图 ======"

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
    echo "为 $display_target 生成缩略图..."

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

    # 确定生成模式：优先使用非交互 CLI_THUMB_MODE / AUTO_YES
    local mode_choice="" lower_mode=""
    if [ -n "$CLI_THUMB_MODE" ]; then
        mode_choice="$CLI_THUMB_MODE"
    elif [ "${AUTO_YES:-0}" = "1" ]; then
        mode_choice="1"
    else
        echo "请选择缩略图生成模式："
        echo "1. 生成合并缩略图（所有视频合并为一张）"
        echo "2. 生成详细缩略图（每个视频单独生成16帧缩略图）"
        echo "3. 两种模式都生成"
        show_separator
        if ! IFS= read -rp "请选择 (1/2/3): " mode_choice; then
            printf '\n'
            color_echo "33" "未读取到模式选择，默认生成合并缩略图"
            mode_choice="1"
        fi
    fi

    lower_mode=$(to_lower "$mode_choice")
    case "$lower_mode" in
        1|combined) mode_choice="1" ;;
        2|detailed) mode_choice="2" ;;
        3|both|all) mode_choice="3" ;;
        *)
            echo "无效选择，默认生成合并缩略图"
            mode_choice="1"
            ;;
    esac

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
    rm -f -- "$THUMBS_DIR/combined_thumbnails_info.jpg" "$THUMBS_DIR/LXGWWenKai-Regular.ttf"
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

    local generation_status=0
    case "$mode_choice" in
        1)
            echo "选择模式1：生成合并缩略图"
            generate_combined_thumbnails || generation_status=1
            if ! has_pending_thumbnail_markers "$THUMB_MARKER_DIR/combined"; then
                rm -rf -- "$THUMB_MARKER_DIR/combined"
            fi
            ;;
        2)
            echo "选择模式2：生成详细缩略图"
            generate_detailed_thumbnails || generation_status=1
            if ! has_pending_thumbnail_markers "$THUMB_MARKER_DIR/detailed"; then
                rm -rf -- "$THUMB_MARKER_DIR/detailed"
            fi
            ;;
        3)
            echo "选择模式3：两种模式都生成"
            generate_combined_thumbnails || generation_status=1
            if ! has_pending_thumbnail_markers "$THUMB_MARKER_DIR/combined"; then
                rm -rf -- "$THUMB_MARKER_DIR/combined"
            fi
            generate_detailed_thumbnails || generation_status=1
            if ! has_pending_thumbnail_markers "$THUMB_MARKER_DIR/detailed"; then
                rm -rf -- "$THUMB_MARKER_DIR/detailed"
            fi
            ;;
    esac

    rm -f -- "$THUMBS_DIR/LXGWWenKai-Regular.ttf"

    if has_pending_thumbnail_markers "$THUMB_MARKER_DIR"; then
        color_echo "31" "✗ 部分缩略图生成失败，未删除的标识文件位于: $THUMB_MARKER_DIR"
        show_separator
        pause_and_continue
        return 1
    fi

    # 确认无任何未完成标识文件后，递归清理空 .pending 目录树避免泄漏
    if [ -n "$THUMB_MARKER_DIR" ] && [ "$THUMB_MARKER_DIR" = "${THUMBS_DIR%/}/.pending" ] && [ -d "$THUMB_MARKER_DIR" ]; then
        rm -rf -- "$THUMB_MARKER_DIR"
    fi

    if [ "$generation_status" -ne 0 ]; then
        color_echo "31" "✗ 缩略图生成未成功完成"
        show_separator
        pause_and_continue
        return "$generation_status"
    fi

    color_echo "32" "✓ 全部缩略图已成功生成"
    show_separator
    pause_and_continue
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

# 检查系统类型（不污染全局命名空间，检查可读性并支持空 ID 回退）
detect_os() {
    local os_id="" os_like="" line key val
    OS="unknown"
    OS_LIKE=""

    if [ -r /etc/os-release ]; then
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
        done < /etc/os-release
    fi

    if [ -n "$os_id" ]; then
        OS=$(to_lower "$os_id")
    else
        OS=$(uname -s 2>/dev/null || printf 'unknown')
    fi
    if [ -n "$os_like" ]; then
        OS_LIKE=$(to_lower "$os_like")
    fi
    echo "系统检测: $OS"
}

# 检查依赖。安装由用户显式执行，脚本不会在启动时调用sudo。
check_dependencies() {
    echo "正在检查系统依赖..."

    local missing=()
    local pkg os_hint
    for pkg in ffmpeg ffprobe mediainfo mktorrent 7z curl; do
        if command -v "$pkg" &>/dev/null; then
            color_echo "32" "✓ $pkg 已安装"
        else
            missing+=("$pkg")
            color_echo "33" "⚠️ $pkg 未安装"
        fi
    done

    MISSING_DEPENDENCIES="${#missing[@]}"

    if [ "${#missing[@]}" -gt 0 ]; then
        echo "缺少依赖: ${missing[*]}"
        os_hint="${OS} ${OS_LIKE}"
        case "$OS" in
            ubuntu|debian)
                echo "请按需安装: sudo apt install ffmpeg mediainfo mktorrent p7zip-full curl"
                ;;
            fedora)
                echo "请按需安装: sudo dnf install ffmpeg mediainfo mktorrent p7zip p7zip-plugins curl"
                ;;
            centos|rhel|rocky|almalinux)
                echo "请按需安装: sudo yum install ffmpeg mediainfo mktorrent p7zip p7zip-plugins curl"
                ;;
            Darwin|darwin)
                echo "请按需安装: brew install ffmpeg mediainfo mktorrent p7zip curl"
                ;;
            *)
                case "$os_hint" in
                    *debian*|*ubuntu*)
                        echo "请按需安装: sudo apt install ffmpeg mediainfo mktorrent p7zip-full curl"
                        ;;
                    *fedora*)
                        echo "请按需安装: sudo dnf install ffmpeg mediainfo mktorrent p7zip p7zip-plugins curl"
                        ;;
                    *rhel*|*centos*)
                        echo "请按需安装: sudo yum install ffmpeg mediainfo mktorrent p7zip p7zip-plugins curl"
                        ;;
                    *)
                        echo "请使用当前系统的包管理器按需安装以上依赖"
                        ;;
                esac
                ;;
        esac
    else
        color_echo "32" "✓ 系统依赖检查完成"
    fi
}

# ========================================
# 种子生成功能
# ========================================

# 生成种子文件
generate_torrent() {
    clear_screen
    echo "====== 生成种子文件 ======"
    analyze_source_path

    if [ -z "$TRACKER_URL" ]; then
        color_echo "31" "错误: 请先设置Tracker地址" >&2
        echo "请在基础设置中配置Tracker地址"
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
        color_echo "31" "错误: mktorrent未安装，请先安装" >&2
        case "$OS" in
            ubuntu|debian)
                echo "安装命令: sudo apt install mktorrent"
                ;;
            fedora)
                echo "安装命令: sudo dnf install mktorrent"
                ;;
            centos|rhel|rocky|almalinux)
                echo "安装命令: sudo yum install mktorrent"
                ;;
        esac
        show_separator
        pause_and_continue
        return 1
    fi

    # 规范化并创建种子文件存放目录
    local norm_torrent_dir safe_torrent_dir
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

    echo "开始生成种子文件..."
    echo "源目录: $SRC_DIR"
    echo "种子文件: $torrent_file"
    echo "Tracker: $TRACKER_URL"
    echo "私人种子: $([ "$IS_PRIVATE" = "1" ] && printf '是' || printf '否')"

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
    elif [ "$SOURCE_KIND" = "directory" ] && [ "$INCLUDE_THUMBS" != "y" ] && \
        { [ "$has_thumbs_dir" = "1" ] || [ "$has_thumbs_new" = "1" ]; }; then
        if [ -z "$exclude_flag" ]; then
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
            torrent_source="$torrent_stage_dir/$SOURCE_BASENAME"
            if ! prepare_filtered_torrent_source "$SRC_DIR" "$torrent_source"; then
                remove_temp_path "$torrent_stage_dir"
                show_separator
                pause_and_continue
                return 1
            fi
            echo "当前 mktorrent 不支持排除参数，将使用不含缩略图目录的临时暂存副本"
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
        total_bytes=$(get_directory_size_bytes "$SRC_DIR" "1") || {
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

    build_mktorrent_args "$effective_piece_size"
    if [ "$SOURCE_KIND" = "directory" ] && [ "$INCLUDE_THUMBS" != "y" ] && [ -n "$exclude_flag" ]; then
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
        save_config_cache
    fi

    # 在目标目录内创建私有临时目录，成功后再原子 mv 覆盖目标 .torrent
    local temp_out_dir="" temp_torrent="" err_log=""
    temp_out_dir=$(mktemp -d "${TORRENT_DIR%/}/.seeder_out.XXXXXX") || {
        color_echo "31" "错误: 无法在种子目录创建临时输出目录: $TORRENT_DIR" >&2
        [ -n "$torrent_stage_dir" ] && remove_temp_path "$torrent_stage_dir"
        show_separator
        pause_and_continue
        return 1
    }
    register_temp_path "$temp_out_dir" || {
        rm -rf -- "$temp_out_dir"
        [ -n "$torrent_stage_dir" ] && remove_temp_path "$torrent_stage_dir"
        show_separator
        pause_and_continue
        return 1
    }
    temp_torrent="$temp_out_dir/output.torrent"
    err_log="$temp_out_dir/mktorrent.err"

    local mktorrent_status=0
    if [ "$SHOW_PROGRESS" = "1" ]; then
        echo "使用进度显示模式生成种子文件..."
        mktorrent "${MKTORRENT_ARGS[@]}" -o "$temp_torrent" -- "$torrent_source"
        mktorrent_status=$?
    else
        echo "正在生成种子文件，请稍候..."
        mktorrent "${MKTORRENT_ARGS[@]}" -o "$temp_torrent" -- "$torrent_source" >/dev/null 2>"$err_log"
        mktorrent_status=$?
    fi

    if [ "$mktorrent_status" -eq 0 ] && [ -s "$temp_torrent" ] && mv -f -- "$temp_torrent" "$torrent_file"; then
        remove_temp_path "$temp_out_dir"
        [ -n "$torrent_stage_dir" ] && remove_temp_path "$torrent_stage_dir"

        color_echo "32" "✓ 种子文件生成成功: $torrent_file"

        # 显示种子文件信息
        local torrent_size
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

        echo "种子文件大小: $torrent_size_str"
        show_separator
        pause_and_continue
        return 0
    else
        color_echo "31" "✗ 种子文件生成失败" >&2
        if [ "$SHOW_PROGRESS" != "1" ] && [ -s "$err_log" ]; then
            cat -- "$err_log" >&2
        fi
        remove_temp_path "$temp_out_dir"
        [ -n "$torrent_stage_dir" ] && remove_temp_path "$torrent_stage_dir"
        show_separator
        pause_and_continue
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
    raw_out=$(ffprobe -v error "$@" 2>/dev/null || true)
    printf '%s\n' "$raw_out" | awk 'NF { gsub(/[,[:space:]]/, "", $0); print; exit }'
}

# 获取视频信息
get_video_info() {
    local video_file="$1"
    local safe_vid probe_path filename file_size size_bytes
    local width height resolution duration duration_int

    safe_vid=$(safe_path "$video_file")
    probe_path=$(ffmpeg_safe_input_path "$video_file")
    filename=$(basename -- "$safe_vid")
    size_bytes=$(get_file_size "$video_file") || size_bytes=0
    if (( size_bytes >= 1073741824 )); then
        file_size=$(awk -v size="$size_bytes" 'BEGIN {printf "%.1fGB", size / 1073741824}')
    else
        file_size=$(awk -v size="$size_bytes" 'BEGIN {printf "%.1fMB", size / 1048576}')
    fi

    width=$(ffprobe_first_value -select_streams v:0 -show_entries stream=width -of default=noprint_wrappers=1:nokey=1 "$probe_path")
    height=$(ffprobe_first_value -select_streams v:0 -show_entries stream=height -of default=noprint_wrappers=1:nokey=1 "$probe_path")
    if [[ "$width" =~ ^[0-9]+$ ]] && [[ "$height" =~ ^[0-9]+$ ]]; then
        resolution="${width}x${height}"
    else
        resolution="Unknown"
    fi

    duration=$(ffprobe_first_value -show_entries format=duration -of default=noprint_wrappers=1:nokey=1 "$probe_path")
    if [[ "$duration" =~ ^\.[0-9]+$ ]]; then
        duration_int="0"
    else
        duration_int="${duration%%.*}"
    fi
    if [[ "$duration_int" =~ ^[0-9]+$ ]]; then
        local total_sec hours minutes seconds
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
    else
        duration="Unknown"
    fi

    VIDEO_INFO_FILENAME="$filename"
    VIDEO_INFO_SIZE="$file_size"
    VIDEO_INFO_RESOLUTION="$resolution"
    VIDEO_INFO_DURATION="$duration"
}

ensure_thumbnail_font() {
    THUMB_FONT_PATH="$THUMBS_DIR/LXGWWenKai-Regular.ttf"
    if [ -s "$THUMB_FONT_PATH" ]; then
        THUMB_FONT_FAILED="0"
        return 0
    fi
    if [ "${THUMB_FONT_FAILED:-0}" = "1" ]; then
        return 1
    fi

    echo "正在下载中文字体..."
    if ! download_file \
        "https://github.com/lxgw/LxgwWenKai/releases/download/v1.520/LXGWWenKai-Regular.ttf" \
        "$THUMB_FONT_PATH" || [ ! -s "$THUMB_FONT_PATH" ]; then
        rm -f -- "$THUMB_FONT_PATH"
        THUMB_FONT_FAILED="1"
        color_echo "33" "⚠️ 中文字体下载失败，将尝试使用系统默认字体"
        return 1
    fi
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

# 生成单个视频的详细缩略图（返回: 0=成功, 1=失败, 2=短于10秒主动跳过）
generate_single_video_thumbnail() {
    local video_file="$1"
    local output_path="$2"
    local safe_vid probe_path abs_video filename duration duration_int temp_dir
    local filename_part size_part resolution_part duration_part
    local frame_name offset filter font_option=""

    safe_vid=$(safe_path "$video_file")
    probe_path=$(ffmpeg_safe_input_path "$video_file")
    abs_video=$(normalize_path "$safe_vid" 2>/dev/null) || abs_video="$probe_path"
    filename=$(basename -- "$safe_vid")
    rm -f -- "$output_path"

    duration=$(ffprobe_first_value -show_entries format=duration -of default=noprint_wrappers=1:nokey=1 "$probe_path")
    if [[ "$duration" =~ ^\.[0-9]+$ ]]; then
        duration_int="0"
    else
        duration_int="${duration%%.*}"
    fi
    if ! [[ "$duration_int" =~ ^[0-9]+$ ]]; then
        color_echo "31" "✗ 无法读取视频时长: $filename"
        return 1
    fi
    if (( 10#$duration_int < 10 )); then
        color_echo "33" "⚠️ 跳过短视频（短于10秒）: $filename"
        return 2
    fi

    temp_dir=$(mktemp -d) || return 1
    temp_dir=$(normalize_path "$temp_dir") || { rm -rf -- "$temp_dir"; return 1; }
    register_temp_path "$temp_dir" || { rm -rf -- "$temp_dir"; return 1; }
    get_video_info "$video_file"
    filename_part="$VIDEO_INFO_FILENAME"
    size_part="$VIDEO_INFO_SIZE"
    resolution_part="$VIDEO_INFO_RESOLUTION"
    duration_part="$VIDEO_INFO_DURATION"

    local i
    for ((i=0; i<16; i++)); do
        offset=$(awk -v duration="$duration" -v frame_index="$i" \
            'BEGIN {
                if (duration > 12) {
                    printf "%.3f", 5 + (duration - 10) * frame_index / 15
                } else {
                    printf "%.3f", duration * (frame_index + 0.5) / 16
                }
            }')
        printf -v frame_name 'frame_%02d.jpg' "$i"
        if ! (CDPATH='' cd -- "$temp_dir" && \
            ffmpeg -nostdin -loglevel error -y -ss "$offset" -i "$abs_video" \
                -frames:v 1 -update 1 -vf "scale=1024:-2" -q:v 1 "$frame_name" </dev/null) || \
            [ ! -s "$temp_dir/$frame_name" ]; then
            color_echo "31" "✗ 抽取第 $((i + 1)) 帧失败: $filename"
            remove_temp_path "$temp_dir"
            return 1
        fi
    done

    if ! (CDPATH='' cd -- "$temp_dir" && \
        ffmpeg -nostdin -loglevel error -y -framerate 1 -start_number 0 \
            -i "frame_%02d.jpg" -vf "tile=4x4" -frames:v 1 -update 1 \
            -q:v 1 "grid.jpg" </dev/null) || [ ! -s "$temp_dir/grid.jpg" ]; then
        color_echo "31" "✗ 网格生成失败: $filename"
        remove_temp_path "$temp_dir"
        return 1
    fi

    printf '%s - %s | %s | %s' \
        "$filename_part" "$size_part" "$resolution_part" "$duration_part" > "$temp_dir/info.txt"
    if ensure_thumbnail_font && cp -- "$THUMB_FONT_PATH" "$temp_dir/font.ttf" 2>/dev/null && [ -s "$temp_dir/font.ttf" ]; then
        font_option="fontfile='font.ttf':"
    fi
    # 在 temp_dir 内以纯安全相对文件名调用 drawtext，规避 $TMPDIR 特殊字符的两级滤镜转义问题
    filter="drawtext=${font_option}textfile='info.txt':expansion=none:fontcolor=black:fontsize=32:x=15:y=15:box=1:boxcolor=white@0.9:boxborderw=8"

    if ! (CDPATH='' cd -- "$temp_dir" && \
        ffmpeg -nostdin -loglevel error -y -i "grid.jpg" -vf "$filter" \
            -frames:v 1 -update 1 -q:v 1 "final.jpg" </dev/null) || [ ! -s "$temp_dir/final.jpg" ]; then
        color_echo "31" "✗ 生成详细缩略图失败: $filename"
        rm -f -- "$output_path"
        remove_temp_path "$temp_dir"
        return 1
    fi

    mkdir -p -- "${output_path%/*}" || {
        remove_temp_path "$temp_dir"
        return 1
    }
    if ! mv -f -- "$temp_dir/final.jpg" "$output_path"; then
        color_echo "31" "✗ 保存详细缩略图失败: $output_path"
        rm -f -- "$output_path"
        remove_temp_path "$temp_dir"
        return 1
    fi

    remove_temp_path "$temp_dir"
    color_echo "32" "✓ 已生成详细缩略图: $output_path"
    return 0
}

generate_combined_thumbnails() {
    echo "开始生成合并缩略图..."
    create_thumbnail_markers "combined" || return 1

    local temp_dir idx=0 video safe_vid probe_path abs_video video_name
    local duration duration_int mid_sec frame_name
    local count cols rows montage filter font_option=""
    local failed_count=0
    local -a successful_videos=()
    local -a skipped_videos=()

    temp_dir=$(mktemp -d) || return 1
    temp_dir=$(normalize_path "$temp_dir") || { rm -rf -- "$temp_dir"; return 1; }
    register_temp_path "$temp_dir" || { rm -rf -- "$temp_dir"; return 1; }

    for video in "${video_files[@]}"; do
        safe_vid=$(safe_path "$video")
        probe_path=$(ffmpeg_safe_input_path "$video")
        abs_video=$(normalize_path "$safe_vid" 2>/dev/null) || abs_video="$probe_path"
        video_name=$(basename -- "$safe_vid")

        duration=$(ffprobe_first_value -show_entries format=duration -of default=noprint_wrappers=1:nokey=1 "$probe_path")
        if [[ "$duration" =~ ^\.[0-9]+$ ]]; then
            duration_int="0"
        else
            duration_int="${duration%%.*}"
        fi
        if ! [[ "$duration_int" =~ ^[0-9]+$ ]]; then
            color_echo "31" "✗ 无法读取视频时长: $video_name"
            failed_count=$((failed_count + 1))
            continue
        fi
        if (( 10#$duration_int < 10 )); then
            color_echo "33" "⚠️ 跳过短视频（短于10秒）: $video_name"
            skipped_videos+=("$video")
            continue
        fi

        mid_sec=$(( 10#$duration_int / 2 ))
        printf -v frame_name 't_%06d.jpg' "$idx"
        if (CDPATH='' cd -- "$temp_dir" && \
            ffmpeg -nostdin -y -ss "$mid_sec" -i "$abs_video" \
                -vf "scale=320:180:force_original_aspect_ratio=decrease,pad=320:180:(ow-iw)/2:(oh-ih)/2:white" \
                -frames:v 1 -update 1 -q:v 2 -loglevel error "$frame_name" </dev/null) && \
            [ -s "$temp_dir/$frame_name" ]; then
            successful_videos+=("$video")
            idx=$((idx + 1))
        else
            color_echo "31" "✗ 无法生成中间帧: $video_name"
            failed_count=$((failed_count + 1))
        fi
    done

    count=${#successful_videos[@]}
    if (( count == 0 )); then
        for video in "${skipped_videos[@]}"; do
            remove_thumbnail_marker "combined" "$video"
        done
        if (( failed_count == 0 )) && [ "${#skipped_videos[@]}" -gt 0 ]; then
            color_echo "33" "⚠️ 所有视频均短于10秒，已跳过合并缩略图生成"
        else
            color_echo "31" "✗ 没有可用于合并的缩略图"
        fi
        remove_temp_path "$temp_dir"
        return 1
    fi

    cols=$(awk -v n="$count" 'BEGIN {c=int(sqrt(n)); if (c*c<n) c++; print c}')
    rows=$(((count + cols - 1) / cols))
    montage="$THUMBS_DIR/combined_thumbnails.jpg"
    rm -f -- "$montage"
    echo "布局: ${cols}x${rows}"

    if ! (CDPATH='' cd -- "$temp_dir" && \
        ffmpeg -nostdin -y -framerate 1 -start_number 0 -i "t_%06d.jpg" \
            -vf "tile=${cols}x${rows}:nb_frames=${count}:padding=5:margin=5:color=white" \
            -frames:v 1 -update 1 -q:v 2 -loglevel error "montage.jpg" </dev/null) || \
        [ ! -s "$temp_dir/montage.jpg" ]; then
        color_echo "31" "✗ 合并缩略图失败"
        remove_temp_path "$temp_dir"
        return 1
    fi

    printf '视频数: %s | 目录: %s' "$count" "$(basename -- "$(safe_path "$SRC_DIR")")" > "$temp_dir/info.txt"
    if ensure_thumbnail_font && cp -- "$THUMB_FONT_PATH" "$temp_dir/font.ttf" 2>/dev/null && [ -s "$temp_dir/font.ttf" ]; then
        font_option="fontfile='font.ttf':"
    fi
    filter="pad=iw+mod(iw\,2):ih+60+mod(ih\,2):0:60:white,drawtext=${font_option}textfile='info.txt':expansion=none:fontsize=26:fontcolor=black:x=10:y=15"

    if ! (CDPATH='' cd -- "$temp_dir" && \
        ffmpeg -nostdin -y -i "montage.jpg" -vf "$filter" \
            -frames:v 1 -update 1 -q:v 2 -loglevel error "combined_with_info.jpg" </dev/null) || \
        [ ! -s "$temp_dir/combined_with_info.jpg" ]; then
        color_echo "31" "✗ 添加合并图信息栏失败"
        remove_temp_path "$temp_dir"
        return 1
    fi

    if ! mv -f -- "$temp_dir/combined_with_info.jpg" "$montage"; then
        remove_temp_path "$temp_dir"
        return 1
    fi
    remove_temp_path "$temp_dir"

    for video in "${successful_videos[@]}"; do
        remove_thumbnail_marker "combined" "$video"
    done
    for video in "${skipped_videos[@]}"; do
        remove_thumbnail_marker "combined" "$video"
    done

    if (( failed_count > 0 )); then
        color_echo "31" "✗ 合并图已生成，但有 $failed_count 个视频处理失败"
        return 1
    fi

    color_echo "32" "✓ 已生成自适应合并缩略图: $montage"
    return 0
}

# 生成详细缩略图（输出路径保留源视频完整文件名与扩展名，避免同名不同格式碰撞）
generate_detailed_thumbnails() {
    echo "开始生成详细缩略图..."
    show_separator
    create_thumbnail_markers "detailed" || return 1

    local current=0 failed=0 skipped=0 generated=0 rc=0
    local video safe_vid filename relative_path output_path progress_percent
    for video in "${video_files[@]}"; do
        current=$((current + 1))
        safe_vid=$(safe_path "$video")
        filename=$(basename -- "$safe_vid")
        progress_percent=$((current * 100 / total_videos))
        printf '[%d/%d] (%d%%) 正在生成: %s\n' \
            "$current" "$total_videos" "$progress_percent" "$filename"

        set_thumbnail_relative_path "$video"
        relative_path="$THUMB_RELATIVE_PATH"
        output_path="$THUMBS_DIR/detailed/${relative_path}_4x4_thumb.jpg"

        rc=0
        generate_single_video_thumbnail "$video" "$output_path" || rc=$?
        if [ "$rc" -eq 0 ]; then
            generated=$((generated + 1))
            remove_thumbnail_marker "detailed" "$video"
        elif [ "$rc" -eq 2 ]; then
            skipped=$((skipped + 1))
            remove_thumbnail_marker "detailed" "$video"
        else
            failed=$((failed + 1))
        fi
    done

    show_separator
    if (( failed > 0 )); then
        color_echo "31" "✗ 详细缩略图生成结束，失败 $failed 个"
        return 1
    fi
    if (( generated == 0 )) && (( skipped > 0 )); then
        color_echo "33" "⚠️ 所有视频均短于10秒，未生成详细缩略图（已跳过 $skipped 个）"
        return 1
    fi

    color_echo "32" "✓ 详细缩略图生成完毕"
    echo "共处理 $total_videos 个视频文件（成功 $generated 个，跳过短视频 $skipped 个）"
    echo "详细缩略图文件夹: $THUMBS_DIR/detailed"
    return 0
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

    # 在缩略图目录内部以相对路径排除 ./.pending，避免父路径含 .pending 误排除并支持软链
    local folder_size=0 file_count=0 file_size rel_file file
    while IFS= read -r -d '' rel_file; do
        file="$abs_thumbs_dir/${rel_file#./}"
        file_size=$(get_file_size "$file") || continue
        folder_size=$((folder_size + file_size))
        file_count=$((file_count + 1))
    done < <(CDPATH='' cd -- "$abs_thumbs_dir" && find -L . -path './.pending' -prune -o -type f -print0 2>/dev/null)

    if (( file_count == 0 )); then
        color_echo "31" "错误: 缩略图目录中没有可上传文件"
        show_separator
        pause_and_continue
        return 1
    fi

    echo "thumbs文件夹统计:"
    echo "  文件数量: $file_count"
    awk -v size="$folder_size" 'BEGIN {printf "  总大小: %.1fMB\n", size / 1048576}'

    local temp_dir archive max_size=26214400 volume_size=25000000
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
        7z a -t7z -m0=lzma2 -mx=9 -l -xr!.pending -- "$archive" "$thumbs_base" >/dev/null); then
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
            7z a -t7z -m0=lzma2 -mx=9 -l -xr!.pending -v"${volume_size}b" -- "$archive" "$thumbs_base" >/dev/null); then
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
    local target="${1:-${BASH_SOURCE[0]:-$0}}"
    local safe_target resolved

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
            else
                printf '%s\n' "1"
            fi
            return 0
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
    local checksum_file actual actual_lower expected_lower

    if [ -n "$expected" ]; then
        [[ "$expected" =~ ^[A-Fa-f0-9]{64}$ ]] || return 1
    elif [ -n "$GITHUB_SHA256_URL" ]; then
        checksum_file=$(mktemp) || return 1
        register_temp_path "$checksum_file" || { rm -f -- "$checksum_file"; return 1; }
        # 配置了 GITHUB_SHA256_URL 时严格失败关闭，下载或解析失败必须返回 1 而非 2
        if ! download_file "$GITHUB_SHA256_URL" "$checksum_file" || [ ! -s "$checksum_file" ]; then
            remove_temp_path "$checksum_file"
            return 1
        fi

        local target_name line trimmed tok rest fname
        local first_hash="" matched_hash="" hash_count=0
        local bsd_re='^SHA256[[:space:]]*\(([^)]+)\)[[:space:]]*=[[:space:]]*([A-Fa-f0-9]{64})[[:space:]]*$'
        target_name="${GITHUB_RAW_URL%%\?*}"
        target_name="${target_name##*/}"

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

# 检查更新功能
check_update() {
    clear_screen
    echo "====== 检查更新 ======"
    echo "当前版本: $SCRIPT_VERSION"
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
    if ! download_file "$GITHUB_RAW_URL" "$temp_file"; then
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
        echo "请手动访问 $GITHUB_REPO_URL 检查更新"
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
    cmp=$(compare_semver "$SCRIPT_VERSION" "$remote_version")

    if [ "$cmp" = "0" ]; then
        color_echo "32" "✓ 当前已是最新版本"
        echo "您的脚本版本 $SCRIPT_VERSION 是最新的"
        show_separator
        pause_and_continue
    elif [ "$cmp" = "-1" ]; then
        color_echo "33" "⚠️ 发现新版本可用"
        echo "当前版本: $SCRIPT_VERSION"
        echo "最新版本: $remote_version"
        echo ""

        if [ "${AUTO_YES:-0}" = "1" ]; then
            if [ "$update_verified" = "1" ]; then
                echo "正在在线更新脚本..."
                update_script "$temp_file" || status=$?
            elif [ "$checksum_status" -eq 2 ]; then
                color_echo "33" "⚠️ 未提供远程SHA-256，因指定 --yes 将在备份后继续更新..."
                update_script "$temp_file" || status=$?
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
                            update_script "$temp_file" || status=$?
                        elif [ "$checksum_status" -eq 2 ]; then
                            color_echo "33" "远程脚本未提供可验证的SHA-256。"
                            local unsafe_update="" parsed_unsafe=""
                            if ! IFS= read -rp "仍要在备份后覆盖当前脚本吗？(y/n): " unsafe_update; then
                                printf '\n'
                                echo "已取消更新"
                                status=1
                            elif parsed_unsafe=$(parse_yes_no "$unsafe_update") && [ "$parsed_unsafe" = "y" ]; then
                                update_script "$temp_file" || status=$?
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
                        echo "$GITHUB_REPO_URL"
                        echo ""
                        echo "下载后请替换当前脚本文件"
                        show_separator
                        pause_and_continue
                        ;;
                    3)
                        echo "请访问以下地址查看更新日志:"
                        echo "$GITHUB_REPO_URL"
                        echo ""
                        echo "或查看GitHub项目的提交历史"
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
        echo "当前版本: $SCRIPT_VERSION"
        echo "远程版本: $remote_version"
        show_separator
        pause_and_continue
    fi

    remove_temp_path "$temp_file"
    return "$status"
}

# 自动更新脚本（解析符号链接真实目标、保留权限、同目录原子 mv 替换并清理临时路径）
update_script() {
    local temp_file="$1"
    local script_path script_dir script_name ts backup_path staged_file orig_mode

    if ! script_path=$(resolve_script_path) || [ ! -f "$script_path" ]; then
        color_echo "31" "✗ 无法定位当前脚本文件: ${script_path:-$0}"
        show_separator
        pause_and_continue
        return 1
    fi
    script_dir=$(dirname -- "$script_path")
    script_name=$(basename -- "$script_path")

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
    if [ ! -w "$script_path" ]; then
        color_echo "31" "✗ 脚本更新失败：目标脚本不可写: $script_path"
        echo "请检查文件权限或手动下载更新"
        echo "备份文件位置: $backup_path"
        show_separator
        pause_and_continue
        return 1
    fi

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

        color_echo "32" "✓ 脚本更新成功！"
        echo "新版本已安装到: $script_path"
        echo ""
        echo "请重新运行脚本以使用新版本"
        echo "如需恢复旧版本，请使用备份文件: $backup_path"

        if [ "${UPDATE_ONLY:-0}" = "1" ] || [ "${AUTO_YES:-0}" = "1" ]; then
            return 0
        fi

        local restart_choice="" parsed_restart=""
        if IFS= read -rp "是否立即重启脚本？(y/n): " restart_choice && \
            parsed_restart=$(parse_yes_no "$restart_choice") && [ "$parsed_restart" = "y" ]; then
            local -a restart_args=()
            local arg
            for arg in "${ORIGINAL_ARGS[@]}"; do
                [ "$arg" = "--update" ] && continue
                restart_args+=("$arg")
            done
            echo "正在重启脚本..."
            # exec 不会触发 EXIT 陷阱，重启前显式清理所有已注册临时路径
            cleanup_temp_paths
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

# 显示版本信息（非 TTY 与 CLI -v/--version 下不清屏不阻塞）
show_version_info() {
    local resolved_path=""
    resolved_path=$(resolve_script_path 2>/dev/null) || resolved_path="$0"

    clear_screen
    echo "====== 版本信息 ======"
    echo "脚本名称: Seeder Improved"
    echo "当前版本: $SCRIPT_VERSION"
    echo "脚本路径: $resolved_path"
    echo "脚本目录: $SCRIPT_DIR"
    echo ""
    echo "GitHub项目地址:"
    echo "$GITHUB_REPO_URL"
    echo ""
    echo "功能特性:"
    echo "• 自动生成种子文件"
    echo "• 生成视频缩略图"
    echo "• 上传文件到临时服务器"
    echo "• 自动检查更新"
    echo "• 支持多种视频格式"
    echo "• 支持私人/公开种子"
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
    local lower_val=""
    while [[ $# -gt 0 ]]; do
        case "$1" in
            -d|--dir)
                if [ $# -lt 2 ] || [ -z "$2" ]; then
                    echo "错误: $1 缺少或为空的路径参数" >&2
                    return 1
                fi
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
                if [ -e "$2" ]; then
                    TORRENT_DIR="$2"
                else
                    TORRENT_DIR=$(expand_tilde_path "$2")
                fi
                shift 2
                ;;
            -a|--announce)
                if [ $# -lt 2 ] || [ -z "$2" ]; then
                    echo "错误: $1 缺少或为空的Tracker参数" >&2
                    return 1
                fi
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
                    echo "错误: 分片大小指数必须是14到30之间的十进制整数（不含前导零）或 auto" >&2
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
            *)
                echo "错误: 未知参数: $1" >&2
                echo "使用 --help 查看可用选项" >&2
                return 1
                ;;
        esac
    done

    build_mktorrent_args
    return 0
}

# 显示帮助信息
show_help() {
    echo "====== Seeder Improved v$SCRIPT_VERSION - 帮助信息 ======"
    echo ""
    echo "用法: $0 [选项]"
    echo ""
    echo "选项:"
    echo "  -d, --dir PATH                  设置源文件或源目录"
    echo "  -t, --torrent-dir DIR           设置种子文件存放目录"
    echo "  -a, --announce URL              设置Tracker地址"
    echo "  -l, --piece-length, --piece-size SIZE|auto"
    echo "                                  设置分片大小指数（14-30，不含前导零）或 auto 恢复自动优化"
    echo "                                  默认自动，目标约2万片，范围256KiB-64MiB"
    echo "  -p, --private                   设置为私人种子（默认）"
    echo "  -P, --public                    设置为公开种子"
    echo "  --progress                      开启进度显示"
    echo "  --no-progress                   关闭进度显示"
    echo "  --include-thumbs                制种时包含缩略图目录（非交互指定）"
    echo "  --exclude-thumbs                制种时排除缩略图目录（非交互指定）"
    echo "  --thumb-mode MODE               非交互指定缩略图模式（combined|detailed|both 或 1|2|3）"
    echo "  -y, --yes                       非交互模式下自动确认提示"
    echo "  --allow-public-upload           允许在非交互模式下将 .torrent 上传至公开暂存服务"
    echo "  --no-cache                      本次运行不读取也不写入配置缓存"
    echo "  --save-config                   将当前命令行配置写入持久化缓存"
    echo "  --generate-torrent              生成种子文件（可与其他动作标志组合按流水线依次执行）"
    echo "  --generate-thumbnails           生成缩略图"
    echo "  --upload-thumbs                 上传thumbs文件夹"
    echo "  --upload-torrent                上传种子文件"
    echo "  --update                        检查 GitHub 最新版本并在线更新"
    echo "  -v, --version                   显示版本信息"
    echo "  -h, --help                      显示此帮助信息"
    echo ""
    echo "示例:"
    echo "  $0 -d /path/to/videos -a http://tracker.example.com/announce --generate-torrent"
    echo "  $0 --dir /videos --announce http://tracker.example.com/announce --private --progress --generate-torrent"
    echo "  $0 -d /videos -a http://tracker.example.com/announce --generate-thumbnails --thumb-mode combined --generate-torrent --exclude-thumbs"
    echo ""
    show_separator
}

main() {
    trap cleanup_temp_paths EXIT
    trap 'exit 129' HUP
    trap 'exit 130' INT
    trap 'exit 143' TERM

    check_color_support

    # 预扫描参数：-h/-v 与 --no-cache 不触发配置缓存读取或写入
    local arg pre_no_cache=0 pre_help=0 pre_version=0 skip_next=0
    for arg in "$@"; do
        if [ "$skip_next" = "1" ]; then
            skip_next=0
            continue
        fi
        case "$arg" in
            -d|--dir|-t|--torrent-dir|-a|--announce|-l|--piece-length|--piece-size|--thumb-mode)
                skip_next=1
                ;;
            --no-cache)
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

    if [ "$SAVE_CONFIG" = "1" ] && [ "$NO_CACHE" != "1" ]; then
        save_config_cache
    fi

    local has_pipeline_action=0
    if [ "$GENERATE_THUMBNAILS_ONLY" = "1" ] || \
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

    # 进入交互主菜单；若存在缺失依赖，先暂停让用户看清安装提示
    INTERACTIVE_MODE="1"
    if [ "$MISSING_DEPENDENCIES" -gt 0 ] 2>/dev/null; then
        pause_and_continue
    fi
    main_menu
}

if [[ "${BASH_SOURCE[0]}" == "$0" ]]; then
    main "$@"
fi
