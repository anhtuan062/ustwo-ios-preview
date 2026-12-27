import CoreLocation
import SwiftUI
import UIKit
import WebKit

/// Interactive map prioritizing Google Maps JS API (when key configured) with free OpenStreetMap/Esri Vietnam fallback,
/// always displaying Vietnamese sovereignty labels for Quần đảo Hoàng Sa & Quần đảo Trường Sa.
public struct VietnamWebMapView: UIViewRepresentable {
    public enum FocusTarget: String, Equatable {
        case both
        case own
        case partner
    }

    public struct PinPayload: Equatable {
        public let lat: Double
        public let lng: Double
        public let label: String
        public let initials: String
        public let avatarBase64: String?
        public let accuracyRadiusMeters: Double?
    }

    public struct SavedPlacePayload: Equatable {
        public let id: String
        public let name: String
        public let lat: Double
        public let lng: Double
        public let radiusMeters: Double

        public init(id: String, name: String, lat: Double, lng: Double, radiusMeters: Double) {
            self.id = id
            self.name = name
            self.lat = lat
            self.lng = lng
            self.radiusMeters = radiusMeters
        }
    }

    let googleMapsApiKey: String
    let ownPin: PinPayload?
    let partnerPin: PinPayload?
    let savedPlaces: [SavedPlacePayload]
    let showSavedPlaces: Bool
    let isSatellite: Bool
    let distanceLabel: String?
    let focusTarget: FocusTarget
    let recenterToken: Int

