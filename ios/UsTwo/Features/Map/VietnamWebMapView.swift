import CoreLocation
import SwiftUI
import UIKit
import WebKit

/// Interactive map prioritizing Google Maps JS API (when key configured) with free OpenStreetMap Vietnam fallback,
/// always displaying Vietnamese sovereignty labels for Quần đảo Hoàng Sa & Quần đảo Trường Sa.
public struct VietnamWebMapView: UIViewRepresentable {
    public struct PinPayload: Equatable {
        public let lat: Double
        public let lng: Double
        public let label: String
        public let initials: String
        public let avatarBase64: String?
        public let accuracyRadiusMeters: Double?
    }

    let googleMapsApiKey: String
    let ownPin: PinPayload?
    let partnerPin: PinPayload?
    let recenterToken: Int

    public init(
        googleMapsApiKey: String,
        ownPin: PinPayload?,
        partnerPin: PinPayload?,
        recenterToken: Int
    ) {
        self.googleMapsApiKey = googleMapsApiKey
        self.ownPin = ownPin
        self.partnerPin = partnerPin
        self.recenterToken = recenterToken
    }

    public func makeCoordinator() -> Coordinator {
        Coordinator()
    }

    public func makeUIView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.allowsInlineMediaPlayback = true
        let webView = WKWebView(frame: .zero, configuration: config)
        webView.navigationDelegate = context.coordinator
        webView.scrollView.isScrollEnabled = false
        webView.isOpaque = false
        webView.backgroundColor = UIColor(red: 0.96, green: 0.95, blue: 0.93, alpha: 1.0)
        context.coordinator.loadedKey = googleMapsApiKey
        webView.loadHTMLString(Self.buildHTML(googleMapsApiKey: googleMapsApiKey), baseURL: URL(string: "https://ustwo.local"))
        return webView
    }

    public func updateUIView(_ webView: WKWebView, context: Context) {
        if context.coordinator.loadedKey != googleMapsApiKey {
            context.coordinator.loadedKey = googleMapsApiKey
            context.coordinator.isReady = false
            webView.loadHTMLString(Self.buildHTML(googleMapsApiKey: googleMapsApiKey), baseURL: URL(string: "https://ustwo.local"))
        }

        let payload = Self.encodeStateJSON(own: ownPin, partner: partnerPin, shouldRecenter: context.coordinator.lastRecenterToken != recenterToken)
        context.coordinator.lastRecenterToken = recenterToken
        context.coordinator.pendingScript = "window.ustwoRender && window.ustwoRender(\(payload));"

        if context.coordinator.isReady, let js = context.coordinator.pendingScript {
            webView.evaluateJavaScript(js, completionHandler: nil)
        }
    }

    public final class Coordinator: NSObject, WKNavigationDelegate {
        var isReady = false
        var loadedKey = ""
        var lastRecenterToken = -1
        var pendingScript: String?

        public func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            isReady = true
            if let js = pendingScript {
                webView.evaluateJavaScript(js, completionHandler: nil)
            }
        }
    }

    private static func encodeStateJSON(own: PinPayload?, partner: PinPayload?, shouldRecenter: Bool) -> String {
        func dict(_ p: PinPayload?) -> [String: Any]? {
            guard let p else { return nil }
            var d: [String: Any] = [
                "lat": p.lat,
                "lng": p.lng,
                "label": p.label,
                "initials": p.initials
            ]
            if let b64 = p.avatarBase64 { d["avatar"] = b64 }
            if let r = p.accuracyRadiusMeters { d["radius"] = r }
            return d
        }
        var root: [String: Any] = ["recenter": shouldRecenter]
        if let o = dict(own) { root["own"] = o }
        if let p = dict(partner) { root["partner"] = p }
        guard let data = try? JSONSerialization.data(withJSONObject: root),
              let str = String(data: data, encoding: .utf8) else {
            return "{}"
        }
        return str
    }

    private static func buildHTML(googleMapsApiKey: String) -> String {
        let escapedKey = googleMapsApiKey
            .replacingOccurrences(of: "\\", with: "")
            .replacingOccurrences(of: "\"", with: "")
            .replacingOccurrences(of: "'", with: "")
            .replacingOccurrences(of: "<", with: "")
            .replacingOccurrences(of: ">", with: "")

        let useGoogle = !escapedKey.isEmpty

        if useGoogle {
            return """
            <!doctype html>
            <html lang="vi">
            <head>
              <meta charset="utf-8" />
              <meta name="viewport" content="width=device-width,initial-scale=1,maximum-scale=1,user-scalable=no" />
              <style>
                html,body,#map { margin:0; padding:0; width:100%; height:100%; background:#f5f2ed; font-family:-apple-system,sans-serif; }
                .vn-island { background:rgba(255,255,255,0.92); color:#8B1125; border:1px solid rgba(139,17,37,0.35); border-radius:999px; padding:3px 9px; font-size:11px; font-weight:700; white-space:nowrap; box-shadow:0 2px 6px rgba(0,0,0,0.12); }
              </style>
            </head>
            <body>
              <div id="map"></div>
              <script>
                let gmap, ownMarker, partnerMarker, partnerCircle, didInitialCenter = false;
                function initGMap() {
                  gmap = new google.maps.Map(document.getElementById('map'), {
                    center: { lat: 14.0583, lng: 108.2772 },
                    zoom: 6,
                    disableDefaultUI: true,
                    gestureHandling: 'greedy'
                  });
                  // Sovereignty markers for Quần đảo Hoàng Sa & Trường Sa (Việt Nam)
                  const islands = [
                    { lat: 16.5333, lng: 111.6167, title: 'Quần đảo Hoàng Sa (Việt Nam)' },
                    { lat: 10.7233, lng: 115.8265, title: 'Quần đảo Trường Sa (Việt Nam)' }
                  ];
                  islands.forEach(isl => {
                    new google.maps.Marker({
                      position: { lat: isl.lat, lng: isl.lng },
                      map: gmap,
                      label: { text: isl.title, color: '#8B1125', fontSize: '11px', fontWeight: '700' },
                      icon: { path: google.maps.SymbolPath.CIRCLE, scale: 5, fillColor: '#8B1125', fillOpacity: 0.9, strokeColor: '#fff', strokeWeight: 2 }
                    });
                  });
                  if (window._pendingState) window.ustwoRender(window._pendingState);
                }
                window.ustwoRender = function(state) {
                  window._pendingState = state;
                  if (!gmap) return;
                  if (ownMarker) ownMarker.setMap(null);
                  if (partnerMarker) partnerMarker.setMap(null);
                  if (partnerCircle) partnerCircle.setMap(null);
                  const pts = [];
                  if (state.own) {
                    const pos = { lat: state.own.lat, lng: state.own.lng };
                    pts.push(pos);
                    ownMarker = new google.maps.Marker({
                      position: pos, map: gmap,
                      label: { text: state.own.label || 'Bạn', color: '#301A16', fontWeight: '700', fontSize: '12px' }
                    });
                  }
                  if (state.partner) {
                    const pos = { lat: state.partner.lat, lng: state.partner.lng };
                    pts.push(pos);
                    partnerMarker = new google.maps.Marker({
                      position: pos, map: gmap,
                      label: { text: state.partner.label || 'Người ấy', color: '#8B1125', fontWeight: '700', fontSize: '12px' }
                    });
                    if (state.partner.radius) {
                      partnerCircle = new google.maps.Circle({
                        center: pos, radius: state.partner.radius, map: gmap,
                        fillColor: '#8B1125', fillOpacity: 0.10, strokeColor: '#8B1125', strokeOpacity: 0.35, strokeWeight: 1
                      });
                    }
                  }
                  if (pts.length > 0 && (!didInitialCenter || state.recenter)) {
                    didInitialCenter = true;
                    if (pts.length === 1) { gmap.setCenter(pts[0]); gmap.setZoom(15); }
                    else {
                      const b = new google.maps.LatLngBounds();
                      pts.forEach(p => b.extend(p));
                      gmap.fitBounds(b, { top: 90, bottom: 200, left: 50, right: 50 });
                    }
                  }
                };
              </script>
              <script async defer src="https://maps.googleapis.com/maps/api/js?key=\(escapedKey)&language=vi&region=VN&callback=initGMap"></script>
            </body>
            </html>
            """
        }

        // Free Leaflet + OpenStreetMap Vietnam fallback (zero API key, full Vietnamese street detail + Hoàng Sa & Trường Sa)
        return """
        <!doctype html>
        <html lang="vi">
        <head>
          <meta charset="utf-8" />
          <meta name="viewport" content="width=device-width,initial-scale=1,maximum-scale=1,user-scalable=no" />
          <link rel="stylesheet" href="https://unpkg.com/leaflet@1.9.4/dist/leaflet.css" />
          <style>
            html,body,#map { margin:0; padding:0; width:100%; height:100%; background:#f5f2ed; font-family:-apple-system,BlinkMacSystemFont,sans-serif; }
            .leaflet-control-attribution { font-size:9px !important; opacity:0.65; }
            .pin-wrap { display:flex; flex-direction:column; align-items:center; transform:translate(-50%,-100%); }
            .pin-avatar { width:46px; height:46px; border-radius:50%; border:3px solid #fff; box-shadow:0 3px 10px rgba(0,0,0,0.22); background:#8B1125; color:#fff; font-weight:700; font-size:18px; display:flex; align-items:center; justify-content:center; overflow:hidden; }
            .pin-avatar img { width:100%; height:100%; object-fit:cover; }
            .pin-tip { width:0; height:0; border-left:6px solid transparent; border-right:6px solid transparent; border-top:8px solid #fff; margin-top:-1px; }
            .pin-label { margin-top:2px; background:rgba(252,248,243,0.96); color:#301A16; border:1px solid rgba(48,26,22,0.12); border-radius:999px; padding:2px 9px; font-size:11.5px; font-weight:600; white-space:nowrap; box-shadow:0 2px 6px rgba(0,0,0,0.10); }
            .vn-island-tag { display:inline-flex; align-items:center; gap:5px; background:rgba(255,255,255,0.94); color:#8B1125; border:1px solid rgba(139,17,37,0.35); border-radius:999px; padding:3px 9px; font-size:11px; font-weight:700; white-space:nowrap; box-shadow:0 2px 6px rgba(0,0,0,0.12); transform:translate(-50%,-50%); }
            .vn-dot { width:7px; height:7px; border-radius:50%; background:#8B1125; display:inline-block; }
          </style>
        </head>
        <body>
          <div id="map"></div>
          <script src="https://unpkg.com/leaflet@1.9.4/dist/leaflet.js"></script>
          <script>
            const map = L.map('map', { zoomControl: false, attributionControl: true }).setView([14.0583, 108.2772], 6);
            L.tileLayer('https://tile.openstreetmap.org/{z}/{x}/{y}.png', {
              maxZoom: 19,
              attribution: '© OpenStreetMap · Việt Nam'
            }).addTo(map);

            // Always render Vietnamese sovereignty markers for Quần đảo Hoàng Sa & Trường Sa
            [
              { lat: 16.5333, lng: 111.6167, label: 'Quần đảo Hoàng Sa (Việt Nam)' },
              { lat: 10.7233, lng: 115.8265, label: 'Quần đảo Trường Sa (Việt Nam)' }
            ].forEach(isl => {
              const icon = L.divIcon({
                className: '',
                html: `<div class="vn-island-tag"><span class="vn-dot"></span>${isl.label}</div>`,
                iconSize: [0, 0]
              });
              L.marker([isl.lat, isl.lng], { icon, interactive: false }).addTo(map);
            });

            let ownMarker = null, partnerMarker = null, partnerCircle = null, didInitialCenter = false;

            function makePinIcon(p) {
              const inner = p.avatar
                ? `<img src="data:image/jpeg;base64,${p.avatar}" />`
                : `${(p.initials || '?').slice(0, 1)}`;
              const safeLabel = (p.label || '').replace(/</g, '&lt;');
              return L.divIcon({
                className: '',
                html: `<div class="pin-wrap"><div class="pin-avatar">${inner}</div><div class="pin-tip"></div><div class="pin-label">${safeLabel}</div></div>`,
                iconSize: [0, 0]
              });
            }

            window.ustwoRender = function(state) {
              if (ownMarker) { map.removeLayer(ownMarker); ownMarker = null; }
              if (partnerMarker) { map.removeLayer(partnerMarker); partnerMarker = null; }
              if (partnerCircle) { map.removeLayer(partnerCircle); partnerCircle = null; }
              const pts = [];
              if (state.own) {
                pts.push([state.own.lat, state.own.lng]);
                ownMarker = L.marker([state.own.lat, state.own.lng], { icon: makePinIcon(state.own) }).addTo(map);
              }
              if (state.partner) {
                pts.push([state.partner.lat, state.partner.lng]);
                partnerMarker = L.marker([state.partner.lat, state.partner.lng], { icon: makePinIcon(state.partner) }).addTo(map);
                if (state.partner.radius) {
                  partnerCircle = L.circle([state.partner.lat, state.partner.lng], {
                    radius: state.partner.radius,
                    color: '#8B1125', weight: 1, opacity: 0.4, fillColor: '#8B1125', fillOpacity: 0.1
                  }).addTo(map);
                }
              }
              if (pts.length > 0 && (!didInitialCenter || state.recenter)) {
                didInitialCenter = true;
                if (pts.length === 1) {
                  map.setView(pts[0], 15, { animate: true });
                } else {
                  map.fitBounds(L.latLngBounds(pts), { paddingTopLeft: [48, 96], paddingBottomRight: [48, 200], maxZoom: 16 });
                }
              }
            };
          </script>
        </body>
        </html>
        """
    }
}
