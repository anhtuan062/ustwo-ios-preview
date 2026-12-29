"use strict";
const ui = (id) => document.getElementById(id);
const copy = { offline: "Chưa kết nối được máy chủ. Hãy thử lại.", storage: "Thiết bị chưa lưu được liên kết. Hãy mở UsTwo Notify từ Màn hình chính." };
const initial = new URL(location.href);
const incoming = initial.searchParams.has("open");
const bridge = incoming ? { route: NotifyRoutes.destination(initial.searchParams.get("open")), kind: initial.searchParams.get("kind") } : null;
const obsoleteLink = Boolean(initial.hash) || ["pid", "sec", "api", "token"].some((key) => initial.searchParams.has(key));
initial.hash = "";
initial.search = "";
history.replaceState(null, "", initial.href);
try {
  for (const key of Object.keys(localStorage)) {
    if (/^(?:ustwo[._-].*(?:notify|push)|ustwo_notify)/i.test(key)) localStorage.removeItem(key);
  }
} catch { /* private browsing may disable localStorage */ }
const installed = matchMedia("(display-mode: standalone)").matches || navigator.standalone === true;
let server = "", db, credentials = {}, registration, vapid, busy = false, reconciling = false, reconcilingGeneration = 0;
let pendingTimer, lastClaim = 0, lastTest = 0;

