"use strict";
importScripts("./routes.js");
const PREFIX = "ustwo-notify-shell:";
const CACHE = PREFIX + self.registration.scope + ":v4";
const REQUIRED = ["./index.html", "./styles.css", "./app.js", "./routes.js"];
const OPTIONAL = ["./manifest.webmanifest", "./icons/apple-touch-icon.png", "./icons/icon-192.png", "./icons/icon-512.png",
  "./art/notify-bell.png", "./art/notify-connected.png", "./art/notify-icon.png", "./art/notify-invitation.png", "./art/notify-letter.png"];
const scope = new URL(self.registration.scope);
const shell = new URL("./index.html", scope).href;

self.addEventListener("install", (event) => {
  event.waitUntil((async () => {
    const cache = await caches.open(CACHE);
    await cache.addAll(REQUIRED.map((path) => new Request(new URL(path, scope), { cache: "reload" })));
    await Promise.allSettled(OPTIONAL.map((path) => cache.add(new URL(path, scope))));
    await self.skipWaiting();
  })());
});
self.addEventListener("activate", (event) => {
  event.waitUntil((async () => {
    const names = await caches.keys();
    await Promise.all(names.filter((name) => name.startsWith(PREFIX + self.registration.scope + ":") && name !== CACHE).map((name) => caches.delete(name)));
    await self.clients.claim();
  })());
});
self.addEventListener("fetch", (event) => {
  const url = new URL(event.request.url);
  if (event.request.method !== "GET" || url.origin !== scope.origin || !url.pathname.startsWith(scope.pathname)) return;
  if (event.request.mode === "navigate") {
    if (url.pathname === scope.pathname || url.href.split("?")[0] === shell) {
      event.respondWith(fetch(event.request).catch(async () => (await caches.open(CACHE)).match(shell)));
    }
    return;
  }
  const allowed = [...REQUIRED, ...OPTIONAL].some((path) => new URL(path, scope).href === url.href);
  if (allowed) event.respondWith(caches.open(CACHE).then(async (cache) => (await cache.match(event.request)) || fetch(event.request)));
});
self.addEventListener("push", (event) => {
  let payload = {};
  try { payload = event.data?.json() || {}; } catch { /* use discreet message */ }
  const kind = String(payload.kind || "");
  const tag = typeof payload.tag === "string" && /^[a-z0-9:_-]{1,100}$/i.test(payload.tag) ? payload.tag : new Date().toISOString();
  const sender = typeof payload.sender === "string" ? payload.sender.replace(/[\p{C}]/gu, "").trim().slice(0, 60) : "";
  const body = sender && (kind === "message" || kind === "moment")
    ? sender + (kind === "moment" ? " đã gửi một khoảnh khắc" : payload.voice === true ? " đã gửi một tin nhắn thoại" : " đã gửi một tin nhắn")
    : NotifyRoutes.title(kind);
  event.waitUntil(self.registration.showNotification("UsTwo Notify", {
    body, tag, icon: new URL("icons/icon-192.png", scope).href,
    data: { kind, route: NotifyRoutes.destination(payload.deepLink) },
  }));
});
self.addEventListener("notificationclick", (event) => {
  event.notification.close();
  event.waitUntil((async () => {
    const target = new URL("./index.html", scope);
    target.searchParams.set("open", NotifyRoutes.destination(event.notification.data?.route));
    target.searchParams.set("kind", event.notification.data?.kind || "");
    const windows = await self.clients.matchAll({ type: "window", includeUncontrolled: true });
    for (const client of windows) {
      const current = new URL(client.url);
      if (current.origin !== scope.origin || ![scope.pathname, new URL(shell).pathname].includes(current.pathname)) continue;
      const navigated = await client.navigate(target.href).catch(() => null);
      if (navigated) { await navigated.focus(); return; }
    }
    await self.clients.openWindow(target.href);
  })());
});
