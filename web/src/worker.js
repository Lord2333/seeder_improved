import {
  buildBootstrapScript,
  DEFAULT_SHORT_DOMAIN,
  DEFAULT_UPSTREAM_RAW_URL,
} from './bootstrap.js';

const CLI_UA_PATTERNS = [
  'curl/',
  'wget/',
  'httpie/',
  'fetch/',
  'libfetch/',
  'libcurl',
  'powershell',
  'windows-powershell',
  'invoke-webrequest',
  'aria2/',
  'xh/',
  'busybox',
];

const WORKER_ROUTES = new Set(['/', '/sh', '/seeder_improved.sh', '/api/stats']);

const INCREMENT_SQL =
  "INSERT INTO stats (key, count) VALUES ('cli_launches', 1) ON CONFLICT(key) DO UPDATE SET count = count + 1";
const SELECT_STATS_SQL = "SELECT count FROM stats WHERE key = 'cli_launches'";

export function isCliRequest(request) {
  const url = new URL(request.url);
  if (url.searchParams.get('sh') === '1' || url.searchParams.get('raw') === '1') {
    return true;
  }

  const ua = (request.headers.get('user-agent') || '').toLowerCase();
  if (!ua) {
    return false;
  }

  const accept = (request.headers.get('accept') || '').toLowerCase();
  if (ua.includes('mozilla/') && accept.includes('text/html')) {
    return false;
  }

  return CLI_UA_PATTERNS.some((token) => ua.includes(token));
}

async function incrementLaunchCount(env) {
  if (!env?.DB || typeof env.DB.prepare !== 'function') {
    return;
  }
  try {
    await env.DB.prepare(INCREMENT_SQL).run();
  } catch {
    // D1 errors must never block or fail CLI script delivery.
  }
}

function scheduleLaunchIncrement(env, ctx) {
  const task = incrementLaunchCount(env);
  if (ctx && typeof ctx.waitUntil === 'function') {
    ctx.waitUntil(task);
  }
}

function buildBootstrapResponse(method, env, { includeVary = false } = {}) {
  const script = buildBootstrapScript({
    shortDomain: env?.SHORT_DOMAIN || DEFAULT_SHORT_DOMAIN,
    upstreamRawUrl: env?.UPSTREAM_RAW_URL || DEFAULT_UPSTREAM_RAW_URL,
  });

  const headers = {
    'Content-Type': 'text/x-shellscript; charset=utf-8',
    'Cache-Control': 'no-store',
    'X-Content-Type-Options': 'nosniff',
  };
  if (includeVary) {
    headers.Vary = 'User-Agent, Accept';
  }

  return new Response(method === 'HEAD' ? null : script, {
    status: 200,
    headers,
  });
}

async function handleScriptProxy(method, env) {
  const upstreamUrl = env?.UPSTREAM_RAW_URL || DEFAULT_UPSTREAM_RAW_URL;
  let upstreamResp;
  try {
    upstreamResp = await fetch(upstreamUrl, {
      method: 'GET',
      headers: {
        'User-Agent': 'SeederImproved-Worker/1.0',
      },
      cf: {
        cacheTtl: 300,
        cacheEverything: true,
      },
    });
  } catch {
    return new Response('Upstream script fetch failed\n', {
      status: 502,
      headers: {
        'Content-Type': 'text/plain; charset=utf-8',
        'Cache-Control': 'no-store',
      },
    });
  }

  if (!upstreamResp.ok) {
    try {
      await upstreamResp.body?.cancel?.();
    } catch {
      // Ignore stream cancellation errors.
    }
    return new Response('Upstream script unavailable\n', {
      status: 502,
      headers: {
        'Content-Type': 'text/plain; charset=utf-8',
        'Cache-Control': 'no-store',
      },
    });
  }

  if (method === 'HEAD') {
    try {
      await upstreamResp.body?.cancel?.();
    } catch {
      // Ignore stream cancellation errors.
    }
  }

  return new Response(method === 'HEAD' ? null : upstreamResp.body, {
    status: 200,
    headers: {
      'Content-Type': 'text/x-shellscript; charset=utf-8',
      'Cache-Control': 'public, max-age=300',
      'X-Content-Type-Options': 'nosniff',
      'X-Seeder-Upstream': 'github',
    },
  });
}

async function handleStats(method, env) {
  let launches = null;
  if (env?.DB && typeof env.DB.prepare === 'function') {
    try {
      const row = await env.DB.prepare(SELECT_STATS_SQL).first();
      const raw = row && typeof row === 'object' ? row.count : row;
      if (typeof raw === 'number' && Number.isFinite(raw)) {
        launches = raw;
      } else if (typeof raw === 'string' && /^\d+$/.test(raw)) {
        launches = Number(raw);
      }
    } catch {
      launches = null;
    }
  }

  const payload = JSON.stringify({ launches });
  return new Response(method === 'HEAD' ? null : payload, {
    status: 200,
    headers: {
      'Content-Type': 'application/json; charset=utf-8',
      'Cache-Control': 'public, max-age=30',
      'X-Content-Type-Options': 'nosniff',
    },
  });
}

async function serveAsset(request, env, { includeVary = false } = {}) {
  if (!env?.ASSETS || typeof env.ASSETS.fetch !== 'function') {
    return new Response('Not Found\n', {
      status: 404,
      headers: { 'Content-Type': 'text/plain; charset=utf-8' },
    });
  }

  const assetResp = await env.ASSETS.fetch(request);
  if (!includeVary) {
    return assetResp;
  }

  const headers = new Headers(assetResp.headers);
  const existingVary = headers.get('vary');
  if (!existingVary) {
    headers.set('Vary', 'User-Agent, Accept');
  } else {
    const tokens = new Set(existingVary.split(',').map((item) => item.trim()).filter(Boolean));
    tokens.add('User-Agent');
    tokens.add('Accept');
    headers.set('Vary', Array.from(tokens).join(', '));
  }

  return new Response(assetResp.body, {
    status: assetResp.status,
    statusText: assetResp.statusText,
    headers,
  });
}

export default {
  async fetch(request, env, ctx) {
    const url = new URL(request.url);
    const { pathname } = url;
    const method = (request.method || 'GET').toUpperCase();

    if (WORKER_ROUTES.has(pathname) && method !== 'GET' && method !== 'HEAD') {
      return new Response('Method Not Allowed\n', {
        status: 405,
        headers: {
          Allow: 'GET, HEAD',
          'Content-Type': 'text/plain; charset=utf-8',
          'Cache-Control': 'no-store',
        },
      });
    }

    if (pathname === '/') {
      if (isCliRequest(request)) {
        if (method === 'GET') {
          scheduleLaunchIncrement(env, ctx);
        }
        return buildBootstrapResponse(method, env, { includeVary: true });
      }
      return serveAsset(request, env, { includeVary: true });
    }

    if (pathname === '/sh') {
      if (method === 'GET') {
        scheduleLaunchIncrement(env, ctx);
      }
      return buildBootstrapResponse(method, env);
    }

    if (pathname === '/seeder_improved.sh') {
      return handleScriptProxy(method, env);
    }

    if (pathname === '/api/stats') {
      return handleStats(method, env);
    }

    return serveAsset(request, env);
  },
};
