// UsTwo Notify Client — 1-Tap Pre-Approved & Auto-Claim PWA + VAPID PushManager + Focused Deep-Link Landing (U55)

const DEFAULT_BASE_URL = "https://bzlqntkqrvtbqvudzpmd.supabase.co";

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
  return (localStorage.getItem(STORAGE.baseUrl) || DEFAULT_BASE_URL).replace(/\/+$/, "");
}

function isStandaloneMode() {
  return window.matchMedia("(display-mode: standalone)").matches || window.navigator.standalone === true;
}

function parseHashParams() {
  const rawHash = (window.location.hash || "").replace(/^#/, "");
  return new URLSearchParams(rawHash);
}

let swRegistration = null;
let autoClaimBusy = false;

async function claimPairing({ silent = false } = {}) {
  if (autoClaimBusy) return false;
  const base = getBaseUrl();
  const pairing_id = localStorage.getItem(STORAGE.pairingId);
  const client_secret = localStorage.getItem(STORAGE.clientSecret);
  if (!base || !pairing_id || !client_secret) return false;

  autoClaimBusy = true;
  try {
    const res = await fetch(`${base}/functions/v1/widget-api/pair/claim`, {
      method: "POST",
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify({ pairing_id, client_secret }),
    });
    const data = await res.json().catch(() => null);
    if (res.status === 202) {
      if (!silent) {
        $("push-status").textContent = "Đang chờ xác nhận từ UsTwo. Hãy bấm Mở lại UsTwo để tự duyệt.";
      }
      return false;
    }
    if (!res.ok || !data?.access_token) {
      localStorage.removeItem(STORAGE.shortCode);
      localStorage.removeItem(STORAGE.pairingId);
      localStorage.removeItem(STORAGE.clientSecret);
      if (!silent) {
        $("push-status").textContent = `Liên kết đã hết hạn hoặc bị từ chối (${data?.error || res.status}). Hãy bấm Kết nối nhanh 1 chạm lại.`;
      }
      renderState();
      return false;
    }
    localStorage.setItem(STORAGE.grantToken, data.access_token);
    localStorage.removeItem(STORAGE.shortCode);
    localStorage.removeItem(STORAGE.pairingId);
    localStorage.removeItem(STORAGE.clientSecret);
    if (window.location.hash) {
      history.replaceState(null, "", window.location.pathname + window.location.search);
    }
    $("push-status").textContent = "Đã kết nối tự động thành công. Bấm Bật thông báo bên dưới là xong.";
    renderState();
    return true;
  } finally {
    autoClaimBusy = false;
  }
}

async function init() {
  // Push-landing mode: when opened from a notification (?open=ustwo://...), show focused bridge only
  const params = new URLSearchParams(window.location.search);
  const hashParams = parseHashParams();
  const openTarget = params.get("open");
  if (openTarget && openTarget.startsWith("ustwo://")) {
    $("open-bridge").classList.remove("hidden");
    $("open-native-btn").setAttribute("href", openTarget);
    $("wizard-flow").classList.add("hidden");
    const toggleBtn = $("toggle-setup-btn");
    if (toggleBtn) {
      toggleBtn.classList.remove("hidden");
      toggleBtn.addEventListener("click", () => {
        $("wizard-flow").classList.toggle("hidden");
      });
    }
  }

  // Auto-fill Supabase server URL from ?api=... or #api=... or built-in default
  const apiParam = hashParams.get("api") || params.get("api");
  if (apiParam && apiParam.startsWith("https://")) {
    localStorage.setItem(STORAGE.baseUrl, apiParam.replace(/\/+$/, ""));
  } else if (!localStorage.getItem(STORAGE.baseUrl)) {
    localStorage.setItem(STORAGE.baseUrl, DEFAULT_BASE_URL);
  }

  $("api-base").value = getBaseUrl();

  // Check for 1-tap pre-approved handoff (#pid=...&sec=...) from UsTwo iOS app
  const prePid = hashParams.get("pid");
  const preSec = hashParams.get("sec");
  const hasPreApproved = Boolean(prePid && preSec);

  const banner = $("env-banner");
  const hasPush = "serviceWorker" in navigator && "PushManager" in window && "Notification" in window;
  if (!isStandaloneMode()) {
    if (hasPreApproved) {
      // Keep #pid=...&sec=... intact so iOS Add-to-Home-Screen saves the pre-approved bookmark!
      banner.textContent = "Liên kết đã duyệt sẵn! Hãy bấm nút Chia sẻ ở thanh dưới → Thêm vào Màn hình chính, rồi mở biểu tượng UsTwo Notify ngoài Màn hình chính để tự kích hoạt.";
    } else {
      banner.textContent = "Trên iPhone, hãy mở bằng Safari → Chia sẻ → Thêm vào Màn hình chính, rồi mở lại từ biểu tượng UsTwo Notify.";
    }
    banner.classList.remove("hidden");
  } else if (!hasPush) {
    banner.textContent = "Trình duyệt hiện tại chưa hỗ trợ Web Push. Tin nhắn trong UsTwo vẫn tự đồng bộ khi bạn mở app.";
    banner.classList.remove("hidden");
  }

  if ("serviceWorker" in navigator) {
    try {
      swRegistration = await navigator.serviceWorker.register("./sw.js", { scope: "./" });
    } catch (err) {
      $("push-status").textContent = `Không thể đăng ký Service Worker: ${err.message}`;
    }
  }

  // In standalone Home-Screen PWA, claim pre-approved pairing automatically!
  if (isStandaloneMode() && hasPreApproved && !localStorage.getItem(STORAGE.grantToken)) {
    localStorage.setItem(STORAGE.pairingId, prePid);
    localStorage.setItem(STORAGE.clientSecret, preSec);
    await claimPairing({ silent: false });
  } else if (!localStorage.getItem(STORAGE.grantToken) && localStorage.getItem(STORAGE.pairingId)) {
    await claimPairing({ silent: true });
  }

  // Auto-claim the moment user switches back from UsTwo app after 1-tap approval!
  const tryAutoClaimOnReturn = () => {
    if (document.visibilityState === "hidden") return;
    if (!localStorage.getItem(STORAGE.grantToken) && localStorage.getItem(STORAGE.pairingId)) {
      claimPairing({ silent: true });
    }
  };
  document.addEventListener("visibilitychange", tryAutoClaimOnReturn);
  window.addEventListener("focus", tryAutoClaimOnReturn);
  window.addEventListener("pageshow", tryAutoClaimOnReturn);

  renderState();
}

function updateStepIndicator(activeStep) {
  const dots = document.querySelectorAll("#step-progress .step-dot");
  dots.forEach((el) => {
    const step = Number(el.getAttribute("data-step"));
    el.classList.toggle("done", step < activeStep);
    el.classList.toggle("active", step === activeStep);
  });
}

function renderState() {
  const base = getBaseUrl();
  const token = localStorage.getItem(STORAGE.grantToken);
  const code = localStorage.getItem(STORAGE.shortCode);

  if (!base) {
    updateStepIndicator(1);
  } else if (!token) {
    updateStepIndicator(2);
  } else {
    updateStepIndicator(3);
  }

  if (token) {
    $("pair-status").textContent = "Đã kết nối với UsTwo";
    $("pair-status").className = "status-pill ok";
    $("pair-code-box").classList.add("hidden");
    $("claim-pair-btn").classList.add("hidden");
    $("open-ustwo-pair").classList.add("hidden");
    $("start-pair-btn").classList.add("hidden");
    $("enable-push-btn").disabled = false;
    $("test-push-btn").disabled = false;
    $("unlink-btn").classList.remove("hidden");
  } else if (code) {
    const pairLink = `ustwo://pair?purpose=notify&code=${encodeURIComponent(code)}`;
    $("pair-status").textContent = "Đang chờ UsTwo tự duyệt";
    $("pair-status").className = "status-pill pending";
    $("pair-code-box").textContent = code;
    $("pair-code-box").classList.remove("hidden");
    $("claim-pair-btn").classList.remove("hidden");
    $("open-ustwo-pair").setAttribute("href", pairLink);
    $("open-ustwo-pair").classList.remove("hidden");
    $("start-pair-btn").classList.remove("hidden");
    $("enable-push-btn").disabled = true;
    $("test-push-btn").disabled = true;
    $("unlink-btn").classList.add("hidden");
  } else {
    $("pair-status").textContent = "Chưa liên kết";
    $("pair-status").className = "status-pill";
    $("pair-code-box").classList.add("hidden");
    $("claim-pair-btn").classList.add("hidden");
    $("open-ustwo-pair").classList.add("hidden");
    $("start-pair-btn").classList.remove("hidden");
    $("enable-push-btn").disabled = true;
    $("test-push-btn").disabled = true;
    $("unlink-btn").classList.add("hidden");
  }
}

$("save-endpoint-btn").addEventListener("click", () => {
  const val = $("api-base").value.trim().replace(/\/+$/, "");
  if (!val.startsWith("https://")) {
    $("push-status").textContent = "URL máy chủ phải bắt đầu bằng https://";
    return;
  }
  localStorage.setItem(STORAGE.baseUrl, val);
  $("push-status").textContent = "Đã lưu địa chỉ máy chủ.";
  renderState();
});

$("start-pair-btn").addEventListener("click", async () => {
  const base = getBaseUrl();
  if (!base) {
    $("push-status").textContent = "Chưa có địa chỉ máy chủ.";
    return;
  }
  const res = await fetch(`${base}/functions/v1/widget-api/pair/start`, {
    method: "POST",
    headers: { "Content-Type": "application/json" },
    body: JSON.stringify({ purpose: "notify", device_label: "iPhone UsTwo Notify" }),
  });
  const data = await res.json().catch(() => null);
  if (!res.ok || !data?.short_code) {
    $("push-status").textContent = `Không tạo được phiên kết nối (${data?.error || res.status}).`;
    return;
  }
  localStorage.setItem(STORAGE.pairingId, data.pairing_id);
  localStorage.setItem(STORAGE.clientSecret, data.client_secret);
  localStorage.setItem(STORAGE.shortCode, data.short_code);
  renderState();

  // Immediately launch UsTwo app via 1-tap deep link so user NEVER has to copy or type the 6-char code!
  const pairLink = `ustwo://pair?purpose=notify&code=${encodeURIComponent(data.short_code)}`;
  $("push-status").textContent = "Đang mở UsTwo để tự duyệt kết nối. Xong bạn quay lại trang này.";
  window.location.href = pairLink;
});

$("claim-pair-btn").addEventListener("click", async () => {
  await claimPairing({ silent: false });
});

$("enable-push-btn").addEventListener("click", async () => {
  const base = getBaseUrl();
  const token = localStorage.getItem(STORAGE.grantToken);
  if (!base || !token || !swRegistration) return;

  if (Notification.permission === "denied") {
    $("push-status").textContent = "Quyền thông báo đang bị tắt. Mở Cài đặt iPhone → Thông báo → UsTwo Notify để bật lại.";
    return;
  }

  const perm = await Notification.requestPermission();
  if (perm !== "granted") {
    $("push-status").textContent = "Bạn chưa bật quyền thông báo. Bạn có thể bật lại bất kỳ lúc nào.";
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
    $("push-status").textContent = "Đã bật thông báo thành công. Bạn có thể gửi thử một thông báo ngay.";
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
    ? "Đã gửi thông báo thử. Khóa màn hình hoặc thoát ra Màn hình chính để xem."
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
  $("push-status").textContent = "Đã ngắt liên kết UsTwo Notify trên thiết bị này.";
  renderState();
});

init();
