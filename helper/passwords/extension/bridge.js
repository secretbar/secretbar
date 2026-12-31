// Client of the Passwords helper of macOS (native host com.apple.passwordmanager), spec 046.
// secret-passwords loads this extension in a headless browser and calls globalThis.api over the
// DevTools pipe. A value comes in as an argument and goes out only encrypted to the native host.
// compare() gives booleans only. take() gives a value only to secret-passwords (passwords pull).
"use strict";

// SRP-6a group of 3072 bits from RFC 5054, g = 5 (research.md R5).
const N = BigInt("0x" + [
  "FFFFFFFFFFFFFFFFC90FDAA22168C234C4C6628B80DC1CD129024E088A67CC74",
  "020BBEA63B139B22514A08798E3404DDEF9519B3CD3A431B302B0A6DF25F1437",
  "4FE1356D6D51C245E485B576625E7EC6F44C42E9A637ED6B0BFF5CB6F406B7ED",
  "EE386BFB5A899FA5AE9F24117C4B1FE649286651ECE45B3DC2007CB8A163BF05",
  "98DA48361C55D39A69163FA8FD24CF5F83655D23DCA3AD961C62F356208552BB",
  "9ED529077096966D670C354E4ABC9804F1746C08CA18217C32905E462E36CE3B",
  "E39E772C180E86039B2783A2EC07A28FB5C55DF06F4C52C9DE2BCBF695581718",
  "3995497CEA956AE515D2261898FA051015728E5A8AAAC42DAD33170D04507A33",
  "A85521ABDF1CBA64ECFB850458DBEF0A8AEA71575D060C7DB3970F85A6E1E4C7",
  "ABF5AE8CDB0933D71E8C94E04A25619DCEE3D2261AD2EE6BF12FFA06D98A0864",
  "D87602733EC86A64521F2B18177B200CBBE117577A615D6C770988C0BAD946E2",
  "08E24FA074E5AB3143DB5BFCE0FD108E4B82D120A93AD2CAFFFFFFFFFFFFFFFF",
].join(""));
const G = 5n;
const NLEN = 384;
const enc = new TextEncoder();
const dec = new TextDecoder();

function modPow(b, e, m) {
  let r = 1n;
  b %= m;
  while (e > 0n) {
    if (e & 1n) r = (r * b) % m;
    b = (b * b) % m;
    e >>= 1n;
  }
  return r;
}
function bytesToBig(u) {
  let h = "";
  for (const x of u) h += x.toString(16).padStart(2, "0");
  return h ? BigInt("0x" + h) : 0n;
}
// Big-endian bytes, as short as possible, or left-padded to len.
function bigToBytes(x, len) {
  let h = x.toString(16);
  if (h.length % 2) h = "0" + h;
  let u = new Uint8Array(h.length / 2);
  for (let i = 0; i < u.length; i++) u[i] = parseInt(h.substr(2 * i, 2), 16);
  if (len && u.length < len) {
    const p = new Uint8Array(len);
    p.set(u, len - u.length);
    u = p;
  }
  return u;
}
function cat(...parts) {
  const r = new Uint8Array(parts.reduce((s, x) => s + x.length, 0));
  let o = 0;
  for (const x of parts) { r.set(x, o); o += x.length; }
  return r;
}
function b64(u) { let s = ""; for (const x of u) s += String.fromCharCode(x); return btoa(s); }
function unb64(s) { const t = atob(s), u = new Uint8Array(t.length); for (let i = 0; i < t.length; i++) u[i] = t.charCodeAt(i); return u; }
function rnd(n) { return crypto.getRandomValues(new Uint8Array(n)); }
function same(a, b) {
  if (a.length !== b.length) return false;
  let d = 0;
  for (let i = 0; i < a.length; i++) d |= a[i] ^ b[i];
  return d === 0;
}
async function H(...parts) { return new Uint8Array(await crypto.subtle.digest("SHA-256", cat(...parts))); }

// One request at a time: secret-passwords waits for each call.
let port = null;
let waiter = null;
let session = null;

function connect() {
  if (port) return;
  const mine = chrome.runtime.connectNative("com.apple.passwordmanager");
  port = mine;
  mine.onMessage.addListener((m) => {
    if (port !== mine) return;
    if (typeof m.payload === "string") { try { m.payload = JSON.parse(m.payload); } catch (e) { /* keep the text */ } }
    if (waiter && waiter.match(m)) { const w = waiter; waiter = null; clearTimeout(w.timer); w.ok(m); }
  });
  mine.onDisconnect.addListener(() => {
    if (port !== mine) return;
    const why = (chrome.runtime.lastError && chrome.runtime.lastError.message) || "the native host closed";
    port = null;
    session = null;
    if (waiter) { const w = waiter; waiter = null; clearTimeout(w.timer); w.fail(new Error(why)); }
  });
}
// The answers have no id, so a late one would look like the answer for the next item. After a
// timeout the session ends, and the other items fail with "not paired" (055).
function drop() {
  const p = port;
  port = null;
  session = null;
  if (p) p.disconnect();
}
function request(msg, match, ms) {
  connect();
  if (waiter) return Promise.reject(new Error("busy"));
  return new Promise((ok, fail) => {
    waiter = { match, ok, fail, timer: setTimeout(() => { waiter = null; drop(); fail(new Error("no answer from the Passwords helper")); }, ms) };
    port.postMessage(msg);
  });
}

