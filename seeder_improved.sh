#!/bin/bash
set -o pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

# ========================================
# 版本信息
# ========================================
SCRIPT_VERSION="1.0.3"
GITHUB_RAW_URL="${SEEDER_GITHUB_RAW_URL:-https://raw.githubusercontent.com/Lord2333/seeder_improved/main/seeder_improved.sh}"
GITHUB_REPO_URL="${SEEDER_GITHUB_REPO_URL:-https://github.com/Lord2333/seeder_improved}"
# 可选的远程 SHA-256 文件地址。发布到 GitHub 后可配置为同目录下的 .sha256 文件。
GITHUB_SHA256_URL="${SEEDER_GITHUB_SHA256_URL:-}"
# 发布新版本时由维护者在本地版本中写入；留空时禁止自动覆盖脚本。
TRUSTED_UPDATE_SHA256="${SEEDER_TRUSTED_UPDATE_SHA256:-}"

# ========================================
# 通用工具函数
# ========================================

# 清屏函数
clear_screen() {
    if command -v clear &>/dev/null; then
        clear
    else
        printf "\033[2J\033[H"
    fi
}

# 暂停等待用户按回车
pause_and_continue() {
    [ -t 0 ] || return 0
    echo ""
    read -rp "按回车键继续..." -n 1
    echo ""
}

# 带颜色的输出函数（改进版）
color_echo() {
    local color_code="$1"
    local message="$2"
    
    if [ "$COLOR_SUPPORT" = "1" ]; then
        echo -e "\033[${color_code}m${message}\033[0m"
    else
        echo "$message"
    fi
}

# 显示分隔线
show_separator() {
    echo "=========================================="
}

get_file_size() {
    local file_path="$1"
    local file_size

    file_size=$(stat -c%s "$file_path" 2>/dev/null) || \
        file_size=$(stat -f%z "$file_path" 2>/dev/null) || return 1
    printf '%s\n' "$file_size"
}

download_file() {
    local url="$1"
    local output_path="$2"

    if command -v curl &>/dev/null; then
        curl --fail --location --silent --show-error \
            --proto '=https' --tlsv1.2 --output "$output_path" "$url"
    elif command -v wget &>/dev/null; then
        wget --https-only --quiet --output-document="$output_path" "$url"
    else
        return 127
    fi
}

calculate_sha256() {
    local file_path="$1"
    if command -v sha256sum &>/dev/null; then
        sha256sum "$file_path" | awk '{print $1}'
    elif command -v shasum &>/dev/null; then
        shasum -a 256 "$file_path" | awk '{print $1}'
    else
        return 127
    fi
}

TEMP_PATHS=()

register_temp_path() {
    local temp_path="$1"
    [ -n "$temp_path" ] && [ "$temp_path" != "/" ] || return 1
    TEMP_PATHS+=("$temp_path")
}

remove_temp_path() {
    local target="$1"
    local path
    local -a remaining=()
    local registered=0

    for path in "${TEMP_PATHS[@]}"; do
        if [ "$path" = "$target" ]; then
            registered=1
        else
            remaining+=("$path")
        fi
    done
    TEMP_PATHS=("${remaining[@]}")

    if [ "$registered" = "1" ] && [ -n "$target" ] && [ "$target" != "/" ]; then
        rm -rf -- "$target"
    fi
}

cleanup_temp_paths() {
    local path
    for path in "${TEMP_PATHS[@]}"; do
        [ -n "$path" ] && [ "$path" != "/" ] && rm -rf -- "$path"
    done
    TEMP_PATHS=()
}

cache_file_path() {
    local cache_root="${XDG_CACHE_HOME:-${TMPDIR:-/tmp}}"
    printf '%s/seeder_fixing_%s.conf\n' "$cache_root" "${UID:-$(id -u)}"
}

load_config_cache() {
    local cache_file="$(cache_file_path)"
    local line key value owner mode current_user

    [ -f "$cache_file" ] || return 0
    owner=$(stat -c '%u' "$cache_file" 2>/dev/null || stat -f '%u' "$cache_file" 2>/dev/null || echo '')
    current_user=$(id -u 2>/dev/null || echo '')
    mode=$(stat -c '%a' "$cache_file" 2>/dev/null || stat -f '%Lp' "$cache_file" 2>/dev/null || echo '')
    if [ -n "$owner" ] && [ -n "$current_user" ] && [ "$owner" != "$current_user" ]; then
        color_echo "33" "⚠️ 忽略不属于当前用户的缓存文件: $cache_file"
        return 0
    fi
    if [ -n "$mode" ] && [ "$mode" != "600" ]; then
        chmod 600 "$cache_file" 2>/dev/null || return 0
    fi

    while IFS= read -r line || [ -n "$line" ]; do
        key="${line%%=*}"
        value="${line#*=}"
        case "$key" in
            SRC_DIR) SRC_DIR="$value" ;;
            TORRENT_DIR) TORRENT_DIR="$value" ;;
            TRACKER_URL) TRACKER_URL="$value" ;;
            PIECE_SIZE)
                if [ -z "$value" ] || { [[ "$value" =~ ^[0-9]+$ ]] && (( value >= 14 && value <= 30 )); }; then
                    PIECE_SIZE="$value"
                fi
                ;;
            IS_PRIVATE) [[ "$value" =~ ^[01]$ ]] && IS_PRIVATE="$value" ;;
            SHOW_PROGRESS) [[ "$value" =~ ^[01]$ ]] && SHOW_PROGRESS="$value" ;;
            INCLUDE_THUMBS) [[ "$value" =~ ^[YyNn]$ ]] && INCLUDE_THUMBS="${value,,}" ;;
        esac
    done < "$cache_file"
}

save_config_cache() {
    local cache_file="$(cache_file_path)"
    local cache_root="${cache_file%/*}"
    local temp_cache="${cache_file}.tmp.$$"

    mkdir -p "$cache_root" 2>/dev/null || return 1
    umask 077
    {
        printf 'SRC_DIR=%s\n' "$SRC_DIR"
        printf 'TORRENT_DIR=%s\n' "$TORRENT_DIR"
        printf 'TRACKER_URL=%s\n' "$TRACKER_URL"
        printf 'PIECE_SIZE=%s\n' "$PIECE_SIZE"
        printf 'IS_PRIVATE=%s\n' "$IS_PRIVATE"
        printf 'SHOW_PROGRESS=%s\n' "$SHOW_PROGRESS"
        printf 'INCLUDE_THUMBS=%s\n' "$INCLUDE_THUMBS"
    } > "$temp_cache" && chmod 600 "$temp_cache" && mv -f -- "$temp_cache" "$cache_file"
}

clear_config_cache() {
    local cache_file="$(cache_file_path)"
    if [ -f "$cache_file" ]; then
        rm -f -- "$cache_file" || return 1
        color_echo "32" "✓ 临时配置缓存已清除"
    else
        echo "当前没有配置缓存"
    fi
}

get_directory_size_bytes() {
    local source_dir="$1"
    local file file_size total=0

    if [ -f "$source_dir" ]; then
        get_file_size "$source_dir"
        return $?
    fi
    [ -d "$source_dir" ] || return 1

    while IFS= read -r -d '' file; do
        file_size=$(get_file_size "$file") || continue
        total=$((total + file_size))
    done < <(find "$source_dir" -type f -print0 2>/dev/null)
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

    [ "$total_bytes" -gt 0 ] 2>/dev/null || total_bytes=1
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
    [ -n "$effective_piece_size" ] && MKTORRENT_ARGS+=(-l "$effective_piece_size")
    [ "$IS_PRIVATE" = "1" ] && MKTORRENT_ARGS+=(-p)
    return 0
}

