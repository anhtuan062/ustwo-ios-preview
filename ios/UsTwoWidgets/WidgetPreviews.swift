#if DEBUG
import SwiftUI
import UIKit
import WidgetKit

@MainActor
private enum WidgetPreviewSamples {
    static func entry(_ state: UsTwoWidgetEntry.State) -> UsTwoWidgetEntry {
        UsTwoWidgetEntry(date: Date(), endpoint: WidgetContract.endpoint("https://widget.example.test"), state: state)
    }

    static func content(video: Bool, poster: Bool) -> UsTwoWidgetEntry {
        let item = WidgetPresentation(momentID: UUID(), isVideo: video,
            name: "Bình Nguyễn · Chiều cùng nhau", caption: video ? "Cà phê chiều nay" : "Một buổi chiều thật đẹp 🌿",
            badge: video ? "99+" : "+3", location: "Trường học", locationDetail: "Cách bạn 2,4 km",
            hasMapLink: true, counter: "46 ngày đồng hành")
        let size = video ? CGSize(width: 220, height: 130) : CGSize(width: 135, height: 220)
        let image = poster ? UIGraphicsImageRenderer(size: size).image { drawing in
            let context = drawing.cgContext
            UIColor(red: 0.98, green: 0.83, blue: 0.68, alpha: 1).setFill()
            context.fill(CGRect(origin: .zero, size: size))
            UIColor.white.setFill()
            context.fillEllipse(in: CGRect(x: size.width * 0.32, y: size.height * 0.22, width: 38, height: 38))
            UIColor(red: 0.38, green: 0.45, blue: 0.33, alpha: 1).setFill()
            context.fillEllipse(in: CGRect(x: -35, y: size.height * 0.52, width: size.width + 40, height: size.height))
        } : nil
        return entry(.content(item, image))
    }

    static var empty: UsTwoWidgetEntry {
        entry(.content(WidgetPresentation(name: "Bình Nguyễn", location: "Ở nhà", counter: "46 ngày đồng hành"), nil))
    }
}

#Preview("UsTwo Nhỏ", as: .systemSmall) {
    MomentPhotoWidget()
} timeline: {
    WidgetPreviewSamples.content(video: false, poster: true)
    WidgetPreviewSamples.content(video: true, poster: true)
    WidgetPreviewSamples.content(video: true, poster: false)
    WidgetPreviewSamples.empty
    WidgetPreviewSamples.entry(.unpaired(expired: false))
    WidgetPreviewSamples.entry(.pending(code: "AQ23WE"))
}

#Preview("UsTwo Vừa", as: .systemMedium) {
    MomentPhotoWidget()
} timeline: {
    WidgetPreviewSamples.content(video: false, poster: true)
    WidgetPreviewSamples.content(video: true, poster: true)
    WidgetPreviewSamples.content(video: true, poster: false)
    WidgetPreviewSamples.empty
    WidgetPreviewSamples.entry(.unpaired(expired: false))
    WidgetPreviewSamples.entry(.pending(code: "AQ23WE"))
}
#endif