    public init(
        googleMapsApiKey: String,
        ownPin: PinPayload?,
        partnerPin: PinPayload?,
        savedPlaces: [SavedPlacePayload] = [],
        showSavedPlaces: Bool = true,
        isSatellite: Bool = false,
        distanceLabel: String? = nil,
        focusTarget: FocusTarget = .both,
        recenterToken: Int
    ) {
        self.googleMapsApiKey = googleMapsApiKey
        self.ownPin = ownPin
        self.partnerPin = partnerPin
        self.savedPlaces = savedPlaces
        self.showSavedPlaces = showSavedPlaces
        self.isSatellite = isSatellite
        self.distanceLabel = distanceLabel
        self.focusTarget = focusTarget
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

        let shouldRecenter = context.coordinator.lastRecenterToken != recenterToken
        let payload = Self.encodeStateJSON(
            own: ownPin,
            partner: partnerPin,
            savedPlaces: showSavedPlaces ? savedPlaces : [],
            isSatellite: isSatellite,
            distanceLabel: distanceLabel,
            focusTarget: focusTarget,
            shouldRecenter: shouldRecenter
        )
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

    private static func encodeStateJSON(
        own: PinPayload?,
        partner: PinPayload?,
        savedPlaces: [SavedPlacePayload],
        isSatellite: Bool,
        distanceLabel: String?,
        focusTarget: FocusTarget,
        shouldRecenter: Bool
    ) -> String {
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
        let placesArr: [[String: Any]] = savedPlaces.map { sp in
            [
                "id": sp.id,
                "name": sp.name,
                "lat": sp.lat,
                "lng": sp.lng,
                "radius": sp.radiusMeters
            ]
        }
        var root: [String: Any] = [
            "recenter": shouldRecenter,
            "focus": focusTarget.rawValue,
            "satellite": isSatellite,
            "places": placesArr
        ]
        if let o = dict(own) { root["own"] = o }
        if let p = dict(partner) { root["partner"] = p }
        if let d = distanceLabel, !d.isEmpty { root["distanceLabel"] = d }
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
              </style>
            </head>
            <body>
              <div id="map"></div>
              <script>
                let gmap, ownMarker, partnerMarker, partnerCircle, connectLine, distMarker, placeMarkers = [], didInitialCenter = false;

                function buildCircularIcon(avatarB64, initials, ringColor, cb) {
                  const size = 96;
                  const canvas = document.createElement('canvas');
                  canvas.width = size; canvas.height = size + 14;
                  const ctx = canvas.getContext('2d');
                  function drawPin(img) {
                    ctx.clearRect(0, 0, canvas.width, canvas.height);
                    // Pointer tip
                    ctx.beginPath();
                    ctx.moveTo(size / 2 - 10, size - 8);
                    ctx.lineTo(size / 2 + 10, size - 8);
                    ctx.lineTo(size / 2, size + 10);
                    ctx.closePath();
                    ctx.fillStyle = ringColor;
                    ctx.fill();
                    // Outer ring
                    ctx.beginPath();
                    ctx.arc(size / 2, size / 2, size / 2 - 4, 0, Math.PI * 2);
                    ctx.fillStyle = ringColor;
                    ctx.fill();
                    // Inner photo or initials
                    ctx.save();
                    ctx.beginPath();
                    ctx.arc(size / 2, size / 2, size / 2 - 10, 0, Math.PI * 2);
                    ctx.clip();
                    if (img) {
                      ctx.drawImage(img, 8, 8, size - 16, size - 16);
                    } else {
                      ctx.fillStyle = '#8B1125';
                      ctx.fillRect(0, 0, size, size);
                      ctx.fillStyle = '#fff';
                      ctx.font = 'bold 34px -apple-system, sans-serif';
                      ctx.textAlign = 'center';
                      ctx.textBaseline = 'middle';
                      ctx.fillText((initials || '?').slice(0, 1), size / 2, size / 2 + 2);
                    }
                    ctx.restore();
                    cb({
                      url: canvas.toDataURL('image/png'),
                      scaledSize: new google.maps.Size(48, 55),
                      anchor: new google.maps.Point(24, 55),
                      labelOrigin: new google.maps.Point(24, 65)
                    });
                  }
                  if (avatarB64) {
                    const img = new Image();
                    img.onload = () => drawPin(img);
                    img.onerror = () => drawPin(null);
                    img.src = 'data:image/jpeg;base64,' + avatarB64;
                  } else {
                    drawPin(null);
                  }
                }

                function initGMap() {
                  gmap = new google.maps.Map(document.getElementById('map'), {
                    center: { lat: 14.0583, lng: 108.2772 },
                    zoom: 6,
                    disableDefaultUI: true,
                    gestureHandling: 'greedy'
                  });
                  // Sovereignty markers for Quần đảo Hoàng Sa & Trường Sa (Việt Nam)
                  [
                    { lat: 16.5333, lng: 111.6167, title: 'Quần đảo Hoàng Sa (Việt Nam)' },
                    { lat: 10.7233, lng: 115.8265, title: 'Quần đảo Trường Sa (Việt Nam)' }
                  ].forEach(isl => {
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
                  gmap.setMapTypeId(state.satellite ? 'hybrid' : 'roadmap');
                  if (ownMarker) { ownMarker.setMap(null); ownMarker = null; }
                  if (partnerMarker) { partnerMarker.setMap(null); partnerMarker = null; }
                  if (partnerCircle) { partnerCircle.setMap(null); partnerCircle = null; }
                  if (connectLine) { connectLine.setMap(null); connectLine = null; }
                  if (distMarker) { distMarker.setMap(null); distMarker = null; }
                  placeMarkers.forEach(m => m.setMap(null));
                  placeMarkers = [];

                  // Saved places
                  (state.places || []).forEach(pl => {
                    const pm = new google.maps.Marker({
                      position: { lat: pl.lat, lng: pl.lng },
                      map: gmap,
                      label: { text: pl.name, color: '#301A16', fontSize: '11px', fontWeight: '600' },
                      icon: { path: google.maps.SymbolPath.CIRCLE, scale: 7, fillColor: '#4B7A63', fillOpacity: 0.92, strokeColor: '#fff', strokeWeight: 2 }
                    });
                    placeMarkers.push(pm);
                  });

                  const pts = [];
                  if (state.own) {
                    const pos = { lat: state.own.lat, lng: state.own.lng };
                    pts.push(pos);
                    buildCircularIcon(state.own.avatar, state.own.initials, '#FFFFFF', icon => {
                      ownMarker = new google.maps.Marker({
                        position: pos, map: gmap, icon, zIndex: 200,
                        label: { text: state.own.label || 'Bạn', color: '#301A16', fontWeight: '700', fontSize: '11px' }
                      });
                    });
                  }
                  if (state.partner) {
                    const pos = { lat: state.partner.lat, lng: state.partner.lng };
                    pts.push(pos);
                    buildCircularIcon(state.partner.avatar, state.partner.initials, '#8B1125', icon => {
                      partnerMarker = new google.maps.Marker({
                        position: pos, map: gmap, icon, zIndex: 500,
                        label: { text: state.partner.label || 'Người ấy', color: '#8B1125', fontWeight: '700', fontSize: '11px' }
                      });
                    });
                    if (state.partner.radius) {
                      partnerCircle = new google.maps.Circle({
                        center: pos, radius: state.partner.radius, map: gmap,
                        fillColor: '#8B1125', fillOpacity: 0.10, strokeColor: '#8B1125', strokeOpacity: 0.35, strokeWeight: 1
                      });
                    }
                  }
                  if (state.own && state.partner) {
                    const lineSymbol = { path: 'M 0,-1 0,1', strokeOpacity: 0.85, scale: 3 };
                    connectLine = new google.maps.Polyline({
                      path: [{ lat: state.own.lat, lng: state.own.lng }, { lat: state.partner.lat, lng: state.partner.lng }],
                      strokeOpacity: 0,
                      strokeColor: '#8B1125',
                      icons: [{ icon: lineSymbol, offset: '0', repeat: '14px' }],
                      map: gmap
                    });
                    if (state.distanceLabel) {
                      const mid = { lat: (state.own.lat + state.partner.lat) / 2, lng: (state.own.lng + state.partner.lng) / 2 };
                      distMarker = new google.maps.Marker({
                        position: mid, map: gmap, clickable: false,
                        icon: { path: google.maps.SymbolPath.CIRCLE, scale: 0 },
                        label: { text: state.distanceLabel, color: '#8B1125', fontSize: '11px', fontWeight: '700' }
                      });
                    }
                  }
                  if (pts.length > 0 && (!didInitialCenter || state.recenter)) {
                    didInitialCenter = true;
                    if (state.focus === 'own' && state.own) {
                      gmap.panTo({ lat: state.own.lat, lng: state.own.lng }); gmap.setZoom(16);
                    } else if (state.focus === 'partner' && state.partner) {
                      gmap.panTo({ lat: state.partner.lat, lng: state.partner.lng }); gmap.setZoom(16);
                    } else if (pts.length === 1) {
                      gmap.setCenter(pts[0]); gmap.setZoom(15);
                    } else {
                      const b = new google.maps.LatLngBounds();
                      pts.forEach(p => b.extend(p));
                      gmap.fitBounds(b, { top: 100, bottom: 220, left: 50, right: 50 });
                    }
                  }
                };
              </script>
              <script async defer src="https://maps.googleapis.com/maps/api/js?key=\(escapedKey)&language=vi&region=VN&callback=initGMap"></script>
            </body>
            </html>
            """
        }

        // Free Leaflet + OpenStreetMap / Esri Satellite Vietnam with dashed couple link, saved places & Hoàng Sa + Trường Sa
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
            .pin-avatar { width:46px; height:46px; border-radius:50%; border:3px solid #fff; box-shadow:0 4px 12px rgba(0,0,0,0.26); background:#8B1125; color:#fff; font-weight:700; font-size:18px; display:flex; align-items:center; justify-content:center; overflow:hidden; }
            .pin-avatar img { width:100%; height:100%; object-fit:cover; }
            .pin-tip { width:0; height:0; border-left:6px solid transparent; border-right:6px solid transparent; border-top:8px solid #fff; margin-top:-1px; }
            .pin-label { margin-top:2px; background:rgba(252,248,243,0.96); color:#301A16; border:1px solid rgba(48,26,22,0.14); border-radius:999px; padding:2px 9px; font-size:11.5px; font-weight:600; white-space:nowrap; box-shadow:0 2px 6px rgba(0,0,0,0.12); }
            .dist-pill { display:inline-flex; align-items:center; gap:4px; background:rgba(139,17,37,0.94); color:#fff; border:1.5px solid rgba(255,255,255,0.9); border-radius:999px; padding:3px 9px; font-size:11px; font-weight:700; white-space:nowrap; box-shadow:0 3px 10px rgba(0,0,0,0.22); transform:translate(-50%,-50%); }
            .place-pill { display:inline-flex; align-items:center; gap:4px; background:rgba(255,255,255,0.95); color:#301A16; border:1.5px solid #4B7A63; border-radius:999px; padding:3px 8px; font-size:10.5px; font-weight:700; white-space:nowrap; box-shadow:0 2px 8px rgba(0,0,0,0.14); transform:translate(-50%,-50%); }
            .place-dot { width:7px; height:7px; border-radius:50%; background:#4B7A63; display:inline-block; }
            .vn-island-tag { display:inline-flex; align-items:center; gap:5px; background:rgba(255,255,255,0.94); color:#8B1125; border:1px solid rgba(139,17,37,0.35); border-radius:999px; padding:3px 9px; font-size:11px; font-weight:700; white-space:nowrap; box-shadow:0 2px 6px rgba(0,0,0,0.12); transform:translate(-50%,-50%); }
            .vn-dot { width:7px; height:7px; border-radius:50%; background:#8B1125; display:inline-block; }
          </style>
        </head>
        <body>
          <div id="map"></div>
          <script src="https://unpkg.com/leaflet@1.9.4/dist/leaflet.js"></script>
          <script>
            const map = L.map('map', { zoomControl: false, attributionControl: true }).setView([14.0583, 108.2772], 6);

            const streetLayer = L.tileLayer(
              "https://tile.openstreetmap.org/{z}/{x}/{y}.png",
              {
                maxZoom: 19,
                attribution: "© OpenStreetMap · Việt Nam"
              }
            );
            const satLayer = L.tileLayer(
              "https://server.arcgisonline.com/ArcGIS/rest/services/World_Imagery/MapServer/tile/{z}/{y}/{x}",
              {
                maxZoom: 19,
                attribution: "© Esri · Việt Nam"
              }
            );
            const satLabelsLayer = L.tileLayer(
              "https://server.arcgisonline.com/ArcGIS/rest/services/Reference/World_Boundaries_and_Places/MapServer/tile/{z}/{y}/{x}",
              {
                maxZoom: 19,
                opacity: 0.9
              }
            );
            streetLayer.addTo(map);
            let currentSatellite = false;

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
              L.marker([isl.lat, isl.lng], { icon, interactive: false, zIndexOffset: 900 }).addTo(map);
            });

            let ownMarker = null, partnerMarker = null, partnerCircle = null, connectLine = null, distBadge = null, placeLayers = [], didInitialCenter = false;

            function makePinIcon(p, shiftPx, isPartner) {
              const inner = p.avatar
                ? `<img src="data:image/jpeg;base64,${p.avatar}" />`
                : `${(p.initials || '?').slice(0, 1)}`;
              const safeLabel = (p.label || '').replace(/</g, '&lt;');
              const ringColor = isPartner ? '#8B1125' : '#FFFFFF';
              const shiftStyle = shiftPx ? `margin-left:${shiftPx}px;` : '';
              return L.divIcon({
                className: '',
                html: `<div class="pin-wrap" style="${shiftStyle}"><div class="pin-avatar" style="border-color:${ringColor};">${inner}</div><div class="pin-tip" style="border-top-color:${ringColor};"></div><div class="pin-label">${safeLabel}</div></div>`,
                iconSize: [0, 0]
              });
            }

            window.ustwoRender = function(state) {
              // Toggle Street vs Satellite layer cleanly
              const wantSat = !!state.satellite;
              if (wantSat !== currentSatellite) {
                currentSatellite = wantSat;
                if (wantSat) {
                  map.removeLayer(streetLayer);
                  satLayer.addTo(map);
                  satLabelsLayer.addTo(map);
                } else {
                  map.removeLayer(satLayer);
                  map.removeLayer(satLabelsLayer);
                  streetLayer.addTo(map);
                }
              }

              if (ownMarker) { map.removeLayer(ownMarker); ownMarker = null; }
              if (partnerMarker) { map.removeLayer(partnerMarker); partnerMarker = null; }
              if (partnerCircle) { map.removeLayer(partnerCircle); partnerCircle = null; }
              if (connectLine) { map.removeLayer(connectLine); connectLine = null; }
              if (distBadge) { map.removeLayer(distBadge); distBadge = null; }
              placeLayers.forEach(l => map.removeLayer(l));
              placeLayers = [];

              // Render Saved Places pins + subtle geofence rings
              (state.places || []).forEach(pl => {
                const safeName = (pl.name || '').replace(/</g, '&lt;');
                const ring = L.circle([pl.lat, pl.lng], {
                  radius: Math.max(40, Math.min(pl.radius || 120, 400)),
                  color: '#4B7A63', weight: 1, opacity: 0.45, fillColor: '#4B7A63', fillOpacity: 0.08
                }).addTo(map);
                const pIcon = L.divIcon({
                  className: '',
                  html: `<div class="place-pill"><span class="place-dot"></span>${safeName}</div>`,
                  iconSize: [0, 0]
                });
                const pm = L.marker([pl.lat, pl.lng], { icon: pIcon, interactive: false, zIndexOffset: 100 }).addTo(map);
                placeLayers.push(ring, pm);
              });

              const pts = [];
              let overlapShift = 0;
              let distM = 0;
              if (state.own && state.partner) {
                distM = map.distance([state.own.lat, state.own.lng], [state.partner.lat, state.partner.lng]);
                if (distM < 35) { overlapShift = 28; }
              }
              if (state.own) {
                pts.push([state.own.lat, state.own.lng]);
                ownMarker = L.marker([state.own.lat, state.own.lng], {
                  icon: makePinIcon(state.own, -overlapShift, false),
                  zIndexOffset: 300
                }).addTo(map);
              }
              if (state.partner) {
                pts.push([state.partner.lat, state.partner.lng]);
                partnerMarker = L.marker([state.partner.lat, state.partner.lng], {
                  icon: makePinIcon(state.partner, overlapShift, true),
                  zIndexOffset: 500
                }).addTo(map);
                if (state.partner.radius) {
                  partnerCircle = L.circle([state.partner.lat, state.partner.lng], {
                    radius: state.partner.radius,
                    color: '#8B1125', weight: 1, opacity: 0.4, fillColor: '#8B1125', fillOpacity: 0.1
                  }).addTo(map);
                }
              }

              // Dashed burgundy couple connector + midpoint distance badge
              if (state.own && state.partner && distM >= 40) {
                connectLine = L.polyline([[state.own.lat, state.own.lng], [state.partner.lat, state.partner.lng]], {
                  color: '#8B1125',
                  weight: 2.5,
                  opacity: 0.85,
                  dashArray: '6, 8'
                }).addTo(map);
                if (state.distanceLabel) {
                  const midLat = (state.own.lat + state.partner.lat) / 2;
                  const midLng = (state.own.lng + state.partner.lng) / 2;
                  const safeDist = String(state.distanceLabel).replace(/</g, '&lt;');
                  const dIcon = L.divIcon({
                    className: '',
                    html: `<div class="dist-pill">♥ ${safeDist}</div>`,
                    iconSize: [0, 0]
                  });
                  distBadge = L.marker([midLat, midLng], { icon: dIcon, interactive: false, zIndexOffset: 420 }).addTo(map);
                }
              }

              if (pts.length > 0 && (!didInitialCenter || state.recenter)) {
                didInitialCenter = true;
                if (state.focus === 'own' && state.own) {
                  map.flyTo([state.own.lat, state.own.lng], 16, { duration: 0.65 });
                } else if (state.focus === 'partner' && state.partner) {
                  map.flyTo([state.partner.lat, state.partner.lng], 16, { duration: 0.65 });
                } else if (pts.length === 1) {
                  map.setView(pts[0], 15, { animate: true });
                } else {
                  map.fitBounds(L.latLngBounds(pts), { paddingTopLeft: [48, 108], paddingBottomRight: [48, 220], maxZoom: 16 });
                }
              }
            };
          </script>
        </body>
        </html>
        """
    }
}

/// Unified Vietnam / Google Maps Memory Pins viewer for Album > Địa điểm.
/// Uses the exact same Google Maps JS API / OpenStreetMap Vietnam + Quần đảo Hoàng Sa & Trường Sa engine,
/// rendering circular couple photo pins directly on the map with tap-to-open detail callbacks.
public struct VietnamMemoryPinsWebMapView: UIViewRepresentable {
    public struct MemoryPinPayload: Equatable {
        public let id: UUID
        public let lat: Double
        public let lng: Double
        public let title: String
        public let status: String // "visited" | "planned"
        public let photoBase64: String?

        public init(id: UUID, lat: Double, lng: Double, title: String, status: String, photoBase64: String?) {
            self.id = id
            self.lat = lat
            self.lng = lng
            self.title = title
            self.status = status
            self.photoBase64 = photoBase64
        }
    }

    let googleMapsApiKey: String
    let pins: [MemoryPinPayload]
    let onSelectPin: (UUID) -> Void

    public init(googleMapsApiKey: String, pins: [MemoryPinPayload], onSelectPin: @escaping (UUID) -> Void) {
        self.googleMapsApiKey = googleMapsApiKey
        self.pins = pins
        self.onSelectPin = onSelectPin
    }

    public func makeCoordinator() -> Coordinator {
        Coordinator(onSelectPin: onSelectPin)
    }

    public func makeUIView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.allowsInlineMediaPlayback = true
        config.userContentController.add(context.coordinator, name: "ustwoPinTap")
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
        context.coordinator.onSelectPin = onSelectPin
        if context.coordinator.loadedKey != googleMapsApiKey {
            context.coordinator.loadedKey = googleMapsApiKey
            context.coordinator.isReady = false
            webView.loadHTMLString(Self.buildHTML(googleMapsApiKey: googleMapsApiKey), baseURL: URL(string: "https://ustwo.local"))
        }
        let json = Self.encodePinsJSON(pins)
        let js = "window.ustwoRenderMemoryPins && window.ustwoRenderMemoryPins(\(json));"
        context.coordinator.pendingScript = js
        if context.coordinator.isReady {
            webView.evaluateJavaScript(js, completionHandler: nil)
        }
    }

    public static func dismantleUIView(_ uiView: WKWebView, coordinator: Coordinator) {
        uiView.configuration.userContentController.removeScriptMessageHandler(forName: "ustwoPinTap")
    }

    public final class Coordinator: NSObject, WKNavigationDelegate, WKScriptMessageHandler {
        var isReady = false
        var loadedKey = ""
        var pendingScript: String?
        var onSelectPin: (UUID) -> Void

        init(onSelectPin: @escaping (UUID) -> Void) {
            self.onSelectPin = onSelectPin
        }

        public func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            isReady = true
            if let js = pendingScript {
                webView.evaluateJavaScript(js, completionHandler: nil)
            }
        }

        public func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
            guard message.name == "ustwoPinTap",
                  let raw = message.body as? String,
                  let id = UUID(uuidString: raw) else { return }
            DispatchQueue.main.async {
                self.onSelectPin(id)
            }
        }
    }

