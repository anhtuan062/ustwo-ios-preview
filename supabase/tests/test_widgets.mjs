import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import test from "node:test";
import vm from "node:vm";
import { safeThumbnail } from "../functions/widget-api/contract.ts";
import { widgetHandler } from "../functions/widget-api/handler.ts";

const fixture = JSON.parse(readFileSync(new URL("./fixtures/widget.json", import.meta.url), "utf8"));
const script = readFileSync(new URL("../../scriptable/UsTwoPhoto.js", import.meta.url), "utf8");
const endpoint = "https://a.example.test/functions/v1/widget-api";
const otherEndpoint = "https://b.example.test/functions/v1/widget-api";
const id = fixture.photo.moment_id;
const thumbRoute = "/thumb/" + id;
const token = "ustw_" + "a".repeat(64);
const pending = {
  pairing_id: "12345678-1234-4234-8234-123456789aaa", short_code: "AQ23WE",
  client_secret: "d".repeat(64), expires_at: "2026-12-29T17:03:00Z",
};
const grant = {
  grant_id: "12345678-1234-4234-8234-123456789bbb", companion_type: "scriptable",
  access_token: token, expires_at: fixture.photo.grant_expires_at,
};
const now = Date.parse(fixture.now);
const photoJPEG = Buffer.from(fixture.photoJpeg, "base64");
const posterJPEG = Buffer.from(fixture.posterJpeg, "base64");
const notifyRoot = new URL("../../web/notify/", import.meta.url);

test("NT03/NT05/NT06/NT13: PWA validates bridge routes and uses the supplied artwork", () => {
  const routesSource = readFileSync(new URL("routes.js", notifyRoot), "utf8");
  const routes = vm.runInNewContext(routesSource + "; NotifyRoutes;", {});
  const html = readFileSync(new URL("index.html", notifyRoot), "utf8");
  const worker = readFileSync(new URL("sw.js", notifyRoot), "utf8");
  const artwork = ["notify-bell.png", "notify-connected.png", "notify-icon.png", "notify-invitation.png", "notify-letter.png"];
  for (const filename of artwork) {
    const bytes = readFileSync(new URL("art/" + filename, notifyRoot));
    assert.equal(bytes.subarray(0, 8).toString("hex"), "89504e470d0a1a0a");
  }
  for (const filename of ["notify-bell.png", "notify-connected.png", "notify-icon.png", "notify-invitation.png", "notify-letter.png"]) {
    assert.ok(html.includes("./art/" + filename));
  }
  assert.ok(worker.includes("./art/notify-icon.png"));
  assert.equal(routes.destination("ustwo://chat?messageId=12345678-1234-4234-8234-123456789abc"),
    "ustwo://chat?messageId=12345678-1234-4234-8234-123456789abc");
  assert.equal(routes.destination("ustwo://calendar/12345678-1234-4234-8234-123456789abc"),
    "ustwo://calendar/12345678-1234-4234-8234-123456789abc");
  assert.equal(routes.destination("https://attacker.invalid/"), "ustwo://home");
  assert.equal(routes.destination("ustwo://pair?purpose=notify&code=AQ23WE"), "ustwo://home");
  assert.equal(routes.destination("ustwo://letter/12345678-1234-4234-8234-123456789abc?consume=true"), "ustwo://home");
});

function request(route, options = {}) {
  return new Request(endpoint + route, {
    method: options.body ? "POST" : "GET",
    headers: { ...options.headers, ...(options.token ? { Authorization: "Bearer " + options.token } : {}) },
    body: options.body && JSON.stringify(options.body),
  });
}