prepare_filtered_torrent_source() {
    local source_dir="$1"
    local stage_root="$2"
    local file relative_path destination

    mkdir -p "$stage_root" || return 1
    while IFS= read -r -d '' file; do
        relative_path="${file#"$source_dir"/}"
        destination="$stage_root/$relative_path"
        mkdir -p "${destination%/*}" || return 1
        if ! ln "$file" "$destination" 2>/dev/null; then
            color_echo "31" "无法为种子测试副本创建硬链接: $file"
            return 1
        fi
    done < <(find "$source_dir" \( -path "$source_dir/thumbs" -o -path "$source_dir/thumbs_new" \) -prune -o \
        -type f -links +0 -print0 2>/dev/null)
}

prepare_single_file_torrent_source() {
    local source_file="$1"
    local thumbs_dir="$2"
    local stage_root="$3"
    local include_thumbs="$4"
    local source_name source_dir file relative_path destination

    source_name="${source_file##*/}"
    source_dir="$stage_root/${source_name%.*}"
    mkdir -p "$source_dir" || return 1
    ln "$source_file" "$source_dir/$source_name" 2>/dev/null || {
        color_echo "31" "无法为种子测试副本创建硬链接: $source_file"
        return 1
    }
    if [ "$include_thumbs" = "1" ] && [ -d "$thumbs_dir" ]; then
        while IFS= read -r -d '' file; do
            relative_path="${file#"$thumbs_dir"/}"
            destination="$source_dir/$(basename "$thumbs_dir")/$relative_path"
            mkdir -p "${destination%/*}" || return 1
            ln "$file" "$destination" 2>/dev/null || {
                color_echo "31" "无法为种子测试副本创建硬链接: $file"
                return 1
            }
        done < <(find "$thumbs_dir" -path "$thumbs_dir/.pending" -prune -o -type f -print0 2>/dev/null)
    fi
    printf '%s\n' "$source_dir"
}

analyze_source_path() {
    while [ "$SRC_DIR" != "/" ] && [[ "$SRC_DIR" == */ ]]; do
        SRC_DIR="${SRC_DIR%/}"
    done
    SOURCE_KIND="unknown"
    SOURCE_FILE=""
    SOURCE_BASENAME=""
    SOURCE_STEM=""
    THUMBS_DIR=""

    if [ -f "$SRC_DIR" ]; then
        SOURCE_KIND="file"
        SOURCE_FILE="$SRC_DIR"
        SOURCE_BASENAME="${SRC_DIR##*/}"
        SOURCE_STEM="${SOURCE_BASENAME%.*}"
        [ "$SOURCE_STEM" = "$SOURCE_BASENAME" ] && SOURCE_STEM="$SOURCE_BASENAME"
        THUMBS_DIR="$(dirname "$SRC_DIR")/thumbs"
    elif [ -d "$SRC_DIR" ]; then
        SOURCE_KIND="directory"
        SOURCE_BASENAME="${SRC_DIR%/}"
        SOURCE_BASENAME="${SOURCE_BASENAME##*/}"
        SOURCE_STEM="$SOURCE_BASENAME"
        THUMBS_DIR="${SRC_DIR%/}/thumbs"
    fi
}

source_label() {
    analyze_source_path
    if [ "$SOURCE_KIND" = "file" ]; then
        printf '%s\n' "$SOURCE_STEM"
    else
        printf '%s\n' "$SOURCE_BASENAME"
    fi
}

# ========================================
# 主菜单函数
# ========================================

