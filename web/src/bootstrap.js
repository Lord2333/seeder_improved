export const DEFAULT_SHORT_DOMAIN = 'si.j8.pics';
export const DEFAULT_UPSTREAM_RAW_URL =
  'https://raw.githubusercontent.com/Lord2333/seeder_improved/main/seeder_improved.sh';

function escapeSingleQuotedShell(value) {
  return String(value).replace(/'/g, "'\\''");
}

function normalizeShortDomain(rawDomain) {
  const cleaned = String(rawDomain || '')
    .trim()
    .replace(/^https?:\/\//i, '')
    .replace(/\/+$/, '');
  return cleaned || DEFAULT_SHORT_DOMAIN;
}

export function buildBootstrapScript({
  shortDomain = DEFAULT_SHORT_DOMAIN,
  upstreamRawUrl = DEFAULT_UPSTREAM_RAW_URL,
} = {}) {
  const domain = normalizeShortDomain(shortDomain);
  const upstream = String(upstreamRawUrl || '').trim() || DEFAULT_UPSTREAM_RAW_URL;
  const origin = `https://${domain}`;
  const primary = `${origin}/seeder_improved.sh`;

  const primaryEscaped = escapeSingleQuotedShell(primary);
  const fallbackEscaped = escapeSingleQuotedShell(upstream);
  const originEscaped = escapeSingleQuotedShell(origin);

  return `#!/usr/bin/env bash
{
set -o pipefail

if ! command -v curl >/dev/null 2>&1 && ! command -v wget >/dev/null 2>&1; then
    printf 'SeederImproved: 未检测到 curl 或 wget，请先安装其中之一后重试。\\n' >&2
    exit 1
fi

default_primary='${primaryEscaped}'
default_fallback='${fallbackEscaped}'
primary_url="\${SEEDER_BOOTSTRAP_PRIMARY_URL:-\$default_primary}"
fallback_url="\${SEEDER_BOOTSTRAP_FALLBACK_URL:-\$default_fallback}"
launch_origin='${originEscaped}'

tmp_dir=\$(mktemp -d "\${TMPDIR:-/tmp}/seeder_run.XXXXXX") || {
    printf 'SeederImproved: 无法创建临时目录。\\n' >&2
    exit 1
}
trap 'rm -rf -- "\$tmp_dir"' EXIT HUP INT TERM
tmp_script="\$tmp_dir/seeder_improved.sh"

fetch_script() {
    local url="\$1" dest="\$2"
    rm -f -- "\$dest"
    if command -v curl >/dev/null 2>&1; then
        curl -fsSL --connect-timeout 15 --max-time 60 "\$url" -o "\$dest" 2>/dev/null || return 1
    else
        wget -q -T 30 -O "\$dest" "\$url" 2>/dev/null || return 1
    fi
    [ -s "\$dest" ] && bash -n "\$dest" >/dev/null 2>&1
}

if ! fetch_script "\$primary_url" "\$tmp_script"; then
    if [ -z "\$fallback_url" ] || [ "\$fallback_url" = "\$primary_url" ] || ! fetch_script "\$fallback_url" "\$tmp_script"; then
        printf 'SeederImproved: 下载主脚本失败，请检查网络连接后重试。\\n' >&2
        exit 1
    fi
fi

chmod 700 "\$tmp_script" 2>/dev/null || true

if [ "\$#" -gt 0 ]; then
    SEEDER_EPHEMERAL_LAUNCH=1 SEEDER_LAUNCH_ORIGIN="\$launch_origin" SEEDER_EPHEMERAL_TMPDIR="\$tmp_dir" bash "\$tmp_script" "\$@"
    rc=\$?
elif [ ! -t 0 ] && [ -r /dev/tty ] && [ -w /dev/tty ] && (: </dev/tty) 2>/dev/null; then
    SEEDER_EPHEMERAL_LAUNCH=1 SEEDER_LAUNCH_ORIGIN="\$launch_origin" SEEDER_EPHEMERAL_TMPDIR="\$tmp_dir" bash "\$tmp_script" </dev/tty
    rc=\$?
else
    SEEDER_EPHEMERAL_LAUNCH=1 SEEDER_LAUNCH_ORIGIN="\$launch_origin" SEEDER_EPHEMERAL_TMPDIR="\$tmp_dir" bash "\$tmp_script"
    rc=\$?
fi

exit "\$rc"
}
`;
}