test("W04/W07/PRIV: sanitize genuine baseline JPEG and progressive poster, reject oversized and non-JPEG", () => {
  for (const input of [photoJPEG, posterJPEG]) {
    assert.ok(input.includes(Buffer.from("Exif")));
    const output = safeThumbnail(input);
    assert.ok(output);
    assert.ok(!Buffer.from(output).includes(Buffer.from("Synthetic fixture metadata")));
    assert.equal(output[0], 0xff);
    assert.equal(output.at(-1), 0xd9);
    assert.equal(safeThumbnail(input.subarray(0, input.length - 2)), null);
  }
  assert.equal(safeThumbnail(Buffer.alloc(512 * 1024 + 1)), null);
  assert.equal(safeThumbnail(Buffer.from("ftypmp42")), null);
});

test("W03: Edge retries a code collision, preserves 202, validates approval input, issues only scoped credentials", async () => {
  const calls = [];
  const results = [{ error: "CODE_COLLISION" }, { pairing_id: pending.pairing_id, short_code: pending.short_code, expires_at: pending.expires_at }];
  const handler = widgetHandler({
    rpc: async (name, params) => {
      calls.push([name, params]);
      if (name === "start_widget_pairing") return results.shift();
      return params.p_cancel ? { status: "cancelled" } : { status: "pending_approval" };
    },
    approve: async () => { throw new Error("should not be called"); },
    download: async () => { throw new Error("should not be called"); },
  });
  assert.equal((await handler(request("/pair/approve", { body: { purpose: "widgetkit", short_code: pending.short_code } }))).status, 401);
  assert.equal(calls.length, 0);
  const start = await handler(request("/pair/start", { body: { purpose: "scriptable" } }));
  const details = await start.json();
  assert.equal(details.short_code, pending.short_code);
  assert.equal(details.expires_at, pending.expires_at);
  assert.equal(calls.length, 2);
  assert.notEqual(calls[0][1].p_secret_hash, details.client_secret);
  const credentials = { pairing_id: details.pairing_id, client_secret: details.client_secret };
  const claim = await handler(request("/pair/claim", { body: credentials }));
  assert.equal(claim.status, 202);
  assert.ok(!Object.hasOwn(await claim.json(), "access_token"));
  const cancel = await handler(request("/pair/cancel", { body: credentials }));
  assert.deepEqual(await cancel.json(), { status: "cancelled" });
});

test("W05/W08/PRIV: Edge ignores stale conditional requests and classifies grant, resource, rate and server failures", async () => {
  let outcome = fixture.empty;
  const calls = [];
  const handler = widgetHandler({
    rpc: async (name, params) => {
      calls.push([name, params]);
      if (outcome === null) throw new Error("a private DB error");
      return outcome;
    },
    download: async () => { throw new Error("should not be called"); },
  });
  assert.equal((await handler(request("/latest"))).status, 401);
  assert.equal(calls.length, 0);
  let reply = await handler(request("/latest", { token, headers: { "If-None-Match": '"old"' } }));
  assert.equal(reply.status, 200);
  assert.equal((await reply.json()).moment_id, null);
  assert.match(reply.headers.get("Cache-Control"), /no-store/);
  assert.equal(calls[0][1].p_token_hash.length, 64);

  for (const [error, status] of [["UNAUTHORIZED_OR_REVOKED", 401], ["MOMENT_FORBIDDEN", 403], ["RATE_LIMITED", 429]]) {
    outcome = { error };
    reply = await handler(request(thumbRoute, { token }));
    assert.equal(reply.status, status);
    if (status === 429) assert.equal(reply.headers.get("Retry-After"), "60");
  }
  outcome = null;
  reply = await handler(request("/latest", { token }));
  assert.equal(reply.status, 503);
  assert.deepEqual(await reply.json(), { error: "WIDGET_UNAVAILABLE" });
});