# 主菜单
main_menu() {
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
        read -rp "请选择功能: " choice
        case $choice in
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
    while true; do
        clear_screen
        echo "====== 快捷功能菜单 ======"
        echo "1. 生成视频缩略图"
        echo "2. 上传文件"
        echo "3. 获取体积最大视频的mediainfo"
        echo "0. 返回主菜单"
        show_separator
        read -rp "请选择快捷功能: " quick_choice
        case $quick_choice in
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
        read -rp "请选择设置选项: " setting_choice
        case $setting_choice in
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
GENERATE_TORRENT_ONLY="0"
GENERATE_THUMBNAILS_ONLY="0"
UPLOAD_THUMBS_ONLY="0"
UPLOAD_TORRENT_ONLY="0"
UPDATE_ONLY="0"
THUMBS_DIR=""
THUMB_MARKER_DIR=""
THUMB_FONT_PATH=""
SOURCE_KIND="unknown"
SOURCE_FILE=""
SOURCE_BASENAME=""
SOURCE_STEM=""
ORIGINAL_ARGS=("$@")
FFMPEG_INSTALLED=0
MEDIAINFO_INSTALLED=0
MKTORRENT_INSTALLED=0

# ========================================
# 基础设置相关函数
# ========================================

# 选择目录
choose_dir() {
    clear_screen
    echo "====== 设置目录 ======"
    echo "当前源目录: $SRC_DIR"
    echo "当前种子目录: $TORRENT_DIR"
    show_separator
    
    read -rp "请输入待做种文件或目录（默认$SRC_DIR）: " input
    [ -n "$input" ] && SRC_DIR="$input"
    analyze_source_path
    
    read -rp "请输入种子文件存放目录（默认$TORRENT_DIR）: " input
    [ -n "$input" ] && TORRENT_DIR="$input"
    save_config_cache
    
    echo ""
    color_echo "32" "✓ 目录设置已更新"
    echo "源目录: $SRC_DIR"
    echo "源类型: $([ "$SOURCE_KIND" = "file" ] && echo "单个文件" || echo "目录")"
    echo "种子目录: $TORRENT_DIR"
    show_separator
    pause_and_continue
}

# 设置种子参数
set_torrent_info() {
    clear_screen
    echo "====== 设置种子参数 ======"
    echo "当前Tracker: $([ -n "$TRACKER_URL" ] && echo "$TRACKER_URL" || echo "未设置")"
    echo "当前分片大小: $([ -n "$PIECE_SIZE" ] && echo "$PIECE_SIZE" || echo "自动")"
    echo "当前种子类型: $([ "$IS_PRIVATE" = "1" ] && echo "私人种子" || echo "公开种子")"
    show_separator
    
    local input_tracker="$TRACKER_URL"
    local input_piece_size="$PIECE_SIZE"
    read -rp "请输入Tracker地址（默认$([ -n "$TRACKER_URL" ] && echo "$TRACKER_URL" || echo "留空")）: " input_tracker
    [ -n "$input_tracker" ] && TRACKER_URL="$input_tracker"
    read -rp "请输入分片大小指数（18=256KiB，20=1MiB，留空自动）: " input_piece_size
    PIECE_SIZE="$input_piece_size"
    if [ -n "$PIECE_SIZE" ] && \
        { ! [[ "$PIECE_SIZE" =~ ^[0-9]+$ ]] || (( PIECE_SIZE < 14 || PIECE_SIZE > 30 )); }; then
        color_echo "31" "错误: 分片大小指数必须是14到30之间的整数"
        pause_and_continue
        return 1
    fi
    local private_choice
    private_choice=$([ "$IS_PRIVATE" = "1" ] && echo "y" || echo "n")
    read -rp "是否为私人种子？(y/n，默认$private_choice): " input
    [ -n "$input" ] && private_choice="$input"
    if [[ "$private_choice" =~ ^[Yy]$ ]]; then
        IS_PRIVATE="1"
        color_echo "32" "✓ 设置为私人种子"
    else
        IS_PRIVATE="0"
        color_echo "33" "✓ 设置为公开种子"
    fi
    
    build_mktorrent_args
    save_config_cache
    
    echo ""
    color_echo "32" "✓ 种子参数设置已更新"
    show_separator
    pause_and_continue
}

# 设置进度显示
set_progress_option() {
    clear_screen
    echo "====== 设置进度显示 ======"
    echo "当前进度显示设置: $([ "$SHOW_PROGRESS" = "1" ] && echo "开启" || echo "关闭")"
    show_separator
    
    read -rp "是否在生成种子时显示进度？(y/n，默认n): " progress_choice
    [ -z "$progress_choice" ] && progress_choice="n"
    if [[ "$progress_choice" =~ ^[Yy]$ ]]; then
        SHOW_PROGRESS="1"
        color_echo "32" "✓ 已开启进度显示"
    else
        SHOW_PROGRESS="0"
        color_echo "33" "✓ 已关闭进度显示"
    fi

    save_config_cache
    
    show_separator
    pause_and_continue
}

# 显示当前设置
show_current_settings() {
    clear_screen
    echo "====== 当前设置 ======"
    analyze_source_path
    echo "源目录: $SRC_DIR"
    echo "源类型: $([ "$SOURCE_KIND" = "file" ] && echo "单个文件" || echo "目录")"
    [ "$SOURCE_KIND" != "unknown" ] && echo "缩略图目录: $THUMBS_DIR"
    echo "种子目录: $TORRENT_DIR"
    echo "Tracker: $([ -n "$TRACKER_URL" ] && echo "$TRACKER_URL" || echo "未设置")"
    echo "分片大小指数: $([ -n "$PIECE_SIZE" ] && echo "$PIECE_SIZE" || echo "自动（按目录大小计算）")"
    echo "私人种子: $([ "$IS_PRIVATE" = "1" ] && echo "是" || echo "否")"
    echo "进度显示: $([ "$SHOW_PROGRESS" = "1" ] && echo "开启" || echo "关闭")"
    echo "缩略图加入种子: $([ "$INCLUDE_THUMBS" = "y" ] && echo "是" || echo "否")"
    show_separator
    pause_and_continue
}

# ========================================
# 快捷功能相关函数
# ========================================

is_video_file() {
    local file_path="$1"
    [[ "$file_path" =~ \.(mp4|avi|mkv|mov|wmv|flv|webm|m4v|3gp|ts)$ ]]
}

# 获取最大视频的mediainfo
get_largest_mediainfo() {
    clear_screen
    echo "====== 获取最大视频信息 ======"

    if ! command -v mediainfo &>/dev/null; then
        color_echo "31" "错误: mediainfo未安装"
        return 1
    fi

    analyze_source_path
    if [ "$SOURCE_KIND" = "file" ]; then
        if ! is_video_file "$SRC_DIR"; then
            color_echo "31" "源文件不是受支持的视频格式: $SRC_DIR"
            return 1
        fi
        echo "视频文件: $SRC_DIR"
        show_separator
        mediainfo "$SRC_DIR"
        show_separator
        pause_and_continue
        return 0
    elif [ "$SOURCE_KIND" != "directory" ]; then
        color_echo "31" "错误: 源路径不存在: $SRC_DIR"
        return 1
    fi

    local largest=""
    local largest_size=-1
    local file file_size
    while IFS= read -r -d '' file; do
        file_size=$(get_file_size "$file") || continue
        if (( file_size > largest_size )); then
            largest="$file"
            largest_size=$file_size
        fi
    done < <(find "$SRC_DIR" -path "$THUMBS_DIR" -prune -o -type f \
        \( -iname '*.mp4' -o -iname '*.avi' -o -iname '*.mkv' -o -iname '*.mov' \
        -o -iname '*.wmv' -o -iname '*.flv' -o -iname '*.webm' -o -iname '*.m4v' \
        -o -iname '*.3gp' -o -iname '*.ts' \) -print0 2>/dev/null)

    if [ -n "$largest" ]; then
        echo "体积最大的视频文件: $largest"
        show_separator
        mediainfo "$largest"
        show_separator
        pause_and_continue
    else
        color_echo "31" "未找到视频文件"
        echo "请检查源路径: $SRC_DIR"
        show_separator
        pause_and_continue
    fi
}

# 上传功能
upload_files() {
    clear_screen
    echo "====== 上传功能 ======"
    echo "1. 上传thumbs文件夹（自动压缩）"
    echo "2. 上传种子文件"
    echo "0. 返回主菜单"
    show_separator
    read -rp "请选择上传选项: " upload_choice
    
    case $upload_choice in
        1) upload_thumbs ;;
        2) upload_torrent ;;
        0) return ;;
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
    analyze_source_path
    if [ "$SOURCE_KIND" = "unknown" ]; then
        color_echo "31" "错误: 源路径不存在: $SRC_DIR"
        return 1
    fi
    if [ "$SOURCE_KIND" = "file" ] && ! is_video_file "$SRC_DIR"; then
        color_echo "31" "错误: 源文件不是受支持的视频格式: $SRC_DIR"
        return 1
    fi
    echo "为 $([ "$SOURCE_KIND" = "file" ] && echo "$(basename "$SRC_DIR")" || echo "$SRC_DIR") 生成缩略图..."

    THUMB_MARKER_DIR="$THUMBS_DIR/.pending"
    mkdir -p "$THUMBS_DIR" || return 1
    
    # 首先统计总视频数量
    echo "正在扫描视频文件..."
    total_videos=0
    video_files=()
    
    if [ "$SOURCE_KIND" = "file" ]; then
        video_files=("$SRC_DIR")
        total_videos=1
    else
        while IFS= read -r -d '' f; do
            total_videos=$((total_videos + 1))
            video_files+=("$f")
        done < <(find "$SRC_DIR" -path "$THUMBS_DIR" -prune -o -type f \
            \( -iname '*.mp4' -o -iname '*.avi' -o -iname '*.mkv' -o -iname '*.mov' \
            -o -iname '*.wmv' -o -iname '*.flv' -o -iname '*.webm' -o -iname '*.m4v' \
            -o -iname '*.3gp' -o -iname '*.ts' \) -print0 2>/dev/null)
    fi
    
    if [ $total_videos -eq 0 ]; then
        color_echo "31" "未找到支持的视频文件"
        echo "请检查源路径: $SRC_DIR"
        show_separator
        pause_and_continue
        return 1
    fi
    
    echo "找到 $total_videos 个视频文件"
    show_separator
    
    # 询问用户选择模式
    echo "请选择缩略图生成模式："
    echo "1. 生成合并缩略图（所有视频合并为一张）"
    echo "2. 生成详细缩略图（每个视频单独生成16帧缩略图）"
    echo "3. 两种模式都生成"
    show_separator
    read -rp "请选择 (1/2/3): " mode_choice

    rm -rf "$THUMB_MARKER_DIR"
    mkdir -p "$THUMB_MARKER_DIR" || return 1
    find "$THUMBS_DIR" -maxdepth 1 -type f \
        \( -name 't_*.jpg' -o -name 'combined_thumbnails_info.jpg' -o -name 'LXGWWenKai-Regular.ttf' \) \
        -delete 2>/dev/null
    case $mode_choice in
        1) rm -f "$THUMBS_DIR/combined_thumbnails.jpg" ;;
        2) rm -rf "$THUMBS_DIR/detailed" ;;
        3)
            rm -f "$THUMBS_DIR/combined_thumbnails.jpg"
            rm -rf "$THUMBS_DIR/detailed"
            ;;
        *) rm -f "$THUMBS_DIR/combined_thumbnails.jpg" ;;
    esac
    
    local generation_status=0
    case $mode_choice in
        1)
            echo "选择模式1：生成合并缩略图"
            generate_combined_thumbnails || generation_status=1
            ;;
        2)
            echo "选择模式2：生成详细缩略图"
            generate_detailed_thumbnails || generation_status=1
            ;;
        3)
            echo "选择模式3：两种模式都生成"
            generate_combined_thumbnails || generation_status=1
            generate_detailed_thumbnails || generation_status=1
            ;;
        *)
            echo "无效选择，默认生成合并缩略图"
            generate_combined_thumbnails || generation_status=1
            ;;
    esac

    rm -f "$THUMBS_DIR/LXGWWenKai-Regular.ttf"

    if has_pending_thumbnail_markers "$THUMB_MARKER_DIR"; then
        color_echo "31" "✗ 部分缩略图生成失败，未删除的标识文件位于: $THUMB_MARKER_DIR"
        return 1
    fi

    rmdir "$THUMB_MARKER_DIR" 2>/dev/null || true
    color_echo "32" "✓ 全部缩略图已成功生成"
    return "$generation_status"
}

# ========================================
# 系统检测和工具函数
# ========================================

# 检查终端颜色支持
check_color_support() {
    if [ -t 1 ] && command -v tput &>/dev/null && [ "$(tput colors)" -ge 8 ]; then
        COLOR_SUPPORT=1
    else
        COLOR_SUPPORT=0
    fi
}

