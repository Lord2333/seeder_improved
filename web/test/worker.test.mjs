import test from 'node:test';
import assert from 'node:assert/strict';

import worker, { isCliRequest } from '../src/worker.js';
import { buildBootstrapScript } from '../src/bootstrap.js';

function createMockDb({ initialCount = 0, throwOnRun = false, throwOnFirst = false, throwOnPrepare = false } = {}) {
  let count = initialCount;
  let incrementCalls = 0;

  return {
    get count() {
      return count;
    },
    get incrementCalls() {
      return incrementCalls;
    },
    prepare(sql) {
      if (throwOnPrepare) {
        throw new Error('D1 prepare failed');
      }
      const normalized = sql.replace(/\s+/g, ' ').trim().toLowerCase();
      return {
        async run() {
          if (throwOnRun) {
            throw new Error('D1 run failed');
          }
          if (normalized.startsWith('insert into stats') && normalized.includes("'cli_launches'")) {
            count += 1;
            incrementCalls += 1;
          }
          return { success: true };
        },
        async first() {
          if (throwOnFirst) {
            throw new Error('D1 first failed');
          }
          if (normalized.startsWith('select count from stats')) {
            return { count };
          }
          return null;
        },
      };
    },
  };
}

function createMockAssets() {
  const calls = [];
  return {
    calls,
    async fetch(request) {
      calls.push(new URL(request.url).pathname);
      const pathname = new URL(request.url).pathname;
      if (pathname === '/' || pathname === '/index.html') {
        return new Response('<!doctype html><html><body>SeederImproved</body></html>', {
          status: 200,
          headers: { 'Content-Type': 'text/html; charset=utf-8' },
        });
      }
      if (pathname === '/assets/logo-full.png') {
        return new Response('PNGDATA', {
          status: 200,
          headers: { 'Content-Type': 'image/png' },
        });
      }
      return new Response('Not Found', { status: 404 });
    },
  };
}

function createMockCtx() {
  const pending = [];
  return {
    waitUntil(promise) {
      pending.push(Promise.resolve(promise));
    },
    async flush() {
      await Promise.all(pending);
    },
  };
}

function createEnv(overrides = {}) {
  return {
    SHORT_DOMAIN: 'si.j8.pics',
    UPSTREAM_RAW_URL: 'https://raw.githubusercontent.com/Lord2333/seeder_improved/main/seeder_improved.sh',
    REPO_URL: 'https://github.com/Lord2333/seeder_improved',
    DB: createMockDb(),
    ASSETS: createMockAssets(),
    ...overrides,
  };
}

test('isCliRequest classifies CLI, browser, empty UA, and query overrides accurately', () => {
  const cliAgents = [
    'curl/8.5.0',
    'Wget/1.21.4 (linux-gnu)',
    'HTTPie/3.2.2',
    'fetch/1.0',
    'libfetch/2.0',
    'my-tool libcurl/8.4.0',
    'PowerShell/7.4.1',
    'Mozilla/5.0 (Windows NT; Windows NT 10.0; en-US) WindowsPowerShell/5.1.19041.3031',
    'Invoke-WebRequest',
    'aria2/1.37.0',
    'xh/0.20.1',
    'BusyBox v1.36.1',
  ];

  for (const ua of cliAgents) {
    assert.equal(
      isCliRequest(new Request('https://si.j8.pics/', { headers: { 'User-Agent': ua } })),
      true,
      `Expected CLI for UA=${ua}`,
    );
  }

  // curl sending Accept: text/html must still route to CLI script
  assert.equal(
    isCliRequest(
      new Request('https://si.j8.pics/', {
        headers: { 'User-Agent': 'curl/8.5.0', Accept: 'text/html' },
      }),
    ),
    true,
  );

  // Browser UA + Accept: text/html routes to HTML
  assert.equal(
    isCliRequest(
      new Request('https://si.j8.pics/', {
        headers: {
          'User-Agent': 'Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36 Chrome/128.0.0.0',
          Accept: 'text/html,application/xhtml+xml',
        },
      }),
    ),
    false,
  );

  // Browser UA with explicit ?sh=1 or ?raw=1 forces script branch
  assert.equal(
    isCliRequest(
      new Request('https://si.j8.pics/?sh=1', {
        headers: { 'User-Agent': 'Mozilla/5.0 Chrome/128.0', Accept: 'text/html' },
      }),
    ),
    true,
  );
  assert.equal(
    isCliRequest(
      new Request('https://si.j8.pics/?raw=1', {
        headers: { 'User-Agent': 'Mozilla/5.0 Chrome/128.0', Accept: 'text/html' },
      }),
    ),
    true,
  );

  // ?sh=0 does not force CLI
  assert.equal(
    isCliRequest(
      new Request('https://si.j8.pics/?sh=0', {
        headers: { 'User-Agent': 'Mozilla/5.0 Chrome/128.0', Accept: 'text/html' },
      }),
    ),
    false,
  );

  // Empty or missing UA defaults safely to browser HTML
  assert.equal(isCliRequest(new Request('https://si.j8.pics/')), false);
  assert.equal(isCliRequest(new Request('https://si.j8.pics/', { headers: { 'User-Agent': '' } })), false);
  assert.equal(isCliRequest(new Request('https://si.j8.pics/?sh=1', { headers: { 'User-Agent': '' } })), true);
});

