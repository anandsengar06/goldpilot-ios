// JS mirror of GoldPilot/AppConfig.swift (normalize, startURL, isSameServer) so the rules can be
// checked on Windows with `node tools/logic_mirror.js`. Same cases as GoldPilotTests/AppConfigTests.swift.
// This tests the RULES, not the Swift code itself: keep the two files in step when either changes.
'use strict';

function normalize(raw) {
  let s = String(raw || '').trim();
  if (!s) return null;
  const low = s.toLowerCase();
  if (!low.startsWith('http://') && !low.startsWith('https://')) {
    if (s.includes('://')) return null;
    s = 'http://' + s;
  }
  let u;
  try { u = new URL(s); } catch (e) { return null; }
  if (!u.hostname || /\s/.test(u.hostname)) return null;
  u.search = ''; u.hash = ''; u.username = ''; u.password = '';
  if (!u.pathname.endsWith('/')) u.pathname += '/';
  return u.toString();
}

function startURL(base, key, withKeyInQuery) {
  if (!withKeyInQuery || !key) return base;
  // like Swift's addingPercentEncoding(alphanumerics + "-._~")
  const enc = Array.from(new TextEncoder().encode(key)).map(b => {
    const c = String.fromCharCode(b);
    return /[A-Za-z0-9\-._~]/.test(c) ? c : '%' + b.toString(16).toUpperCase().padStart(2, '0');
  }).join('');
  const u = new URL(base); u.search = '?k=' + enc; return u.toString();
}

function isSameServer(url, base) {
  if (!url) return false;
  if (/^(about|blob|data):/.test(url)) return true;
  const a = new URL(url), b = new URL(base);
  const port = x => x.port || (x.protocol === 'https:' ? '443' : '80');
  return a.protocol === b.protocol && a.hostname === b.hostname && port(a) === port(b);
}

let fails = 0;
function eq(got, want, what) {
  if (got !== want) { fails++; console.log('FAIL', what, '\n  got ', got, '\n  want', want); }
}
eq(normalize('100.64.0.1:8788'), 'http://100.64.0.1:8788/', 'bare ip:port');
eq(normalize('  http://100.64.0.1:8788  '), 'http://100.64.0.1:8788/', 'spaces');
eq(normalize('http://100.64.0.1:8788/?k=SECRET#x'), 'http://100.64.0.1:8788/', 'drops ?k=');
eq(normalize('HTTP://MY-SERVER.example.ts.net:8787'), 'http://my-server.example.ts.net:8787/', 'ts.net name');
eq(normalize('https://example.ts.net/v3'), 'https://example.ts.net/v3/', 'https + path');
eq(normalize(''), null, 'empty');
eq(normalize('ftp://x'), null, 'ftp');
eq(normalize('http://'), null, 'no host');
const b = 'http://100.64.0.1:8788/';
eq(startURL(b, 'abc', false), b, 'no query');
eq(startURL(b, 'abc', true), 'http://100.64.0.1:8788/?k=abc', 'query');
eq(new URL(startURL(b, 'a+b&c', true)).search, '?k=a%2Bb%26c', 'plus encoded');
eq(startURL(b, null, true), b, 'no key');
eq(isSameServer('http://100.64.0.1:8788/api/state', b), true, 'same');
eq(isSameServer('http://100.64.0.1:8787/', b), false, 'other port');
eq(isSameServer('https://t.me/goldpilot_signals', b), false, 'telegram');
eq(isSameServer('about:blank', b), true, 'about');
console.log(fails ? fails + ' FAILED' : 'logic mirror: all 16 cases pass');
process.exit(fails ? 1 : 0);
