(function () {
  'use strict';

  var THEME_STORAGE_KEY = 'seeder-improved-theme';

  function readSavedTheme() {
    try {
      var val = localStorage.getItem(THEME_STORAGE_KEY);
      return val === 'dark' || val === 'light' ? val : null;
    } catch (_) {
      return null;
    }
  }

  function saveTheme(theme) {
    try {
      localStorage.setItem(THEME_STORAGE_KEY, theme);
    } catch (_) {
      // Ignore storage quota or private-mode restrictions.
    }
  }

  function getSystemTheme() {
    if (window.matchMedia && window.matchMedia('(prefers-color-scheme: dark)').matches) {
      return 'dark';
    }
    return 'light';
  }

  function applyTheme(theme) {
    document.documentElement.setAttribute('data-theme', theme);
    var btn = document.getElementById('theme-toggle');
    if (btn) {
      var isDark = theme === 'dark';
      btn.setAttribute('aria-pressed', String(isDark));
      btn.setAttribute('title', isDark ? '切换为浅色主题' : '切换为深色主题');
    }
  }

  function initTheme() {
    var current = readSavedTheme() || document.documentElement.getAttribute('data-theme') || getSystemTheme();
    applyTheme(current);

    var btn = document.getElementById('theme-toggle');
    if (btn) {
      btn.addEventListener('click', function () {
        var next = document.documentElement.getAttribute('data-theme') === 'dark' ? 'light' : 'dark';
        saveTheme(next);
        applyTheme(next);
      });
    }

    if (window.matchMedia) {
      var mq = window.matchMedia('(prefers-color-scheme: dark)');
      var onChange = function (evt) {
        if (!readSavedTheme()) {
          applyTheme(evt.matches ? 'dark' : 'light');
        }
      };
      if (typeof mq.addEventListener === 'function') {
        mq.addEventListener('change', onChange);
      } else if (typeof mq.addListener === 'function') {
        mq.addListener(onChange);
      }
    }
  }

  function fallbackCopyText(text) {
    return new Promise(function (resolve, reject) {
      try {
        var ta = document.createElement('textarea');
        ta.value = text;
        ta.setAttribute('readonly', '');
        ta.style.position = 'fixed';
        ta.style.top = '-9999px';
        ta.style.left = '-9999px';
        ta.style.opacity = '0';
        document.body.appendChild(ta);
        ta.focus();
        ta.select();
        var ok = document.execCommand('copy');
        document.body.removeChild(ta);
        if (ok) {
          resolve();
        } else {
          reject(new Error('execCommand copy returned false'));
        }
      } catch (err) {
        reject(err);
      }
    });
  }

  function copyToClipboard(text) {
    if (navigator.clipboard && typeof navigator.clipboard.writeText === 'function' && window.isSecureContext !== false) {
      return navigator.clipboard.writeText(text).catch(function () {
        return fallbackCopyText(text);
      });
    }
    return fallbackCopyText(text);
  }

  function initCopyButtons() {
    var buttons = document.querySelectorAll('[data-copy]');
    buttons.forEach(function (btn) {
      var timerId = null;
      var labelEl = btn.querySelector('.copy-label');
      var defaultLabel = labelEl ? labelEl.textContent : btn.textContent;

      btn.addEventListener('click', function () {
        var text = btn.getAttribute('data-copy');
        if (!text) {
          return;
        }
        copyToClipboard(text).then(function () {
          if (timerId) {
            clearTimeout(timerId);
          }
          btn.classList.add('is-copied');
          if (labelEl) {
            labelEl.textContent = '已复制';
          } else {
            btn.textContent = '已复制';
          }
          timerId = setTimeout(function () {
            btn.classList.remove('is-copied');
            if (labelEl) {
              labelEl.textContent = defaultLabel;
            } else {
              btn.textContent = defaultLabel;
            }
            timerId = null;
          }, 1800);
        }).catch(function () {
          // Gracefully ignore clipboard denial without breaking page UX.
        });
      });
    });
  }

  function initLaunchStats() {
    var statsEl = document.getElementById('launch-stats');
    var countEl = document.getElementById('launch-count');
    if (!statsEl || !countEl || typeof window.fetch !== 'function') {
      return;
    }

    fetch('/api/stats', {
      method: 'GET',
      headers: { Accept: 'application/json' },
      cache: 'default'
    })
      .then(function (res) {
        if (!res.ok) {
          return null;
        }
        return res.json();
      })
      .then(function (data) {
        if (!data || typeof data.launches !== 'number' || !Number.isFinite(data.launches) || data.launches < 0) {
          statsEl.hidden = true;
          return;
        }
        var count = Math.floor(data.launches);
        countEl.textContent = count.toLocaleString('en-US');
        statsEl.hidden = false;
        requestAnimationFrame(function () {
          statsEl.classList.add('is-visible');
        });
      })
      .catch(function () {
        statsEl.hidden = true;
      });
  }

  if (document.readyState === 'loading') {
    document.addEventListener('DOMContentLoaded', function () {
      initTheme();
      initCopyButtons();
      initLaunchStats();
    });
  } else {
    initTheme();
    initCopyButtons();
    initLaunchStats();
  }
})();