# 检查系统类型
detect_os() {
    if [ -f /etc/os-release ]; then
        . /etc/os-release
        OS=$ID
    else
        OS=$(uname -s)
    fi
    echo "系统检测: $OS"
}

# 检查依赖。安装由用户显式执行，脚本不会在启动时调用sudo。
check_dependencies() {
    echo "正在检查系统依赖..."

    local missing=()
    local pkg
    for pkg in ffmpeg ffprobe mediainfo mktorrent 7z curl; do
        if command -v "$pkg" &>/dev/null; then
            color_echo "32" "✓ $pkg 已安装"
        else
            missing+=("$pkg")
            color_echo "33" "⚠️ $pkg 未安装"
        fi
    done

    if [ ${#missing[@]} -gt 0 ]; then
        echo "缺少依赖: ${missing[*]}"
        case "$OS" in
            ubuntu|debian)
                echo "请按需安装: sudo apt install ffmpeg mediainfo mktorrent p7zip-full curl"
                ;;
            centos|rhel|rocky)
                echo "请按需安装: sudo yum install ffmpeg mediainfo mktorrent p7zip curl"
                ;;
            *)
                echo "请使用当前系统的包管理器按需安装以上依赖"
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
        color_echo "31" "错误: 请先设置Tracker地址"
        echo "请在基础设置中配置Tracker地址"
        show_separator
        pause_and_continue
        return 1
    fi
    
    if [ "$SOURCE_KIND" = "unknown" ]; then
        color_echo "31" "错误: 源文件或目录不存在: $SRC_DIR"
        show_separator
        pause_and_continue
        return 1
    fi
    
    # 检查mktorrent是否安装
    if ! command -v mktorrent &>/dev/null; then
        color_echo "31" "错误: mktorrent未安装，请先安装"
        case "$OS" in
            ubuntu|debian)
                echo "安装命令: sudo apt install mktorrent"
                ;;
            centos|rhel|rocky)
                echo "安装命令: sudo yum install mktorrent"
                ;;
        esac
        show_separator
        pause_and_continue
        return 1
    fi
    
    # 创建种子文件存放目录
    if ! mkdir -p "$TORRENT_DIR"; then
        color_echo "31" "错误: 无法创建种子目录: $TORRENT_DIR"
        return 1
    fi
    
    # 使用目录名或单文件名作为种子文件名
    local dir_name
    if [ "$SOURCE_KIND" = "file" ]; then
        dir_name="$SOURCE_STEM"
    else
        dir_name="$SOURCE_BASENAME"
    fi
    local torrent_file="$TORRENT_DIR/${dir_name}.torrent"
    
    echo "开始生成种子文件..."
    echo "源目录: $SRC_DIR"
    echo "种子文件: $torrent_file"
    echo "Tracker: $TRACKER_URL"
    echo "私人种子: $([ "$IS_PRIVATE" = "1" ] && echo "是" || echo "否")"
    local include_thumbs="$INCLUDE_THUMBS"
    local torrent_source="$SRC_DIR"
    local torrent_stage_dir=""
    local exclude_supported=0
    if mktorrent --help 2>&1 | grep -Eq -- '(^|[[:space:],])(--exclude|-e)([=[:space:],]|$)'; then
        exclude_supported=1
    fi
    if [ -d "$THUMBS_DIR" ]; then
        local thumbs_label
        thumbs_label="$(basename "$THUMBS_DIR")"
        read -rp "是否将 $thumbs_label 缩略图目录加入种子文件？(y/n，默认$include_thumbs): " input
        [ -n "$input" ] && include_thumbs="$input"
        [[ "$include_thumbs" =~ ^[Yy]$ ]] && INCLUDE_THUMBS="y" || INCLUDE_THUMBS="n"
        if [ "$INCLUDE_THUMBS" = "y" ] && [ -d "$THUMBS_DIR/.pending" ] && \
            has_pending_thumbnail_markers "$THUMBS_DIR/.pending"; then
            color_echo "31" "错误: thumbs 缩略图尚未全部生成，不能加入种子"
            return 1
        fi
        if [ "$SOURCE_KIND" = "file" ] && [[ "$include_thumbs" =~ ^[Yy]$ ]]; then
            echo "将视频文件和 $thumbs_label 一起加入种子"
        elif [ "$SOURCE_KIND" = "directory" ] && [[ ! "$include_thumbs" =~ ^[Yy]$ ]]; then
            if [ "$exclude_supported" = "0" ]; then
                torrent_stage_dir=$(mktemp -d "${SRC_DIR%/}.seeder_stage.XXXXXX" 2>/dev/null) || \
                    torrent_stage_dir=$(mktemp -d) || return 1
                register_temp_path "$torrent_stage_dir" || return 1
                torrent_source="$torrent_stage_dir/$SOURCE_BASENAME"
                if ! prepare_filtered_torrent_source "$SRC_DIR" "$torrent_source"; then
                    remove_temp_path "$torrent_stage_dir"
                    return 1
                fi
                echo "当前 mktorrent 不支持排除参数，将使用不含 $thumbs_label 的临时硬链接副本"
            fi
        fi
    fi

    if [ "$SOURCE_KIND" = "file" ]; then
        torrent_stage_dir=$(mktemp -d "$(dirname "$SRC_DIR")/.seeder_stage.XXXXXX" 2>/dev/null) || \
            torrent_stage_dir=$(mktemp -d) || return 1
        register_temp_path "$torrent_stage_dir" || return 1
        if [ "$INCLUDE_THUMBS" = "y" ]; then
            torrent_source=$(prepare_single_file_torrent_source "$SRC_DIR" "$THUMBS_DIR" "$torrent_stage_dir" "1") || {
                remove_temp_path "$torrent_stage_dir"
                return 1
            }
        else
            torrent_source=$(prepare_single_file_torrent_source "$SRC_DIR" "$THUMBS_DIR" "$torrent_stage_dir" "0") || {
                remove_temp_path "$torrent_stage_dir"
                return 1
            }
        fi
    fi

    local total_bytes effective_piece_size piece_bytes expected_pieces
    total_bytes=$(get_directory_size_bytes "$SRC_DIR") || return 1
    if [ "$SOURCE_KIND" = "file" ] && [ -n "$torrent_stage_dir" ]; then
        total_bytes=$(get_directory_size_bytes "$torrent_source") || return 1
    fi
    if [ -n "$PIECE_SIZE" ]; then
        effective_piece_size="$PIECE_SIZE"
    else
        calculate_auto_piece_size "$total_bytes"
        effective_piece_size="$AUTO_PIECE_SIZE"
    fi
    piece_bytes=$((1 << effective_piece_size))
    expected_pieces=$(( (total_bytes + piece_bytes - 1) / piece_bytes ))
    local piece_size_label
    if (( piece_bytes >= 1048576 )); then
        piece_size_label="$((piece_bytes / 1048576))MiB"
    else
        piece_size_label="$((piece_bytes / 1024))KiB"
    fi
    echo "分片大小指数: $effective_piece_size（$piece_size_label），预计分片数: $expected_pieces"
    show_separator

    build_mktorrent_args "$effective_piece_size"
    if [ "$SOURCE_KIND" = "directory" ] && [ "$INCLUDE_THUMBS" != "y" ] && [ "$exclude_supported" = "1" ]; then
        MKTORRENT_ARGS+=(-e "$(basename "$THUMBS_DIR")")
        [ -d "$SRC_DIR/thumbs_new" ] && MKTORRENT_ARGS+=(-e "thumbs_new")
        echo "将从种子内容中排除 $(basename "$THUMBS_DIR")"
    fi
    save_config_cache

    rm -f "$torrent_file"
    local mktorrent_status
    if [ "$SHOW_PROGRESS" = "1" ]; then
        echo "使用进度显示模式生成种子文件..."
        mktorrent "${MKTORRENT_ARGS[@]}" -o "$torrent_file" "$torrent_source"
        mktorrent_status=$?
    else
        echo "正在生成种子文件，请稍候..."
        mktorrent "${MKTORRENT_ARGS[@]}" -o "$torrent_file" "$torrent_source" >/dev/null 2>&1
        mktorrent_status=$?
    fi

    if [ "$mktorrent_status" -eq 0 ] && [ -s "$torrent_file" ]; then
        color_echo "32" "✓ 种子文件生成成功: $torrent_file"
        
        # 显示种子文件信息
        local torrent_size
        torrent_size=$(get_file_size "$torrent_file") || torrent_size=0
        
        # 格式化种子文件大小显示
        local torrent_size_str=""
        if [ $torrent_size -gt 1048576 ]; then
            local mb_size=$(awk "BEGIN {printf \"%.1f\", $torrent_size / 1048576}")
            torrent_size_str="${mb_size}MB"
        else
            local kb_size=$(awk "BEGIN {printf \"%.1f\", $torrent_size / 1024}")
            torrent_size_str="${kb_size}KB"
        fi
        
        echo "种子文件大小: $torrent_size_str"
        show_separator
        pause_and_continue
        [ -n "$torrent_stage_dir" ] && remove_temp_path "$torrent_stage_dir"
        return 0
    else
        color_echo "31" "✗ 种子文件生成失败"
        show_separator
        pause_and_continue
        [ -n "$torrent_stage_dir" ] && remove_temp_path "$torrent_stage_dir"
        return 1
    fi
}

