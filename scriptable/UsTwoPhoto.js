// Variables used by Scriptable.
// These must be at the very top of the file. Do not edit.
// icon-color: deep-brown; icon-glyph: heart;

/**
 * UsTwoPhoto.js — Widget ảnh dự phòng chạy độc lập trên Scriptable (iOS) (U54).
 * - Hỗ trợ điền sẵn DEFAULT_PUBLIC_BASE_URL (chỉ URL public HTTPS, KHÔNG chứa token hay khóa bí mật).
 * - Lưu quyền tối thiểu trong Scriptable Keychain (không ghi token ra iCloud Drive).
 * - Dùng chung API /functions/v1/widget-api với WidgetKit (quyền độc lập).
 * - Không mở hộp thoại khi đang chạy ở chế độ Widget; caption tối đa 2 dòng gọn ở mép dưới.
 */

// Tùy chọn điền sẵn URL dự án Supabase công khai khi đóng gói cho hai người (không bí mật).
const DEFAULT_PUBLIC_BASE_URL = "";

const KC = {
  endpoint: "ustwo.scriptable.endpoint",
  token: "ustwo.scriptable.grant_token",
  pairingId: "ustwo.scriptable.pairing_id",
  clientSecret: "ustwo.scriptable.client_secret",
  shortCode: "ustwo.scriptable.short_code",
  etag: "ustwo.scriptable.etag",
  showCaption: "ustwo.scriptable.show_caption",
};

function kcGet(key) {
  return Keychain.contains(key) ? Keychain.get(key) : null;
}

function kcSet(key, val) {
  if (val === null || val === undefined || val === "") {
    if (Keychain.contains(key)) Keychain.remove(key);
  } else {
    Keychain.set(key, String(val));
  }
}

function clearAllAuth() {
  [KC.token, KC.pairingId, KC.clientSecret, KC.shortCode, KC.etag].forEach((k) => kcSet(k, null));
}

function normalizeEndpoint(raw) {
  const trimmed = String(raw || "").trim().replace(/\/+$/, "");
  if (!trimmed.startsWith("https://")) return null;
  if (trimmed.endsWith("/widget-api")) return trimmed;
  return `${trimmed}/functions/v1/widget-api`;
}

function resolveEndpoint() {
  return kcGet(KC.endpoint) || normalizeEndpoint(DEFAULT_PUBLIC_BASE_URL);
}

async function apiJson(url, method, body, headers = {}) {
  const req = new Request(url);
  req.method = method;
  req.timeoutInterval = 10;
  req.headers = { "Content-Type": "application/json", ...headers };
  if (body !== undefined && body !== null) {
    req.body = JSON.stringify(body);
  }
  let data = null;
  try {
    data = await req.loadJSON();
  } catch {
    data = null;
  }
  return { status: req.response?.statusCode ?? 0, data, headers: req.response?.headers ?? {} };
}

async function tryClaimPending(base) {
  const pid = kcGet(KC.pairingId);
  const secret = kcGet(KC.clientSecret);
  if (!pid || !secret) return null;
  const res = await apiJson(`${base}/pair/claim`, "POST", { pairing_id: pid, client_secret: secret });
  if (res.status === 200 && res.data?.access_token) {
    kcSet(KC.token, res.data.access_token);
    kcSet(KC.pairingId, null);
    kcSet(KC.clientSecret, null);
    kcSet(KC.shortCode, null);
    return res.data.access_token;
  }
  if (res.status === 410 || res.status === 403) {
    kcSet(KC.pairingId, null);
    kcSet(KC.clientSecret, null);
    kcSet(KC.shortCode, null);
  }
  return null;
}

