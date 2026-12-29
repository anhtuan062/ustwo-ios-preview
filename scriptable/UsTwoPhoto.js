// Variables used by Scriptable.
// These must be at the very top of the file. Do not edit.
// icon-color: deep-brown; icon-glyph: heart;

const API_PATH = "/functions/v1/widget-api";
const SETTINGS = "ustwo://widget-settings";
const HOME = "ustwo://home";
const PREFIX = "ustwo.scriptable.";
const SETTINGS_KEY = PREFIX + "v2.configuration";
const UUID_PATTERN = /^[0-9a-f]{8}(?:-[0-9a-f]{4}){3}-[0-9a-f]{12}$/i;
const COLORS = { paper: "#FFFCFA", wine: "#800F2F", ink: "#261B19", muted: "#746762", surface: "#F4EEEB", blush: "#FBE9E0" };
const MAX_IMAGE_BYTES = 512 * 1024;

function keyRead(key) {
  return Keychain.contains(key) ? Keychain.get(key) : null;
}

function keyWrite(key, value) {
  if (value === null) {
    if (Keychain.contains(key)) Keychain.remove(key);
  } else {
    Keychain.set(key, JSON.stringify(value));
  }
}

function stored(key, fallback) {
  try { return JSON.parse(keyRead(key)) || fallback; } catch { return fallback; }
}

