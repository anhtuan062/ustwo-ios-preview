import SwiftUI

/// T07 (V1.2 / AC16): Milestones (100/200/365/500/1.000 days), anniversary countdown with Feb 29 leap year rule,
/// On This Day and Random Memory pick.
public struct MilestonesView: View {
    @Environment(AppEnvironment.self) private var env
    @State private var randomMoment: MomentItem?

    public var body: some View {
        ScrollView {
            VStack(spacing: UsTwoTheme.spacingMD) {
                let tz = env.couple?.timezone ?? "Asia/Ho_Chi_Minh"
                if let start = env.couple?.startDate,
                   let days = CoupleCalendarMath.loveDayCount(startDate: start, now: env.clock.now, timeZoneIdentifier: tz) {
                    VStack(spacing: 8) {
                        Text("\(days)").font(.system(size: 56, weight: .bold, design: .rounded)).foregroundStyle(UsTwoTheme.accent)
                        Text("Ngày bên nhau (Múi giờ \(tz))").font(.subheadline).foregroundStyle(UsTwoTheme.textSecondary)
                        if let nextAnniv = CoupleCalendarMath.nextAnniversary(from: start, now: env.clock.now, timeZoneIdentifier: tz) {
                            Text("Kỷ niệm tiếp theo: \(nextAnniv.formatted(date: .long, time: .omitted))")
                                .font(.caption.weight(.semibold))
                        }
                    }
                    .frame(maxWidth: .infinity)
                    .usTwoCard()

                    VStack(alignment: .leading, spacing: 10) {
                        Text("Các cột mốc quan trọng").font(.headline)
                        ForEach(CoupleCalendarMath.milestones, id: \.self) { m in
                            HStack {
                                Image(systemName: days >= m ? "checkmark.circle.fill" : "circle")
                                    .foregroundStyle(days >= m ? UsTwoTheme.statusOnline : UsTwoTheme.textSecondary)
                                Text("Mốc \(m) ngày")
                                Spacer()
                                Text(days >= m ? "Đã đạt" : "Còn \(m - days) ngày")
                                    .font(.caption)
                                    .foregroundStyle(UsTwoTheme.textSecondary)
                            }
                        }
                    }
                    .usTwoCard()
                } else {
                    UsTwoEmptyStateView(
                        icon: "calendar.badge.plus",
                        title: "Chưa đặt ngày bắt đầu",
                        subtitle: "Vào Hồ sơ → Hai đứa để nhập ngày bắt đầu và múi giờ tính ngày."
                    )
                    .usTwoCard()
                }

                // Random Memory
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        Text("Kỷ niệm ngẫu nhiên").font(.headline)
                        Spacer()
                        Button("Chọn lại") { randomMoment = env.moments.randomElement() }
                            .font(.caption.weight(.semibold))
                    }
                    if let m = randomMoment ?? env.moments.first {
                        Text(m.caption ?? "Một khoảnh khắc đáng nhớ").font(.subheadline.weight(.medium))
                        Text(m.createdAt.formatted(date: .long, time: .shortened)).font(.caption).foregroundStyle(UsTwoTheme.textSecondary)
                    } else {
                        Text("Chưa có khoảnh khắc trong album.").font(.subheadline).foregroundStyle(UsTwoTheme.textSecondary)
                    }
                }
                .usTwoCard()
            }
            .padding(16)
        }
        .background(UsTwoTheme.background.ignoresSafeArea())
        .navigationTitle("Cột mốc & Kỷ niệm")
    }
}
