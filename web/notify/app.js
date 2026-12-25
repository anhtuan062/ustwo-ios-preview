// UsTwo Notify Client — Standalone PWA pairing + VAPID PushManager.subscribe + Safe Deep Link Bridge

const STORAGE = {
  baseUrl: "ustwo.notify.base_url",
  grantToken: "ustwo.notify.grant_token",
  pairingId: "ustwo.notify.pairing_id",
  clientSecret: "ustwo.notify.client_secret",
  shortCode: "ustwo.notify.short_code",
};

const $ = (id) => document.getElementById(id);

function urlBase64ToUint8Array(base64String) {
  const padding = "=".repeat((4 - (base64String.length % 4)) % 4);
  const base64 = (base64String + padding).replace(/-/g, "+").replace(/_/g, "/");
  const raw = atob(base64);
  const out = new Uint8Array(raw.length);
  for (let i = 0; i < raw.length; i++) out[i] = raw.charCodeAt(i);
  return out;
}

function getBaseUrl() {
  return (localStorage.getItem(STORAGE.baseUrl) || "").replace(/\/+$/, "");
}

function isStandaloneMode() {
  return window.matchMedia("(display-mode: standalone)").matches || window.navigator.standalone === true;
}

let swRegistration = null;

async function init() {
  // Handle deep link bridge from notificationclick (?open=ustwo://...)
  const params = new URLSearchParams(window.location.search);
  const openTarget = params.get("open");
  if (openTarget && openTarget.startsWith("ustwo://")) {
    $("open-bridge").classList.remove("hidden");
    $("open-native-btn").setAttribute("href", openTarget);
  }

  $("api-base").value = getBaseUrl();

  const banner = $("env-banner");
  const hasPush = "serviceWorker" in navigator && "PushManager" in window && "Notification" in window;
  if (!isStandaloneMode()) {
    banner.textContent = "Bạn đang mở trong trình duyệt thường. Trên iPhone, hãy bấm Chia sẻ → Thêm vào Màn hình chính rồi mở lại từ biểu tượng UsTwo Notify để bật Web Push.";
    banner.classList.remove("hidden");
  } else if (!hasPush) {
    banner.textContent = "Trình duyệt/iOS này chưa hỗ trợ Web Push. Chat trong ứng dụng UsTwo vẫn hoạt động và tự đồng bộ khi mở.";
    banner.classList.remove("hidden");
  }

  if ("serviceWorker" in navigator) {
    try {
      swRegistration = await navigator.serviceWorker.register("./sw.js", { scope: "./" });
    } catch (err) {
      $("push-status").textContent = `Không thể đăng ký Service Worker: ${err.message}`;
    }
  }

  renderState();
}

function renderState() {
  const token = localStorage.getItem(STORAGE.grantToken);
  const code = localStorage.getItem(STORAGE.shortCode);

  if (token) {
    $("pair-status").textContent = "Đã liên kết (quyền Notify riêng biệt)";
    $("pair-status").className = "status-pill ok";
    $("pair-code-box").classList.add("hidden");
    $("claim-pair-btn").classList.add("hidden");
    $("open-ustwo-pair").classList.add("hidden");
    $("enable-push-btn").disabled = false;
    $("test-push-btn").disabled = false;
    $("unlink-btn").classList.remove("hidden");
  } else if (code) {
    $("pair-status").textContent = "Đang chờ bạn duyệt trong UsTwo";
    $("pair-status").className = "status-pill pending";
    $("pair-code-box").textContent = `Mã ghép: ${code}`;
    $("pair-code-box").classList.remove("hidden");
    $("claim-pair-btn").classList.remove("hidden");
    $("open-ustwo-pair").classList.remove("hidden");
    $("enable-push-btn").disabled = true;
    $("test-push-btn").disabled = true;
    $("unlink-btn").classList.add("hidden");
  } else {
    $("pair-status").textContent = "Chưa liên kết";
    $("pair-status").className = "status-pill";
    $("pair-code-box").classList.add("hidden");
    $("claim-pair-btn").classList.add("hidden");
    $("open-ustwo-pair").classList.add("hidden");
    $("enable-push-btn").disabled = true;
    $("test-push-btn").disabled = true;
    $("unlink-btn").classList.add("hidden");
  }
}

$("save-endpoint-btn").addEventListener("click", () => {
  const val = $("api-base").value.trim().replace(/\/+$/, "");
  if (!val.startsWith("https://")) {
    alert("URL máy chủ phải bắt đầu bằng https://");
    return;
  }
  localStorage.setItem(STORAGE.baseUrl, val);
  $("push-status").textContent = "Đã lưu địa chỉ máy chủ HTTPS.";
});

$("start-pair-btn").addEventListener("click", async () => {
  const base = getBaseUrl();
  if (!base) {
    alert("Vui lòng lưu URL máy chủ Supabase HTTPS ở Bước 1 trước.");
    return;
  }
  const res = await fetch(`${base}/functions/v1/widget-api/pair/start`, {
    method: "POST",
    headers: { "Content-Type": "application/json" },
    body: JSON.stringify({ purpose: "notify", device_label: "iPhone UsTwo Notify" }),
  });
  const data = await res.json().catch(() => null);
  if (!res.ok || !data?.short_code) {
    $("push-status").textContent = `Không tạo được mã ghép (${data?.error || res.status}).`;
    return;
  }
  localStorage.setItem(STORAGE.pairingId, data.pairing_id);
  localStorage.setItem(STORAGE.clientSecret, data.client_secret);
  localStorage.setItem(STORAGE.shortCode, data.short_code);
  renderState();
});

