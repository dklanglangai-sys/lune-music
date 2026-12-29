/// JavaScript runtime bootstrap shared by MusicFree and LXMUSIC sources.
///
/// The code below runs inside QuickJS via flutter_js. It provides:
///  * an async host bridge (JS Promise <-> Dart HTTP / zlib / crypto)
///  * Buffer, URL, URLSearchParams, TextEncoder/TextDecoder, atob/btoa
///  * fetch and an axios-compatible shim backed by the host HTTP client
///  * controllable timers and a console that forwards logs to the UI
///  * MusicFree CommonJS module loader and LXMUSIC event protocol adapter
const String kJsPrelude = r'''
(function () {
  var __luneSeq = 0;
  var __lunePending = {};
  var __luneQueue = [];
  var __luneTasks = {};
  var __luneTaskSeq = 0;
  var __luneTimers = {};
  var __luneTimerSeq = 0;

  function __luneErrText(e) {
    if (!e) return 'Unknown error';
    if (typeof e === 'string') return e;
    var msg = e.message ? String(e.message) : '';
    var stack = e.stack ? String(e.stack) : '';
    if (msg) {
      if (stack && stack.indexOf(msg) < 0) return msg + '\n' + stack;
      return msg;
    }
    if (stack) return stack;
    try { return JSON.stringify(e); } catch (x) { return String(e); }
  }

  function __luneSafeJson(v) {
    if (v === undefined) return 'null';
    try {
      var seen = [];
      var s = JSON.stringify(v, function (k, val) {
        if (typeof val === 'function') return undefined;
        if (typeof val === 'bigint') return val.toString();
        if (val && typeof val === 'object') {
          if (seen.indexOf(val) >= 0) return undefined;
          seen.push(val);
        }
        return val;
      });
      return s === undefined ? 'null' : s;
    } catch (e) {
      return JSON.stringify(String(v));
    }
  }
  globalThis.__luneSafeJson = __luneSafeJson;

  // ------------------------------------------------------------ host bridge
  globalThis.__luneHostCall = function (method, payload) {
    return new Promise(function (resolve, reject) {
      var id = ++__luneSeq;
      __lunePending[id] = { resolve: resolve, reject: reject };
      __luneQueue.push({ id: id, method: method, payload: payload || {} });
      try { sendMessage('LuneQueue', '1'); } catch (e) { reject(e); }
    });
  };
  globalThis.__luneTakeQueue = function () {
    if (!__luneQueue.length) return '[]';
    return JSON.stringify(__luneQueue.splice(0, __luneQueue.length));
  };
  globalThis.__luneResolve = function (id, ok, dataJson) {
    var p = __lunePending[id];
    if (!p) return;
    delete __lunePending[id];
    try {
      if (ok) p.resolve(JSON.parse(dataJson));
      else p.reject(new Error(String(dataJson)));
    } catch (e) { p.reject(e); }
  };
  globalThis.__luneSync = function (method, payload) {
    try {
      return sendMessage('LuneSync', JSON.stringify({ method: method, payload: payload === undefined ? null : payload }));
    } catch (e) {
      return 'ERR:' + __luneErrText(e);
    }
  };
  globalThis.__luneStartTask = function (fn, args) {
    var id = ++__luneTaskSeq;
    __luneTasks[id] = { status: 'pending', value: null, error: null };
    Promise.resolve().then(function () { return fn.apply(null, args || []); }).then(function (v) {
      __luneTasks[id] = { status: 'done', value: __luneSafeJson(v), error: null };
    }, function (e) {
      __luneTasks[id] = { status: 'error', value: null, error: __luneErrText(e) };
    });
    return id;
  };
  globalThis.__lunePoll = function (id) {
    var t = __luneTasks[id];
    if (!t) return '{"status":"missing"}';
    if (t.status === 'pending') return '{"status":"pending"}';
    delete __luneTasks[id];
    return JSON.stringify(t);
  };

  // --------------------------------------------------------------- logging
  function __luneFmt(a) {
    if (typeof a === 'string') return a;
    if (a instanceof Error) return __luneErrText(a);
    if (a === undefined) return 'undefined';
    try { return JSON.stringify(a); } catch (e) { return String(a); }
  }
  globalThis.__luneLog = function (level, args) {
    var parts = [];
    for (var i = 0; i < args.length; i++) parts.push(__luneFmt(args[i]));
    try {
      sendMessage('LuneLog', JSON.stringify({ level: level, message: parts.join(' ') }));
    } catch (e) {}
  };
  globalThis.console = {
    log: function () { __luneLog('log', arguments); },
    info: function () { __luneLog('info', arguments); },
    debug: function () { __luneLog('debug', arguments); },
    warn: function () { __luneLog('warn', arguments); },
    error: function () { __luneLog('error', arguments); }
  };

  // ---------------------------------------------------------------- encodings
  var __B64 = 'ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/';
  function __b64encode(bytes) {
    var out = '';
    for (var i = 0; i < bytes.length; i += 3) {
      var b0 = bytes[i] & 255;
      var b1 = i + 1 < bytes.length ? bytes[i + 1] & 255 : NaN;
      var b2 = i + 2 < bytes.length ? bytes[i + 2] & 255 : NaN;
      out += __B64.charAt(b0 >> 2);
      out += __B64.charAt(((b0 & 3) << 4) | (isNaN(b1) ? 0 : b1 >> 4));
      out += isNaN(b1) ? '=' : __B64.charAt(((b1 & 15) << 2) | (isNaN(b2) ? 0 : b2 >> 6));
      out += isNaN(b2) ? '=' : __B64.charAt(b2 & 63);
    }
    return out;
  }
  function __b64decode(str) {
    var s = String(str).replace(/[^A-Za-z0-9+/=]/g, '');
    var out = [];
    for (var i = 0; i < s.length; i += 4) {
      var c0 = __B64.indexOf(s.charAt(i));
      var c1 = __B64.indexOf(s.charAt(i + 1));
      var c2 = __B64.indexOf(s.charAt(i + 2));
      var c3 = __B64.indexOf(s.charAt(i + 3));
      if (c0 < 0 || c1 < 0) break;
      out.push(((c0 << 2) | (c1 >> 4)) & 255);
      if (c2 >= 0) out.push(((c1 << 4) | (c2 >> 2)) & 255);
      if (c3 >= 0) out.push(((c2 << 6) | c3) & 255);
    }
    return new Uint8Array(out);
  }
  function __utf8Encode(str) {
    str = String(str);
    var out = [];
    for (var i = 0; i < str.length; i++) {
      var code = str.charCodeAt(i);
      if (code < 0x80) out.push(code);
      else if (code < 0x800) out.push(0xC0 | (code >> 6), 0x80 | (code & 0x3F));
      else if (code >= 0xD800 && code <= 0xDBFF && i + 1 < str.length) {
        var next = str.charCodeAt(i + 1);
        if (next >= 0xDC00 && next <= 0xDFFF) {
          var cp = 0x10000 + ((code - 0xD800) << 10) + (next - 0xDC00);
          out.push(0xF0 | (cp >> 18), 0x80 | ((cp >> 12) & 0x3F), 0x80 | ((cp >> 6) & 0x3F), 0x80 | (cp & 0x3F));
          i++;
        } else out.push(0xEF, 0xBF, 0xBD);
      } else out.push(0xE0 | (code >> 12), 0x80 | ((code >> 6) & 0x3F), 0x80 | (code & 0x3F));
    }
    return new Uint8Array(out);
  }
  function __utf8Decode(bytes) {
    var out = '', i = 0;
    while (i < bytes.length) {
      var b = bytes[i++];
      if (b < 0x80) out += String.fromCharCode(b);
      else if (b >= 0xC0 && b < 0xE0 && i < bytes.length) {
        out += String.fromCharCode(((b & 0x1F) << 6) | (bytes[i++] & 0x3F));
      } else if (b >= 0xE0 && b < 0xF0 && i + 1 < bytes.length) {
        out += String.fromCharCode(((b & 0x0F) << 12) | ((bytes[i] & 0x3F) << 6) | (bytes[i + 1] & 0x3F));
        i += 2;
      } else if (b >= 0xF0 && i + 2 < bytes.length) {
        var cp = ((b & 0x07) << 18) | ((bytes[i] & 0x3F) << 12) | ((bytes[i + 1] & 0x3F) << 6) | (bytes[i + 2] & 0x3F);
        i += 3;
        cp -= 0x10000;
        out += String.fromCharCode(0xD800 + (cp >> 10), 0xDC00 + (cp & 0x3FF));
      } else out += '\uFFFD';
    }
    return out;
  }
  function __hexEncode(bytes) {
    var s = '';
    for (var i = 0; i < bytes.length; i++) {
      var h = (bytes[i] & 255).toString(16);
      s += h.length === 1 ? '0' + h : h;
    }
    return s;
  }
  function __hexDecode(str) {
    var s = String(str).replace(/[^0-9a-fA-F]/g, '');
    if (s.length % 2) s = s.slice(0, s.length - 1);
    var out = new Uint8Array(s.length / 2);
    for (var i = 0; i < out.length; i++) out[i] = parseInt(s.substr(i * 2, 2), 16);
    return out;
  }
  function __binaryEncode(str) {
    var out = new Uint8Array(str.length);
    for (var i = 0; i < str.length; i++) out[i] = str.charCodeAt(i) & 255;
    return out;
  }
  function __binaryDecode(bytes) {
    var s = '';
    for (var i = 0; i < bytes.length; i++) s += String.fromCharCode(bytes[i] & 255);
    return s;
  }
  function __normEnc(enc) {
    var e = String(enc || 'utf8').toLowerCase().replace(/-/g, '');
    if (e === 'utf8' || e === 'utf') return 'utf8';
    if (e === 'base64') return 'base64';
    if (e === 'hex') return 'hex';
    if (e === 'latin1' || e === 'binary' || e === 'ascii') return 'binary';
    if (e === 'ucs2' || e === 'utf16le') return 'utf16le';
    return 'utf8';
  }

  class Buffer extends Uint8Array {
    static from(value, encoding) {
      if (typeof value === 'string') {
        var enc = __normEnc(encoding);
        var bytes;
        if (enc === 'base64') bytes = __b64decode(value);
        else if (enc === 'hex') bytes = __hexDecode(value);
        else if (enc === 'binary') bytes = __binaryEncode(value);
        else if (enc === 'utf16le') {
          var arr = [];
          for (var j = 0; j < value.length; j++) {
            var c = value.charCodeAt(j);
            arr.push(c & 255, (c >> 8) & 255);
          }
          bytes = new Uint8Array(arr);
        } else bytes = __utf8Encode(value);
        var b = new Buffer(bytes.length);
        b.set(bytes);
        return b;
      }
      if (value instanceof Buffer) {
        var b2 = new Buffer(value.length);
        b2.set(value);
        return b2;
      }
      if (value instanceof ArrayBuffer) return new Buffer(value);
      if (value && value.buffer instanceof ArrayBuffer) {
        var view = value instanceof Uint8Array ? value : new Uint8Array(value.buffer, value.byteOffset || 0, value.byteLength || 0);
        var b3 = new Buffer(view.length);
        b3.set(view);
        return b3;
      }
      if (Array.isArray(value)) return new Buffer(value);
      if (value && value.type === 'Buffer' && Array.isArray(value.data)) return new Buffer(value.data);
      if (typeof value === 'number') return Buffer.alloc(value);
      throw new TypeError('Buffer.from: unsupported value');
    }
    static alloc(size, fill) {
      var b = new Buffer(size);
      if (fill !== undefined) {
        if (typeof fill === 'number') b.fill(fill & 255);
        else b.set(Buffer.from(fill).subarray(0, size));
      }
      return b;
    }
    static allocUnsafe(size) { return new Buffer(size); }
    static isBuffer(b) { return b instanceof Uint8Array; }
    static byteLength(value, encoding) { return typeof value === 'string' ? Buffer.from(value, encoding).length : value.byteLength || value.length || 0; }
    static concat(list, totalLength) {
      var len = 0;
      for (var i = 0; i < list.length; i++) len += list[i].length;
      if (typeof totalLength === 'number') len = totalLength;
      var out = new Buffer(len);
      var offset = 0;
      for (var k = 0; k < list.length && offset < len; k++) {
        var item = list[k] instanceof Uint8Array ? list[k] : Buffer.from(list[k]);
        var take = Math.min(item.length, len - offset);
        out.set(item.subarray(0, take), offset);
        offset += take;
      }
      return out;
    }
    toString(encoding, start, end) {
      var bytes = this.subarray(start || 0, end === undefined ? this.length : end);
      var enc = __normEnc(encoding);
      if (enc === 'base64') return __b64encode(bytes);
      if (enc === 'hex') return __hexEncode(bytes);
      if (enc === 'binary') return __binaryDecode(bytes);
      if (enc === 'utf16le') {
        var s = '';
        for (var i = 0; i + 1 < bytes.length; i += 2) s += String.fromCharCode(bytes[i] | (bytes[i + 1] << 8));
        return s;
      }
      return __utf8Decode(bytes);
    }
    slice(start, end) {
      var s = this.subarray(start, end);
      var b = new Buffer(s.length);
      b.set(s);
      return b;
    }
    equals(other) {
      if (!other || this.length !== other.length) return false;
      for (var i = 0; i < this.length; i++) if (this[i] !== other[i]) return false;
      return true;
    }
    readUInt8(offset) { return this[offset || 0]; }
    readUInt16BE(offset) { offset = offset || 0; return (this[offset] << 8) | this[offset + 1]; }
    readUInt16LE(offset) { offset = offset || 0; return this[offset] | (this[offset + 1] << 8); }
    readUInt32BE(offset) { offset = offset || 0; return ((this[offset] << 24) | (this[offset + 1] << 16) | (this[offset + 2] << 8) | this[offset + 3]) >>> 0; }
    readUInt32LE(offset) { offset = offset || 0; return ((this[offset]) | (this[offset + 1] << 8) | (this[offset + 2] << 16) | (this[offset + 3] << 24)) >>> 0; }
    writeUInt32BE(value, offset) { offset = offset || 0; this[offset] = (value >>> 24) & 255; this[offset + 1] = (value >>> 16) & 255; this[offset + 2] = (value >>> 8) & 255; this[offset + 3] = value & 255; return offset + 4; }
    writeUInt32LE(value, offset) { offset = offset || 0; this[offset] = value & 255; this[offset + 1] = (value >>> 8) & 255; this[offset + 2] = (value >>> 16) & 255; this[offset + 3] = (value >>> 24) & 255; return offset + 4; }
  }
  globalThis.Buffer = Buffer;
  globalThis.__luneUtf8Decode = __utf8Decode;
  globalThis.__luneB64Decode = __b64decode;

  globalThis.btoa = function (s) { return __b64encode(__binaryEncode(String(s))); };
  globalThis.atob = function (s) { return __binaryDecode(__b64decode(String(s))); };

  class TextEncoder {
    constructor() { this.encoding = 'utf-8'; }
    encode(input) { return __utf8Encode(input === undefined ? '' : input); }
  }
  class TextDecoder {
    constructor(label) { this.encoding = label || 'utf-8'; }
    decode(input) {
      if (!input) return '';
      if (typeof input === 'string') return input;
      if (input instanceof ArrayBuffer) return __utf8Decode(new Uint8Array(input));
      return __utf8Decode(input);
    }
  }
  if (typeof globalThis.TextEncoder === 'undefined') globalThis.TextEncoder = TextEncoder;
  if (typeof globalThis.TextDecoder === 'undefined') globalThis.TextDecoder = TextDecoder;

  if (typeof globalThis.crypto === 'undefined') {
    globalThis.crypto = {
      getRandomValues: function (arr) {
        for (var i = 0; i < arr.length; i++) arr[i] = Math.floor(Math.random() * 256);
        return arr;
      },
      randomUUID: function () {
        return 'xxxxxxxx-xxxx-4xxx-yxxx-xxxxxxxxxxxx'.replace(/[xy]/g, function (c) {
          var r = Math.random() * 16 | 0;
          return (c === 'x' ? r : (r & 3 | 8)).toString(16);
        });
      }
    };
  }
  if (typeof globalThis.performance === 'undefined') globalThis.performance = { now: function () { return Date.now(); } };

  // ---------------------------------------------------------- URL utilities
  class URLSearchParams {
    constructor(init) {
      this._list = [];
      if (!init) return;
      if (typeof init === 'string') {
        var s = init.charAt(0) === '?' ? init.slice(1) : init;
        if (!s) return;
        var pairs = s.split('&');
        for (var i = 0; i < pairs.length; i++) {
          if (!pairs[i]) continue;
          var idx = pairs[i].indexOf('=');
          var k = idx >= 0 ? pairs[i].slice(0, idx) : pairs[i];
          var v = idx >= 0 ? pairs[i].slice(idx + 1) : '';
          try { k = decodeURIComponent(k.replace(/\+/g, ' ')); } catch (e) {}
          try { v = decodeURIComponent(v.replace(/\+/g, ' ')); } catch (e) {}
          this._list.push([k, v]);
        }
      } else if (Array.isArray(init)) {
        for (var j = 0; j < init.length; j++) this.append(init[j][0], init[j][1]);
      } else if (typeof init === 'object') {
        var self = this;
        Object.keys(init).forEach(function (k) { self.append(k, init[k]); });
      }
    }
    append(k, v) { this._list.push([String(k), String(v)]); }
    set(k, v) {
      k = String(k);
      var found = false;
      var next = [];
      for (var i = 0; i < this._list.length; i++) {
        if (this._list[i][0] === k) {
          if (!found) { next.push([k, String(v)]); found = true; }
        } else next.push(this._list[i]);
      }
      if (!found) next.push([k, String(v)]);
      this._list = next;
    }
    get(k) { k = String(k); for (var i = 0; i < this._list.length; i++) if (this._list[i][0] === k) return this._list[i][1]; return null; }
    getAll(k) { k = String(k); var out = []; for (var i = 0; i < this._list.length; i++) if (this._list[i][0] === k) out.push(this._list[i][1]); return out; }
    has(k) { return this.get(k) !== null; }
    delete(k) { k = String(k); this._list = this._list.filter(function (p) { return p[0] !== k; }); }
    forEach(cb, thisArg) { for (var i = 0; i < this._list.length; i++) cb.call(thisArg, this._list[i][1], this._list[i][0], this); }
    keys() { return this._list.map(function (p) { return p[0]; }); }
    values() { return this._list.map(function (p) { return p[1]; }); }
    entries() { return this._list.map(function (p) { return [p[0], p[1]]; }); }
    toString() {
      var parts = [];
      for (var i = 0; i < this._list.length; i++) {
        parts.push(encodeURIComponent(this._list[i][0]) + '=' + encodeURIComponent(this._list[i][1]));
      }
      return parts.join('&');
    }
  }
  globalThis.URLSearchParams = URLSearchParams;

  class URL {
    constructor(input, base) {
      var s = String(input == null ? '' : input).trim();
      if (!/^[a-zA-Z][a-zA-Z0-9+.-]*:/.test(s)) {
        if (base) {
          var b = base instanceof URL ? base : new URL(base);
          if (s.slice(0, 2) === '//') s = b.protocol + s;
          else if (s.charAt(0) === '/') s = b.origin + s;
          else if (s.charAt(0) === '?') s = b.origin + b.pathname + s;
          else if (s.charAt(0) === '#') s = b.origin + b.pathname + b.search + s;
          else {
            var dir = b.pathname.split('/');
            dir.pop();
            s = b.origin + dir.join('/') + '/' + s;
          }
        } else {
          s = 'http://localhost/' + s;
        }
      }
      var m = /^([a-zA-Z][a-zA-Z0-9+.-]*):\/\/([^\/?#]*)([^?#]*)(\?[^#]*)?(#.*)?$/.exec(s);
      if (!m) {
        var m2 = /^([a-zA-Z][a-zA-Z0-9+.-]*):(.*)$/.exec(s);
        if (!m2) throw new TypeError('Invalid URL: ' + input);
        this.protocol = m2[1].toLowerCase() + ':';
        this.username = ''; this.password = ''; this.hostname = ''; this.port = '';
        var rest = m2[2];
        var hi = rest.indexOf('#');
        this.hash = hi >= 0 ? rest.slice(hi) : '';
        if (hi >= 0) rest = rest.slice(0, hi);
        var qi = rest.indexOf('?');
        this._query = qi >= 0 ? rest.slice(qi + 1) : '';
        this.pathname = qi >= 0 ? rest.slice(0, qi) : rest;
      } else {
        this.protocol = m[1].toLowerCase() + ':';
        var authority = m[2];
        var at = authority.lastIndexOf('@');
        if (at >= 0) {
          var userInfo = authority.slice(0, at);
          authority = authority.slice(at + 1);
          var colon = userInfo.indexOf(':');
          this.username = colon >= 0 ? userInfo.slice(0, colon) : userInfo;
          this.password = colon >= 0 ? userInfo.slice(colon + 1) : '';
        } else { this.username = ''; this.password = ''; }
        var hp = /^(\[[^\]]+\]|[^:]*)(?::(\d*))?$/.exec(authority) || [null, authority, ''];
        this.hostname = (hp[1] || '').toLowerCase();
        this.port = hp[2] || '';
        this.pathname = m[3] || '/';
        this._query = m[4] ? m[4].slice(1) : '';
        this.hash = m[5] || '';
      }
      this.searchParams = new URLSearchParams(this._query);
    }
    get search() { var q = this.searchParams.toString(); return q ? '?' + q : ''; }
    get host() { return this.hostname + (this.port ? ':' + this.port : ''); }
    get origin() { return this.protocol + '//' + this.host; }
    get href() { return this.origin + this.pathname + this.search + this.hash; }
    toString() { return this.href; }
    toJSON() { return this.href; }
  }
  if (typeof globalThis.URL === 'undefined') globalThis.URL = URL;

  // ------------------------------------------------------------------ timers
  globalThis.setTimeout = function (fn, ms) {
    var args = Array.prototype.slice.call(arguments, 2);
    var id = ++__luneTimerSeq;
    __luneTimers[id] = { fn: fn, args: args };
    try { sendMessage('LuneTimer', JSON.stringify({ id: id, ms: Math.max(0, Number(ms) || 0) })); } catch (e) {}
    return id;
  };
  globalThis.clearTimeout = function (id) { delete __luneTimers[id]; };
  globalThis.setInterval = function (fn, ms) {
    var args = Array.prototype.slice.call(arguments, 2);
    var id = ++__luneTimerSeq;
    __luneTimers[id] = { fn: fn, args: args, repeat: true };
    try { sendMessage('LuneInterval', JSON.stringify({ id: id, ms: Math.max(10, Number(ms) || 10) })); } catch (e) {}
    return id;
  };
  globalThis.clearInterval = function (id) { delete __luneTimers[id]; };
  globalThis.__luneFireTimer = function (id, repeat) {
    var t = __luneTimers[id];
    if (!t) return;
    if (!repeat) delete __luneTimers[id];
    try {
      if (typeof t.fn === 'function') t.fn.apply(null, t.args);
      else (0, eval)(String(t.fn));
    } catch (e) { console.error(e); }
  };
  globalThis.queueMicrotask = function (fn) { Promise.resolve().then(fn); };

  // ------------------------------------------------------------------- fetch
  function __luneHeaderObject(headers) {
    var obj = {};
    if (!headers) return obj;
    if (typeof headers.forEach === 'function' && !Array.isArray(headers)) {
      headers.forEach(function (v, k) { obj[String(k)] = String(v); });
    } else if (Array.isArray(headers)) {
      headers.forEach(function (p) { obj[String(p[0])] = String(p[1]); });
    } else if (typeof headers === 'object') {
      Object.keys(headers).forEach(function (k) { obj[k] = String(headers[k]); });
    }
    return obj;
  }
  function __luneBodyText(body) {
    if (body == null) return null;
    if (typeof body === 'string') return body;
    if (body instanceof Uint8Array || body instanceof ArrayBuffer) {
      var u8 = body instanceof ArrayBuffer ? new Uint8Array(body) : body;
      return Buffer.from(u8).toString('utf8');
    }
    if (typeof URLSearchParams !== 'undefined' && body instanceof URLSearchParams) return body.toString();
    if (typeof body === 'object') return JSON.stringify(body);
    return String(body);
  }
  globalThis.fetch = function (input, init) {
    init = init || {};
    var url = typeof input === 'string' ? input : (input && input.url) || String(input);
    var headers = __luneHeaderObject(init.headers);
    var payload = {
      url: url,
      method: String(init.method || 'GET').toUpperCase(),
      headers: headers,
      body: __luneBodyText(init.body),
      timeout: init.timeout || 30000,
      responseType: 'text'
    };
    return __luneHostCall('http', payload).then(function (r) {
      var hs = r.headers || {};
      var respHeaders = {
        get: function (k) { var v = hs[String(k).toLowerCase()]; return v === undefined ? null : v; },
        has: function (k) { return hs[String(k).toLowerCase()] !== undefined; },
        forEach: function (cb) { Object.keys(hs).forEach(function (k) { cb(hs[k], k); }); }
      };
      var text = r.body == null ? '' : String(r.body);
      return {
        ok: r.status >= 200 && r.status < 300,
        status: r.status,
        statusText: r.statusText || '',
        url: r.url || url,
        headers: respHeaders,
        text: function () { return Promise.resolve(text); },
        json: function () { return Promise.resolve().then(function () { return JSON.parse(text); }); },
        arrayBuffer: function () {
          var b = Buffer.from(text, 'utf8');
          return Promise.resolve(b.buffer.slice(b.byteOffset, b.byteOffset + b.byteLength));
        },
        clone: function () { return this; }
      };
    });
  };

  // ---------------------------------------------------------- axios (shim)
  function __luneAxios(configOrUrl, maybeConfig) {
    var config = typeof configOrUrl === 'string'
      ? Object.assign({ url: configOrUrl }, maybeConfig || {})
      : Object.assign({}, configOrUrl || {});
    var method = String(config.method || 'GET').toUpperCase();
    var url = String(config.url || '');
    if (config.baseURL && !/^[a-zA-Z][a-zA-Z0-9+.-]*:\/\//.test(url)) {
      url = String(config.baseURL).replace(/\/+$/, '') + '/' + url.replace(/^\/+/, '');
    }
    if (config.params) {
      try {
        var usp = new URLSearchParams();
        var params = config.params;
        if (typeof params === 'string') usp = new URLSearchParams(params);
        else if (params instanceof URLSearchParams) usp = params;
        else {
          Object.keys(params).forEach(function (k) {
            var v = params[k];
            if (v === undefined || v === null) return;
            if (Array.isArray(v)) v.forEach(function (item) { usp.append(k, item); });
            else usp.append(k, v);
          });
        }
        var qs = usp.toString();
        if (qs) url += (url.indexOf('?') >= 0 ? '&' : '?') + qs;
      } catch (e) {}
    }
    var headers = {};
    var defaults = __luneAxios.defaults || {};
    if (defaults.headers) {
      Object.keys(defaults.headers).forEach(function (k) {
        if (k !== 'common' && typeof defaults.headers[k] === 'object') {
          Object.keys(defaults.headers[k]).forEach(function (h) { headers[h] = defaults.headers[k][h]; });
        }
      });
      if (defaults.headers.common) Object.keys(defaults.headers.common).forEach(function (h) { headers[h] = defaults.headers.common[h]; });
    }
    var extra = __luneHeaderObject(config.headers);
    Object.keys(extra).forEach(function (k) { headers[k] = extra[k]; });
    var hasCT = Object.keys(headers).some(function (k) { return k.toLowerCase() === 'content-type'; });
    var data = config.data;
    if (data != null && typeof data === 'object' && !(data instanceof Uint8Array) && !(data instanceof ArrayBuffer) && !(typeof URLSearchParams !== 'undefined' && data instanceof URLSearchParams)) {
      if (!hasCT) headers['Content-Type'] = 'application/json';
      data = JSON.stringify(data);
    }
    var payload = {
      url: url,
      method: method,
      headers: headers,
      body: __luneBodyText(data),
      timeout: config.timeout || 30000,
      responseType: config.responseType === 'arraybuffer' ? 'base64' : 'text'
    };
    return __luneHostCall('http', payload).then(function (r) {
      var rh = {};
      var lower = {};
      Object.keys(r.headers || {}).forEach(function (k) { rh[k] = r.headers[k]; lower[k.toLowerCase()] = r.headers[k]; });
      var body;
      if (r.isBase64) body = Buffer.from(r.body || '', 'base64');
      else {
        body = r.body;
        if (typeof body === 'string' && body.length > 0) {
          // Real axios parses JSON by default even when the server sends a
          // loose content-type (several music APIs return JSON as text/html).
          if (config.responseType !== 'text' && config.responseType !== 'arraybuffer') {
            var trimmedBody = body.trim();
            if (trimmedBody.charAt(0) === '{' || trimmedBody.charAt(0) === '[') {
              try { body = JSON.parse(trimmedBody); } catch (e) {}
            }
          }
        }
      }
      var response = { data: body, status: r.status, statusText: r.statusText || '', headers: rh, config: config, request: {} };
      var validate = typeof config.validateStatus === 'function' ? config.validateStatus : function (s) { return s >= 200 && s < 300; };
      if (!validate(r.status)) {
        var err = new Error('Request failed with status code ' + r.status);
        err.response = response; err.config = config; err.isAxiosError = true;
        throw err;
      }
      return response;
    }, function (e) {
      var err = new Error(e && e.message ? e.message : String(e));
      err.config = config; err.isAxiosError = true;
      throw err;
    });
  }
  __luneAxios.defaults = { headers: { common: {} } };
  __luneAxios.request = function (config) { return __luneAxios(config); };
  ['get', 'delete', 'head', 'options'].forEach(function (m) {
    __luneAxios[m] = function (url, config) { return __luneAxios(Object.assign({}, config || {}, { url: url, method: m })); };
  });
  ['post', 'put', 'patch'].forEach(function (m) {
    __luneAxios[m] = function (url, data, config) { return __luneAxios(Object.assign({}, config || {}, { url: url, data: data, method: m })); };
  });
  __luneAxios.create = function (defaults) {
    var inst = function (a, b) {
      var cfg = typeof a === 'string' ? Object.assign({ url: a }, b || {}) : Object.assign({}, a || {});
      if (defaults) {
        if (defaults.baseURL && !cfg.baseURL) cfg.baseURL = defaults.baseURL;
        if (defaults.timeout && !cfg.timeout) cfg.timeout = defaults.timeout;
        if (defaults.headers) cfg.headers = Object.assign({}, defaults.headers, cfg.headers || {});
      }
      return __luneAxios(cfg);
    };
    inst.get = function (url, config) { return inst(Object.assign({}, config || {}, { url: url, method: 'get' })); };
    inst.post = function (url, data, config) { return inst(Object.assign({}, config || {}, { url: url, data: data, method: 'post' })); };
    inst.put = function (url, data, config) { return inst(Object.assign({}, config || {}, { url: url, data: data, method: 'put' })); };
    inst.delete = function (url, config) { return inst(Object.assign({}, config || {}, { url: url, method: 'delete' })); };
    inst.request = inst;
    inst.defaults = defaults || { headers: {} };
    return inst;
  };
  __luneAxios.all = function (list) { return Promise.all(list); };
  __luneAxios.spread = function (fn) { return function (arr) { return fn.apply(null, arr); }; };
  __luneAxios.isAxiosError = function (e) { return !!(e && e.isAxiosError); };
  // TypeScript/esModuleInterop plugins call `axios_1.default.get(...)`.
  __luneAxios.default = __luneAxios;
  globalThis.axios = __luneAxios;

  globalThis.__luneLibs = {};
  globalThis.__luneRequire = function (name) {
    if (name === 'axios') return __luneAxios;
    if (globalThis.__luneLibs[name]) return globalThis.__luneLibs[name];
    throw new Error('当前运行环境未内置模块 "' + name + '"（已内置：axios、cheerio、crypto-js、he、big-integer、dayjs、qs、fetch）');
  };

  globalThis.window = globalThis;
  globalThis.self = globalThis;
})();
''';