# 获取视频信息
get_video_info() {
    local video_file="$1"
    local filename file_size size_bytes width height resolution duration duration_int

    filename=$(basename "$video_file")
    size_bytes=$(get_file_size "$video_file") || size_bytes=0
    if (( size_bytes >= 1073741824 )); then
        file_size=$(awk -v size="$size_bytes" 'BEGIN {printf "%.1fGB", size / 1073741824}')
    else
        file_size=$(awk -v size="$size_bytes" 'BEGIN {printf "%.1fMB", size / 1048576}')
    fi

    width=$(ffprobe -v error -select_streams v:0 -show_entries stream=width -of csv=p=0 "$video_file" 2>/dev/null)
    height=$(ffprobe -v error -select_streams v:0 -show_entries stream=height -of csv=p=0 "$video_file" 2>/dev/null)
    if [[ "$width" =~ ^[0-9]+$ ]] && [[ "$height" =~ ^[0-9]+$ ]]; then
        resolution="${width}x${height}"
    else
        resolution="Unknown"
    fi

    duration=$(ffprobe -v error -show_entries format=duration -of csv=p=0 "$video_file" 2>/dev/null)
    duration_int=${duration%.*}
    if [[ "$duration_int" =~ ^[0-9]+$ ]]; then
        local hours=$((duration_int / 3600))
        local minutes=$(((duration_int % 3600) / 60))
        local seconds=$((duration_int % 60))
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
    [ -s "$THUMB_FONT_PATH" ] && return 0

    echo "正在下载中文字体..."
    if ! download_file \
        "https://github.com/lxgw/LxgwWenKai/releases/download/v1.520/LXGWWenKai-Regular.ttf" \
        "$THUMB_FONT_PATH"; then
        rm -f "$THUMB_FONT_PATH"
        color_echo "33" "⚠️ 中文字体下载失败，将尝试使用系统默认字体"
        return 1
    fi
}

set_thumbnail_relative_path() {
    local video_file="$1"
    THUMB_RELATIVE_PATH="${video_file#"$SRC_DIR"/}"
    [ "$THUMB_RELATIVE_PATH" = "$video_file" ] && THUMB_RELATIVE_PATH="${video_file##*/}"
    return 0
}

create_thumbnail_markers() {
    local mode="$1"
    local video_file relative_path marker_path

    for video_file in "${video_files[@]}"; do
        set_thumbnail_relative_path "$video_file"
        relative_path="$THUMB_RELATIVE_PATH"
        marker_path="$THUMB_MARKER_DIR/$mode/$relative_path"
        mkdir -p "${marker_path%/*}" || return 1
        : > "$marker_path" || return 1
    done
}

has_pending_thumbnail_markers() {
    local marker_root="$1"
    local marker
    while IFS= read -r -d '' marker; do
        return 0
    done < <(find "$marker_root" -type f -print0 2>/dev/null)
    return 1
}

remove_thumbnail_marker() {
    local mode="$1"
    local video_file="$2"
    local relative_path
    set_thumbnail_relative_path "$video_file"
    relative_path="$THUMB_RELATIVE_PATH"
    rm -f "$THUMB_MARKER_DIR/$mode/$relative_path"
}