async function seal(body) {
  const key = await crypto.subtle.importKey("raw", session.key, "AES-GCM", false, ["encrypt"]);
  const iv = rnd(16);
  const ct = new Uint8Array(await crypto.subtle.encrypt({ name: "AES-GCM", iv, tagLength: 128 }, key, enc.encode(JSON.stringify(body))));
  return JSON.stringify({ TID: session.tid, SDATA: b64(cat(ct, iv)) });
}
async function open(v) {
  const o = typeof v === "string" ? JSON.parse(v) : v;
  if (o.TID !== session.tid) throw new Error("an answer for another session");
  const d = unb64(o.SDATA);
  const key = await crypto.subtle.importKey("raw", session.key, "AES-GCM", false, ["decrypt"]);
  return JSON.parse(dec.decode(await crypto.subtle.decrypt({ name: "AES-GCM", iv: d.slice(0, 16), tagLength: 128 }, key, d.slice(16))));
}
// The answer to cmd 6 comes as cmd 4 and has no QID: take the next message with SMSG.
async function query(cmd, qid, body) {
  if (!session || !session.key) throw new Error("not paired");
  // The helper of macOS stops (NSDictionary with nil) when the message has no url.
  const msg = { cmd, tabId: 0, frameId: 0, url: body.URL || body.NURL || "", payload: JSON.stringify({ QID: qid, SMSG: await seal(body) }) };
  const r = await request(msg, (m) => !!(m.payload && m.payload.SMSG), 20000);
  return open(r.payload.SMSG);
}
async function entries(site, user) {
  const r = await query(5, "CmdGetPassword4LoginName", { ACT: 2, URL: site, USR: user });
  return { status: r.STATUS, list: (r.Entries || []).filter((e) => e.USR === user) };
}

globalThis.api = {
  async hello() {
    const r = await request({ cmd: 14 }, (m) => m.cmd === 14, 10000);
    return r.capabilities || {};
  },
  // MSG 0 → MSG 1. macOS shows the code after this call.
  async startPairing(name) {
    const a = bytesToBig(rnd(32));
    session = { I: bytesToBig(rnd(16)), a };
    session.A = modPow(G, a, N);
    session.tid = b64(bigToBytes(session.I));
    const m0 = { TID: session.tid, MSG: 0, A: b64(bigToBytes(session.A)), VER: "1.0", PROTO: [1] };
    const r = await request({ cmd: 2, msg: JSON.stringify({ QID: "m0", PAKE: b64(enc.encode(JSON.stringify(m0))), HSTBRSR: name }) },
      (m) => m.cmd === 2 && m.payload && m.payload.QID === "m0", 30000);
    const m1 = JSON.parse(dec.decode(unb64(r.payload.PAKE)));
    if (m1.TID !== session.tid || Number(m1.MSG) !== 1) throw new Error("an unexpected pairing answer");
    if (Number(m1.PROTO) !== 1) throw new Error("the Passwords helper wants protocol " + m1.PROTO);
    session.m1 = m1;
    return true;
  },
  // MSG 2 → MSG 3: the code is the SRP password.
  async finishPairing(code) {
    const salt = unb64(session.m1.s);
    const B = bytesToBig(unb64(session.m1.B));
    if (B % N === 0n) throw new Error("a bad pairing answer");
    const x = bytesToBig(await H(salt, await H(enc.encode(session.tid + ":" + code))));
    const v = modPow(G, x, N);
    const k = bytesToBig(await H(bigToBytes(N), bigToBytes(G, NLEN)));
    const u = bytesToBig(await H(bigToBytes(session.A, NLEN), bigToBytes(B, NLEN)));
    const base = (((B - ((k * v) % N)) % N) + N) % N;
    const K = await H(bigToBytes(modPow(base, session.a + u * x, N)));
    const hn = await H(bigToBytes(N));
    const hg = await H(bigToBytes(G, NLEN));
    for (let i = 0; i < hn.length; i++) hn[i] ^= hg[i];
    const A = bigToBytes(session.A);
    const M = await H(hn, await H(enc.encode(session.tid)), salt, A, bigToBytes(B), K);
    const proof = await H(A, M, K);
    const m2 = { TID: session.tid, MSG: 2, M: b64(M) };
    const r = await request({ cmd: 2, msg: JSON.stringify({ QID: "m2", PAKE: b64(enc.encode(JSON.stringify(m2))) }) },
      (m) => m.cmd === 2 && m.payload && m.payload.QID === "m2", 30000);
    const m3 = JSON.parse(dec.decode(unb64(r.payload.PAKE)));
    delete session.a;
    delete session.m1;
    if (m3.ErrCode !== 0 || !m3.HAMK || !same(unb64(m3.HAMK), proof)) { session = null; throw new Error("pairing failed (wrong code?)"); }
    session.key = K.slice(0, 16);
    return true;
  },
  // ACT 4: add, or change the password of the item for site and user.
  async push(site, user, value) {
    const r = await query(6, "CmdSetPassword4LoginName_URL", { ACT: 4, URL: "", USR: "", PWD: "", NURL: site, NUSR: user, NPWD: value });
    return { status: r.STATUS };
  },
  async compare(site, user, value) {
    const e = await entries(site, user);
    return { status: e.status, found: e.list.length, same: e.list.some((x) => x.PWD === value) };
  },
  async take(site, user) {
    const e = await entries(site, user);
    if (e.list.length !== 1) return { status: e.status, found: e.list.length };
    return { status: e.status, found: 1, value: e.list[0].PWD };
  },
};