/// Installs the CommonJS loader + env for a MusicFree plugin. The plugin body
/// is evaluated separately into `globalThis.__luneFactory` by Dart.
const String kMusicFreeLoader = r'''
(function () {
  globalThis.__luneMFInit = function (variablesJson, filename) {
    globalThis.__luneVariablesJson = variablesJson || '{}';
    globalThis.__luneEnv = {
      getUserVariables: function () {
        try { return JSON.parse(globalThis.__luneVariablesJson || '{}'); } catch (e) { return {}; }
      },
      capabilities: { structuredLyric: true }
    };
    var module = { exports: {} };
    var ret = globalThis.__luneFactory(module, module.exports, globalThis.__luneRequire, globalThis.__luneEnv, filename || 'plugin.js', '/');
    var exp = module.exports;
    if (ret !== undefined && exp && typeof exp === 'object' && Object.keys(exp).length === 0) exp = ret;
    if (exp && exp.default && typeof exp.default === 'object' && !exp.platform && !exp.search && !exp.getMediaSource) {
      var merged = {};
      Object.keys(exp.default).forEach(function (k) { merged[k] = exp.default[k]; });
      Object.keys(exp).forEach(function (k) { if (k !== 'default' && k !== '__esModule') merged[k] = exp[k]; });
      exp = merged;
    }
    globalThis.__luneMF = exp || {};
    var mf = globalThis.__luneMF;
    var methods = ['search', 'getMediaSource', 'getMusicInfo', 'getLyric', 'getAlbumInfo', 'getPlaylistInfo', 'getMusicSheetInfo', 'getArtistWorks', 'importMusicItem', 'importPlaylist', 'importMusicSheet', 'getTopLists', 'getTopListDetail', 'getRecommendPlaylistTags', 'getRecommendSheetTags', 'getRecommendPlaylistsByTag', 'getRecommendSheetsByTag', 'getMusicComments'];
    var present = methods.filter(function (m) { return typeof mf[m] === 'function'; });
    function arr(v) { return Array.isArray(v) ? v : []; }
    var meta = {
      platform: mf.platform ? String(mf.platform) : '',
      author: mf.author ? String(mf.author) : '',
      version: mf.version ? String(mf.version) : '0.0.0',
      srcUrl: mf.srcUrl ? String(mf.srcUrl) : '',
      description: mf.description ? String(mf.description) : '',
      homepage: mf.homepage ? String(mf.homepage) : '',
      supportedSearchType: arr(mf.supportedSearchType).map(String),
      userVariables: arr(mf.userVariables).filter(function (v) { return v && v.key; }).map(function (v) {
        return { key: String(v.key), name: v.name ? String(v.name) : '', hint: v.hint ? String(v.hint) : '' };
      }),
      methods: present
    };
    return JSON.stringify(meta);
  };
  globalThis.__luneMFInvoke = function (method, argsJson) {
    var args = JSON.parse(argsJson);
    var mf = globalThis.__luneMF || {};
    var fn = mf[method];
    if (typeof fn !== 'function' && mf.default) fn = mf.default[method];
    if (typeof fn !== 'function') throw new Error('插件未实现方法: ' + method);
    return __luneStartTask(fn.bind(mf), args);
  };
  globalThis.__luneMFSetVars = function (variablesJson) {
    globalThis.__luneVariablesJson = variablesJson || '{}';
    return 'ok';
  };
})();
''';