test('GET / from CLI UA returns bootstrap script and increments D1 counter via waitUntil', async () => {
  const env = createEnv();
  const ctx = createMockCtx();

  const res = await worker.fetch(
    new Request('https://si.j8.pics/', { headers: { 'User-Agent': 'curl/8.5.0', Accept: 'text/html' } }),
    env,
    ctx,
  );
  await ctx.flush();

  assert.equal(res.status, 200);
  assert.equal(res.headers.get('content-type'), 'text/x-shellscript; charset=utf-8');
  assert.equal(res.headers.get('cache-control'), 'no-store');
  const body = await res.text();
  assert.match(body, /^#!\/usr\/bin\/env bash\n/);
  assert.match(body, /SEEDER_EPHEMERAL_LAUNCH=1/);
  assert.match(body, /SEEDER_EPHEMERAL_TMPDIR="\$tmp_dir"/);
  assert.match(body, /https:\/\/si\.j8\.pics\/seeder_improved\.sh/);
  assert.equal(env.DB.count, 1);
  assert.equal(env.ASSETS.calls.length, 0);
});

test('GET / from browser or empty UA delegates to ASSETS without incrementing counter', async () => {
  const env = createEnv();
  const ctx = createMockCtx();

  const resBrowser = await worker.fetch(
    new Request('https://si.j8.pics/', {
      headers: { 'User-Agent': 'Mozilla/5.0 Firefox/130.0', Accept: 'text/html' },
    }),
    env,
    ctx,
  );
  const resEmpty = await worker.fetch(new Request('https://si.j8.pics/'), env, ctx);
  await ctx.flush();

  assert.equal(resBrowser.status, 200);
  assert.match(await resBrowser.text(), /SeederImproved/);
  assert.equal(resEmpty.status, 200);
  assert.equal(env.DB.count, 0);
  assert.deepEqual(env.ASSETS.calls, ['/', '/']);
});

test('GET /?sh=1 and GET /sh always return bootstrap script and increment counter', async () => {
  const env = createEnv();
  const ctx = createMockCtx();

  const resQuery = await worker.fetch(
    new Request('https://si.j8.pics/?sh=1', {
      headers: { 'User-Agent': 'Mozilla/5.0 Chrome/128.0', Accept: 'text/html' },
    }),
    env,
    ctx,
  );
  const resSh = await worker.fetch(
    new Request('https://si.j8.pics/sh', {
      headers: { 'User-Agent': 'Mozilla/5.0 Chrome/128.0', Accept: 'text/html' },
    }),
    env,
    ctx,
  );
  await ctx.flush();

  assert.equal(resQuery.status, 200);
  assert.equal(resQuery.headers.get('content-type'), 'text/x-shellscript; charset=utf-8');
  assert.equal(resSh.status, 200);
  assert.equal(resSh.headers.get('content-type'), 'text/x-shellscript; charset=utf-8');
  assert.equal(env.DB.count, 2);
});

test('HEAD / (CLI & browser), HEAD /sh, and HEAD /api/stats return 200 without incrementing counter', async () => {
  const env = createEnv({ DB: createMockDb({ initialCount: 7 }) });
  const ctx = createMockCtx();

  const resRootCli = await worker.fetch(
    new Request('https://si.j8.pics/', { method: 'HEAD', headers: { 'User-Agent': 'curl/8.5.0' } }),
    env,
    ctx,
  );
  const resRootBrowser = await worker.fetch(
    new Request('https://si.j8.pics/', {
      method: 'HEAD',
      headers: { 'User-Agent': 'Mozilla/5.0 Chrome/128.0', Accept: 'text/html' },
    }),
    env,
    ctx,
  );
  const resSh = await worker.fetch(new Request('https://si.j8.pics/sh', { method: 'HEAD' }), env, ctx);
  const resStats = await worker.fetch(new Request('https://si.j8.pics/api/stats', { method: 'HEAD' }), env, ctx);
  await ctx.flush();

  assert.equal(resRootCli.status, 200);
  assert.equal(resRootCli.headers.get('content-type'), 'text/x-shellscript; charset=utf-8');
  assert.equal(await resRootCli.text(), '');
  assert.equal(resRootBrowser.status, 200);
  assert.equal(resSh.status, 200);
  assert.equal(await resSh.text(), '');
  assert.equal(resStats.status, 200);
  assert.equal(resStats.headers.get('cache-control'), 'public, max-age=30');
  assert.equal(await resStats.text(), '');
  assert.equal(env.DB.count, 7);
  assert.equal(env.DB.incrementCalls, 0);
});

test('Non-GET/HEAD requests on Worker routes return 405 with Allow: GET, HEAD', async () => {
  const env = createEnv();
  const ctx = createMockCtx();

  for (const [method, path] of [
    ['POST', '/'],
    ['PUT', '/sh'],
    ['DELETE', '/seeder_improved.sh'],
    ['PATCH', '/api/stats'],
  ]) {
    const res = await worker.fetch(
      new Request(`https://si.j8.pics${path}`, { method, headers: { 'User-Agent': 'curl/8.5.0' } }),
      env,
      ctx,
    );
    assert.equal(res.status, 405, `Expected 405 for ${method} ${path}`);
    assert.equal(res.headers.get('allow'), 'GET, HEAD');
  }
  await ctx.flush();
  assert.equal(env.DB.count, 0);
});

test('GET /api/stats returns cached count and gracefully degrades to launches: null on D1 errors', async () => {
  const env = createEnv({ DB: createMockDb({ initialCount: 1234 }) });
  const ctx = createMockCtx();

  const okRes = await worker.fetch(new Request('https://si.j8.pics/api/stats'), env, ctx);
  assert.equal(okRes.status, 200);
  assert.equal(okRes.headers.get('cache-control'), 'public, max-age=30');
  assert.deepEqual(await okRes.json(), { launches: 1234 });
  assert.equal(env.DB.incrementCalls, 0);

  const missingDbRes = await worker.fetch(
    new Request('https://si.j8.pics/api/stats'),
    createEnv({ DB: undefined }),
    ctx,
  );
  assert.equal(missingDbRes.status, 200);
  assert.deepEqual(await missingDbRes.json(), { launches: null });

  const errorDbRes = await worker.fetch(
    new Request('https://si.j8.pics/api/stats'),
    createEnv({ DB: createMockDb({ throwOnFirst: true }) }),
    ctx,
  );
  assert.equal(errorDbRes.status, 200);
  assert.deepEqual(await errorDbRes.json(), { launches: null });
});

test('CLI bootstrap delivery succeeds even when D1 is missing or throws', async () => {
  for (const db of [undefined, createMockDb({ throwOnRun: true }), createMockDb({ throwOnPrepare: true })]) {
    const env = createEnv({ DB: db });
    const ctx = createMockCtx();
    const res = await worker.fetch(
      new Request('https://si.j8.pics/', { headers: { 'User-Agent': 'Wget/1.21' } }),
      env,
      ctx,
    );
    await ctx.flush();
    assert.equal(res.status, 200);
    assert.match(await res.text(), /SEEDER_EPHEMERAL_LAUNCH=1/);
  }
});

test('GET /seeder_improved.sh edge-caches upstream proxy for 300s without incrementing counter', async () => {
  const env = createEnv();
  const ctx = createMockCtx();
  const origFetch = globalThis.fetch;
  let capturedUrl = null;
  let capturedInit = null;

  try {
    globalThis.fetch = async (url, init) => {
      capturedUrl = url;
      capturedInit = init;
      return new Response('#!/usr/bin/env bash\necho ok\n', { status: 200 });
    };

    const res = await worker.fetch(
      new Request('https://si.j8.pics/seeder_improved.sh', { headers: { 'User-Agent': 'curl/8.5.0' } }),
      env,
      ctx,
    );
    await ctx.flush();

    assert.equal(res.status, 200);
    assert.equal(res.headers.get('content-type'), 'text/x-shellscript; charset=utf-8');
    assert.equal(res.headers.get('cache-control'), 'public, max-age=300');
    assert.equal(res.headers.get('x-seeder-upstream'), 'github');
    assert.equal(capturedUrl, env.UPSTREAM_RAW_URL);
    assert.deepEqual(capturedInit?.cf, { cacheTtl: 300, cacheEverything: true });
    assert.match(await res.text(), /echo ok/);
    assert.equal(env.DB.count, 0);

    // Upstream HTTP failure and network throw both map to 502 with no-store
    globalThis.fetch = async () => new Response('upstream fail', { status: 503 });
    const failRes = await worker.fetch(new Request('https://si.j8.pics/seeder_improved.sh'), env, ctx);
    assert.equal(failRes.status, 502);
    assert.equal(failRes.headers.get('cache-control'), 'no-store');

    globalThis.fetch = async () => {
      throw new Error('network timeout');
    };
    const errRes = await worker.fetch(new Request('https://si.j8.pics/seeder_improved.sh'), env, ctx);
    assert.equal(errRes.status, 502);
    assert.equal(errRes.headers.get('cache-control'), 'no-store');

    // HEAD /seeder_improved.sh returns 200 with empty body and no increment
    globalThis.fetch = async () => new Response('#!/usr/bin/env bash\necho ok\n', { status: 200 });
    const headRes = await worker.fetch(
      new Request('https://si.j8.pics/seeder_improved.sh', { method: 'HEAD' }),
      env,
      ctx,
    );
    assert.equal(headRes.status, 200);
    assert.equal(headRes.headers.get('x-seeder-upstream'), 'github');
    assert.equal(await headRes.text(), '');
    assert.equal(env.DB.count, 0);
  } finally {
    globalThis.fetch = origFetch;
  }
});

test('Other asset paths delegate to env.ASSETS without incrementing counter', async () => {
  const env = createEnv();
  const ctx = createMockCtx();
  const res = await worker.fetch(new Request('https://si.j8.pics/assets/logo-full.png'), env, ctx);
  await ctx.flush();

  assert.equal(res.status, 200);
  assert.equal(res.headers.get('content-type'), 'image/png');
  assert.deepEqual(env.ASSETS.calls, ['/assets/logo-full.png']);
  assert.equal(env.DB.count, 0);
});

test('buildBootstrapScript normalizes shortDomain, forwards SEEDER_EPHEMERAL_TMPDIR, and avoids exec', () => {
  const script = buildBootstrapScript({
    shortDomain: 'https://si.j8.pics/',
    upstreamRawUrl: 'https://raw.githubusercontent.com/Lord2333/seeder_improved/main/seeder_improved.sh',
  });
  const lineCount = script.trim().split('\n').length;
  assert.ok(lineCount >= 20 && lineCount <= 60, `Expected 20-60 lines, got ${lineCount}`);
  assert.match(script, /https:\/\/si\.j8\.pics\/seeder_improved\.sh/);
  assert.doesNotMatch(script, /https:\/\/https:\/\//);
  assert.match(script, /trap 'rm -rf -- "\$tmp_dir"' EXIT HUP INT TERM/);
  assert.doesNotMatch(script, /\bexec\b/);
  const launchLines = script
    .split('\n')
    .map((line) => line.trim())
    .filter((line) => line.includes('bash "$tmp_script"'));
  assert.equal(launchLines.length, 3);
  for (const line of launchLines) {
    assert.match(
      line,
      /SEEDER_EPHEMERAL_LAUNCH=1 SEEDER_LAUNCH_ORIGIN="\$launch_origin" SEEDER_EPHEMERAL_TMPDIR="\$tmp_dir" bash "\$tmp_script"/,
    );
  }
});