async function fetchWidgetPayload() {
  const base = resolveEndpoint();
  if (!base) return { state: "need_setup", note: "Mở Scriptable để kết nối UsTwo" };

  let token = kcGet(KC.token);
  if (!token) token = await tryClaimPending(base);
  if (!token) {
    const code = kcGet(KC.shortCode);
    return {
      state: "unpaired",
      note: code ? `Mã ${code} · Duyệt trong UsTwo` : "Mở Scriptable để lấy mã ghép",
    };
  }

  const headers = { Authorization: `Bearer ${token}` };
  const etag = kcGet(KC.etag);
  if (etag) headers["If-None-Match"] = etag;

  const res = await apiJson(`${base}/latest`, "GET", null, headers);
  if (res.status === 401 || res.status === 403) {
    clearAllAuth();
    return { state: "revoked", note: "Quyền đã bị thu hồi — mở Scriptable để kết nối lại" };
  }
  if (res.status === 204) {
    return { state: "empty", note: "Chưa có ảnh mới" };
  }
  if (res.status === 429) {
    return { state: "ratelimit", note: "Đang chờ làm mới" };
  }
  if (res.status !== 200 || !res.data?.moment_id) {
    return { state: "offline", note: "Chạm để mở UsTwo" };
  }

  if (res.data.version) kcSet(KC.etag, res.data.version);
  const thumbPath = String(res.data.thumbnail_path || "").replace(/^\/+/, "");
  const imgReq = new Request(`${base}/${thumbPath}`);
  imgReq.timeoutInterval = 10;
  imgReq.headers = { Authorization: `Bearer ${token}` };
  let img = null;
  try {
    img = await imgReq.loadImage();
  } catch {
    img = null;
  }
  return { state: "ready", meta: res.data, image: img };
}

function buildWidget(result) {
  const w = new ListWidget();
  w.backgroundColor = new Color("#FCF8F3");
  w.refreshAfterDate = new Date(Date.now() + 20 * 60 * 1000);
  const showCaption = kcGet(KC.showCaption) !== "false";

  if (result.state === "ready" && result.meta) {
    w.url = result.meta.deep_link || `ustwo://moment/${result.meta.moment_id}`;
    if (result.image) {
      w.backgroundImage = result.image;
      w.setPadding(8, 10, 8, 10);
    }
    w.addSpacer();

    if (showCaption) {
      const stack = w.addStack();
      stack.layoutVertically();
      stack.backgroundColor = new Color("#301A16", 0.58);
      stack.cornerRadius = 8;
      stack.setPadding(5, 8, 5, 8);

      const sender = stack.addText(result.meta.sender_name || "UsTwo");
      sender.font = Font.semiboldSystemFont(10);
      sender.textColor = Color.white();
      sender.lineLimit = 1;

      if (result.meta.caption) {
        const cap = stack.addText(result.meta.caption);
        cap.font = Font.regularSystemFont(11);
        cap.textColor = Color.white();
        cap.lineLimit = 2;
      }
    }
  } else {
    w.url = "ustwo://home";
    w.setPadding(14, 14, 14, 14);
    const title = w.addText("UsTwo");
    title.font = Font.semiboldSystemFont(15);
    title.textColor = new Color("#8B1125");
    w.addSpacer(6);
    const sub = w.addText(result.note || "Chạm để mở UsTwo");
    sub.font = Font.regularSystemFont(12);
    sub.textColor = new Color("#685F5B");
    sub.lineLimit = 3;
  }
  return w;
}

async function startPairingFlow(base) {
  const start = await apiJson(`${base}/pair/start`, "POST", {
    purpose: "scriptable",
    device_label: Device.name() || "iPhone Scriptable",
  });
  if (start.status === 200 && start.data?.short_code) {
    kcSet(KC.pairingId, start.data.pairing_id);
    kcSet(KC.clientSecret, start.data.client_secret);
    kcSet(KC.shortCode, start.data.short_code);
    const info = new Alert();
    info.title = `Mã ghép: ${start.data.short_code}`;
    info.message =
      "Mã hết hạn sau 5 phút. Mở UsTwo → Hai đứa → Cài đặt → Ảnh trên widget → Hướng dẫn cài đặt → chọn Scriptable rồi nhập mã này.";
    info.addAction("Mở UsTwo");
    info.addCancelAction("Xong");
    if ((await info.presentAlert()) === 0) {
      Safari.open("ustwo://home");
    }
  } else {
    const err = new Alert();
    err.title = "Không tạo được mã ghép";
    err.message = "Kiểm tra lại địa chỉ máy chủ và kết nối mạng.";
    await err.presentAlert();
  }
}

