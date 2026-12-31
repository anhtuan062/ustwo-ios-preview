import SwiftUI
import UIKit
import WidgetKit

private enum WidgetPalette {
    static let canvas = Color(red: 1, green: 252/255, blue: 250/255)
    static let wine = Color(red: 128/255, green: 15/255, blue: 47/255)
    static let ink = Color(red: 38/255, green: 27/255, blue: 25/255)
    static let muted = Color(red: 116/255, green: 103/255, blue: 98/255)
    static let surface = Color(red: 244/255, green: 238/255, blue: 235/255)
    static let blush = Color(red: 251/255, green: 233/255, blue: 224/255)
}

struct UnifiedUsTwoWidgetView: View {
    @Environment(\.widgetFamily) private var family
    @Environment(\.redactionReasons) private var redaction
    @Environment(\.colorSchemeContrast) private var contrast
    let entry: UsTwoWidgetEntry

    var body: some View {
        Group {
            if redaction.contains(.privacy) {
                EmptyWidgetPhoto(message: "Khoảnh khắc UsTwo")
            } else {
                content
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .widgetCanvasBackground()
        .preferredColorScheme(.light)
        .widgetURL(redaction.contains(.privacy) ? UsTwoDeepLink.home.url : fallbackURL)
    }

    private var fallbackURL: URL {
        if family == .systemMedium, case .content = entry.state { return UsTwoDeepLink.home.url }
        return entry.url
    }

    @ViewBuilder private var content: some View {
        switch entry.state {
        case .gallery:
            layout(WidgetPresentation(name: "Người ấy"), image: nil, gallery: true)
        case .content(let item, let image):
            layout(item, image: image).privacySensitive()
        case .empty:
            layout(WidgetPresentation(), image: nil)
        case .needsServer:
            status(icon: "gearshape", title: "Thiết lập Widget", detail: "Mở UsTwo để xem cách kết nối", retry: false)
        case .unpaired(let expired):
            connect(expired: expired)
        case .pending(let code):
            pending(code: code).privacySensitive()
        case .unavailable:
            status(icon: "wifi.exclamationmark", title: "Chưa thể cập nhật", detail: "Thử làm mới Widget", retry: true)
        case .waiting:
            status(icon: "clock", title: "Đang chờ làm mới", detail: nil, retry: false)
        }
    }

    @ViewBuilder private func layout(_ item: WidgetPresentation, image: UIImage?, gallery: Bool = false) -> some View {
        if family == .systemMedium {
            medium(item, image: image, gallery: gallery)
        } else {
            small(item, image: image, gallery: gallery)
        }
    }

    private func small(_ item: WidgetPresentation, image: UIImage?, gallery: Bool) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 2) {
                if let name = item.name { heading(name, size: 18) }
                Spacer(minLength: 0)
                if !gallery { refresh() }
            }
            if let location = item.location {
                if item.hasMapLink {
                    Link(destination: UsTwoDeepLink.map.url) { locationRow(location, detail: item.locationDetail) }
                        .buttonStyle(.plain)
                } else {
                    locationRow(location, detail: item.locationDetail)
                }
            }
            Group {
                if let image, item.momentID != nil {
                    poster(item, image: image, small: false)
                        .overlay(alignment: .topTrailing) { refresh(onPhoto: true).padding(3) }
                } else {
                    EmptyWidgetPhoto(message: placeholderTitle(item), isVideo: item.isVideo)
                        .overlay(alignment: .topLeading) {
                            if item.momentID != nil { badges(item, onPhoto: false) }
                        }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .padding(10)
    }

    private func medium(_ item: WidgetPresentation, image: UIImage?, gallery: Bool) -> some View {
        GeometryReader { geometry in
            let available = max(0, geometry.size.width - 10)
            let tile = min(available * 0.47, geometry.size.height * 1.12)
            HStack(spacing: 10) {
                VStack(alignment: .leading, spacing: 0) {
                    HStack(spacing: 0) {
                        if let name = item.name { heading(name, size: 22) }
                        Spacer(minLength: 0)
                        if !gallery { refresh() }
                    }
                    Spacer(minLength: 1)
                    if let location = item.location {
                        if item.hasMapLink {
                            Link(destination: UsTwoDeepLink.map.url) { locationRow(location, detail: item.locationDetail) }
                                .buttonStyle(.plain)
                        } else {
                            locationRow(location, detail: item.locationDetail)
                        }
                    }
                    Spacer(minLength: 1)
                    if let counter = item.counter {
                        Label {
                            Text(counter).font(.system(size: 16, weight: .semibold, design: .serif))
                                .lineLimit(1).minimumScaleFactor(0.72)
                        } icon: {
                            Image(systemName: "heart.fill").font(.system(size: 14)).accessibilityHidden(true)
                        }
                        .foregroundStyle(WidgetPalette.wine)
                        .padding(.bottom, 7)
                    }
                }
                .frame(width: max(0, available - tile), height: geometry.size.height)
                Group {
                    if let id = item.momentID {
                        Link(destination: UsTwoDeepLink.moment(id: id).url) {
                            tileContent(item, image: image)
                        }
                        .buttonStyle(.plain)
                        .accessibilityHint(item.isVideo ? "Mở video trong Khoảnh khắc" : "Mở ảnh trong Khoảnh khắc")
                    } else {
                        tileContent(item, image: nil)
                    }
                }
                .frame(width: tile, height: geometry.size.height)
                .clipShape(RoundedRectangle(cornerRadius: 17))
            }
        }
        .padding(10)
    }

    @ViewBuilder private func tileContent(_ item: WidgetPresentation, image: UIImage?) -> some View {
        if let image {
            poster(item, image: image, small: false)
        } else {
            EmptyWidgetPhoto(message: placeholderTitle(item), isVideo: item.isVideo)
                .background(WidgetPalette.blush.opacity(0.72))
                .overlay(alignment: .topLeading) { if item.momentID != nil { badges(item, onPhoto: false).padding(6) } }
        }
    }

    private func placeholderTitle(_ item: WidgetPresentation) -> String {
        guard item.momentID != nil else { return "Chưa có ảnh mới" }
        return item.isVideo ? "Chạm để phát video" : "Chạm để xem ảnh"
    }

    private func poster(_ item: WidgetPresentation, image: UIImage, small: Bool) -> some View {
        GeometryReader { geometry in
            Image(uiImage: image).resizable().scaledToFill()
                .frame(width: geometry.size.width, height: geometry.size.height)
                .clipped().accessibilityHidden(true)
                .overlay(alignment: .bottomLeading) {
                    if (small && item.name != nil) || item.caption != nil {
                        LinearGradient(colors: [.clear, .black.opacity(contrast == .increased ? 0.92 : 0.78)], startPoint: .top, endPoint: .bottom)
                            .frame(height: geometry.size.height * (small ? 0.56 : 0.43))
                            .accessibilityHidden(true)
                        VStack(alignment: .leading, spacing: 2) {
                            if small, let name = item.name {
                                Text(name).font(.system(size: 18, weight: .semibold, design: .serif))
                                    .lineLimit(1).minimumScaleFactor(0.72)
                            }
                            if let caption = item.caption {
                                Text(caption).font(.system(size: small ? 13 : 12, weight: .medium))
                                    .lineLimit(geometry.size.width < 120 ? 1 : 2)
                            }
                        }
                        .foregroundStyle(.white)
                        .padding(.horizontal, small ? 11 : 9)
                        .padding(.bottom, small ? 11 : 8)
                    }
                }
                .overlay(alignment: .topLeading) { badges(item, onPhoto: true).padding(small ? 9 : 7) }
        }
        .accessibilityElement(children: .combine)
    }

    private func badges(_ item: WidgetPresentation, onPhoto: Bool) -> some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 3) {
                if item.isVideo { badge("Video", icon: "play.fill", onPhoto: onPhoto) }
                if let count = item.badge { badge(count, onPhoto: onPhoto).accessibilityLabel("Khoảnh khắc khác chưa xem \(count)") }
            }
            if item.isVideo { badge("Video", icon: "play.fill", onPhoto: onPhoto) }
        }
        .padding(.trailing, family == .systemSmall ? 43 : 0)
    }

    private func badge(_ text: String, icon: String? = nil, onPhoto: Bool) -> some View {
        HStack(spacing: 3) {
            if let icon { Image(systemName: icon).accessibilityHidden(true) }
            Text(text).lineLimit(1)
        }
        .font(.system(size: 10, weight: .semibold))
        .foregroundStyle(onPhoto ? Color.white : WidgetPalette.wine)
        .padding(.horizontal, 6).padding(.vertical, 4)
        .background(onPhoto ? Color.black.opacity(0.52) : WidgetPalette.surface, in: Capsule())
    }

    private func heading(_ name: String, size: CGFloat) -> some View {
        Text(name).font(.system(size: size, weight: .semibold, design: .serif))
            .foregroundStyle(WidgetPalette.wine).lineLimit(1).minimumScaleFactor(0.7)
    }

    private func locationRow(_ label: String, detail: String?) -> some View {
        HStack(alignment: .top, spacing: 5) {
            Image(systemName: "mappin").foregroundStyle(WidgetPalette.wine).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 3) {
                Text(label).font(.system(size: family == .systemSmall ? 12 : 14, weight: .semibold))
                    .foregroundStyle(WidgetPalette.ink).lineLimit(1).minimumScaleFactor(0.75)
                if let detail {
                    Text(detail).font(.system(size: 12)).foregroundStyle(WidgetPalette.muted)
                        .lineLimit(1).minimumScaleFactor(0.76)
                }
            }
        }
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder private func refresh(onPhoto: Bool = false) -> some View {
        if #available(iOS 17.0, *), entry.endpoint != nil {
            Button(intent: RefreshUsTwoWidgetIntent(endpoint: entry.endpoint)) {
                Image(systemName: "arrow.clockwise").font(.system(size: 17, weight: .medium))
                    .foregroundStyle(onPhoto ? Color.white : WidgetPalette.muted)
                    .frame(width: 28, height: 28)
                    .background(onPhoto ? Color.black.opacity(0.52) : Color.clear, in: Circle())
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Làm mới Widget")
        }
    }

    private func connect(expired: Bool) -> some View {
        VStack(spacing: 8) {
            Image(systemName: "link").font(.system(size: 27, weight: .light))
                .foregroundStyle(WidgetPalette.wine).accessibilityHidden(true)
            heading("Kết nối UsTwo", size: family == .systemSmall ? 19 : 23)
            if #available(iOS 17.0, *) {
                Button(intent: StartWidgetPairingIntent(endpoint: entry.endpoint)) {
                    Text(expired ? "Tạo mã mới" : "Tạo mã").font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(.white).padding(.horizontal, 18).frame(minHeight: 36)
                        .background(WidgetPalette.wine, in: Capsule()).frame(minHeight: 44).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            } else {
                Text("Mở UsTwo để ghép hoặc dùng Scriptable")
                    .font(.system(size: 12))
                    .foregroundStyle(WidgetPalette.muted)
                    .multilineTextAlignment(.center)
            }
        }
        .padding(10)
    }

    private func pending(code: String) -> some View {
        VStack(spacing: 8) {
            heading("Ghép Widget", size: family == .systemSmall ? 18 : 24)
            Text(code).font(.system(size: family == .systemSmall ? 19 : 27, weight: .semibold, design: .monospaced))
                .tracking(family == .systemSmall ? 3 : 6).lineLimit(1).minimumScaleFactor(0.65)
                .foregroundStyle(WidgetPalette.ink)
                .padding(.horizontal, 12).padding(.vertical, 6)
                .background(WidgetPalette.blush, in: RoundedRectangle(cornerRadius: 10))
                .accessibilityLabel("Mã ghép \(code.map(String.init).joined(separator: ", "))")
            Text("Chạm để duyệt trong UsTwo").font(.system(size: 12)).foregroundStyle(WidgetPalette.muted)
                .multilineTextAlignment(.center)
            if #available(iOS 17.0, *) {
                Button(intent: StartWidgetPairingIntent(endpoint: entry.endpoint, replace: true)) {
                    Text("Tạo lại mã").font(.system(size: 11, weight: .semibold)).foregroundStyle(WidgetPalette.wine)
                        .padding(.horizontal, 8).frame(minHeight: 28).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 10)
        .padding(.top, family == .systemSmall ? 25 : 0)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .overlay(alignment: .topTrailing) { refresh().padding(2) }
    }

    private func status(icon: String, title: String, detail: String?, retry: Bool) -> some View {
        VStack(spacing: 7) {
            Image(systemName: icon).font(.system(size: 24, weight: .light))
                .foregroundStyle(WidgetPalette.wine).accessibilityHidden(true)
            heading(title, size: 18)
            if let detail { Text(detail).font(.system(size: 12)).foregroundStyle(WidgetPalette.muted).multilineTextAlignment(.center) }
        }
        .padding(10)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .overlay(alignment: .topTrailing) { if retry { refresh().padding(2) } }
    }
}