function notice(message = "") { ui("feedback").textContent = message; }
function show(id) {
  for (const element of document.querySelectorAll("main > section")) element.hidden = element.id !== id;
  ui("help").hidden = !installed || ["bridge", "loading"].includes(id);
}
function normalize(value) {
  try {
    const url = new URL(value.trim());
    if (url.protocol !== "https:" || url.username || url.password || url.search || url.hash ||
        !["", "/"].includes(url.pathname)) return "";
    return url.origin;
  } catch { return ""; }
}
async function openStorage() {
  return new Promise((resolve, reject) => {
    const request = indexedDB.open("ustwo-notify-v2:" + new URL("./", document.baseURI).pathname, 1);
    request.onupgradeneeded = () => request.result.createObjectStore("state");
    request.onsuccess = () => resolve(request.result);
    request.onerror = reject;
  });
}
function storage(key, value) {
  return new Promise((resolve, reject) => {
    const reading = value === undefined;
    const tx = db.transaction("state", reading ? "readonly" : "readwrite");
    const store = tx.objectStore("state");
    const request = reading ? store.get(key) : value === null ? store.delete(key) : store.put(value, key);
    tx.oncomplete = () => resolve(request.result);
    tx.onerror = reject;
    tx.onabort = reject;
  });
}
async function save(value) {
  await storage("grant:" + server, value);
  credentials = value || {};
}
async function api(service, route, options = {}) {
  if (!server || !navigator.onLine) throw Error("OFFLINE");
  const headers = { Accept: "application/json" };
  if (options.body !== undefined) headers["Content-Type"] = "application/json";
  if (options.auth && credentials.token) headers.Authorization = "Bearer " + credentials.token;
  const response = await fetch(server + "/functions/v1/" + service + route, {
    method: options.method || (options.body === undefined ? "GET" : "POST"),
    body: options.body === undefined ? undefined : JSON.stringify(options.body),
    headers, cache: "no-store", redirect: "error", credentials: "omit", referrerPolicy: "no-referrer", signal: AbortSignal.timeout(9000),
  });
  return { status: response.status, ok: response.ok, data: await response.json().catch(() => ({})) };
}
function validPending() {
  const p = credentials.pending;
  return p && Date.parse(p.expires_at) > Date.now() && /^[A-Z0-9]{6}$/.test(p.short_code);
}
function linkScreen() {
  show("link");
  const valid = validPending();
  ui("start").hidden = Boolean(valid);
  ui("pending").hidden = !valid;
  clearTimeout(pendingTimer);
  if (valid) {
    const p = credentials.pending;
    ui("code").textContent = p.short_code;
    ui("expiry").textContent = "Có hiệu lực đến " + new Date(p.expires_at).toLocaleTimeString("vi-VN", { hour: "2-digit", minute: "2-digit" });
    ui("approval").href = "ustwo://pair?purpose=notify&code=" + encodeURIComponent(p.short_code);
    pendingTimer = setTimeout(() => {
      if (!ui("link").hidden && !validPending()) { linkScreen(); notice("Mã đã hết hạn. Hãy tạo mã mới."); }
    }, Math.max(10, Date.parse(p.expires_at) - Date.now()));
  }
}
function guarded(id, run) {
  return async () => {
    if (busy) return;
    busy = true;
    const element = ui(id);
    element.disabled = true;
    notice();
    try { await run(); } catch { notice(copy.offline); }
    finally { busy = false; if (id !== "enable") element.disabled = false; }
  };
}
async function claim() {
  if (!validPending()) { linkScreen(); notice("Mã đã hết hạn. Hãy tạo mã mới."); return; }
  lastClaim = Date.now();
  const { pairing_id, client_secret } = credentials.pending;
  const result = await api("widget-api", "/pair/claim", { body: { pairing_id, client_secret } });
  if (result.status === 202) { notice("Mã vẫn đang chờ xác nhận trong UsTwo."); return; }
  if ([403, 404, 410].includes(result.status)) {
    await save(null); linkScreen(); notice("Mã đã hết hạn, bị hủy hoặc đã dùng. Hãy tạo mã mới."); return;
  }
  if (!result.ok || result.data.companion_type !== "notify" || !result.data.access_token) throw Error("CLAIM");
  await save({ token: result.data.access_token, grant: result.data.grant_id, expires: result.data.expires_at });
  await reconcile();
}
function supported() {
  return isSecureContext && "serviceWorker" in navigator && "PushManager" in window && "Notification" in window;
}
function decodeKey(key) {
  const bytes = atob(key.replace(/-/g, "+").replace(/_/g, "/"));
  return Uint8Array.from(bytes, (value) => value.charCodeAt(0));
}
function keyMatches(subscription) {
  const old = subscription?.options?.applicationServerKey;
  return old && old.byteLength === vapid.byteLength && new Uint8Array(old).every((byte, index) => byte === vapid[index]);
}
async function reconcile() {
  if (reconciling) return;
  reconciling = true;
  const generation = ++reconcilingGeneration;
  try {
    if (!server) { show("problem"); notice("Nhập địa chỉ HTTPS trong Trợ giúp kết nối hoặc mở từ UsTwo."); return; }
    if (!credentials.token || (credentials.expires && Date.parse(credentials.expires) <= Date.now())) {
      if (credentials.token) await save(null);
      linkScreen();
      return;
    }
    show("permission");
    const button = ui("enable");
    button.disabled = true;
    ui("permission-title").textContent = "Bật thông báo";
    if (!supported()) { ui("permission-help").textContent = "Thiết bị chưa hỗ trợ Web Push. Trên iPhone, mở UsTwo Notify từ Màn hình chính."; return; }
    registration = await navigator.serviceWorker.register(new URL("./sw.js", document.baseURI));
    const active = registration.active ? registration : await Promise.race([
      navigator.serviceWorker.ready, new Promise((_, reject) => setTimeout(() => reject(Error("SW")), 9000)),
    ]);
    registration = active;
    const [key, subscription] = await Promise.all([
      api("web-push-api", "/vapid-public-key"),
      registration.pushManager.getSubscription(),
    ]);
    const status = await api("web-push-api", "/status", { method: "POST", body: { endpoint: subscription?.endpoint || null }, auth: true });
    if (generation !== reconcilingGeneration) return;
    if (status.status === 401) { await save(null); linkScreen(); notice("Quyền đã hết hạn hoặc bị thu hồi. Hãy liên kết lại."); return; }
    if (!status.ok) throw Error("STATUS");
    if (Notification.permission === "denied") {
      ui("permission-help").textContent = "Mở Cài đặt iPhone → Thông báo → UsTwo Notify để cho phép, rồi kiểm tra lại.";
      return;
    }
    if (!key.ok || !key.data.vapid_public_key) {
      ui("permission-help").textContent = "Máy chủ chưa cấu hình khóa Web Push. Hãy kiểm tra lại sau.";
      return;
    }
    vapid = decodeKey(key.data.vapid_public_key);
    if (vapid.length !== 65 || vapid[0] !== 4) throw Error("VAPID");
    if (Notification.permission === "granted" && subscription && keyMatches(subscription) && status.data.registered === true) { show("connected"); return; }
    button.disabled = false;
    button.textContent = Notification.permission === "granted" ? "Đăng ký Web Push" : "Bật thông báo";
    ui("permission-help").textContent = subscription && !keyMatches(subscription)
      ? "Khóa Web Push đã thay đổi. Bấm Đăng ký Web Push để cập nhật."
      : "Chọn Cho phép khi iPhone hỏi.";
  } catch {
    if (generation === reconcilingGeneration) { show("problem"); notice(copy.offline); }
  } finally { reconciling = false; }
}
async function unlink() {
  let confirmed = !credentials.token && !validPending();
  try {
    if (credentials.token) {
      const r = await api("widget-api", "/revoke", { body: {}, auth: true });
      confirmed = r.ok && r.data.revoked === true;
    } else if (validPending()) {
      const { pairing_id, client_secret } = credentials.pending;
      const r = await api("widget-api", "/pair/cancel", { body: { pairing_id, client_secret } });
      confirmed = [200, 404, 410].includes(r.status);
    }
  } catch { /* explicitly report unconfirmed revocation */ }
  if (registration) {
    const subscriptions = await registration.pushManager.getSubscription().catch(() => null);
    await subscriptions?.unsubscribe().catch(() => false);
    for (const notification of await registration.getNotifications().catch(() => [])) notification.close();
  }
  await save(null);
  return confirmed;
}
ui("start").onclick = guarded("start", async () => {
  if (validPending()) return linkScreen();
  const r = await api("widget-api", "/pair/start", { body: { purpose: "notify", device_label: "iPhone UsTwo Notify" } });
  if (r.status === 429) { notice("Bạn thao tác quá nhanh. Hãy thử lại sau."); return; }
  if (!r.ok || !r.data.client_secret) throw Error("PAIR");
  await save({ pending: r.data });
  linkScreen();
});
ui("claim").onclick = guarded("claim", claim);
ui("manual").ontoggle = () => { if (ui("manual").open && !validPending()) ui("start").focus(); };
ui("retry").onclick = guarded("retry", reconcile);
ui("repair").onclick = guarded("repair", reconcile);
ui("enable").onclick = guarded("enable", async () => {
  if (!registration || !vapid || !supported()) return;
  const permission = Notification.permission === "default" ? await Notification.requestPermission() : Notification.permission;
  if (permission !== "granted") { await reconcile(); notice("Quyền thông báo chưa được cấp."); return; }
  try {
    let subscription = await registration.pushManager.getSubscription();
    if (subscription && !keyMatches(subscription)) {
      const unregistered = await api("web-push-api", "/unsubscribe", { body: { endpoint: subscription.endpoint }, auth: true });
      if (!unregistered.ok) throw Error("UNSUBSCRIBE");
      if (!(await subscription.unsubscribe())) throw Error("LOCAL_UNSUBSCRIBE");
      subscription = null;
    }
    subscription ||= await registration.pushManager.subscribe({ userVisibleOnly: true, applicationServerKey: vapid });
    const r = await api("web-push-api", "/subscribe", { body: subscription.toJSON(), auth: true });
    if (!r.ok || !r.data.subscribed) throw Error("SUBSCRIBE");
    await reconcile();
  } catch {
    ui("enable").disabled = false;
    ui("enable").textContent = "Thử đăng ký lại";
    notice("Chưa lưu được đăng ký Web Push. Bạn có thể thử lại.");
  }
});
ui("test").onclick = guarded("test", async () => {
  if (Date.now() - lastTest < 30000) { notice("Hãy chờ trước khi gửi lại thông báo thử."); return; }
  lastTest = Date.now();
  const r = await api("web-push-api", "/test-self", { body: {}, auth: true });
  notice(r.data.state === "accepted" ? "Dịch vụ đã nhận yêu cầu gửi thử."
    : r.ok && r.data.queued ? "Đã xếp hàng thông báo thử cho thiết bị này."
    : "Chưa gửi được thông báo thử.");
});
ui("unlink").onclick = guarded("unlink", async () => {
  if (!window.confirm("Ngừng nhận thông báo trên thiết bị này?")) return;
  const confirmed = await unlink();
  await reconcile();
  notice(confirmed ? "Đã ngắt liên kết trên máy này." : "Đã xóa quyền cục bộ. Hãy thu hồi thiết bị trong UsTwo để xác nhận với máy chủ.");
});
ui("save-server").onclick = guarded("save-server", async () => {
  if (reconciling) return;
  const next = normalize(ui("server").value);
  if (!next) { notice("Nhập URL gốc HTTPS hợp lệ."); return; }
  if (server && server !== next && (credentials.token || validPending())) {
    if (!window.confirm("Đổi máy chủ sẽ ngắt liên kết hiện tại. Tiếp tục?")) return;
    const confirmed = await unlink();
    if (!confirmed) notice("Hãy thu hồi kết nối trong UsTwo trên máy chủ cũ.");
  }
  server = next;
  await storage("server", server);
  credentials = (await storage("grant:" + server)) || {};
  await reconcile();
});
ui("later").onclick = () => { if (installed) void start(); else show("install"); };
document.addEventListener("visibilitychange", () => {
  if (document.visibilityState === "visible" && installed && !busy && !ui("bridge").hidden) return;
  if (document.visibilityState === "visible" && installed && !busy && db) {
    if (validPending() && Date.now() - lastClaim >= 10000) void ui("claim").onclick();
    else void reconcile();
  }
});
async function start() {
  if (!installed) { show("install"); return; }
  try {
    db ||= await openStorage();
    const config = await fetch("./notify-config.json", { cache: "no-store" }).then((r) => r.json()).catch(() => ({}));
    const publicSiteServer = normalize(config.supabaseUrl || "");
    if (publicSiteServer) await storage("published-server", publicSiteServer);
    server = normalize((await storage("server")) || publicSiteServer || (await storage("published-server")) || "");
    ui("server").value = server;
    credentials = server ? (await storage("grant:" + server)) || {} : {};
    await reconcile();
    if (obsoleteLink) notice("Liên kết cũ đã được loại bỏ. Hãy tạo mã nếu cần ghép lại.");
  } catch { show("problem"); notice(copy.storage); }
}
if (bridge) {
  ui("bridge-title").textContent = NotifyRoutes.title(bridge.kind);
  ui("open-native").href = bridge.kind === "test" ? "ustwo://notify-settings" : bridge.route;
  show("bridge");
} else {
  void start();
}