    private static func encodePinsJSON(_ pins: [MemoryPinPayload]) -> String {
        let arr: [[String: Any]] = pins.map { p in
            var d: [String: Any] = [
                "id": p.id.uuidString,
                "lat": p.lat,
                "lng": p.lng,
                "title": p.title,
                "status": p.status
            ]
            if let b64 = p.photoBase64 { d["photo"] = b64 }
            return d
        }
        guard let data = try? JSONSerialization.data(withJSONObject: arr),
              let str = String(data: data, encoding: .utf8) else {
            return "[]"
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

        if !escapedKey.isEmpty {
            return """
            <!doctype html>
            <html lang="vi">
            <head>
              <meta charset="utf-8" />
              <meta name="viewport" content="width=device-width,initial-scale=1,maximum-scale=1,user-scalable=no" />
              <style>
                html,body,#map { margin:0; padding:0; width:100%; height:100%; background:#f5f2ed; font-family:-apple-system,sans-serif; }
              </style>
            </head>
            <body>
              <div id="map"></div>
              <script>
                let gmap, markers = [], lastPinSig = '';
                function initGMap() {
                  gmap = new google.maps.Map(document.getElementById('map'), {
                    center: { lat: 14.0583, lng: 108.2772 },
                    zoom: 6,
                    disableDefaultUI: true,
                    gestureHandling: 'greedy'
                  });
                  [
                    { lat: 16.5333, lng: 111.6167, title: 'Quần đảo Hoàng Sa (Việt Nam)' },
                    { lat: 10.7233, lng: 115.8265, title: 'Quần đảo Trường Sa (Việt Nam)' }
                  ].forEach(isl => {
                    new google.maps.Marker({
                      position: { lat: isl.lat, lng: isl.lng },
                      map: gmap,
                      label: { text: isl.title, color: '#8B1125', fontSize: '11px', fontWeight: '700' },
                      icon: { path: google.maps.SymbolPath.CIRCLE, scale: 5, fillColor: '#8B1125', fillOpacity: 0.9, strokeColor: '#fff', strokeWeight: 2 }
                    });
                  });
                  if (window._pendingPins) window.ustwoRenderMemoryPins(window._pendingPins);
                }
                window.ustwoRenderMemoryPins = function(pins) {
                  window._pendingPins = pins;
                  if (!gmap) return;
                  markers.forEach(m => m.setMap(null));
                  markers = [];
                  const bounds = new google.maps.LatLngBounds();
                  pins.forEach(p => {
                    const pos = { lat: p.lat, lng: p.lng };
                    bounds.extend(pos);
                    const m = new google.maps.Marker({
                      position: pos,
                      map: gmap,
                      title: p.title,
                      label: { text: p.title, color: p.status === 'visited' ? '#8B1125' : '#9A6B2F', fontWeight: '700', fontSize: '12px' }
                    });
                    m.addListener('click', () => {
                      window.webkit && window.webkit.messageHandlers.ustwoPinTap.postMessage(p.id);
                    });
                    markers.push(m);
                  });
                  const sig = pins.map(p => p.id).join(',');
                  if (pins.length > 0 && sig !== lastPinSig) {
                    lastPinSig = sig;
                    if (pins.length === 1) { gmap.setCenter({ lat: pins[0].lat, lng: pins[0].lng }); gmap.setZoom(14); }
                    else { gmap.fitBounds(bounds, { top: 60, bottom: 80, left: 40, right: 40 }); }
                  }
                };
              </script>
              <script async defer src="https://maps.googleapis.com/maps/api/js?key=\(escapedKey)&language=vi&region=VN&callback=initGMap"></script>
            </body>
            </html>
            """
        }

        // Free Leaflet + OpenStreetMap Vietnam with circular couple photo markers + Hoàng Sa & Trường Sa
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
            .mem-wrap { display:flex; flex-direction:column; align-items:center; transform:translate(-50%,-100%); cursor:pointer; }
            .mem-photo { width:48px; height:48px; border-radius:14px; border:2.5px solid #fff; box-shadow:0 4px 12px rgba(0,0,0,0.24); background:#8B1125; color:#fff; font-size:20px; display:flex; align-items:center; justify-content:center; overflow:hidden; position:relative; }
            .mem-photo.planned { background:#B8863B; }
            .mem-photo img { width:100%; height:100%; object-fit:cover; }
            .mem-tip { width:0; height:0; border-left:6px solid transparent; border-right:6px solid transparent; border-top:8px solid #fff; margin-top:-1px; }
            .mem-label { margin-top:2px; background:rgba(252,248,243,0.96); color:#301A16; border:1px solid rgba(48,26,22,0.14); border-radius:999px; padding:2px 9px; font-size:11px; font-weight:600; max-width:130px; overflow:hidden; text-overflow:ellipsis; white-space:nowrap; box-shadow:0 2px 6px rgba(0,0,0,0.10); }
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

            let pinLayers = [], lastPinSig = '';

            window.ustwoRenderMemoryPins = function(pins) {
              pinLayers.forEach(l => map.removeLayer(l));
              pinLayers = [];
              const pts = [];
              pins.forEach(p => {
                pts.push([p.lat, p.lng]);
                const safeTitle = (p.title || '').replace(/</g, '&lt;');
                const cls = p.status === 'visited' ? 'mem-photo' : 'mem-photo planned';
                const inner = p.photo
                  ? `<img src="data:image/jpeg;base64,${p.photo}" />`
                  : (p.status === 'visited' ? '♥' : '★');
                const icon = L.divIcon({
                  className: '',
                  html: `<div class="mem-wrap"><div class="${cls}">${inner}</div><div class="mem-tip"></div><div class="mem-label">${safeTitle}</div></div>`,
                  iconSize: [0, 0]
                });
                const marker = L.marker([p.lat, p.lng], { icon }).addTo(map);
                marker.on('click', () => {
                  window.webkit && window.webkit.messageHandlers.ustwoPinTap.postMessage(p.id);
                });
                pinLayers.push(marker);
              });
              const sig = pins.map(p => p.id).join(',');
              if (pts.length > 0 && sig !== lastPinSig) {
                lastPinSig = sig;
                if (pts.length === 1) {
                  map.setView(pts[0], 14, { animate: true });
                } else {
                  map.fitBounds(L.latLngBounds(pts), { padding: [54, 54], maxZoom: 15 });
                }
              }
            };
          </script>
        </body>
        </html>
        """
    }
}