$("claim-pair-btn").addEventListener("click", async () => {
  const base = getBaseUrl();
  const pairing_id = localStorage.getItem(STORAGE.pairingId);
  const client_secret = localStorage.getItem(STORAGE.clientSecret);
  if (!base || !pairing_id || !client_secret) return;

  const res = await fetch(`${base}/functions/v1/widget-api/pair/claim`, {
    method: "POST",
    headers: { "Content-Type": "application/json" },
    body: JSON.stringify({ pairing_id, client_secret }),
  });
  const data = await res.json().catch(() => null);
  if (res.status === 202) {
    $("push-status").textContent = "Chưa thấy lượt duyệt. Hãy mở UsTwo → Hai đứa → Widget & Thông báo và bấm Duyệt.";
    return;
  }
  if (!res.ok || !data?.access_token) {
    localStorage.removeItem(STORAGE.shortCode);
    localStorage.removeItem(STORAGE.pairingId);
    localStorage.removeItem(STORAGE.clientSecret);
    $("push-status").textContent = `Mã đã hết hạn hoặc bị từ chối (${data?.error || res.status}). Hãy tạo mã mới.`;
    renderState();
    return;
  }
  localStorage.setItem(STORAGE.grantToken, data.access_token);
  localStorage.removeItem(STORAGE.shortCode);
  localStorage.removeItem(STORAGE.pairingId);
  localStorage.removeItem(STORAGE.clientSecret);
  $("push-status").textContent = "Liên kết thành công! Bây giờ bấm 'Bật thông báo'.";
  renderState();
});

$("enable-push-btn").addEventListener("click", async () => {
  const base = getBaseUrl();
  const token = localStorage.getItem(STORAGE.grantToken);
  if (!base || !token || !swRegistration) return;

  if (Notification.permission === "denied") {
    $("push-status").textContent = "Quyền thông báo đang bị từ chối. Mở Cài đặt iPhone → Thông báo → UsTwo Notify để bật lại.";
    return;
  }

  // Must request permission directly inside user click gesture
  const perm = await Notification.requestPermission();
  if (perm !== "granted") {
    $("push-status").textContent = "Bạn chưa cấp quyền thông báo. Bạn có thể bật lại bất kỳ lúc nào.";
    return;
  }

  const keyRes = await fetch(`${base}/functions/v1/web-push-api/vapid-public-key`);
  const keyJson = await keyRes.json().catch(() => null);
  if (!keyRes.ok || !keyJson?.vapid_public_key) {
    $("push-status").textContent = "Máy chủ chưa cấu hình VAPID_PUBLIC_KEY.";
    return;
  }

  let sub = await swRegistration.pushManager.getSubscription();
  if (!sub) {
    sub = await swRegistration.pushManager.subscribe({
      userVisibleOnly: true,
      applicationServerKey: urlBase64ToUint8Array(keyJson.vapid_public_key),
    });
  }

  const subRes = await fetch(`${base}/functions/v1/web-push-api/subscribe`, {
    method: "POST",
    headers: {
      "Content-Type": "application/json",
      Authorization: `Bearer ${token}`,
    },
    body: JSON.stringify(sub.toJSON()),
  });

  if (subRes.ok) {
    $("push-status").textContent = "Đã đăng ký Web Push thành công! Bấm 'Gửi thông báo thử' để kiểm tra trên iPhone.";
  } else {
    $("push-status").textContent = `Lỗi đăng ký với máy chủ (${subRes.status}).`;
  }
});

$("test-push-btn").addEventListener("click", async () => {
  const base = getBaseUrl();
  const token = localStorage.getItem(STORAGE.grantToken);
  if (!base || !token) return;
  const res = await fetch(`${base}/functions/v1/web-push-api/test-self`, {
    method: "POST",
    headers: { Authorization: `Bearer ${token}` },
  });
  $("push-status").textContent = res.ok
    ? "Đã xếp hàng thông báo thử trên máy chủ. Khóa màn hình hoặc thoát ra Màn hình chính để kiểm tra."
    : `Không gửi được thông báo thử (${res.status}).`;
});

$("unlink-btn").addEventListener("click", async () => {
  const base = getBaseUrl();
  const token = localStorage.getItem(STORAGE.grantToken);
  if (swRegistration) {
    const sub = await swRegistration.pushManager.getSubscription();
    if (sub) await sub.unsubscribe().catch(() => {});
  }
  if (base && token) {
    await fetch(`${base}/functions/v1/web-push-api/unsubscribe`, {
      method: "POST",
      headers: { Authorization: `Bearer ${token}` },
    }).catch(() => {});
    await fetch(`${base}/functions/v1/widget-api/revoke`, {
      method: "POST",
      headers: { Authorization: `Bearer ${token}` },
    }).catch(() => {});
  }
  localStorage.removeItem(STORAGE.grantToken);
  $("push-status").textContent = "Đã ngắt liên kết UsTwo Notify trên máy này.";
  renderState();
});

init();