test("W07/W08: thumbnail paths are authorized again after I/O, with no original or public cache", async () => {
  const path = "fictitious/pair/thumb.jpg";
  let pendingRecheck = { storage_thumbnail_path: path };
  let authorizationCount = 0;
  let downloads = 0;
  let source = { storage_thumbnail_path: path };
  const handler = widgetHandler({
    rpc: async () => (authorizationCount++ % 2 === 0 ? source : pendingRecheck),
    download: async (storagePath) => {
      downloads++;
      assert.equal(storagePath, path);
      return new Response(posterJPEG, { headers: { "Content-Type": "image/jpeg" } });
    },
  });
  let reply = await handler(request(thumbRoute, { token }));
  assert.equal(reply.status, 200);
  assert.equal(reply.headers.get("Content-Type"), "image/jpeg");
  assert.match(reply.headers.get("Cache-Control"), /no-store/);
  assert.ok(!Buffer.from(await reply.arrayBuffer()).includes(Buffer.from("Exif")));
  pendingRecheck = { error: "MOMENT_FORBIDDEN" };
  assert.equal((await handler(request(thumbRoute, { token }))).status, 403);
  source = { storage_thumbnail_path: null };
  assert.equal((await handler(request(thumbRoute, { token }))).status, 404);
  assert.equal(downloads, 2);
});

function scriptRuntime() {
  const keychain = new Map();
  const calls = [];
  const responses = [];
  const output = { completed: 0, widgets: [], previews: [], alerts: [], links: [] };
  const fakeDate = class extends Date {
    constructor(...args) { super(...(args.length ? args : [now])); }
    static now() { return now; }
  };
  class FakeRequest {
    constructor(url) { this.url = url; }
    async load() {
      calls.push(this);
      const [status, data, headers = {}] = responses.shift() || [0];
      this.response = { statusCode: status, headers };
      if (!status) throw new Error("offline");
      return {
        toRawString: () => (typeof data === "string" ? data : JSON.stringify(data)),
        getBytes: () => data,
      };
    }
  }
  class Stack {
    constructor() { this.children = []; }
    addStack() { const child = new Stack(); this.children.push(child); return child; }
    addText(value) { this.children.push(value); return { centerAlignText() {} }; }
    addImage(value) { const node = { value }; this.children.push(node); return node; }
    addSpacer() {}
    centerAlignContent() {}
    topAlignContent() {}
    layoutVertically() {}
    setPadding() {}
    addRefreshButton(value) { this.children.push(value); }
  }
  class FakeWidget extends Stack {
    async presentSmall() { output.previews.push("small"); }
    async presentMedium() { output.previews.push("medium"); }
  }
  class DrawContext {
    getImage() { return {}; }
    drawImageInRect() {}
    fillRect() {}
    fillEllipse() {}
    fillPath() {}
    addPath() {}
    setFillColor() {}
    setTextColor() {}
    setFont() {}
    drawText() {}
  }
  class Value {
    constructor(width, height) { this.width = width; this.height = height; }
  }
  const config = { runsInApp: false, runsInWidget: true, widgetFamily: "small" };
  const context = vm.createContext({
    Date: fakeDate, config, args: { queryParameters: {} },
    Keychain: { contains: (key) => keychain.has(key), get: (key) => keychain.get(key), set: (key, value) => keychain.set(key, value), remove: (key) => keychain.delete(key) },
    Request: FakeRequest,
    Alert: class {
      constructor() { output.alerts.push(this); }
      addAction() {}
      addCancelAction() {}
      addDestructiveAction() {}
      async presentSheet() { return this.title.startsWith("UsTwo") ? output.menuAction ?? -1 : -1; }
      async presentAlert() { return output.alertAction ?? -1; }
    },
    Safari: { open: (url) => output.links.push(url) },
    URLScheme: { forRunningScript: () => "scriptable:///run/UsTwoPhoto" },
    Script: { complete: () => output.completed++, setWidget: (widget) => output.widgets.push(widget) },
    Color: Value, Font: class { static systemFont() {} static semiboldSystemFont() {} }, ListWidget: FakeWidget,
    Size: Value, Rect: Value, Point: Value, Device: { screenSize: () => ({ width: 375, height: 812 }) },
    SFSymbol: { named: () => ({ image: {}, applyFont() {} }) },
    DrawContext, Path: class { addRoundedRect() {} }, Image: { fromData: () => ({ size: { width: 27, height: 38 } }) },
  });
  const end = script.lastIndexOf("await main();");
  assert.ok(end > 0);
  const runtime = vm.runInContext(script.slice(0, end) + "({main, normalizeEndpoint, configuration, saveState, authState, fetchWidgetPayload, mapContent, buildWidget, revoke, showCode})", context);
  return { ...runtime, keychain, calls, responses, output, config };
}

