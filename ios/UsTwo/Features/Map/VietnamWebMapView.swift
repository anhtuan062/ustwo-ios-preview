import CoreLocation
import SwiftUI
import UIKit
import WebKit

/// Interactive OpenStreetMap/Esri map with app-rendered Vietnamese labels for
/// Quần đảo Hoàng Sa and Quần đảo Trường Sa.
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
        public let isSelected: Bool

        public init(
            lat: Double,
            lng: Double,
            label: String,
            initials: String,
            avatarBase64: String?,
            accuracyRadiusMeters: Double?,
            isSelected: Bool = false
        ) {
            self.lat = lat
            self.lng = lng
            self.label = label
            self.initials = initials
            self.avatarBase64 = avatarBase64
            self.accuracyRadiusMeters = accuracyRadiusMeters
            self.isSelected = isSelected
        }
    }

    public struct SavedPlacePayload: Equatable {
        public let id: String
        public let name: String
        public let lat: Double
        public let lng: Double
        public let radiusMeters: Double
        public let symbolName: String
        public let isSelected: Bool

        public init(
            id: String,
            name: String,
            lat: Double,
            lng: Double,
            radiusMeters: Double,
            symbolName: String = "mappin",
            isSelected: Bool = false
        ) {
            self.id = id
            self.name = name
            self.lat = lat
            self.lng = lng
            self.radiusMeters = radiusMeters
            self.symbolName = symbolName
            self.isSelected = isSelected
        }
    }

    let googleMapsApiKey: String
    let ownPin: PinPayload?
    let partnerPin: PinPayload?
    let savedPlaces: [SavedPlacePayload]
    let showSavedPlaces: Bool
    let showAllSavedPlaceRadii: Bool
    let fitSavedPlaces: Bool
    let isSatellite: Bool
    let selectedSavedPlaceID: String?
    let focusTarget: FocusTarget
    let initialCameraCenter: CLLocationCoordinate2D?
    let initialCameraZoom: Double
    let recenterToken: Int
    let reloadToken: Int
    let visibleBottomInset: Double
    let onPinSelected: (FocusTarget) -> Void
    let onSavedPlaceSelected: (String) -> Void
    let onMapStyleStatus: (Bool, String?) -> Void
    let onMapInteraction: () -> Void
    let onMapTap: () -> Void
    let onMapCoordinateSelected: (Double, Double) -> Void
    let onRendererUnavailable: (Bool) -> Void

    public init(
        googleMapsApiKey: String,
        ownPin: PinPayload?,
        partnerPin: PinPayload?,
        savedPlaces: [SavedPlacePayload] = [],
        showSavedPlaces: Bool = true,
        showAllSavedPlaceRadii: Bool = false,
        fitSavedPlaces: Bool = false,
        isSatellite: Bool = false,
        selectedSavedPlaceID: String? = nil,
        focusTarget: FocusTarget = .both,
        initialCameraCenter: CLLocationCoordinate2D? = nil,
        initialCameraZoom: Double = 15,
        recenterToken: Int,
        reloadToken: Int = 0,
        visibleBottomInset: Double = 180,
        onPinSelected: @escaping (FocusTarget) -> Void = { _ in },
        onSavedPlaceSelected: @escaping (String) -> Void = { _ in },
        onMapStyleStatus: @escaping (Bool, String?) -> Void = { _, _ in },
        onMapInteraction: @escaping () -> Void = {},
        onMapTap: @escaping () -> Void = {},
        onMapCoordinateSelected: @escaping (Double, Double) -> Void = { _, _ in },
        onRendererUnavailable: @escaping (Bool) -> Void = { _ in }
    ) {
        self.googleMapsApiKey = googleMapsApiKey
        self.ownPin = ownPin
        self.partnerPin = partnerPin
        self.savedPlaces = savedPlaces
        self.showSavedPlaces = showSavedPlaces
        self.showAllSavedPlaceRadii = showAllSavedPlaceRadii
        self.fitSavedPlaces = fitSavedPlaces
        self.isSatellite = isSatellite
        self.selectedSavedPlaceID = selectedSavedPlaceID
        self.focusTarget = focusTarget
        self.initialCameraCenter = initialCameraCenter
        self.initialCameraZoom = initialCameraZoom
        self.recenterToken = recenterToken
        self.reloadToken = reloadToken
        self.visibleBottomInset = visibleBottomInset
        self.onPinSelected = onPinSelected
        self.onSavedPlaceSelected = onSavedPlaceSelected
        self.onMapStyleStatus = onMapStyleStatus
        self.onMapInteraction = onMapInteraction
        self.onMapTap = onMapTap
        self.onMapCoordinateSelected = onMapCoordinateSelected
        self.onRendererUnavailable = onRendererUnavailable
    }

    public func makeCoordinator() -> Coordinator {
        Coordinator()
    }

    public func makeUIView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.allowsInlineMediaPlayback = true
        config.userContentController.add(context.coordinator, name: "ustwoMap")
        let webView = WKWebView(frame: .zero, configuration: config)
        webView.navigationDelegate = context.coordinator
        webView.scrollView.isScrollEnabled = false
        webView.isOpaque = false
        webView.backgroundColor = UIColor(red: 0.96, green: 0.95, blue: 0.93, alpha: 1.0)
        context.coordinator.loadedKey = googleMapsApiKey
        context.coordinator.lastReloadToken = reloadToken
        webView.loadHTMLString(Self.buildHTML(googleMapsApiKey: googleMapsApiKey), baseURL: URL(string: "https://ustwo.local"))
        return webView
    }

    public static func dismantleUIView(_ webView: WKWebView, coordinator: Coordinator) {
        webView.configuration.userContentController.removeScriptMessageHandler(forName: "ustwoMap")
        webView.navigationDelegate = nil
    }

    public func updateUIView(_ webView: WKWebView, context: Context) {
        context.coordinator.onPinSelected = onPinSelected
        context.coordinator.onSavedPlaceSelected = onSavedPlaceSelected
        context.coordinator.onMapStyleStatus = onMapStyleStatus
        context.coordinator.onMapInteraction = onMapInteraction
        context.coordinator.onMapTap = onMapTap
        context.coordinator.onMapCoordinateSelected = onMapCoordinateSelected
        context.coordinator.onRendererUnavailable = onRendererUnavailable
        if context.coordinator.loadedKey != googleMapsApiKey || context.coordinator.lastReloadToken != reloadToken {
            context.coordinator.loadedKey = googleMapsApiKey
            context.coordinator.lastReloadToken = reloadToken
            context.coordinator.isReady = false
            context.coordinator.lastPayload = nil
            if context.coordinator.lastCameraSnapshot == nil {
                context.coordinator.lastRecenterToken = -1
            }
            context.coordinator.hasAvatarSnapshot = false
            context.coordinator.didAutoRecoverAfterTermination = false
            webView.loadHTMLString(Self.buildHTML(googleMapsApiKey: googleMapsApiKey), baseURL: URL(string: "https://ustwo.local"))
        }

        let shouldRecenter = context.coordinator.lastRecenterToken != recenterToken
        let ownAvatarChanged = !context.coordinator.hasAvatarSnapshot
            || context.coordinator.lastOwnPinPresent != (ownPin != nil)
            || context.coordinator.lastOwnAvatar != ownPin?.avatarBase64
        let partnerAvatarChanged = !context.coordinator.hasAvatarSnapshot
            || context.coordinator.lastPartnerPinPresent != (partnerPin != nil)
            || context.coordinator.lastPartnerAvatar != partnerPin?.avatarBase64
        let effectiveCameraSnapshot: [String: Double]? = context.coordinator.lastCameraSnapshot ?? initialCameraCenter.map {
            ["latitude": $0.latitude, "longitude": $0.longitude, "zoom": initialCameraZoom]
        }
        let payload = Self.encodeStateJSON(
            own: ownPin,
            partner: partnerPin,
            savedPlaces: showSavedPlaces ? savedPlaces : [],
            selectedSavedPlaceID: showSavedPlaces ? selectedSavedPlaceID : nil,
            showAllSavedPlaceRadii: showSavedPlaces && showAllSavedPlaceRadii,
            fitSavedPlaces: showSavedPlaces && fitSavedPlaces,
            isSatellite: isSatellite,
            focusTarget: focusTarget,
            shouldRecenter: shouldRecenter,
            visibleBottomInset: visibleBottomInset,
            cameraSnapshot: effectiveCameraSnapshot,
            ownAvatarChanged: ownAvatarChanged,
            partnerAvatarChanged: partnerAvatarChanged
        )
        let js = "window.ustwoRender && window.ustwoRender(\(payload));"
        let snapshot = Coordinator.DeliveredSnapshot(
            ownPinPresent: ownPin != nil,
            partnerPinPresent: partnerPin != nil,
            ownAvatar: ownPin?.avatarBase64,
            partnerAvatar: partnerPin?.avatarBase64,
            recenterToken: recenterToken
        )
        if payload != context.coordinator.lastPayload {
            context.coordinator.lastPayload = payload
            context.coordinator.pendingScript = js
            context.coordinator.pendingSnapshot = snapshot
        }

        if context.coordinator.isReady, let pending = context.coordinator.pendingScript {
            webView.evaluateJavaScript(pending, completionHandler: nil)
            context.coordinator.commitPendingSnapshot()
            context.coordinator.pendingScript = nil
        }
    }

    public final class Coordinator: NSObject, WKNavigationDelegate, WKScriptMessageHandler {
        struct DeliveredSnapshot {
            let ownPinPresent: Bool
            let partnerPinPresent: Bool
            let ownAvatar: String?
            let partnerAvatar: String?
            let recenterToken: Int
        }

        var isReady = false
        var loadedKey = ""
        var lastRecenterToken = -1
        var lastReloadToken = -1
        var lastPayload: String?
        var pendingScript: String?
        var pendingSnapshot: DeliveredSnapshot?
        var hasAvatarSnapshot = false
        var lastOwnPinPresent = false
        var lastPartnerPinPresent = false
        var lastOwnAvatar: String?
        var lastPartnerAvatar: String?
        var didAutoRecoverAfterTermination = false

        func commitPendingSnapshot() {
            guard let snap = pendingSnapshot else { return }
            hasAvatarSnapshot = true
            lastOwnPinPresent = snap.ownPinPresent
            lastPartnerPinPresent = snap.partnerPinPresent
            lastOwnAvatar = snap.ownAvatar
            lastPartnerAvatar = snap.partnerAvatar
            lastRecenterToken = snap.recenterToken
            pendingSnapshot = nil
        }
        var lastCameraSnapshot: [String: Double]?
        var hasUserInteractedWithMap = false
        var onPinSelected: ((FocusTarget) -> Void)?
        var onSavedPlaceSelected: ((String) -> Void)?
        var onMapStyleStatus: ((Bool, String?) -> Void)?
        var onMapInteraction: (() -> Void)?
        var onMapTap: (() -> Void)?
        var onMapCoordinateSelected: ((Double, Double) -> Void)?
        var onRendererUnavailable: ((Bool) -> Void)?

        public func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
            guard message.name == "ustwoMap", let payload = message.body as? [String: Any],
                  let type = payload["type"] as? String else { return }
            switch type {
            case "pin":
                guard let rawTarget = payload["target"] as? String, let target = FocusTarget(rawValue: rawTarget) else { return }
                DispatchQueue.main.async { self.onPinSelected?(target) }
            case "savedPlace":
                guard let id = payload["id"] as? String else { return }
                DispatchQueue.main.async { self.onSavedPlaceSelected?(id) }
            case "styleStatus":
                guard let satellite = payload["satellite"] as? Bool else { return }
                let error = payload["error"] as? String
                DispatchQueue.main.async { self.onMapStyleStatus?(satellite, error) }
            case "mapTap":
                DispatchQueue.main.async { self.onMapTap?() }
            case "mapCoordinate":
                guard let latitude = payload["latitude"] as? Double,
                      let longitude = payload["longitude"] as? Double,
                      latitude.isFinite, (-90...90).contains(latitude),
                      longitude.isFinite, (-180...180).contains(longitude) else { return }
                DispatchQueue.main.async { self.onMapCoordinateSelected?(latitude, longitude) }
            case "userGesture":
                hasUserInteractedWithMap = true
                DispatchQueue.main.async { self.onMapInteraction?() }
            case "rendererError":
                DispatchQueue.main.async { self.onRendererUnavailable?(true) }
            case "ready":
                didAutoRecoverAfterTermination = false
                DispatchQueue.main.async { self.onRendererUnavailable?(false) }
            case "camera":
                guard let latitude = payload["latitude"] as? Double,
                      let longitude = payload["longitude"] as? Double,
                      let zoom = payload["zoom"] as? Double,
                      latitude.isFinite, (-90...90).contains(latitude),
                      longitude.isFinite, (-180...180).contains(longitude),
                      zoom.isFinite, (0...22).contains(zoom), hasUserInteractedWithMap else { return }
                lastCameraSnapshot = ["latitude": latitude, "longitude": longitude, "zoom": zoom]
            default:
                break
            }
        }

        public func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            isReady = true
            if let js = pendingScript {
                webView.evaluateJavaScript(js, completionHandler: nil)
                commitPendingSnapshot()
                pendingScript = nil
            }
        }

        public func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
            isReady = false
            onRendererUnavailable?(true)
        }

        public func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
            isReady = false
            onRendererUnavailable?(true)
        }

        public func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
            isReady = false
            onRendererUnavailable?(true)
            guard !didAutoRecoverAfterTermination else { return }
            didAutoRecoverAfterTermination = true
            hasAvatarSnapshot = false
            if let payload = lastPayload,
               let data = payload.data(using: .utf8),
               var state = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] {
                if var own = state["own"] as? [String: Any] {
                    own["avatarChanged"] = true
                    own["avatar"] = lastOwnAvatar ?? ""
                    state["own"] = own
                }
                if var partner = state["partner"] as? [String: Any] {
                    partner["avatarChanged"] = true
                    partner["avatar"] = lastPartnerAvatar ?? ""
                    state["partner"] = partner
                }
                if let lastCameraSnapshot { state["camera"] = lastCameraSnapshot }
                state["recenter"] = false
                if let restored = try? JSONSerialization.data(withJSONObject: state),
                   let json = String(data: restored, encoding: .utf8) {
                    pendingScript = "window.ustwoRender && window.ustwoRender(\(json));"
                }
            }
            webView.loadHTMLString(VietnamWebMapView.buildHTML(googleMapsApiKey: loadedKey), baseURL: URL(string: "https://ustwo.local"))
        }
    }

    private static func encodeStateJSON(
        own: PinPayload?,
        partner: PinPayload?,
        savedPlaces: [SavedPlacePayload],
        selectedSavedPlaceID: String?,
        showAllSavedPlaceRadii: Bool,
        fitSavedPlaces: Bool,
        isSatellite: Bool,
        focusTarget: FocusTarget,
        shouldRecenter: Bool,
        visibleBottomInset: Double,
        cameraSnapshot: [String: Double]?,
        ownAvatarChanged: Bool,
        partnerAvatarChanged: Bool
    ) -> String {
        func dict(_ p: PinPayload?, avatarChanged: Bool) -> [String: Any]? {
            guard let p else { return nil }
            var d: [String: Any] = [
                "lat": p.lat,
                "lng": p.lng,
                "label": p.label,
                "initials": p.initials,
                "avatarChanged": avatarChanged
            ]
            if avatarChanged { d["avatar"] = p.avatarBase64 ?? "" }
            if let r = p.accuracyRadiusMeters { d["radius"] = r }
            d["selected"] = p.isSelected
            return d
        }
        let placesArr: [[String: Any]] = savedPlaces.map { sp in
            [
                "id": sp.id,
                "name": sp.name,
                "lat": sp.lat,
                "lng": sp.lng,
                "radius": sp.radiusMeters,
                "symbol": sp.symbolName,
                "selected": sp.isSelected
            ]
        }
        var root: [String: Any] = [
            "recenter": shouldRecenter,
            "focus": focusTarget.rawValue,
            "satellite": isSatellite,
            "places": placesArr,
            "showAllSavedPlaceRadii": showAllSavedPlaceRadii,
            "fitSavedPlaces": fitSavedPlaces,
            "bottomInset": visibleBottomInset
        ]
        if let selectedSavedPlaceID { root["selectedPlaceID"] = selectedSavedPlaceID }
        if let cameraSnapshot { root["camera"] = cameraSnapshot }
        if let o = dict(own, avatarChanged: ownAvatarChanged) { root["own"] = o }
        if let p = dict(partner, avatarChanged: partnerAvatarChanged) { root["partner"] = p }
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
                let gmap, ownMarker, partnerMarker, partnerCircle, placeMarkers = new Map(), placeCircles = new Map(), didInitialCenter = false, pendingRecenter = false;
                const personState = { own: null, partner: null };
                const placeState = new Map();
                function notify(type, extra) {
                  try { window.webkit.messageHandlers.ustwoMap.postMessage(Object.assign({ type }, extra || {})); } catch (_) {}
                }

                function savedPlaceIcon(symbol, selected) {
                  const paths = {
                    house: 'M3 10.5 12 3l9 7.5M5.5 9v11h13V9M9.5 20v-6h5v6',
                    'cup.and.saucer': 'M4 9h13v5a5 5 0 0 1-5 5h-3a5 5 0 0 1-5-5V9Zm13 2h2a2 2 0 0 1 0 4h-2M8 4v2m5-3v2',
                    'fork.knife': 'M7 3v7M4 3v4a3 3 0 0 0 6 0V3M7 10v11M16 3v18M16 3c-2 2-3 5-3 8h3',
                    graduationcap: 'm2 9 10-5 10 5-10 5L2 9Zm4 3v5c4 3 8 3 12 0v-5m4-3v6',
                    books: 'M4 5h4v15H4zM10 4h4v16h-4zM16 6h4v14h-4z',
                    'books.vertical': 'M4 5h4v15H4zM10 4h4v16h-4zM16 6h4v14h-4z',
                    briefcase: 'M4 8h16v12H4zM9 8V5h6v3M4 12h16M10 12v2h4v-2',
                    leaf: 'M20 4C9 4 4 9 4 16c0 3 2 4 4 4 7 0 12-5 12-16ZM5 19l9-9',
                    cart: 'M3 4h2l2.2 11h10.9l2-8H6M9 19h.01M17 19h.01',
                    dumbbell: 'M4 9v6m4-9v12m8-12v12m4-9v6M8 12h8',
                    'cross.case': 'M4 8h16v12H4zM9 8V5h6v3M12 11v6m-3-3h6',
                    mappin: 'M12 21s7-6.2 7-12a7 7 0 1 0-14 0c0 5.8 7 12 7 12Zm0-9a3 3 0 1 0 0-6 3 3 0 0 0 0 6Z'
                  };
                  const path = paths[symbol] || paths.mappin;
                  const size = selected ? 42 : 36;
                  const svg = '<svg xmlns="http://www.w3.org/2000/svg" width="' + size + '" height="' + size + '" viewBox="0 0 24 24"><circle cx="12" cy="12" r="10" fill="#FFFCFA" stroke="#800F2F" stroke-width="' + (selected ? '1.6' : '1.2') + '"/><path d="' + path + '" fill="none" stroke="#800F2F" stroke-width="1.4" stroke-linecap="round" stroke-linejoin="round"/></svg>';
                  return { url: 'data:image/svg+xml;charset=UTF-8,' + encodeURIComponent(svg), scaledSize: new google.maps.Size(size, size), anchor: new google.maps.Point(size / 2, size / 2) };
                }

                function buildCircularIcon(avatarB64, initials, ringColor, offset, selected, cb) {
                  const size = 96;
                  const canvas = document.createElement('canvas');
                  canvas.width = size + 80; canvas.height = size + 14;
                  const ctx = canvas.getContext('2d');
                  function drawPin(img) {
                    ctx.clearRect(0, 0, canvas.width, canvas.height);
                    const anchorX = canvas.width / 2;
                    const centerX = anchorX + (offset || 0) * 2;
                    const radius = selected ? 46 : 42;
                    // Pointer tip
                    ctx.beginPath();
                    ctx.moveTo(centerX - 10, size - 8);
                    ctx.lineTo(centerX + 10, size - 8);
                    ctx.lineTo(anchorX, size + 10);
                    ctx.closePath();
                    ctx.fillStyle = ringColor;
                    ctx.fill();
                    // Outer ring
                    ctx.beginPath();
                    ctx.arc(centerX, size / 2, radius, 0, Math.PI * 2);
                    ctx.fillStyle = ringColor;
                    ctx.fill();
                    // Inner photo or initials
                    ctx.save();
                    ctx.beginPath();
                    ctx.arc(centerX, size / 2, radius - 6, 0, Math.PI * 2);
                    ctx.clip();
                    if (img) {
                      ctx.drawImage(img, centerX - radius + 6, size / 2 - radius + 6, (radius - 6) * 2, (radius - 6) * 2);
                    } else {
                      ctx.fillStyle = '#8B1125';
                      ctx.fillRect(centerX - radius + 6, size / 2 - radius + 6, (radius - 6) * 2, (radius - 6) * 2);
                      ctx.fillStyle = '#fff';
                      ctx.font = 'bold 34px -apple-system, sans-serif';
                      ctx.textAlign = 'center';
                      ctx.textBaseline = 'middle';
                      ctx.fillText((initials || '?').slice(0, 1), centerX, size / 2 + 2);
                    }
                    ctx.restore();
                    cb({
                      url: canvas.toDataURL('image/png'),
                      scaledSize: new google.maps.Size(88, 55),
                      anchor: new google.maps.Point(44, 55),
                      labelOrigin: new google.maps.Point(44 + (offset || 0), 65)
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
                  window._ustwoGMapReady = true;
                  gmap.addListener('dragstart', () => notify('userGesture'));
                  gmap.addListener('click', event => {
                    notify('mapTap');
                    if (event && event.latLng) notify('mapCoordinate', { latitude: event.latLng.lat(), longitude: event.latLng.lng() });
                  });
                  document.getElementById('map').addEventListener('wheel', () => notify('userGesture'), { passive: true });
                  document.getElementById('map').addEventListener('touchstart', event => {
                    if (event.touches && event.touches.length > 1) notify('userGesture');
                  }, { passive: true });
                  gmap.addListener('idle', () => {
                    if (gmap) notify('camera', { latitude: gmap.getCenter().lat(), longitude: gmap.getCenter().lng(), zoom: gmap.getZoom() || 0 });
                  });
                  gmap.addListener('tilesloaded', () => notify('styleStatus', { satellite: gmap.getMapTypeId() === 'hybrid', error: null }));
                  gmap.addListener('maptypeid_changed', () => notify('styleStatus', { satellite: gmap.getMapTypeId() === 'hybrid', error: null }));
                  gmap.addListener('zoom_changed', () => {
                    if (window._activeState) requestAnimationFrame(() => window.ustwoRender(window._activeState));
                  });
                  notify('ready');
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

                function mercatorPixelDistance(a, b) {
                  if (!gmap) return Infinity;
                  const zoom = gmap.getZoom() || 15;
                  const scale = 256 * Math.pow(2, zoom);
                  const x1 = (a.lng + 180) / 360 * scale;
                  const x2 = (b.lng + 180) / 360 * scale;
                  const lat1 = Math.max(-85, Math.min(85, a.lat)) * Math.PI / 180;
                  const lat2 = Math.max(-85, Math.min(85, b.lat)) * Math.PI / 180;
                  const y1 = (1 - Math.log(Math.tan(lat1) + 1 / Math.cos(lat1)) / Math.PI) / 2 * scale;
                  const y2 = (1 - Math.log(Math.tan(lat2) + 1 / Math.cos(lat2)) / Math.PI) / 2 * scale;
                  return Math.hypot(x1 - x2, y1 - y2);
                }
                function setPerson(target, person, offset) {
                  let marker = target === 'own' ? ownMarker : partnerMarker;
                  if (!person) {
                    if (marker) marker.setMap(null);
                    personState[target] = null;
                    return;
                  }
                  const pos = { lat: person.lat, lng: person.lng };
                  const old = personState[target];
                  const avatar = person.avatarChanged ? (person.avatar || '') : ((old && old.avatar) || '');
                  const iconSig = [avatar, person.initials || '', person.selected ? '1' : '0', offset].join('|');
                  if (!marker) {
                    marker = new google.maps.Marker({ map: gmap, zIndex: target === 'partner' ? 500 : 300 });
                    marker.addListener('click', () => notify('pin', { target }));
                    if (target === 'own') ownMarker = marker; else partnerMarker = marker;
                  }
                  marker.setMap(gmap);
                  marker.setPosition(pos);
                  marker.setLabel({ text: person.label || (target === 'own' ? 'Bạn' : 'Người ấy'), color: '#211B1D', fontWeight: '600', fontSize: '11px' });
                  const oldSig = old && old.iconSig;
                  if (iconSig !== oldSig) {
                    const generation = (marker._ustwoIconGeneration || 0) + 1;
                    marker._ustwoIconGeneration = generation;
                    buildCircularIcon(avatar, person.initials, person.selected ? '#800F2F' : '#FFFFFF', offset, !!person.selected, icon => {
                      if (marker._ustwoIconGeneration === generation) marker.setIcon(icon);
                    });
                  }
                  personState[target] = { iconSig, avatar };
                }
                window.ustwoRender = function(state) {
                  window._pendingState = state;
                  if (!gmap) return;
                  if (state.recenter) pendingRecenter = true;
                  window._activeState = Object.assign({}, state, { recenter: false });
                  const wantType = state.satellite ? 'hybrid' : 'roadmap';
                  if (gmap.getMapTypeId() !== wantType) gmap.setMapTypeId(wantType);
                  const visiblePlaceIDs = new Set();
                  (state.places || []).forEach(pl => {
                    const id = String(pl.id);
                    visiblePlaceIDs.add(id);
                    let marker = placeMarkers.get(id);
                    const radius = Number.isFinite(Number(pl.radius)) && Number(pl.radius) > 0 ? Number(pl.radius) : 150;
                    let circle = placeCircles.get(id);
                    const signature = [pl.lat, pl.lng, pl.name, pl.radius, pl.symbol, pl.selected ? 1 : 0].join('|');
                    if (!marker) {
                      marker = new google.maps.Marker({ map: null, zIndex: 120, optimized: true });
                      marker.addListener('click', () => notify('savedPlace', { id }));
                      placeMarkers.set(id, marker);
                    }
                    marker.setMap(gmap);
                    const placeChanged = placeState.get(id) !== signature;
                    if (placeChanged) {
                      marker.setPosition({ lat: pl.lat, lng: pl.lng });
                      marker.setIcon(savedPlaceIcon(pl.symbol, !!pl.selected));
                      marker.setZIndex(pl.selected ? 160 : 120);
                      marker.setTitle(pl.name);
                      marker.setLabel(pl.selected ? { text: pl.name, color: '#211B1D', fontSize: '10px', fontWeight: '600' } : null);
                      placeState.set(id, signature);
                    }
                    if (pl.selected || state.showAllSavedPlaceRadii) {
                      if (!circle) {
                        circle = new google.maps.Circle({ fillColor: '#800F2F', fillOpacity: 0.12, strokeColor: '#800F2F', strokeOpacity: 0.75, strokeWeight: 1, clickable: false, zIndex: 60 });
                        placeCircles.set(id, circle);
                      }
                      circle.setMap(gmap);
                      if (placeChanged) {
                        circle.setCenter({ lat: pl.lat, lng: pl.lng });
                        circle.setRadius(radius);
                      }
                    } else if (circle) {
                      circle.setMap(null);
                    }
                  });
                  Array.from(placeMarkers.keys()).forEach(id => {
                    if (!visiblePlaceIDs.has(id)) {
                      placeMarkers.get(id).setMap(null);
                      placeMarkers.delete(id);
                      placeCircles.get(id)?.setMap(null);
                      placeCircles.delete(id);
                      placeState.delete(id);
                    }
                  });
                  const points = [state.own, state.partner].filter(Boolean).map(p => ({ lat: p.lat, lng: p.lng }));
                  let overlap = false;
                  if (state.own && state.partner) overlap = mercatorPixelDistance(state.own, state.partner) < 72;
                  setPerson('own', state.own, overlap ? -16 : 0);
                  setPerson('partner', state.partner, overlap ? 16 : 0);
                  if (state.partner && state.partner.radius) {
                    if (!partnerCircle) partnerCircle = new google.maps.Circle({ map: null, fillColor: '#800F2F', fillOpacity: 0.08, strokeColor: '#800F2F', strokeOpacity: 0.26, strokeWeight: 1 });
                    partnerCircle.setMap(gmap);
                    partnerCircle.setCenter({ lat: state.partner.lat, lng: state.partner.lng });
                    partnerCircle.setRadius(state.partner.radius);
                  } else if (partnerCircle) partnerCircle.setMap(null);
                  if (state.recenter && state.fitSavedPlaces && !state.selectedPlaceID && (state.places || []).length) {
                    const bounds = new google.maps.LatLngBounds();
                    (state.places || []).forEach(place => bounds.extend({ lat: place.lat, lng: place.lng }));
                    pendingRecenter = false;
                    didInitialCenter = true;
                    if (state.places.length === 1) {
                      gmap.setCenter({ lat: state.places[0].lat, lng: state.places[0].lng });
                      gmap.setZoom(15);
                    } else {
                      gmap.fitBounds(bounds, 30);
                    }
                  } else if (state.recenter && state.selectedPlaceID) {
                    const selected = (state.places || []).find(place => String(place.id) === String(state.selectedPlaceID));
                    if (selected) {
                      pendingRecenter = false;
                      didInitialCenter = true;
                      gmap.panTo({ lat: selected.lat, lng: selected.lng });
                      if ((gmap.getZoom() || 0) < 15) gmap.setZoom(15);
                    }
                  } else if (!didInitialCenter && !pendingRecenter && state.camera) {
                    didInitialCenter = true;
                    gmap.setCenter({ lat: state.camera.latitude, lng: state.camera.longitude });
                    gmap.setZoom(state.camera.zoom);
                  } else if (points.length && (!didInitialCenter || pendingRecenter)) {
                    pendingRecenter = false;
                    didInitialCenter = true;
                    if (state.focus === 'own' && state.own) {
                      gmap.panTo({ lat: state.own.lat, lng: state.own.lng }); gmap.setZoom(16);
                    } else if (state.focus === 'partner' && state.partner) {
                      gmap.panTo({ lat: state.partner.lat, lng: state.partner.lng }); gmap.setZoom(16);
                    } else if (points.length === 1) {
                      gmap.setCenter(points[0]); gmap.setZoom(15);
                    } else {
                      const bounds = new google.maps.LatLngBounds();
                      points.forEach(point => bounds.extend(point));
                      gmap.fitBounds(bounds, { top: 108, bottom: Math.max(220, state.bottomInset + 64), left: 56, right: 74 });
                    }
                  }
                  notify('ready');
                };
              </script>
            <script async defer src="https://maps.googleapis.com/maps/api/js?key=\(escapedKey)&language=vi&region=VN&callback=initGMap" onerror="window.webkit.messageHandlers.ustwoMap.postMessage({type:'rendererError'})"></script>
            <script>setTimeout(function(){ if (!window._ustwoGMapReady) window.webkit.messageHandlers.ustwoMap.postMessage({type:'rendererError'}); }, 12000);</script>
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
            .pin-root { position:relative; width:176px; height:88px; pointer-events:none; }
            .pin-wrap { position:absolute; left:88px; bottom:0; display:flex; flex-direction:column; align-items:center; transform:translateX(calc(-50% + var(--shift))); pointer-events:auto; }
            .pin-avatar { width:50px; height:50px; border-radius:50%; border:3px solid #fff; box-shadow:0 4px 12px rgba(0,0,0,0.22); background:#F9E9ED; color:#800F2F; font-weight:700; font-size:18px; display:flex; align-items:center; justify-content:center; overflow:hidden; box-sizing:border-box; }
            .pin-avatar.selected { width:56px; height:56px; border-color:#800F2F !important; }
            .pin-avatar img { width:100%; height:100%; object-fit:cover; }
            .pin-tip { width:0; height:0; border-left:6px solid transparent; border-right:6px solid transparent; border-top:8px solid #fff; margin-top:-1px; }
            .pin-avatar.selected + .pin-tip { border-top-color:#800F2F; }
            .pin-label { margin-top:2px; max-width:170px; overflow:hidden; text-overflow:ellipsis; background:rgba(255,252,250,0.98); color:#211B1D; border:1px solid rgba(33,27,29,0.12); border-radius:999px; padding:3px 9px; font-size:11.5px; font-weight:600; white-space:nowrap; box-shadow:0 2px 6px rgba(0,0,0,0.10); }
            .pin-leader { position:absolute; bottom:3px; height:1.5px; background:rgba(255,255,255,0.95); box-shadow:0 0 1px rgba(33,27,29,0.35); pointer-events:none; }
            .place-pill { display:inline-flex; align-items:center; gap:4px; background:rgba(255,255,255,0.95); color:#301A16; border:1.5px solid #800F2F; border-radius:999px; padding:3px 8px; font-size:10.5px; font-weight:700; white-space:nowrap; box-shadow:0 2px 8px rgba(0,0,0,0.14); transform:translate(-50%,-50%); }
            .place-dot { width:7px; height:7px; border-radius:50%; background:#800F2F; display:inline-block; }
            .place-marker { width:44px; display:flex; flex-direction:column; align-items:center; pointer-events:auto; }
            .place-marker-disc { width:34px; height:34px; margin-top:5px; display:flex; align-items:center; justify-content:center; color:#800F2F; border:1.4px solid rgba(128,15,47,0.72); border-radius:50%; background:rgba(255,252,250,0.98); box-shadow:0 2px 7px rgba(0,0,0,0.16); box-sizing:border-box; }
            .place-marker.selected .place-marker-disc { width:39px; height:39px; margin-top:2.5px; border-width:2px; }
            .place-marker-disc svg { width:20px; height:20px; fill:none; stroke:#800F2F; stroke-width:1.8; stroke-linecap:round; stroke-linejoin:round; }
            .place-name { max-width:140px; margin-top:2px; padding:2px 7px; border-radius:99px; color:#211B1D; background:rgba(255,252,250,0.96); border:1px solid rgba(128,15,47,0.25); font-size:10px; font-weight:600; line-height:1.25; white-space:nowrap; overflow:hidden; text-overflow:ellipsis; box-shadow:0 1px 4px rgba(0,0,0,0.12); }
            .vn-island-tag { display:inline-flex; align-items:center; gap:5px; background:rgba(255,255,255,0.94); color:#8B1125; border:1px solid rgba(139,17,37,0.35); border-radius:999px; padding:3px 9px; font-size:11px; font-weight:700; white-space:nowrap; box-shadow:0 2px 6px rgba(0,0,0,0.12); transform:translate(-50%,-50%); }
            .vn-dot { width:7px; height:7px; border-radius:50%; background:#8B1125; display:inline-block; }
          </style>
        </head>
        <body>
          <div id="map"></div>
          <script src="https://unpkg.com/leaflet@1.9.4/dist/leaflet.js" onerror="window.webkit.messageHandlers.ustwoMap.postMessage({type:'rendererError'})"></script>
          <script>
            (function() {
            if (typeof L === 'undefined') {
              try { window.webkit.messageHandlers.ustwoMap.postMessage({ type: 'rendererError' }); } catch (_) {}
              return;
            }
            const map = L.map('map', { zoomControl: false, attributionControl: true }).setView([14.0583, 108.2772], 6);

            const streetLayer = L.tileLayer(
              "https://tile.openstreetmap.org/{z}/{x}/{y}.png",
              {
                maxZoom: 19,
                attribution: "© OpenStreetMap · Nhãn Hoàng Sa, Trường Sa: UsTwo"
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
            satLayer.on('tileload', function() {
              if (currentSatellite && !satelliteTilesLoaded) {
                satelliteTilesLoaded = true;
                satelliteStyleErrorSent = false;
                if (satelliteStyleTimer) clearTimeout(satelliteStyleTimer);
                notify('styleStatus', { satellite: true, error: null });
              }
            });
            satLayer.on('tileerror', function() {
              if (!currentSatellite || satelliteTilesLoaded) return;
              satelliteTileErrors += 1;
              if (satelliteTileErrors >= 5 && !satelliteStyleErrorSent) {
                satelliteStyleErrorSent = true;
                if (satelliteStyleTimer) clearTimeout(satelliteStyleTimer);
                notify('styleStatus', { satellite: true, error: 'Không tải được ảnh vệ tinh. Kiểm tra kết nối rồi thử lại.' });
              }
            });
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

            const personMarkers = { own: null, partner: null };
            const personSignatures = { own: '', partner: '' };
            const personAvatarCache = { own: '', partner: '' };
            const placeLayers = new Map();
            let lastState = null, didInitialCenter = false, pendingRecenter = false;
            let satelliteTilesLoaded = false, satelliteTileErrors = 0, satelliteStyleTimer = null, satelliteStyleErrorSent = false;
            function notify(type, extra) {
              try { window.webkit.messageHandlers.ustwoMap.postMessage(Object.assign({ type: type }, extra || {})); } catch (_) {}
            }
            function escapeHTML(value) {
              return String(value || '').replace(/&/g, '&amp;').replace(/</g, '&lt;').replace(/>/g, '&gt;').replace(/"/g, '&quot;').replace(/'/g, '&#39;');
            }
            function placeMarkerMarkup(symbol, selected, name) {
              const paths = {
                house: 'M3 10.5 12 3l9 7.5M5.5 9v11h13V9M9.5 20v-6h5v6',
                'cup.and.saucer': 'M4 9h13v5a5 5 0 0 1-5 5h-3a5 5 0 0 1-5-5V9Zm13 2h2a2 2 0 0 1 0 4h-2M8 4v2m5-3v2',
                'fork.knife': 'M7 3v7M4 3v4a3 3 0 0 0 6 0V3M7 10v11M16 3v18M16 3c-2 2-3 5-3 8h3',
                graduationcap: 'm2 9 10-5 10 5-10 5L2 9Zm4 3v5c4 3 8 3 12 0v-5m4-3v6',
                books: 'M4 5h4v15H4zM10 4h4v16h-4zM16 6h4v14h-4z',
                'books.vertical': 'M4 5h4v15H4zM10 4h4v16h-4zM16 6h4v14h-4z',
                briefcase: 'M4 8h16v12H4zM9 8V5h6v3M4 12h16M10 12v2h4v-2',
                leaf: 'M20 4C9 4 4 9 4 16c0 3 2 4 4 4 7 0 12-5 12-16ZM5 19l9-9',
                cart: 'M3 4h2l2.2 11h10.9l2-8H6M9 19h.01M17 19h.01',
                dumbbell: 'M4 9v6m4-9v12m8-12v12m4-9v6M8 12h8',
                'cross.case': 'M4 8h16v12H4zM9 8V5h6v3M12 11v6m-3-3h6',
                mappin: 'M12 21s7-6.2 7-12a7 7 0 1 0-14 0c0 5.8 7 12 7 12Zm0-9a3 3 0 1 0 0-6 3 3 0 0 0 0 6Z'
              };
              const path = paths[symbol] || paths.mappin;
              const label = selected ? '<span class="place-name">' + escapeHTML(name) + '</span>' : '';
              return '<div class="place-marker' + (selected ? ' selected' : '') + '"><span class="place-marker-disc"><svg viewBox="0 0 24 24"><path d="' + path + '"></path></svg></span>' + label + '</div>';
            }
            function makePinIcon(person, shiftPx) {
              const inner = person.avatar
                ? '<img src="data:image/jpeg;base64,' + person.avatar + '" />'
                : escapeHTML((person.initials || '?').slice(0, 1));
              const label = escapeHTML(person.label || '');
              const start = Math.min(88, 88 + shiftPx);
              const leader = shiftPx ? '<span class="pin-leader" style="left:' + start + 'px;width:' + Math.abs(shiftPx) + 'px;"></span>' : '';
              const selected = person.selected ? ' selected' : '';
              const html = '<div class="pin-root">' + leader +
                '<div class="pin-wrap" style="--shift:' + shiftPx + 'px;"><div class="pin-avatar' + selected + '">' + inner +
                '</div><div class="pin-tip"></div><div class="pin-label">' + label + '</div></div></div>';
              return L.divIcon({ className: '', html: html, iconSize: [176, 88], iconAnchor: [88, 88] });
            }
            function setPerson(target, person, shiftPx) {
              let marker = personMarkers[target];
              if (!person) {
                if (marker) { map.removeLayer(marker); personMarkers[target] = null; personSignatures[target] = ''; personAvatarCache[target] = ''; }
                return;
              }
              const avatar = person.avatarChanged ? (person.avatar || '') : personAvatarCache[target];
              const displayPerson = Object.assign({}, person, { avatar: avatar });
              const signature = [person.lat, person.lng, person.label, person.initials, avatar, person.selected ? 1 : 0, shiftPx].join('|');
              if (!marker) {
                marker = L.marker([person.lat, person.lng], { icon: makePinIcon(displayPerson, shiftPx), zIndexOffset: target === 'partner' ? 500 : 300 }).addTo(map);
                marker.on('click', function() { notify('pin', { target: target }); });
                personMarkers[target] = marker;
                personSignatures[target] = signature;
                personAvatarCache[target] = avatar;
                return;
              }
              marker.setLatLng([person.lat, person.lng]);
              if (personSignatures[target] !== signature) {
                marker.setIcon(makePinIcon(displayPerson, shiftPx));
                personSignatures[target] = signature;
              }
              personAvatarCache[target] = avatar;
            }
            function updateOverlays(state) {
              if (!state.own || !state.partner) {
                setPerson('own', state.own, 0);
                setPerson('partner', state.partner, 0);
                return;
              }
              const ownPoint = map.latLngToContainerPoint([state.own.lat, state.own.lng]);
              const partnerPoint = map.latLngToContainerPoint([state.partner.lat, state.partner.lng]);
              const collides = ownPoint.distanceTo(partnerPoint) < 78;
              setPerson('own', state.own, collides ? -29 : 0);
              setPerson('partner', state.partner, collides ? 29 : 0);
            }
            window.ustwoRender = function(state) {
              lastState = Object.assign({}, state, { recenter: false });
              if (state.recenter) pendingRecenter = true;
              const wantSat = !!state.satellite;
              if (wantSat !== currentSatellite) {
                currentSatellite = wantSat;
                if (wantSat) {
                  satelliteTilesLoaded = false; satelliteTileErrors = 0; satelliteStyleErrorSent = false;
                  if (satelliteStyleTimer) clearTimeout(satelliteStyleTimer);
                  map.removeLayer(streetLayer); satLayer.addTo(map); satLabelsLayer.addTo(map);
                  satelliteStyleTimer = setTimeout(function() {
                    if (currentSatellite && !satelliteTilesLoaded && !satelliteStyleErrorSent) {
                      satelliteStyleErrorSent = true;
                      notify('styleStatus', { satellite: true, error: 'Không tải được ảnh vệ tinh. Kiểm tra kết nối rồi thử lại.' });
                    }
                  }, 8000);
                } else {
                  satelliteStyleErrorSent = false;
                  if (satelliteStyleTimer) clearTimeout(satelliteStyleTimer);
                  map.removeLayer(satLayer); map.removeLayer(satLabelsLayer); streetLayer.addTo(map);
                  notify('styleStatus', { satellite: false, error: null });
                }
              }
              const visibleIDs = new Set();
              (state.places || []).forEach(function(place) {
                const id = String(place.id);
                visibleIDs.add(id);
                const signature = [place.lat, place.lng, place.name, place.radius, place.symbol, place.selected ? 1 : 0].join('|');
                const radius = Number.isFinite(Number(place.radius)) && Number(place.radius) > 0 ? Number(place.radius) : 150;
                let layer = placeLayers.get(id);
                if (!layer) {
                  const icon = L.divIcon({ className: '', html: placeMarkerMarkup(place.symbol, !!place.selected, place.name), iconSize: [44, 44], iconAnchor: [22, 22] });
                  layer = {
                    circle: null,
                    marker: L.marker([place.lat, place.lng], { icon: icon, interactive: true, bubblingMouseEvents: false, zIndexOffset: place.selected ? 180 : 120 }).addTo(map),
                    signature: signature
                  };
                  layer.marker.on('click', function() { notify('savedPlace', { id: id }); });
                  placeLayers.set(id, layer);
                }
                if (layer.signature !== signature) {
                  const icon = L.divIcon({ className: '', html: placeMarkerMarkup(place.symbol, !!place.selected, place.name), iconSize: [44, 44], iconAnchor: [22, 22] });
                  layer.marker.setLatLng([place.lat, place.lng]);
                  layer.marker.setIcon(icon);
                  layer.marker.setZIndexOffset(place.selected ? 180 : 120);
                  layer.signature = signature;
                }
                if (place.selected || state.showAllSavedPlaceRadii) {
                  if (!layer.circle) layer.circle = L.circle([place.lat, place.lng], { radius: radius, color: '#800F2F', weight: 1, opacity: 0.75, fillColor: '#800F2F', fillOpacity: 0.12, interactive: false });
                  layer.circle.setLatLng([place.lat, place.lng]).setRadius(radius);
                  if (!map.hasLayer(layer.circle)) layer.circle.addTo(map);
                } else if (layer.circle && map.hasLayer(layer.circle)) map.removeLayer(layer.circle);
              });
              Array.from(placeLayers.keys()).forEach(function(id) {
                if (!visibleIDs.has(id)) {
                  const layer = placeLayers.get(id);
                  if (layer.circle && map.hasLayer(layer.circle)) map.removeLayer(layer.circle);
                  map.removeLayer(layer.marker); placeLayers.delete(id);
                }
              });
              updateOverlays(state);
              if (state.partner && state.partner.radius) {
                if (!window.partnerAccuracyCircle) window.partnerAccuracyCircle = L.circle([state.partner.lat, state.partner.lng], { radius: state.partner.radius, color: '#800F2F', weight: 1, opacity: 0.35, fillColor: '#800F2F', fillOpacity: 0.08, interactive: false }).addTo(map);
                else window.partnerAccuracyCircle.setLatLng([state.partner.lat, state.partner.lng]).setRadius(state.partner.radius);
              } else if (window.partnerAccuracyCircle) {
                map.removeLayer(window.partnerAccuracyCircle); window.partnerAccuracyCircle = null;
              }
              const points = [state.own, state.partner].filter(Boolean).map(function(pin) { return [pin.lat, pin.lng]; });
              if (state.recenter && state.fitSavedPlaces && !state.selectedPlaceID && (state.places || []).length) {
                const savedPlacePoints = (state.places || []).map(function(place) { return [place.lat, place.lng]; });
                pendingRecenter = false;
                didInitialCenter = true;
                if (savedPlacePoints.length === 1) map.setView(savedPlacePoints[0], 15, { animate: false });
                else map.fitBounds(L.latLngBounds(savedPlacePoints), { padding: [22, 22], maxZoom: 16 });
              } else if (state.recenter && state.selectedPlaceID) {
                const selected = (state.places || []).find(function(place) { return String(place.id) === String(state.selectedPlaceID); });
                if (selected) {
                  pendingRecenter = false;
                  didInitialCenter = true;
                  map.flyTo([selected.lat, selected.lng], Math.max(15, map.getZoom()), { duration: 0.35 });
                }
              } else if (!didInitialCenter && !pendingRecenter && state.camera) {
                didInitialCenter = true;
                map.setView([state.camera.latitude, state.camera.longitude], state.camera.zoom, { animate: false });
              } else if (points.length && (!didInitialCenter || pendingRecenter)) {
                pendingRecenter = false;
                didInitialCenter = true;
                if (state.focus === 'own' && state.own) map.flyTo([state.own.lat, state.own.lng], 16, { duration: 0.42 });
                else if (state.focus === 'partner' && state.partner) map.flyTo([state.partner.lat, state.partner.lng], 16, { duration: 0.42 });
                else if (points.length === 1) map.setView(points[0], 15, { animate: true });
                else map.fitBounds(L.latLngBounds(points), { paddingTopLeft: [52, 108], paddingBottomRight: [58, Math.max(220, state.bottomInset + 68)], maxZoom: 16 });
              }
              notify('ready');
            };
            map.on('click', function(event) {
              notify('mapTap');
              if (event && event.latlng) notify('mapCoordinate', { latitude: event.latlng.lat, longitude: event.latlng.lng });
            });
            map.on('dragstart', function() { notify('userGesture'); });
            map.getContainer().addEventListener('wheel', function() { notify('userGesture'); }, { passive: true });
            map.getContainer().addEventListener('touchstart', function(event) {
              if (event.touches && event.touches.length > 1) notify('userGesture');
            }, { passive: true });
            map.on('zoomend', function() { if (lastState) updateOverlays(lastState); });
            map.on('moveend', function() {
              const center = map.getCenter();
              notify('camera', { latitude: center.lat, longitude: center.lng, zoom: map.getZoom() });
            });
            notify('ready');
            })();
          </script>
        </body>
        </html>
        """
    }
}

/// Unified Vietnam / Google Maps Memory Pins viewer for Album > Địa điểm.
/// Uses the same OpenStreetMap/Esri renderer with app-rendered Vietnamese island labels,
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
    let isSatellite: Bool
    let onSelectPin: (UUID) -> Void

    public init(
        googleMapsApiKey: String,
        pins: [MemoryPinPayload],
        isSatellite: Bool = false,
        onSelectPin: @escaping (UUID) -> Void = { _ in }
    ) {
        self.googleMapsApiKey = googleMapsApiKey
        self.pins = pins
        self.isSatellite = isSatellite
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
        let satellite = isSatellite ? "true" : "false"
        let js = "window._ustwoMemorySatellite = \(satellite); window.ustwoSetMemoryMapStyle && window.ustwoSetMemoryMapStyle(\(satellite)); window.ustwoRenderMemoryPins && window.ustwoRenderMemoryPins(\(json));"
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
                window._ustwoMemorySatellite = false;
                function initGMap() {
                  gmap = new google.maps.Map(document.getElementById('map'), {
                    center: { lat: 14.0583, lng: 108.2772 },
                    zoom: 6,
                    mapTypeId: window._ustwoMemorySatellite ? 'hybrid' : 'roadmap',
                    disableDefaultUI: true,
                    gestureHandling: 'greedy'
                  });
                  window.ustwoSetMemoryMapStyle = function(satellite) {
                    window._ustwoMemorySatellite = satellite;
                    if (gmap) gmap.setMapTypeId(satellite ? 'hybrid' : 'roadmap');
                  };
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

        // Free Leaflet + OpenStreetMap/Esri Vietnam with circular couple photo markers + Hoàng Sa & Trường Sa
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
            window._ustwoMemorySatellite = false;
            const streetLayer = L.tileLayer('https://tile.openstreetmap.org/{z}/{x}/{y}.png', {
              maxZoom: 19,
              attribution: '© OpenStreetMap · Nhãn Hoàng Sa, Trường Sa: UsTwo'
            });
            const satelliteLayer = L.tileLayer('https://server.arcgisonline.com/ArcGIS/rest/services/World_Imagery/MapServer/tile/{z}/{y}/{x}', {
              maxZoom: 19,
              attribution: '© Esri · Việt Nam'
            });
            const satelliteLabelsLayer = L.tileLayer('https://server.arcgisonline.com/ArcGIS/rest/services/Reference/World_Boundaries_and_Places/MapServer/tile/{z}/{y}/{x}', {
              maxZoom: 19,
              opacity: 0.9
            });
            let currentSatellite = false;
            streetLayer.addTo(map);
            window.ustwoSetMemoryMapStyle = function(satellite) {
              window._ustwoMemorySatellite = satellite;
              if (currentSatellite === satellite) return;
              currentSatellite = satellite;
              if (satellite) {
                map.removeLayer(streetLayer);
                satelliteLayer.addTo(map);
                satelliteLabelsLayer.addTo(map);
              } else {
                map.removeLayer(satelliteLayer);
                map.removeLayer(satelliteLabelsLayer);
                streetLayer.addTo(map);
              }
            };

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
