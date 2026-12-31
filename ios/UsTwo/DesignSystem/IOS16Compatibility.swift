import SwiftUI
import UIKit

/// Drop-in iOS 16+ equivalent of iOS 17's `UnevenRoundedRectangle`.
public struct UsTwoUnevenRoundedRectangle: Shape {
    public var topLeadingRadius: CGFloat
    public var bottomLeadingRadius: CGFloat
    public var bottomTrailingRadius: CGFloat
    public var topTrailingRadius: CGFloat
    public var style: RoundedCornerStyle

    public init(
        topLeadingRadius: CGFloat = 0,
        bottomLeadingRadius: CGFloat = 0,
        bottomTrailingRadius: CGFloat = 0,
        topTrailingRadius: CGFloat = 0,
        style: RoundedCornerStyle = .continuous
    ) {
        self.topLeadingRadius = topLeadingRadius
        self.bottomLeadingRadius = bottomLeadingRadius
        self.bottomTrailingRadius = bottomTrailingRadius
        self.topTrailingRadius = topTrailingRadius
        self.style = style
    }

    public func path(in rect: CGRect) -> Path {
        if #available(iOS 17.0, *) {
            return UnevenRoundedRectangle(
                topLeadingRadius: topLeadingRadius,
                bottomLeadingRadius: bottomLeadingRadius,
                bottomTrailingRadius: bottomTrailingRadius,
                topTrailingRadius: topTrailingRadius,
                style: style
            ).path(in: rect)
        }
        let maxR = min(rect.width, rect.height) / 2
        let tl = min(max(0, topLeadingRadius), maxR)
        let tr = min(max(0, topTrailingRadius), maxR)
        let bl = min(max(0, bottomLeadingRadius), maxR)
        let br = min(max(0, bottomTrailingRadius), maxR)

        var path = Path()
        path.move(to: CGPoint(x: rect.minX + tl, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.maxX - tr, y: rect.minY))
        if tr > 0 {
            path.addArc(
                center: CGPoint(x: rect.maxX - tr, y: rect.minY + tr),
                radius: tr,
                startAngle: .degrees(-90),
                endAngle: .degrees(0),
                clockwise: false
            )
        }
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY - br))
        if br > 0 {
            path.addArc(
                center: CGPoint(x: rect.maxX - br, y: rect.maxY - br),
                radius: br,
                startAngle: .degrees(0),
                endAngle: .degrees(90),
                clockwise: false
            )
        }
        path.addLine(to: CGPoint(x: rect.minX + bl, y: rect.maxY))
        if bl > 0 {
            path.addArc(
                center: CGPoint(x: rect.minX + bl, y: rect.maxY - bl),
                radius: bl,
                startAngle: .degrees(90),
                endAngle: .degrees(180),
                clockwise: false
            )
        }
        path.addLine(to: CGPoint(x: rect.minX, y: rect.minY + tl))
        if tl > 0 {
            path.addArc(
                center: CGPoint(x: rect.minX + tl, y: rect.minY + tl),
                radius: tl,
                startAngle: .degrees(180),
                endAngle: .degrees(270),
                clockwise: false
            )
        }
        path.closeSubpath()
        return path
    }
}

/// Drop-in iOS 16+ equivalent of iOS 17's `ContentUnavailableView`.
public struct UsTwoContentUnavailableView: View {
    private let title: String
    private let systemImage: String
    private let descriptionText: String?

    public init(_ title: String, systemImage: String, description: String? = nil) {
        self.title = title
        self.systemImage = systemImage
        self.descriptionText = description
    }

    public var body: some View {
        if #available(iOS 17.0, *) {
            if let descriptionText {
                ContentUnavailableView(title, systemImage: systemImage, description: Text(descriptionText))
            } else {
                ContentUnavailableView(title, systemImage: systemImage)
            }
        } else {
            VStack(spacing: 10) {
                Image(systemName: systemImage)
                    .font(.system(size: 38, weight: .light))
                    .foregroundStyle(UsTwoTheme.textSecondary)
                Text(title)
                    .font(.headline)
                    .foregroundStyle(UsTwoTheme.textPrimary)
                    .multilineTextAlignment(.center)
                if let descriptionText {
                    Text(descriptionText)
                        .font(.subheadline)
                        .foregroundStyle(UsTwoTheme.textSecondary)
                        .multilineTextAlignment(.center)
                }
            }
            .padding(.horizontal, 28)
            .frame(maxWidth: .infinity)
        }
    }
}

private struct LegacyOnChangeModifier<V: Equatable>: ViewModifier {
    let value: V
    let initial: Bool
    let action: (V, V) -> Void
    @State private var previousValue: V

    init(value: V, initial: Bool, action: @escaping (V, V) -> Void) {
        self.value = value
        self.initial = initial
        self.action = action
        _previousValue = State(initialValue: value)
    }

    func body(content: Content) -> some View {
        content
            .onAppear {
                if initial {
                    action(previousValue, value)
                }
                previousValue = value
            }
            .onChange(of: value) { newValue in
                let oldValue = previousValue
                previousValue = newValue
                action(oldValue, newValue)
            }
    }
}

public extension View {
    /// iOS 16+ compatible 2-parameter `.onChange(of:initial:)` helper.
    @ViewBuilder
    func usTwoOnChange<V: Equatable>(
        of value: V,
        initial: Bool = false,
        _ action: @escaping (_ oldValue: V, _ newValue: V) -> Void
    ) -> some View {
        if #available(iOS 17.0, *) {
            self.onChange(of: value, initial: initial, action)
        } else {
            self.modifier(LegacyOnChangeModifier(value: value, initial: initial, action: action))
        }
    }

    @ViewBuilder
    func usTwoSymbolReplaceTransition() -> some View {
        if #available(iOS 17.0, *) {
            self.contentTransition(.symbolEffect(.replace))
        } else {
            self
        }
    }

    @ViewBuilder
    func usTwoContentMarginsTrailing(_ length: CGFloat) -> some View {
        if #available(iOS 17.0, *) {
            self.contentMargins(.trailing, length)
        } else {
            self.padding(.trailing, length)
        }
    }

    @ViewBuilder
    func usTwoChatScrollBehavior(
        onNearBottomChanged: @escaping (Bool) -> Void,
        onUserInteracting: @escaping () -> Void
    ) -> some View {
        if #available(iOS 18.0, *) {
            self
                .defaultScrollAnchor(.bottom, for: .initialOffset)
                .defaultScrollAnchor(.bottom, for: .alignment)
                .scrollDismissesKeyboard(.interactively)
                .onScrollGeometryChange(for: Bool.self) { geo in
                    let distanceFromBottom = geo.contentSize.height - geo.visibleRect.maxY
                    return distanceFromBottom <= 100
                } action: { _, nearBottom in
                    onNearBottomChanged(nearBottom)
                }
                .onScrollPhaseChange { _, phase in
                    if phase == .interacting {
                        onUserInteracting()
                    }
                }
        } else if #available(iOS 17.0, *) {
            self
                .defaultScrollAnchor(.bottom)
                .scrollDismissesKeyboard(.interactively)
        } else {
            self
                .scrollDismissesKeyboard(.interactively)
        }
    }
}