# 生成单个视频的详细缩略图
generate_single_video_thumbnail() {
    local video_file="$1"
    local output_path="$2"
    local filename duration duration_int temp_dir
    local filename_part size_part resolution_part duration_part
    local frame_path offset info_file filter font_option=""

    filename=$(basename "$video_file")
    rm -f "$output_path"
    duration=$(ffprobe -v error -show_entries format=duration -of csv=p=0 "$video_file" 2>/dev/null)
    duration_int=${duration%.*}
    if ! [[ "$duration_int" =~ ^[0-9]+$ ]] || (( duration_int <= 10 )); then
        color_echo "33" "⚠️ 跳过：$filename，无法读取时长或视频短于10秒"
        return 1
    fi

    temp_dir=$(mktemp -d) || return 1
    register_temp_path "$temp_dir" || return 1
    get_video_info "$video_file"
    filename_part="$VIDEO_INFO_FILENAME"
    size_part="$VIDEO_INFO_SIZE"
    resolution_part="$VIDEO_INFO_RESOLUTION"
    duration_part="$VIDEO_INFO_DURATION"

    local i
    for ((i=0; i<16; i++)); do
        offset=$(awk -v duration="$duration" -v frame_index="$i" \
            'BEGIN {printf "%.3f", 5 + (duration - 10) * frame_index / 15}')
        printf -v frame_path '%s/frame_%02d.jpg' "$temp_dir" "$i"
        if ! ffmpeg -loglevel error -y -ss "$offset" -i "$video_file" \
            -frames:v 1 -vf "scale=1024:-2" -q:v 1 "$frame_path" || \
            [ ! -s "$frame_path" ]; then
            color_echo "31" "✗ 抽取第 $((i + 1)) 帧失败: $filename"
            remove_temp_path "$temp_dir"
            return 1
        fi
    done

    if ! ffmpeg -loglevel error -y -framerate 1 -start_number 0 \
        -i "$temp_dir/frame_%02d.jpg" -vf "tile=4x4" -frames:v 1 \
        -q:v 1 "$temp_dir/grid.jpg" || [ ! -s "$temp_dir/grid.jpg" ]; then
        color_echo "31" "✗ 网格生成失败: $filename"
        remove_temp_path "$temp_dir"
        return 1
    fi

    printf '%s - %s | %s | %s' \
        "$filename_part" "$size_part" "$resolution_part" "$duration_part" > "$temp_dir/info.txt"
    info_file="$temp_dir/info.txt"
    if ensure_thumbnail_font; then
        cp "$THUMB_FONT_PATH" "$temp_dir/font.ttf"
        font_option="fontfile='$temp_dir/font.ttf':"
    fi
    filter="drawtext=${font_option}textfile='$info_file':expansion=none:fontcolor=black:fontsize=32:x=15:y=15:box=1:boxcolor=white@0.9:boxborderw=8"

    mkdir -p "${output_path%/*}" || {
        remove_temp_path "$temp_dir"
        return 1
    }
    if ! ffmpeg -loglevel error -y -i "$temp_dir/grid.jpg" -vf "$filter" \
        -q:v 1 "$output_path" || [ ! -s "$output_path" ]; then
        color_echo "31" "✗ 生成详细缩略图失败: $filename"
        rm -f "$output_path"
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

    local temp_dir idx=0 video duration duration_int frame_path
    local count cols rows montage final info_file filter font_option=""
    local -a successful_videos=()
    temp_dir=$(mktemp -d) || return 1
    register_temp_path "$temp_dir" || return 1

    for video in "${video_files[@]}"; do
        duration=$(ffprobe -v error -show_entries format=duration -of csv=p=0 "$video" 2>/dev/null)
        duration_int=${duration%.*}
        if ! [[ "$duration_int" =~ ^[0-9]+$ ]] || (( duration_int < 10 )); then
            color_echo "33" "⚠️ 跳过短视频或无法读取的视频: $(basename "$video")"
            continue
        fi

        printf -v frame_path '%s/t_%06d.jpg' "$temp_dir" "$idx"
        if ffmpeg -y -ss "$((duration_int / 2))" -i "$video" \
            -vf "scale=320:180:force_original_aspect_ratio=decrease,pad=320:180:(ow-iw)/2:(oh-ih)/2:white" \
            -frames:v 1 -q:v 2 -loglevel error "$frame_path" && [ -s "$frame_path" ]; then
            successful_videos+=("$video")
            idx=$((idx + 1))
        else
            color_echo "31" "✗ 无法生成中间帧: $(basename "$video")"
        fi
    done

    count=${#successful_videos[@]}
    if (( count == 0 )); then
        color_echo "31" "✗ 没有可用于合并的缩略图"
        remove_temp_path "$temp_dir"
        return 1
    fi

    cols=$(awk -v n="$count" 'BEGIN {c=int(sqrt(n)); if (c*c<n) c++; print c}')
    rows=$(((count + cols - 1) / cols))
    montage="$THUMBS_DIR/combined_thumbnails.jpg"
    rm -f "$montage"
    final="$temp_dir/combined_with_info.jpg"
    echo "布局: ${cols}x${rows}"

    if ! ffmpeg -y -framerate 1 -start_number 0 -i "$temp_dir/t_%06d.jpg" \
        -vf "tile=${cols}x${rows}:nb_frames=${count}:padding=5:margin=5:color=white" \
        -frames:v 1 -q:v 2 -loglevel error "$temp_dir/montage.jpg" || \
        [ ! -s "$temp_dir/montage.jpg" ]; then
        color_echo "31" "✗ 合并缩略图失败"
        remove_temp_path "$temp_dir"
        return 1
    fi

    printf '视频数: %s | 目录: %s' "$count" "$(basename "$SRC_DIR")" > "$temp_dir/info.txt"
    info_file="$temp_dir/info.txt"
    if ensure_thumbnail_font; then
        cp "$THUMB_FONT_PATH" "$temp_dir/font.ttf"
        font_option="fontfile='$temp_dir/font.ttf':"
    fi
    filter="pad=iw:ih+60:0:60:white,drawtext=${font_option}textfile='$info_file':expansion=none:fontsize=26:fontcolor=black:x=10:y=15"

    if ! ffmpeg -y -i "$temp_dir/montage.jpg" -vf "$filter" \
        -frames:v 1 -q:v 2 -loglevel error "$final" || [ ! -s "$final" ]; then
        color_echo "31" "✗ 添加合并图信息栏失败"
        remove_temp_path "$temp_dir"
        return 1
    fi

    if ! mv "$final" "$montage"; then
        remove_temp_path "$temp_dir"
        return 1
    fi
    remove_temp_path "$temp_dir"

    for video in "${successful_videos[@]}"; do
        remove_thumbnail_marker "combined" "$video"
    done

    if (( count != total_videos )); then
        color_echo "31" "✗ 合并图已生成，但有 $((total_videos - count)) 个视频处理失败"
        return 1
    fi

    color_echo "32" "✓ 已生成自适应合并缩略图: $montage"
    return 0
}

# 生成详细缩略图
generate_detailed_thumbnails() {
    echo "开始生成详细缩略图..."
    show_separator
    create_thumbnail_markers "detailed" || return 1

    local current=0 failed=0 video filename relative_path output_path
    local progress_percent
    for video in "${video_files[@]}"; do
        current=$((current + 1))
        filename=$(basename "$video")
        progress_percent=$((current * 100 / total_videos))
        printf '[%d/%d] (%d%%) 正在生成: %s\n' \
            "$current" "$total_videos" "$progress_percent" "$filename"

        set_thumbnail_relative_path "$video"
        relative_path="$THUMB_RELATIVE_PATH"
        output_path="$THUMBS_DIR/detailed/${relative_path%.*}_4x4_thumb.jpg"
        if generate_single_video_thumbnail "$video" "$output_path"; then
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

    color_echo "32" "✓ 详细缩略图生成完毕"
    echo "共处理 $total_videos 个视频文件"
    echo "详细缩略图文件夹: $THUMBS_DIR/detailed"
    return 0
}
# 上传thumbs文件夹
upload_thumbs() {
    clear_screen
    echo "====== 上传缩略图文件夹 ======"

    analyze_source_path
    local thumbs_dir="${THUMBS_DIR}"
    if [ ! -d "$thumbs_dir" ]; then
        color_echo "31" "错误: 无法找到缩略图目录: $thumbs_dir"
        return 1
    fi
    if [ -d "$thumbs_dir/.pending" ] && \
        has_pending_thumbnail_markers "$thumbs_dir/.pending"; then
        color_echo "31" "错误: 检测到未删除的缩略图标识，生成流程尚未全部成功"
        echo "标识目录: $thumbs_dir/.pending"
        return 1
    fi
    if ! command -v curl &>/dev/null; then
        color_echo "31" "错误: curl未安装，无法上传文件"
        return 1
    fi
    if ! command -v 7z &>/dev/null; then
        color_echo "31" "错误: 7z未安装，无法压缩缩略图"
        return 1
    fi

    local folder_size=0 file_count=0 file_size file
    while IFS= read -r -d '' file; do
        file_size=$(get_file_size "$file") || continue
        folder_size=$((folder_size + file_size))
        file_count=$((file_count + 1))
    done < <(find "$thumbs_dir" -type f ! -path '*/.pending/*' -print0 2>/dev/null)

    if (( file_count == 0 )); then
        color_echo "31" "错误: 缩略图目录中没有可上传文件"
        return 1
    fi

    echo "thumbs文件夹统计:"
    echo "  文件数量: $file_count"
    awk -v size="$folder_size" 'BEGIN {printf "  总大小: %.1fMB\n", size / 1048576}'

    local temp_dir archive max_size=26214400 volume_size=25000000
    local actual_size upload_failed=0
    local -a upload_files=()
    temp_dir=$(mktemp -d) || return 1
    register_temp_path "$temp_dir" || return 1
    archive="$temp_dir/thumbs.7z"

    echo "正在压缩..."
    if ! (cd "$(dirname "$thumbs_dir")" && \
        7z a -t7z -m0=lzma2 -mx=9 "$archive" "$(basename "$thumbs_dir")" >/dev/null); then
        color_echo "31" "✗ 压缩失败"
        remove_temp_path "$temp_dir"
        return 1
    fi

    actual_size=$(get_file_size "$archive") || {
        remove_temp_path "$temp_dir"
        return 1
    }
    if (( actual_size > max_size )); then
        echo "压缩文件超过25MB，正在重新创建分卷..."
        rm -f "$archive"
        if ! (cd "$(dirname "$thumbs_dir")" && \
            7z a -t7z -m0=lzma2 -mx=9 -v${volume_size}b "$archive" \
            "$(basename "$thumbs_dir")" >/dev/null); then
            color_echo "31" "✗ 分卷压缩失败"
            remove_temp_path "$temp_dir"
            return 1
        fi
        while IFS= read -r -d '' file; do
            upload_files+=("$file")
        done < <(find "$temp_dir" -maxdepth 1 -type f -name 'thumbs.7z.*' -print0)
    else
        upload_files+=("$archive")
    fi

    if (( ${#upload_files[@]} == 0 )); then
        color_echo "31" "✗ 未找到压缩产物"
        remove_temp_path "$temp_dir"
        return 1
    fi

    local current=0
    for file in "${upload_files[@]}"; do
        current=$((current + 1))
        echo "正在上传 [$current/${#upload_files[@]}]: $(basename "$file")"
        upload_single_file "$file" || upload_failed=$((upload_failed + 1))
    done
    remove_temp_path "$temp_dir"

    show_separator
    if (( upload_failed > 0 )); then
        color_echo "31" "✗ 上传结束，失败 $upload_failed 个文件"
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
    
    # 检查是否已生成种子文件
    analyze_source_path
    local dir_name
    if [ "$SOURCE_KIND" = "file" ]; then
        dir_name="$SOURCE_STEM"
    else
        dir_name="$SOURCE_BASENAME"
    fi
    local torrent_file="$TORRENT_DIR/${dir_name}.torrent"
    
    if [ ! -f "$torrent_file" ]; then
        color_echo "31" "错误: 种子文件不存在，请先生成种子文件"
        echo "种子文件路径: $torrent_file"
        show_separator
        pause_and_continue
        return 1
    fi
    
    echo "正在上传种子文件: $(basename "$torrent_file")"
    upload_single_file "$torrent_file"
}

# 上传单个文件
upload_single_file() {
    local file_path="$1"
    local filename="${file_path##*/}"
    
    echo "正在上传: $filename"
    
    # 检查文件是否存在
    if [ ! -f "$file_path" ]; then
        color_echo "31" "✗ 文件不存在: $file_path"
        return 1
    fi
    
    # 检查文件大小
    local file_size
    if ! file_size=$(get_file_size "$file_path"); then
        color_echo "31" "✗ 无法读取文件大小: $file_path"
        return 1
    fi
    
    # 格式化文件大小显示
    local size_str=""
    if [ $file_size -gt 1073741824 ]; then
        local gb_size=$(awk "BEGIN {printf \"%.1f\", $file_size / 1073741824}")
        size_str="${gb_size}GB"
    else
        local mb_size=$(awk "BEGIN {printf \"%.1f\", $file_size / 1048576}")
        size_str="${mb_size}MB"
    fi
    
    echo "文件大小: $size_str"
    
    # 检查是否超过25MB
    local max_size=26214400
    if [ $file_size -gt $max_size ]; then
        color_echo "33" "⚠️ 警告: 文件超过25MB，可能上传失败"
        read -rp "是否继续上传？(y/n): " continue_upload
        if [[ ! "$continue_upload" =~ ^[Yy]$ ]]; then
            echo "取消上传"
            return 1
        fi
    fi
    
    # 执行上传
    echo "正在上传到暂存服务器..."
    local current_timestamp
    current_timestamp=$(date +%s)
    local safe_filename="${filename//./_}"
    local upload_result curl_status
    upload_result=$(curl --fail --silent --show-error \
        -Fc="@$file_path" -Fn="${current_timestamp}_${safe_filename}" -Fe=600 \
        https://pb.o1o.zip 2>&1)
    curl_status=$?

    if [ "$curl_status" -eq 0 ] && [ -n "$upload_result" ]; then
        # 尝试多种方法解析JSON响应获取url
        local url=""
        
        # 方法1: 使用grep和cut
        url=$(echo "$upload_result" | grep -o '"url":"[^"]*"' | cut -d'"' -f4)
        
        # 方法2: 如果方法1失败，使用sed
        if [ -z "$url" ]; then
            url=$(echo "$upload_result" | sed -n 's/.*"url":"\([^"]*\)".*/\1/p')
        fi
        
        # 方法3: 如果方法2失败，使用awk
        if [ -z "$url" ]; then
            url=$(echo "$upload_result" | awk -F'"' '/"url"/{print $4}')
        fi
        
        # 方法4: 如果方法3失败，使用更宽松的正则
        if [ -z "$url" ]; then
            url=$(echo "$upload_result" | grep -o 'https://[^"]*' | head -1)
        fi
        
        if [ -n "$url" ]; then
            color_echo "32" "✓ $filename 上传成功"
            echo "文件临时地址：$url"
            color_echo "31" "⚠️ 文件仅保存10分钟！请尽快下载！"
        else
            color_echo "31" "✗ 服务器响应中没有可用的URL"
            echo "服务器响应: $upload_result"
            return 1
        fi
    else
        color_echo "31" "✗ 上传失败"
        echo "curl错误代码: $curl_status"
        if [ -n "$upload_result" ]; then
            echo "服务器响应: $upload_result"
        fi
        return 1
    fi
}

# ========================================
# 其他功能
# ========================================

extract_script_version() {
    local script_file="$1"
    grep -o 'SCRIPT_VERSION="[^"]*"' "$script_file" 2>/dev/null | head -1 | cut -d'"' -f2
}

resolve_script_path() {
    local script_path="$0"
    if [ -f "$script_path" ]; then
        case "$script_path" in
            /*) printf '%s\n' "$script_path" ;;
            *) printf '%s/%s\n' "$PWD" "$script_path" ;;
        esac
    else
        printf '%s\n' "$SCRIPT_DIR/$(basename "$script_path")"
    fi
}

verify_remote_checksum() {
    local script_file="$1"
    local expected="${TRUSTED_UPDATE_SHA256:-}"
    local checksum_file checksum_line actual

    if [ -z "$expected" ] && [ -n "$GITHUB_SHA256_URL" ]; then
        checksum_file=$(mktemp) || return 1
        register_temp_path "$checksum_file" || return 1
        if download_file "$GITHUB_SHA256_URL" "$checksum_file"; then
            checksum_line=$(head -n 1 "$checksum_file")
            expected=$(printf '%s' "$checksum_line" | grep -Eo '[A-Fa-f0-9]{64}' | head -1)
        fi
        remove_temp_path "$checksum_file"
    fi

    [ -n "$expected" ] || return 2
    actual=$(calculate_sha256 "$script_file") || return 1
    if [ "${actual,,}" = "${expected,,}" ]; then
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
    
    # 检查网络连接
    if ! command -v curl &>/dev/null && ! command -v wget &>/dev/null; then
        color_echo "31" "错误: 未安装curl或wget，无法检查更新"
        echo "请安装网络工具后重试"
        return 1
    fi
    
    # 下载远程脚本文件
    local temp_file
    temp_file=$(mktemp) || return 1
    register_temp_path "$temp_file" || return 1
    local download_success=false
    
    echo "正在通过HTTPS下载远程脚本..."
    if download_file "$GITHUB_RAW_URL" "$temp_file"; then
        download_success=true
    fi
    
    if [ "$download_success" = false ]; then
        color_echo "31" "错误: 无法下载远程脚本文件"
        echo "请检查网络连接或稍后重试"
        remove_temp_path "$temp_file"
        return 1
    fi
    
    # 检查下载的文件是否有效
    if [ ! -s "$temp_file" ]; then
        color_echo "31" "错误: 下载的文件为空"
        remove_temp_path "$temp_file"
        return 1
    fi

    if ! bash -n "$temp_file"; then
        color_echo "31" "错误: 远程脚本未通过Bash语法校验，拒绝更新"
        remove_temp_path "$temp_file"
        return 1
    fi
    
    # 提取远程版本号
    local remote_version=""
    remote_version=$(extract_script_version "$temp_file")
    
    if [ -z "$remote_version" ]; then
        color_echo "31" "错误: 无法从远程脚本中提取版本号"
        echo "请手动访问 $GITHUB_REPO_URL 检查更新"
        remove_temp_path "$temp_file"
        return 1
    fi
    
    echo "远程版本: $remote_version"
    echo "=========================================="

    local update_verified=0 checksum_status
    verify_remote_checksum "$temp_file"
    checksum_status=$?
    if [ "$checksum_status" -eq 0 ]; then
        update_verified=1
        color_echo "32" "✓ 远程脚本SHA-256校验通过"
    elif [ "$checksum_status" -eq 1 ]; then
        color_echo "31" "✗ 远程脚本SHA-256校验失败，禁止自动更新"
    else
        color_echo "33" "⚠️ 未提供远程SHA-256，更新前需要用户明确确认"
    fi
    
    # 比较版本号
    if [ "$remote_version" = "$SCRIPT_VERSION" ]; then
        color_echo "32" "✓ 当前已是最新版本"
        echo "您的脚本版本 $SCRIPT_VERSION 是最新的"
        show_separator
        pause_and_continue
    elif [ "$(printf '%s\n%s\n' "$SCRIPT_VERSION" "$remote_version" | sort -V | tail -n 1)" = "$remote_version" ]; then
        color_echo "33" "⚠️ 发现新版本可用"
        echo "当前版本: $SCRIPT_VERSION"
        echo "最新版本: $remote_version"
        echo ""
        echo "更新选项:"
        echo "1. 在线更新脚本（校验通过后直接更新）"
        echo "2. 手动下载新版本"
        echo "3. 查看更新日志"
        echo "0. 取消更新"
        show_separator
        read -rp "请选择操作: " update_choice
        case $update_choice in
            1)
                if [ "$update_verified" = "1" ]; then
                    echo "正在在线更新脚本..."
                    update_script "$temp_file"
                elif [ "$checksum_status" -eq 2 ]; then
                    color_echo "33" "远程脚本未提供可验证的SHA-256。"
                    read -rp "仍要在备份后覆盖当前脚本吗？(y/n): " unsafe_update
                    if [[ "$unsafe_update" =~ ^[Yy]$ ]]; then
                        update_script "$temp_file"
                    else
                        echo "已取消更新"
                        pause_and_continue
                    fi
                else
                    color_echo "31" "无法自动更新：远程脚本哈希校验失败"
                    pause_and_continue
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
                ;;
        esac
    else
        color_echo "33" "⚠️ 远程版本早于当前版本，不执行降级"
        echo "当前版本: $SCRIPT_VERSION"
        echo "远程版本: $remote_version"
        show_separator
        pause_and_continue
    fi
    
    # 清理临时文件
    remove_temp_path "$temp_file"
}

# 自动更新脚本
update_script() {
    local temp_file="$1"
    local script_path
    script_path=$(resolve_script_path)
    
    echo "正在备份当前脚本..."
    local backup_path="${script_path}.backup.$(date +%Y%m%d_%H%M%S)"
    
    if [ ! -f "$script_path" ]; then
        color_echo "31" "✗ 无法定位当前脚本文件: $script_path"
        return 1
    fi
    if cp -p -- "$script_path" "$backup_path" 2>/dev/null; then
        color_echo "32" "✓ 备份已创建: $backup_path"
    else
        color_echo "31" "✗ 无法创建备份，已取消更新"
        return 1
    fi
    
    echo "正在更新脚本..."
    if cp -- "$temp_file" "$script_path" 2>/dev/null; then
        # 设置执行权限
        chmod +x "$script_path" 2>/dev/null
        
        color_echo "32" "✓ 脚本更新成功！"
        echo "新版本已安装到: $script_path"
        echo ""
        echo "请重新运行脚本以使用新版本"
        echo "如需恢复旧版本，请使用备份文件: $backup_path"
        
        # 询问是否立即重启脚本
        read -rp "是否立即重启脚本？(y/n): " restart_choice
        if [[ "$restart_choice" =~ ^[Yy]$ ]]; then
            echo "正在重启脚本..."
            exec "$script_path" "${ORIGINAL_ARGS[@]}"
        else
            echo "请手动重新运行脚本"
            exit 0
        fi
    else
        color_echo "31" "✗ 脚本更新失败"
        echo "请检查文件权限或手动下载更新"
        echo "备份文件位置: $backup_path"
    fi
}

# 显示版本信息
show_version_info() {
    clear_screen
    echo "====== 版本信息 ======"
    echo "脚本名称: Seeder Improved"
    echo "当前版本: $SCRIPT_VERSION"
    echo "脚本路径: $0"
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
    while [[ $# -gt 0 ]]; do
        case $1 in
            -d|--dir)
                [ $# -ge 2 ] || { echo "错误: $1 缺少路径参数"; return 1; }
                SRC_DIR="$2"
                shift 2
                ;;
            -t|--torrent-dir)
                [ $# -ge 2 ] || { echo "错误: $1 缺少目录参数"; return 1; }
                TORRENT_DIR="$2"
                shift 2
                ;;
            -a|--announce)
                [ $# -ge 2 ] || { echo "错误: $1 缺少Tracker参数"; return 1; }
                TRACKER_URL="$2"
                shift 2
                ;;
            -l|--piece-length)
                [ $# -ge 2 ] || { echo "错误: $1 缺少分片大小参数"; return 1; }
                [[ "$2" =~ ^[0-9]+$ ]] && (( $2 >= 14 && $2 <= 30 )) || {
                    echo "错误: 分片大小指数必须是14到30之间的整数"
                    return 1
                }
                PIECE_SIZE="$2"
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
                show_version_info
                exit 0
                ;;
            -h|--help)
                show_help
                exit 0
                ;;
            *)
                echo "未知参数: $1"
                show_help
                exit 1
                ;;
        esac
    done
    
    build_mktorrent_args
}

# 显示帮助信息
show_help() {
    clear_screen
    echo "====== Seeder Improved - 帮助信息 ======"
    echo ""
    echo "用法: $0 [选项]"
    echo ""
    echo "选项:"
    echo "  -d, --dir PATH             设置源文件或源目录"
    echo "  -t, --torrent-dir DIR      设置种子文件存放目录"
    echo "  -a, --announce URL         设置Tracker地址"
    echo "  -l, --piece-length SIZE    手动设置分片大小指数（14-30；省略时自动优化）"
    echo "                              自动模式目标约2万片，范围256KiB-64MiB"
    echo "  -p, --private              设置为私人种子（默认）"
    echo "  -P, --public               设置为公开种子"
    echo "  --progress                 开启进度显示"
    echo "  --no-progress              关闭进度显示"
    echo "  --generate-torrent         仅生成种子文件"
    echo "  --generate-thumbnails      仅生成缩略图"
    echo "  --upload-thumbs            仅上传thumbs文件夹"
    echo "  --upload-torrent           仅上传种子文件"
    echo "  --update                   检查 GitHub 最新版本并在线更新"
    echo "  -v, --version              显示版本信息"
    echo "  -h, --help                 显示此帮助信息"
    echo ""
    echo "示例:"
    echo "  $0 -d /path/to/videos -a http://tracker.example.com/announce"
    echo "  $0 --dir /videos --announce http://tracker.example.com/announce --private --progress"
    echo "  $0 --generate-torrent"
    echo ""
    show_separator
    pause_and_continue
}

main() {
    trap cleanup_temp_paths EXIT
    trap 'exit 130' INT TERM

    # 主流程：先解析参数，帮助和版本命令不会触发依赖检查。
    check_color_support
    load_config_cache
    parse_arguments "$@" || exit 1
    save_config_cache
    if [ "$UPDATE_ONLY" = "1" ]; then
        check_update
        exit $?
    fi
    detect_os
    check_dependencies

    # 显示启动信息
    clear_screen
    echo "====== Seeder Improved v$SCRIPT_VERSION ======"
    echo "欢迎使用 PT 做种工具！"
    echo "输入 --help 查看帮助信息"
    echo ""

    # 如果指定了特定操作，直接执行
    if [ "$GENERATE_TORRENT_ONLY" = "1" ]; then
        echo "直接生成种子文件..."
        generate_torrent
        exit $?
    elif [ "$GENERATE_THUMBNAILS_ONLY" = "1" ]; then
        echo "直接生成缩略图..."
        generate_thumbnails
        exit $?
    elif [ "$UPLOAD_THUMBS_ONLY" = "1" ]; then
        echo "直接上传thumbs文件夹..."
        upload_thumbs
        exit $?
    elif [ "$UPLOAD_TORRENT_ONLY" = "1" ]; then
        echo "直接上传种子文件..."
        upload_torrent
        exit $?
    fi

    # 否则显示菜单
    main_menu
}

if [[ "${BASH_SOURCE[0]}" == "$0" ]]; then
    main "$@"
fi