private struct EmptyWidgetPhoto: View {
    let message: String
    var isVideo = false

    var body: some View {
        VStack(spacing: 5) {
            GeometryReader { geometry in
                let width = min(geometry.size.width * 0.65, geometry.size.height * 1.28, 118)
                ZStack {
                    Ellipse().fill(WidgetPalette.blush).frame(width: width * 1.14, height: width * 0.61)
                    paper(width: width * 0.58).rotationEffect(.degrees(11)).offset(x: width * 0.24, y: -width * 0.04)
                    paper(width: width * 0.58).rotationEffect(.degrees(-12)).offset(x: -width * 0.18, y: width * 0.05)
                    Image(systemName: isVideo ? "play.fill" : "heart.fill")
                        .font(.system(size: max(7, width * 0.13))).foregroundStyle(WidgetPalette.wine)
                        .offset(x: width * 0.03, y: width * 0.24)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            .accessibilityHidden(true)
            Text(message).font(.system(size: 12, weight: .medium)).foregroundStyle(WidgetPalette.ink)
                .lineLimit(2).multilineTextAlignment(.center).padding(.horizontal, 3).padding(.bottom, 4)
        }
        .padding(.vertical, 5)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func paper(width: CGFloat) -> some View {
        RoundedRectangle(cornerRadius: 3).fill(WidgetPalette.canvas)
            .overlay(alignment: .top) {
                RoundedRectangle(cornerRadius: 1.5).fill(WidgetPalette.surface)
                    .frame(width: width * 0.82, height: width * 0.62).padding(.top, width * 0.09)
            }
            .overlay { RoundedRectangle(cornerRadius: 3).strokeBorder(WidgetPalette.wine.opacity(0.14), lineWidth: 1) }
            .frame(width: width, height: width * 0.9)
    }
}

private extension View {
    @ViewBuilder
    func widgetCanvasBackground() -> some View {
        if #available(iOS 17.0, *) {
            self.containerBackground(for: .widget) { WidgetPalette.canvas }
        } else {
            self.background(WidgetPalette.canvas)
        }
    }
}