function configured(runtime, base = endpoint) {
  const preferences = { base, caption: true, location: true, distance: true };
  runtime.keychain.set("ustwo.scriptable.v2.configuration", JSON.stringify(preferences));
  return preferences;
}

function jsonResponse(status, data, headers = {}) {
  return [status, data, { "Content-Type": "application/json", ...headers }];
}

function strings(stack) {
  return stack.children.flatMap((child) => typeof child === "string" ? [child] : child.children ? strings(child) : []);
}

test("W02/W03/W10: Scriptable scopes old and new credentials, uses the correct pending link and never starts pairing in background", async () => {
  const r = scriptRuntime();
  assert.equal(r.normalizeEndpoint(" HTTPS://A.example.test:443/ "), endpoint);
  assert.equal(r.normalizeEndpoint(endpoint + "/"), endpoint);
  for (const invalid of ["", "http://a.example.test", "https://localhost", "https://127.0.0.1:8080", "https://a.example.test/path",
    "https://user:pw@a.example.test", endpoint + "?token=test", endpoint + "#foo", "https://a.example.test:65536"]) {
    assert.equal(r.normalizeEndpoint(invalid), null, invalid);
  }
  r.keychain.set("ustwo.scriptable.endpoint", endpoint);
  r.keychain.set("ustwo.scriptable.grant_token", token);
  await r.main();
  assert.equal(r.calls.length, 0);
  assert.equal(r.output.alerts.length, 0);
  assert.equal(r.output.completed, 1);
  assert.match(r.output.widgets[0].url, /ustwoAction=connect$/);
  configured(r);
  r.saveState(endpoint, { pending });
  r.responses.push(jsonResponse(202, { status: "pending_approval" }));
  await r.main();
  assert.equal(r.output.widgets.at(-1).url, "ustwo://pair?purpose=scriptable&code=AQ23WE");
  assert.equal(r.calls[0].onRedirect(), null);
  assert.equal(r.calls.length, 1);
  assert.equal(r.output.links.length, 0);
  assert.equal(r.output.alerts.length, 0);
  r.saveState(endpoint, { grant });
  configured(r, otherEndpoint);
  await r.main();
  assert.equal(r.calls.length, 1);
  r.saveState(otherEndpoint, { pending: { ...pending, expires_at: fixture.now } });
  await r.main();
  assert.equal(r.calls.length, 1);
  assert.match(strings(r.output.widgets.at(-1)).join(" "), /Tạo mã mới/);
  r.output.alertAction = 0;
  await r.showCode(pending);
  assert.deepEqual(r.output.links, ["ustwo://pair?purpose=scriptable&code=AQ23WE"]);
});

