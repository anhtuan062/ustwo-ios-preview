/* UsTwo Notify Service Worker — caches ONLY static UI shell, NEVER auth responses or chat content. */
const SHELL_CACHE = "ustwo-notify-shell-v1";
const STATIC_ASSETS = [
  "./",
  "./index.html",
  "./styles.css",
  "./app.js",
  "./manifest.webmanifest",
  "./icons/icon-192.png",
  "./icons/apple-touch-icon.png",
];

self.addEventListener("install", (event) => {
  event.waitUntil(
    caches.open(SHELL_CACHE).then((cache) => cache.addAll(STATIC_ASSETS)).then(() => self.skipWaiting())
  );
});

self.addEventListener("activate", (event) => {
  event.waitUntil(
    caches.keys()
      .then((keys) => Promise.all(keys.filter((k) => k !== SHELL_CACHE).map((k) => caches.delete(k))))
      .then(() => self.clients.claim())
  );
});

self.addEventListener("fetch", (event) => {
  const req = event.request;
  if (req.method !== "GET") return;
  const url = new URL(req.url);
  // Only cache same-origin static UI shell files
  if (url.origin !== self.location.origin) return;
  event.respondWith(
    caches.match(req).then((cached) => cached || fetch(req))
  );
});

// Discreet Web Push handler: ALWAYS displays a visible notification via showNotification (no silent push)
self.addEventListener("push", (event) => {
  let payload = {
    title: "UsTwo",
    body: "Bạn có cập nhật mới",
    tag: "ustwo-default",
    deepLink: "ustwo://home",
  };
  if (event.data) {
    try {
      const parsed = event.data.json();
      payload = {
        title: typeof parsed.title === "string" && parsed.title.length <= 60 ? parsed.title : "UsTwo",
        body: typeof parsed.body === "string" && parsed.body.length <= 140 ? parsed.body : "Bạn có cập nhật mới",
        tag: typeof parsed.tag === "string" ? parsed.tag : "ustwo-default",
        deepLink: typeof parsed.deepLink === "string" && parsed.deepLink.startsWith("ustwo://") ? parsed.deepLink : "ustwo://home",
      };
    } catch {
      // Safe discreet fallback if payload is empty/malformed
    }
  }

  event.waitUntil(
    self.registration.showNotification(payload.title, {
      body: payload.body,
      tag: payload.tag,
      icon: "./icons/icon-192.png",
      badge: "./icons/icon-192.png",
      data: { deepLink: payload.deepLink },
    })
  );
});

// Notification click opens/focuses same-origin bridge page so user taps "Mở UsTwo" explicitly (iOS Web Push safe pattern)
self.addEventListener("notificationclick", (event) => {
  event.notification.close();
  const deepLink = event.notification.data?.deepLink || "ustwo://home";
  const targetUrl = new URL(`./index.html?open=${encodeURIComponent(deepLink)}`, self.location.origin).toString();

  event.waitUntil(
    self.clients.matchAll({ type: "window", includeUncontrolled: true }).then((clients) => {
      for (const client of clients) {
        if (client.url.startsWith(self.location.origin) && "focus" in client) {
          client.navigate(targetUrl);
          return client.focus();
        }
      }
      return self.clients.openWindow(targetUrl);
    })
  );
});