async function runInteractiveMenu() {
  const menu = new Alert();
  menu.title = "UsTwo · Scriptable";
  const hasToken = Boolean(kcGet(KC.token));
  menu.message = hasToken
    ? "Đã kết nối với UsTwo."
    : "Chưa kết nối. Scriptable chỉ tải ảnh được phép hiện trên widget.";
  menu.addAction("1. Kết nối / Lấy mã ghép 6 ký tự");
  menu.addAction("2. Xem thử widget ảnh");
  menu.addAction(kcGet(KC.showCaption) === "false" ? "3. Bật hiện chú thích ảnh" : "3. Ẩn chú thích (chỉ hiện ảnh)");
  menu.addAction("4. Đổi URL máy chủ nâng cao");
  menu.addDestructiveAction("5. Ngắt kết nối & xóa quyền");
  menu.addCancelAction("Đóng");

  const idx = await menu.presentSheet();
  if (idx === 0) {
    const preconfigured = resolveEndpoint();
    if (preconfigured) {
      kcSet(KC.endpoint, preconfigured);
      await startPairingFlow(preconfigured);
      return;
    }
    const prompt = new Alert();
    prompt.title = "Địa chỉ máy chủ UsTwo";
    prompt.message = "Nhập URL dự án Supabase HTTPS (chỉ cần nhập 1 lần)";
    prompt.addTextField("https://...", kcGet(KC.endpoint) || "");
    prompt.addAction("Tạo mã ghép");
    prompt.addCancelAction("Hủy");
    if ((await prompt.presentAlert()) === 0) {
      const base = normalizeEndpoint(prompt.textFieldValue(0));
      if (!base) {
        const err = new Alert();
        err.title = "URL không hợp lệ";
        err.message = "Địa chỉ phải bắt đầu bằng https://";
        await err.presentAlert();
        return;
      }
      kcSet(KC.endpoint, base);
      await startPairingFlow(base);
    }
  } else if (idx === 1) {
    const result = await fetchWidgetPayload();
    const w = buildWidget(result);
    await w.presentSmall();
  } else if (idx === 2) {
    const next = kcGet(KC.showCaption) === "false" ? "true" : "false";
    kcSet(KC.showCaption, next);
    const done = new Alert();
    done.title = next === "true" ? "Đã bật chú thích" : "Đã ẩn chú thích (chỉ hiện ảnh)";
    await done.presentAlert();
  } else if (idx === 3) {
    const prompt = new Alert();
    prompt.title = "Đổi URL máy chủ";
    prompt.addTextField("https://...", kcGet(KC.endpoint) || DEFAULT_PUBLIC_BASE_URL);
    prompt.addAction("Lưu");
    prompt.addCancelAction("Hủy");
    if ((await prompt.presentAlert()) === 0) {
      const base = normalizeEndpoint(prompt.textFieldValue(0));
      if (base) kcSet(KC.endpoint, base);
    }
  } else if (idx === 4) {
    const base = resolveEndpoint();
    const token = kcGet(KC.token);
    if (base && token) {
      await apiJson(`${base}/revoke`, "POST", {}, { Authorization: `Bearer ${token}` });
    }
    clearAllAuth();
    const done = new Alert();
    done.title = "Đã ngắt kết nối Scriptable";
    await done.presentAlert();
  }
}

if (config.runsInWidget) {
  const result = await fetchWidgetPayload();
  const widget = buildWidget(result);
  Script.setWidget(widget);
  Script.complete();
} else {
  await runInteractiveMenu();
  Script.complete();
}