test("W04–W07/W10: Scriptable renders both sizes, validated links, missing poster, badge, caption and location policy", async () => {
  const r = scriptRuntime();
  const preferences = configured(r);
  r.saveState(endpoint, { grant });
  r.responses.push(jsonResponse(200, fixture.photo), [200, photoJPEG, { "Content-Type": "image/jpeg" }]);
  await r.main();
  const small = r.output.widgets.at(-1);
  assert.equal(small.url, "ustwo://moment/" + id);
  assert.ok(small.backgroundImage);
  assert.ok(strings(small).includes("+3"));
  assert.ok(strings(small).includes(fixture.photo.caption));
  assert.ok(!strings(small).includes(fixture.photo.partner_location_label));
  assert.ok(r.calls.every((call) => !call.headers["If-None-Match"]));

  r.config.widgetFamily = "medium";
  r.responses.push(jsonResponse(200, fixture.video), [404, null]);
  await r.main();
  const medium = r.output.widgets.at(-1);
  const row = medium.children[0];
  assert.equal(row.children[0].children[1].url, "ustwo://map");
  assert.equal(row.children[1].url, "ustwo://moment/" + id);
  assert.match(strings(medium).join(" "), /Video 99\+ Chạm để phát video/);
  assert.ok(!r.calls.some((call) => call.url.includes(".mp4")));
  assert.equal(r.output.completed, 2);

  const onlyText = r.mapContent(fixture.empty, { ...preferences, location: false, caption: false }, now, timeOfGrant());
  assert.equal(onlyText.place, null);
  assert.equal(onlyText.detail, null);
  assert.equal(onlyText.map, false);
  assert.equal(onlyText.count, "46 ngày đồng hành");
  assert.ok(strings(r.buildWidget({ state: "ready", item: onlyText }, "medium")).includes("Chưa có ảnh mới"));
  const changed = r.mapContent(fixture.photo, preferences, now + 16 * 60000, timeOfGrant());
  assert.equal(changed.count, "47 ngày đồng hành");
  assert.match(changed.detail, /^Cập nhật /);
  assert.equal(r.mapContent(fixture.photo, preferences, Date.parse(fixture.photo.expires_at), timeOfGrant()), null);
  assert.equal(r.mapContent({ ...fixture.photo, additional_unseen_count: 0, thumbnail_path: "https://other.example/a.jpg" },
    preferences, now, timeOfGrant()).thumb, null);
  const countless = r.mapContent({ ...fixture.photo, love_days_count: null, couple_name: "Hai đứa" }, preferences, now, timeOfGrant());
  assert.equal(countless.count, "Hai đứa");
  r.config.runsInWidget = false;
  r.config.runsInApp = true;
  for (const action of [4, 5]) {
    r.output.menuAction = action;
    r.responses.push(jsonResponse(200, fixture.empty));
    await r.main();
  }
  assert.deepEqual(r.output.previews, ["small", "medium"]);
});

function timeOfGrant() { return Date.parse(grant.expires_at); }

test("W05/W08/W10/SESSION: Scriptable avoids stale fallback, distinguishes a rejected photo, and respects Retry-After", async () => {
  const r = scriptRuntime();
  const preferences = configured(r);
  r.saveState(endpoint, { grant });
  for (const [status, state] of [[204, "empty"], [304, "offline"], [500, "offline"], [0, "offline"]]) {
    r.responses.push([status, null]);
    assert.equal((await r.fetchWidgetPayload(preferences)).state, state);
  }
  r.responses.push(jsonResponse(200, "{malformed"));
  assert.equal((await r.fetchWidgetPayload(preferences)).state, "offline");
  r.responses.push(jsonResponse(200, fixture.photo), [403, null]);
  assert.equal((await r.fetchWidgetPayload(preferences)).state, "empty");
  assert.equal(r.authState(endpoint).grant.access_token, token);
  r.responses.push(jsonResponse(429, { error: "RATE_LIMITED" }, { "Retry-After": "150" }));
  assert.equal((await r.fetchWidgetPayload(preferences)).until, now + 150000);
  const callsBefore = r.calls.length;
  assert.equal((await r.fetchWidgetPayload(preferences)).state, "waiting");
  assert.equal(r.calls.length, callsBefore);
  for (const status of [401, 403]) {
    r.saveState(endpoint, { grant });
    r.responses.push([status, null]);
    assert.equal((await r.fetchWidgetPayload(preferences)).state, "unpaired");
    assert.equal(r.authState(endpoint).grant, undefined);
  }
  r.saveState(endpoint, { grant });
  r.responses.push([0]);
  assert.equal(await r.revoke(endpoint), false);
  assert.equal(r.authState(endpoint).grant, undefined);
  r.saveState(endpoint, { grant });
  r.responses.push(jsonResponse(200, { revoked: true }));
  assert.equal(await r.revoke(endpoint), true);
});