function normalizeEndpoint(raw) {
  const value = String(raw || "").trim();
  const match = /^https:\/\/([a-z0-9.-]+)(?::([0-9]+))?(\/[^?#\\%]*)?$/i.exec(value);
  if (!match || value.toUpperCase().includes("YOUR-")) return null;
  const host = match[1].toLowerCase();
  if (host.startsWith("127.") || host === "0.0.0.0") return null;
  if (!host.includes(".") || !host.split(".").every((part) => /^[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?$/i.test(part))) return null;
  const port = match[2] ? Number(match[2]) : 443;
  const path = (match[3] || "").replace(/\/+$/, "");
  if (port < 1 || port > 65535 || (path && path !== API_PATH)) return null;
  return "https://" + host + (port === 443 ? "" : ":" + port) + API_PATH;
}

function configuration() {
  const current = stored(SETTINGS_KEY, null);
  if (current) return { ...current, base: normalizeEndpoint(current.base) };
  const migrated = {
    base: normalizeEndpoint(keyRead(PREFIX + "endpoint")),
    caption: keyRead(PREFIX + "show_caption") !== "false",
    location: false,
    distance: false,
  };
  // The old token was global and can no longer be associated reliably with its issuer.
  for (const suffix of ["endpoint", "grant_token", "pairing_id", "client_secret", "short_code", "etag", "show_caption"]) {
    keyWrite(PREFIX + suffix, null);
  }
  keyWrite(SETTINGS_KEY, migrated);
  return migrated;
}

function stateKey(base) { return PREFIX + "v2.state." + encodeURIComponent(base); }
function authState(base) { return stored(stateKey(base), {}); }
function saveState(base, value) { keyWrite(stateKey(base), value); }
function time(value) { return typeof value === "string" ? Date.parse(value) : Number.NaN; }
function pairingLink(code) { return "ustwo://pair?purpose=scriptable&code=" + encodeURIComponent(code); }
function momentLink(id) { return "ustwo://moment/" + id.toLowerCase(); }
function runLink(action) {
  if (!["menu", "connect"].includes(action) || typeof URLScheme.forRunningScript !== "function") return SETTINGS;
  const url = URLScheme.forRunningScript();
  return url + (url.includes("?") ? "&" : "?") + "ustwoAction=" + action;
}

function header(response, name) {
  const match = Object.entries(response.headers || {}).find(([key]) => key.toLowerCase() === name);
  return match ? String(match[1]) : "";
}

async function api(base, route, options = {}) {
  const request = new Request(base + route);
  request.method = options.body ? "POST" : "GET";
  request.timeoutInterval = 7;
  request.onRedirect = () => null;
  const headers = { Accept: options.image ? "image/jpeg" : "application/json", "Cache-Control": "no-store" };
  if (options.token) headers.Authorization = "Bearer " + options.token;
  if (options.body) {
    headers["Content-Type"] = "application/json";
    request.body = JSON.stringify(options.body);
  }
  request.headers = headers;
  let bytes;
  try { bytes = await request.load(); } catch { /* inspect the response only */ }
  const response = request.response || {};
  const status = response.statusCode || 0;
  const contentType = header(response, "content-type").split(";")[0].trim().toLowerCase();
  let data = null;
  if (bytes && contentType === "application/json") {
    const string = bytes.toRawString();
    try { if (string && string.length <= 16384) data = JSON.parse(string); } catch { /* invalid response */ }
  } else if (bytes && options.image && status === 200 && contentType === "image/jpeg" &&
      Number(header(response, "content-length")) <= MAX_IMAGE_BYTES && isSmallJPEG(bytes.getBytes())) {
    data = Image.fromData(bytes);
  }
  return { status, data, retry: header(response, "retry-after") };
}

function isSmallJPEG(bytes) {
  if (bytes.length > MAX_IMAGE_BYTES || bytes[0] !== 0xff || bytes[1] !== 0xd8) return false;
  for (let offset = 2; offset + 4 <= bytes.length;) {
    if (bytes[offset++] !== 0xff) return false;
    while (bytes[offset] === 0xff) offset++;
    const marker = bytes[offset++];
    const length = bytes[offset] * 256 + bytes[offset + 1];
    if (length < 2 || offset + length > bytes.length || marker === 0xda || marker === 0xd9) return false;
    if (marker === 0xc0 || marker === 0xc2) {
      if (length < 8 || bytes[offset + 2] !== 8) return false;
      const width = bytes[offset + 5] * 256 + bytes[offset + 6];
      const height = bytes[offset + 3] * 256 + bytes[offset + 4];
      return width > 0 && height > 0 && Math.max(width, height) <= 1200;
    }
    offset += length;
  }
  return false;
}

function rateLimited(base, state, retry, now) {
  const numericSeconds = Number(retry);
  const retryDelay = retry && Number.isFinite(numericSeconds) ? numericSeconds * 1000 : time(retry) - now;
  const failures = Math.min(5, (state.failures || 0) + 1);
  const until = now + Math.max(30000 * 2 ** failures, Number.isFinite(retryDelay) ? retryDelay : 0);
  saveState(base, { ...authState(base), backoff: until, failures });
  return { state: "waiting", until };
}

function validPending(value, now) {
  return value && /^[A-Z0-9]{6}$/.test(value.short_code) && UUID_PATTERN.test(value.pairing_id) &&
    /^[a-f0-9]{64}$/.test(value.client_secret) && time(value.expires_at) > now;
}

function validGrant(value, now) {
  return value && value.companion_type === "scriptable" && UUID_PATTERN.test(value.grant_id) &&
    /^ustw_[a-z0-9_]{50,100}$/.test(value.access_token) && time(value.expires_at) > now;
}

function clearMatchingGrant(base, grant) {
  if (authState(base).grant?.grant_id === grant.grant_id) saveState(base, { expired: true });
}

function mapContent(raw, preferences, now, grantUntil) {
  if (!raw || !Object.prototype.hasOwnProperty.call(raw, "moment_id")) return null;
  const metadataGrantExpiry = time(raw.grant_expires_at);
  const expiry = Math.min(time(raw.expires_at), grantUntil, Number.isFinite(metadataGrantExpiry) ? metadataGrantExpiry : grantUntil);
  if (!(now < expiry) || (raw.moment_id !== null && !UUID_PATTERN.test(raw.moment_id))) return null;
  const id = raw.moment_id?.toLowerCase();
  const location = preferences.location && time(raw.location_expires_at) > now;
  const stale = raw.location_state === "stale" || time(raw.location_stale_at) <= now;
  let detail = null;
  if (location && stale && Number.isFinite(time(raw.partner_location_updated_at))) {
    const measured = new Date(raw.partner_location_updated_at);
    try {
      detail = "Cập nhật " + new Intl.DateTimeFormat("vi-VN", {
        timeZone: raw.timezone || "Asia/Ho_Chi_Minh", hour: "2-digit", minute: "2-digit", hourCycle: "h23",
      }).format(measured);
    } catch { /* missing timezone support */ }
  } else if (location && !stale && preferences.distance && time(raw.distance_expires_at) > now) {
    detail = raw.approximate_distance_text;
  }
  const label = typeof raw.day_counter_label === "string" ? raw.day_counter_label.trim() : "";
  const count = Number.isSafeInteger(raw.love_days_count) && raw.love_days_count > 0 && label
    ? (raw.love_days_count + (time(raw.day_counter_rollover_at) <= now ? 1 : 0)) + " " + label
    : raw.couple_name;
  const unread = Number.isSafeInteger(raw.additional_unseen_count) ? raw.additional_unseen_count : 0;
  const transitions = [expiry, time(raw.location_expires_at), time(raw.location_stale_at), time(raw.distance_expires_at), time(raw.day_counter_rollover_at)]
    .filter((date) => date > now);
  return {
    id, video: raw.media_kind === "video", name: raw.sender_name || raw.partner_name,
    caption: preferences.caption && typeof raw.caption === "string" ? raw.caption : null,
    badge: id && unread > 0 ? (unread > 99 ? "99+" : "+" + unread) : null,
    place: location ? raw.partner_location_label || "Vị trí của người ấy"
      : preferences.location && raw.location_state === "waiting" ? "Chưa cập nhật vị trí" : null,
    detail, map: location, count, until: Math.min(...transitions), expiry,
    thumb: id && typeof raw.thumbnail_path === "string" && raw.thumbnail_path.toLowerCase() === "/thumb/" + id ? "/thumb/" + id : null,
  };
}

async function fetchWidgetPayload(preferences, clock = Date.now) {
  const { base } = preferences;
  if (!base) return { state: "setup" };
  const now = clock();
  let state = authState(base);
  if (state.backoff > now) return { state: "waiting", until: state.backoff };
  if (state.grant && !validGrant(state.grant, now)) {
    saveState(base, { expired: true });
    return { state: "unpaired", expired: true };
  }
  if (!state.grant && state.pending) {
    const pending = state.pending;
    if (!validPending(pending, now)) {
      saveState(base, { expired: true });
      return { state: "unpaired", expired: true };
    }
    const claim = await api(base, "/pair/claim", { body: { pairing_id: pending.pairing_id, client_secret: pending.client_secret } });
    if (claim.status === 429) return rateLimited(base, state, claim.retry, clock());
    const latestState = authState(base);
    if (validGrant(latestState.grant, clock())) {
      state = latestState;
    } else if (claim.status === 200 && validGrant(claim.data, clock()) && latestState.pending?.pairing_id === pending.pairing_id) {
      state = { grant: claim.data };
      saveState(base, state);
    } else if ([403, 404, 410].includes(claim.status) || !validPending(pending, clock())) {
      if (latestState.pending?.pairing_id === pending.pairing_id) saveState(base, { expired: true });
      return { state: "unpaired", expired: true };
    } else {
      return { state: "pending", code: pending.short_code, until: time(pending.expires_at) };
    }
  }
  if (!state.grant) return { state: "unpaired", expired: state.expired };
  const grant = state.grant;
  const token = grant.access_token;
  const latest = await api(base, "/latest", { token });
  const activePreferences = configuration();
  if (activePreferences.base !== base || authState(base).grant?.grant_id !== grant.grant_id) return { state: "setup" };
  if ([401, 403].includes(latest.status)) {
    clearMatchingGrant(base, grant);
    return { state: "unpaired", expired: true };
  }
  if (latest.status === 429) return rateLimited(base, state, latest.retry, clock());
  if (latest.status === 204) return { state: "empty" };
  if (latest.status !== 200 || !latest.data) return { state: "offline" };
  let item = mapContent(latest.data, activePreferences, clock(), time(grant.expires_at));
  if (!item) return { state: "offline" };
  if (!item.thumb) {
    if (state.backoff || state.failures) saveState(base, { grant });
    return { state: "ready", item, until: item.until };
  }
  const poster = await api(base, item.thumb, { token, image: true });
  const current = configuration();
  if (current.base !== base || authState(base).grant?.grant_id !== grant.grant_id) return { state: "setup" };
  if (poster.status === 401) {
    clearMatchingGrant(base, grant);
    return { state: "unpaired", expired: true };
  }
  if (poster.status === 403) return { state: "empty" };
  if (poster.status === 429) return rateLimited(base, state, poster.retry, clock());
  if (state.backoff || state.failures) saveState(base, { grant });
  item = mapContent(latest.data, current, clock(), time(grant.expires_at));
  return item ? { state: "ready", item, image: poster.status === 200 ? poster.data : null, until: item.until } : { state: "empty" };
}

function color(name, opacity) { return new Color(COLORS[name] || name, opacity); }
function text(stack, value, size, tone, options = {}) {
  const node = stack.addText(value);
  if (options.serif) {
    try { node.font = new Font("Georgia-Bold", size); } catch { node.font = Font.semiboldSystemFont(size); }
  } else if (options.mono) {
    try { node.font = new Font("Menlo-Bold", size); } catch { node.font = Font.semiboldSystemFont(size); }
  } else {
    node.font = options.bold ? Font.semiboldSystemFont(size) : Font.systemFont(size);
  }
  node.textColor = color(tone);
  node.lineLimit = options.lines || 1;
  node.minimumScaleFactor = 0.72;
  if (options.center) node.centerAlignText();
  return node;
}

function symbol(stack, name, size, tone) {
  const graphic = SFSymbol.named(name);
  graphic.applyFont(Font.systemFont(size));
  const node = stack.addImage(graphic.image);
  node.imageSize = new Size(size, size);
  node.tintColor = color(tone);
  return node;
}

function centered(parent) {
  const row = parent.addStack();
  row.addSpacer();
  const content = row.addStack();
  content.layoutVertically();
  row.addSpacer();
  return content;
}

function posterBackground(image, width, height, shade) {
  const context = new DrawContext();
  context.size = new Size(width * 2, height * 2);
  context.respectScreenScale = false;
  const w = context.size.width, h = context.size.height;
  const scale = Math.max(w / image.size.width, h / image.size.height);
  const iw = image.size.width * scale, ih = image.size.height * scale;
  context.drawImageInRect(image, new Rect((w - iw) / 2, (h - ih) / 2, iw, ih));
  if (shade) {
    const top = h * (1 - shade);
    for (let band = 0; band < 32; band++) {
      const start = top + (h - top) * band / 32;
      const end = top + (h - top) * (band + 1) / 32;
      context.setFillColor(color("#000000", 0.82 * (band / 31) ** 1.15));
      context.fillRect(new Rect(0, Math.floor(start), w, Math.ceil(end) - Math.floor(start)));
    }
  }
  return context.getImage();
}

function emptyIllustration() {
  const context = new DrawContext();
  context.size = new Size(152, 90);
  context.respectScreenScale = true;
  context.setFillColor(color("blush"));
  context.fillEllipse(new Rect(14, 9, 124, 70));
  for (const [x, y, angle] of [[78, 38, 12], [30, 48, -12]]) {
    const paper = new DrawContext();
    paper.size = new Size(56, 58);
    const outline = new Path();
    outline.addRoundedRect(new Rect(1, 1, 54, 56), 4, 4);
    paper.addPath(outline);
    paper.setFillColor(color("paper"));
    paper.fillPath();
    paper.setFillColor(color("surface"));
    paper.fillRect(new Rect(6, 6, 44, 38));
    context.drawImageInRect(paper.getImage(), new Rect(x, y - 31, 52, 54), angle);
  }
  context.setTextColor(color("wine"));
  context.setFont(Font.systemFont(15));
  context.drawText("♥", new Point(75, 58));
  return context.getImage();
}

function addBadges(parent, item, onPhoto) {
  if (!item.video && !item.badge) return;
  const row = parent.addStack();
  row.centerAlignContent();
  const pill = (label, video) => {
    const badge = row.addStack();
    badge.centerAlignContent();
    badge.setPadding(3, 5, 3, 5);
    badge.cornerRadius = 9;
    badge.backgroundColor = onPhoto ? color("#000000", 0.54) : color("surface");
    const tone = onPhoto ? "#FFFFFF" : "wine";
    if (video) { symbol(badge, "play.fill", 8, tone); badge.addSpacer(3); }
    text(badge, label, 10, tone, { bold: true });
  };
  if (item.video) pill("Video", true);
  if (item.video && item.badge) row.addSpacer(4);
  if (item.badge) pill(item.badge, false);
  row.addSpacer();
}

function addLocation(parent, item, compact) {
  if (!item.place) return;
  const row = parent.addStack();
  row.topAlignContent();
  symbol(row, "mappin", 13, "wine");
  row.addSpacer(4);
  const lines = row.addStack();
  lines.layoutVertically();
  text(lines, item.place, compact ? 12 : 14, "ink", { bold: true });
  if (!compact && item.detail) {
    lines.addSpacer(2);
    text(lines, item.detail, 12, "muted");
  }
  if (!compact && item.map) row.url = "ustwo://map";
}

function addRefresh(row) {
  if (typeof row.addRefreshButton === "function") row.addRefreshButton("Làm mới");
}

function buildEmpty(parent, item, width) {
  const message = item.id ? (item.video ? "Chạm để phát video" : "Chạm để xem ảnh") : "Chưa có ảnh mới";
  if (item.id) addBadges(parent, item, false);
  parent.addSpacer();
  const paper = centered(parent).addImage(emptyIllustration());
  paper.imageSize = new Size(Math.min(106, width - 14), 63);
  text(centered(parent), message, 12, "ink", { lines: 2, center: true });
  parent.addSpacer();
}

function deviceWidth() {
  const screen = Device.screenSize();
  return Math.min(screen.width, screen.height);
}

function renderSmall(widget, result) {
  const { item = {}, image } = result;
  const width = Math.round(deviceWidth() * 0.42);
  widget.url = item.id ? momentLink(item.id) : HOME;
  widget.setPadding(10, 10, 10, 10);
  if (image && item.id) {
    widget.backgroundImage = posterBackground(image, width, width, item.name || item.caption ? 0.55 : 0);
    addBadges(widget, item, true);
    widget.addSpacer();
    if (item.name) text(widget, item.name, 18, "#FFFFFF", { serif: true });
    if (item.caption) text(widget, item.caption, 13, "#FFFFFF", { lines: 2 });
  } else {
    if (item.name) text(widget, item.name, 18, "wine", { serif: true });
    if (!item.id) addLocation(widget, item, true);
    buildEmpty(widget, item, width - 20);
  }
}

function renderMedium(widget, result) {
  const { item = {}, image } = result;
  const width = Math.round(deviceWidth() * 0.36);
  const height = Math.round(deviceWidth() * 0.36);
  widget.url = item.id ? momentLink(item.id) : HOME;
  widget.setPadding(10, 10, 10, 10);
  widget.addSpacer();
  const row = widget.addStack();
  row.centerAlignContent();
  row.spacing = 9;
  const left = row.addStack();
  left.layoutVertically();
  left.size = new Size(0, height);
  const heading = left.addStack();
  if (item.name) text(heading, item.name, 21, "wine", { serif: true });
  heading.addSpacer();
  addRefresh(heading);
  left.addSpacer();
  addLocation(left, item, false);
  left.addSpacer();
  if (item.count) {
    const days = left.addStack();
    days.centerAlignContent();
    symbol(days, "heart.fill", 13, "wine");
    days.addSpacer(5);
    text(days, item.count, 15, "wine", { serif: true });
  }
  const right = row.addStack();
  right.size = new Size(width, height);
  right.layoutVertically();
  right.setPadding(7, 7, 7, 7);
  right.cornerRadius = 16;
  right.backgroundColor = color("blush");
  if (item.id) right.url = momentLink(item.id);
  if (image && item.id) {
    right.backgroundImage = posterBackground(image, width, height, item.caption ? 0.47 : 0);
    addBadges(right, item, true);
    right.addSpacer();
    if (item.caption) text(right, item.caption, 12, "#FFFFFF", { lines: 2 });
  } else {
    buildEmpty(right, item, width);
  }
  widget.addSpacer();
}

function buildPairing(widget, result, family) {
  const pending = result.state === "pending";
  widget.url = pending ? pairingLink(result.code) : runLink("connect");
  widget.addSpacer();
  if (pending) {
    text(centered(widget), "Ghép Widget", family === "small" ? 18 : 23, "wine", { serif: true });
    widget.addSpacer(8);
    const chip = centered(widget);
    chip.backgroundColor = color("blush");
    chip.cornerRadius = 10;
    chip.setPadding(6, 10, 6, 10);
    text(chip, result.code.split("").join(family === "small" ? " " : "  "), family === "small" ? 17 : 23, "ink", { mono: true });
    widget.addSpacer(6);
    text(centered(widget), "Chạm để duyệt trong UsTwo", 12, "muted", { lines: 2, center: true });
  } else {
    symbol(centered(widget), "link", 29, "wine");
    widget.addSpacer(8);
    text(centered(widget), "Kết nối UsTwo", family === "small" ? 18 : 23, "wine", { serif: true });
    widget.addSpacer(8);
    const chip = centered(widget);
    chip.backgroundColor = color("wine");
    chip.cornerRadius = 16;
    chip.setPadding(6, 14, 6, 14);
    text(chip, result.expired ? "Tạo mã mới" : "Tạo mã", 13, "#FFFFFF", { bold: true });
  }
  widget.addSpacer();
}

function buildError(widget, state) {
  const wording = {
    setup: ["gearshape", "Thiết lập Widget", "Chạm để kết nối Scriptable", runLink("connect")],
    offline: ["wifi.exclamationmark", "Chưa thể cập nhật", "Chạm để thử lại trong Scriptable", runLink("menu")],
    waiting: ["clock", "Đang chờ làm mới", null, runLink("menu")],
    unsupported: ["rectangle", "Chọn kích thước Nhỏ hoặc Vừa", null, SETTINGS],
  };
  const [icon, title, detail, link] = wording[state] || wording.offline;
  widget.url = link;
  widget.addSpacer();
  symbol(centered(widget), icon, 24, "wine");
  widget.addSpacer(7);
  text(centered(widget), title, 17, "wine", { serif: true, lines: 2, center: true });
  if (detail) {
    widget.addSpacer(5);
    text(centered(widget), detail, 12, "muted", { lines: 2, center: true });
  }
  widget.addSpacer();
}

function buildWidget(result, family, now = Date.now()) {
  const widget = new ListWidget();
  widget.backgroundColor = color("paper");
  widget.setPadding(10, 10, 10, 10);
  widget.refreshAfterDate = new Date(result.state === "waiting" ? Math.max(now + 1000, result.until)
    : Math.min(now + 20 * 60 * 1000, result.until || Infinity));
  if (!["small", "medium"].includes(family)) buildError(widget, "unsupported");
  else if (result.state === "ready" || result.state === "empty") {
    if (family === "small") renderSmall(widget, result);
    else renderMedium(widget, result);
  } else if (result.state === "pending" || result.state === "unpaired") buildPairing(widget, result, family);
  else buildError(widget, result.state);
  return widget;
}

async function show(title, message) {
  const alert = new Alert();
  alert.title = title;
  alert.message = message;
  alert.addAction("Xong");
  await alert.presentAlert();
}

async function configureServer(preferences) {
  const alert = new Alert();
  alert.title = "Máy chủ UsTwo";
  alert.message = "Nhập URL HTTPS được xác nhận trong Cài đặt → Widget & Thông báo. Nếu đổi máy chủ, Scriptable sẽ bỏ quyền cục bộ cũ.";
  alert.addTextField("https://…", preferences.base || "");
  alert.addAction("Lưu máy chủ");
  alert.addCancelAction("Hủy");
  if (await alert.presentAlert() !== 0) return null;
  const base = normalizeEndpoint(alert.textFieldValue(0));
  if (!base) {
    await show("Địa chỉ chưa hợp lệ", "Dùng URL gốc HTTPS của Supabase hoặc đường dẫn kết thúc bằng /functions/v1/widget-api.");
    return null;
  }
  if (preferences.base && base !== preferences.base) {
    const removed = await revoke(preferences.base);
    if (!removed) await show("Quyền cục bộ đã được xóa", "Máy chủ cũ chưa xác nhận thu hồi. Hãy thu hồi Scriptable trong Widget & Thông báo trên máy chủ cũ.");
  }
  const next = { ...preferences, base };
  keyWrite(SETTINGS_KEY, next);
  return next;
}

async function cancelPending(base, pending) {
  return await api(base, "/pair/cancel", { body: { pairing_id: pending.pairing_id, client_secret: pending.client_secret } });
}

async function startPairing(preferences, replace = false) {
  const { base } = preferences;
  if (!base) return;
  const state = authState(base);
  const now = Date.now();
  if (validGrant(state.grant, now)) {
    await show("Scriptable đã kết nối", "Hãy hủy liên kết quyền hiện tại trước khi ghép với tài khoản khác.");
    return;
  }
  if (state.backoff > now) {
    await show("Đang chờ làm mới", "Hãy thử lại sau.");
    return;
  }
  if (validPending(state.pending, now) && !replace) {
    await showCode(state.pending);
    return;
  }
  if (validPending(state.pending, now)) {
    const old = await cancelPending(base, state.pending);
    if (![200, 404, 410].includes(old.status)) {
      await show("Chưa thể hủy mã đang chờ", "Giữ mã hiện tại và thử lại, hoặc đợi mã hết hạn.");
      return;
    }
  }
  const response = await api(base, "/pair/start", { body: { purpose: "scriptable", device_label: "iPhone Scriptable" } });
  if (response.status === 429) rateLimited(base, state, response.retry, Date.now());
  if (response.status !== 200 || !validPending(response.data, Date.now()) || configuration().base !== base) {
    await show("Chưa tạo được mã", "Kiểm tra máy chủ và thử lại sau.");
    return;
  }
  saveState(base, { pending: response.data });
  await showCode(response.data);
}

async function showCode(pending) {
  const alert = new Alert();
  alert.title = "Ghép Widget · " + pending.short_code;
  alert.message = "Chạm để duyệt trong UsTwo. Mã dùng một lần và có hạn 5 phút.";
  alert.addAction("Duyệt trong UsTwo");
  alert.addCancelAction("Để sau");
  if (await alert.presentAlert() === 0 && validPending(pending, Date.now())) Safari.open(pairingLink(pending.short_code));
}

async function revoke(base) {
  const state = authState(base);
  let confirmed = true;
  if (state.grant) {
    const result = await api(base, "/revoke", { token: state.grant.access_token, body: {} });
    confirmed = result.status === 200 && result.data?.revoked === true;
  } else if (validPending(state.pending, Date.now())) {
    const result = await cancelPending(base, state.pending);
    confirmed = [200, 404, 410].includes(result.status);
  }
  saveState(base, null);
  return confirmed;
}

async function editVisibility(preferences) {
  const visibility = new Alert();
  visibility.title = "Chỉ trên Widget Scriptable";
  visibility.message = "Các lựa chọn này chỉ có thể ẩn thêm so với quyền đã duyệt trong UsTwo.";
  visibility.addAction((preferences.caption ? "Ẩn" : "Hiện") + " chú thích");
  visibility.addAction((preferences.location ? "Ẩn" : "Hiện") + " vị trí");
  if (preferences.location) visibility.addAction((preferences.distance ? "Ẩn" : "Hiện") + " khoảng cách");
  visibility.addCancelAction("Xong");
  const action = await visibility.presentSheet();
  const field = ["caption", "location", "distance"][action];
  if (field) keyWrite(SETTINGS_KEY, { ...preferences, [field]: !preferences[field] });
}

async function showStatus(result) {
  const messages = {
    ready: "Đã tải dữ liệu hiện được phép. iOS tự chọn thời điểm làm mới Màn hình chính.",
    empty: "Đã kết nối. Chưa có ảnh được phép hiển thị.",
    pending: "Mã vẫn chờ duyệt trong UsTwo.",
    offline: "Chưa thể cập nhật. Hãy kiểm tra mạng hoặc máy chủ.",
    unpaired: "Cần mã mới để kết nối.",
    setup: "Hãy nhập địa chỉ máy chủ UsTwo.",
    waiting: "Máy chủ yêu cầu chờ trước khi làm mới.",
  };
  await show("UsTwo Scriptable", messages[result.state]);
}

async function runInteractiveMenu(preferences, action) {
  if (action === "connect") {
    await startPairing(preferences.base ? preferences : await configureServer(preferences) || {});
    return;
  }
  const menu = new Alert();
  menu.title = "UsTwo · Scriptable";
  const host = preferences.base?.slice(0, -API_PATH.length);
  menu.message = (host || "Chưa xác nhận máy chủ") + "\nWidget có thể đọc ảnh, tên, chú thích, số ngày và vị trí tóm tắt theo quyền đã chọn.";
  for (const item of [
    "Kết nối / đổi máy chủ", "Xem mã ghép hoặc tạo mã", "Tạo lại mã đang chờ", "Kiểm tra sau duyệt",
    "Xem thử Small", "Xem thử Medium", "Hiển thị chú thích, vị trí, khoảng cách", "Làm mới",
  ]) menu.addAction(item);
  menu.addDestructiveAction("Hủy liên kết");
  menu.addCancelAction("Đóng");
  const selected = await menu.presentSheet();
  if (selected === 0) {
    const next = await configureServer(preferences);
    if (next && !validGrant(authState(next.base).grant, Date.now())) await startPairing(next);
  } else if (selected === 1 || selected === 2) {
    await startPairing(preferences.base ? preferences : await configureServer(preferences) || {}, selected === 2);
  } else if (selected === 3 || selected === 7) {
    await showStatus(await fetchWidgetPayload(preferences));
  } else if (selected === 4 || selected === 5) {
    const family = selected === 4 ? "small" : "medium";
    const preview = buildWidget(await fetchWidgetPayload(preferences), family);
    if (family === "small") await preview.presentSmall();
    else await preview.presentMedium();
  } else if (selected === 6) {
    await editVisibility(preferences);
  } else if (selected === 8 && preferences.base) {
    const confirm = new Alert();
    confirm.title = "Hủy liên kết Scriptable?";
    confirm.message = "Scriptable sẽ xóa quyền cục bộ, kể cả khi không kết nối được máy chủ.";
    confirm.addDestructiveAction("Hủy liên kết");
    confirm.addCancelAction("Giữ kết nối");
    if (await confirm.presentAlert() === 0) {
      const confirmed = await revoke(preferences.base);
      await show("Đã xóa quyền cục bộ", confirmed ? "Kết nối Scriptable đã được hủy." : "Máy chủ chưa xác nhận. Hãy thu hồi Scriptable trong Widget & Thông báo.");
    }
  }
}

async function main() {
  try {
    if (config.runsInWidget) {
      const family = config.widgetFamily;
      let widget;
      try {
        const result = ["small", "medium"].includes(family) ? await fetchWidgetPayload(configuration()) : { state: "unsupported" };
        widget = buildWidget(result, family);
      } catch {
        widget = buildWidget({ state: "offline" }, family);
      }
      Script.setWidget(widget);
    } else if (config.runsInApp) {
      const input = args.queryParameters?.ustwoAction;
      await runInteractiveMenu(configuration(), input === "connect" ? input : "menu");
    }
  } finally {
    Script.complete();
  }
}

await main();