/// Installs `globalThis.lx` with the documented LXMUSIC custom source API.
const String kLxLoader = r'''
(function () {
  globalThis.__luneLXInit = function (infoJson) {
    var info = JSON.parse(infoJson);
    globalThis.__lxState = { handlers: {}, inited: null, callbacks: {}, seq: 0 };
    function lxCallback(id, errJson, respJson, bodyJson) {
      var st = globalThis.__lxState;
      var cb = st.callbacks[id];
      delete st.callbacks[id];
      if (typeof cb !== 'function') return;
      var err = null, resp = null, body;
      try { err = errJson && errJson !== 'null' ? JSON.parse(errJson) : null; } catch (e) { err = String(errJson); }
      try { resp = respJson && respJson !== 'null' ? JSON.parse(respJson) : null; } catch (e) {}
      try { body = bodyJson && bodyJson !== 'null' ? JSON.parse(bodyJson) : undefined; } catch (e) {}
      try { cb(err, resp, body); } catch (e) { console.error(e); }
    }
    globalThis.__luneLXCallback = lxCallback;

    globalThis.lx = {
      version: '2.0.0',
      env: 'desktop',
      currentScriptInfo: info,
      EVENT_NAMES: { request: 'request', inited: 'inited', updateAlert: 'updateAlert' },
      on: function (eventName, handler) {
        if (typeof handler === 'function') globalThis.__lxState.handlers[eventName] = handler;
      },
      send: function (eventName, data) {
        if (eventName === 'inited') globalThis.__lxState.inited = data;
      },
      request: function (url, options, callback) {
        var st = globalThis.__lxState;
        var id = ++st.seq;
        if (typeof callback === 'function') st.callbacks[id] = callback;
        __luneHostCall('lxRequest', { id: id, url: String(url), options: options || {} }).catch(function (e) {
          lxCallback(id, JSON.stringify(String(e && e.message ? e.message : e)), 'null', 'null');
        });
        return function () {
          try { __luneHostCall('lxCancel', { id: id }).catch(function () {}); } catch (e) {}
        };
      },
      utils: {
        crypto: {
          md5: function (str) {
            var r = String(__luneSync('md5', String(str)));
            if (r.indexOf('ERR:') === 0) throw new Error(r.slice(4));
            return r;
          },
          randomBytes: function (size) {
            var r = String(__luneSync('randomBytes', Number(size) || 16));
            if (r.indexOf('ERR:') === 0) throw new Error(r.slice(4));
            return Buffer.from(r, 'base64');
          },
          aesEncrypt: function (buffer, mode, key, iv) {
            var r = String(__luneSync('aesEncrypt', {
              data: Buffer.from(buffer).toString('base64'),
              mode: String(mode || ''),
              key: Buffer.from(key).toString('base64'),
              iv: iv ? Buffer.from(iv).toString('base64') : ''
            }));
            if (r.indexOf('ERR:') === 0) throw new Error(r.slice(4));
            return Buffer.from(r, 'base64');
          },
          rsaEncrypt: function () { throw new Error('当前版本暂未内置 RSA 加密'); }
        },
        buffer: {
          from: function (data, enc) { return Buffer.from(data, enc); },
          bufToString: function (buf, enc) { return Buffer.from(buf).toString(enc || 'utf8'); }
        },
        zlib: {
          inflate: function (buf) {
            return Promise.resolve().then(function () {
              var r = String(__luneSync('zlibInflate', Buffer.from(buf).toString('base64')));
              if (r.indexOf('ERR:') === 0) throw new Error(r.slice(4));
              return Buffer.from(r, 'base64');
            });
          },
          deflate: function (buf) {
            return Promise.resolve().then(function () {
              var r = String(__luneSync('zlibDeflate', Buffer.from(buf).toString('base64')));
              if (r.indexOf('ERR:') === 0) throw new Error(r.slice(4));
              return Buffer.from(r, 'base64');
            });
          }
        }
      }
    };
  };
  globalThis.__luneLXInvoke = function (eventName, payloadJson) {
    var st = globalThis.__lxState;
    var handler = st && st.handlers[eventName];
    if (typeof handler !== 'function') throw new Error('脚本未注册事件处理函数: ' + eventName);
    var payload = JSON.parse(payloadJson);
    return __luneStartTask(handler, [payload]);
  };
  globalThis.__luneLXState = function () {
    var st = globalThis.__lxState;
    return JSON.stringify({ inited: st.inited, handlers: Object.keys(st.handlers || {}) });
  };
})();
''';
