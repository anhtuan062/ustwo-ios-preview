import SwiftUI

/// F02–F03 — Câu hỏi hôm nay
/// - Light editorial paper layout: fine-line two coffee mugs illustration, large serif question,
///   bottom-bordered input, muted "Cùng mở khi cả hai đã trả lời.", wine burgundy CTA.
/// - 3 states: Unanswered / "Đã gửi · Chờ <Partner>" / Both revealed vertically + "Nói tiếp trong Chat" (passing context).
/// - Supports pull-to-refresh, retry on inline error, loading guard on "Làm mới", and foreground day-change refresh.
public struct DailyQuestionView: View {
    @Environment(AppEnvironment.self) private var env
    @Environment(\.scenePhase) private var scenePhase
    @State private var revealState: DailyQuestionReveal?
    @State private var answerDraft = ""
    @State private var isSubmitting = false
    @State private var isLoading = true
    @State private var isRefreshing = false
    @State private var loadedDayKey: String = ""
    @State private var errorMessage: String?

    private var todayDayKey: String {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: env.couple?.timezone ?? "Asia/Ho_Chi_Minh") ?? .current
        let comps = cal.dateComponents([.year, .month, .day], from: env.clock.now)
        return "\(comps.year ?? 0)-\(comps.month ?? 0)-\(comps.day ?? 0)"
    }

    public var body: some View {
        ZStack {
            UsTwoPaperPalette.background.ignoresSafeArea()

            ScrollView(showsIndicators: false) {
                VStack(spacing: 24) {
                    if isLoading && revealState == nil {
                        ProgressView()
                            .tint(UsTwoPaperPalette.wine)
                            .padding(.top, 80)
                    } else if let q = revealState {
                        TwoCoffeeMugsIllustration()
                            .frame(width: 150, height: 112)
                            .padding(.top, 18)
                            .accessibilityHidden(true)

                        Text(q.promptVi)
                            .font(UsTwoTheme.editorialTitle(24))
                            .foregroundStyle(UsTwoPaperPalette.textPrimary)
                            .multilineTextAlignment(.center)
                            .lineSpacing(5)
                            .padding(.horizontal, 12)

                        if q.revealed {
                            revealedAnswersSection(q)
                        } else if let myAnswer = q.selfAnswer, !myAnswer.isEmpty {
                            waitingForPartnerSection(myAnswer: myAnswer)
                        } else {
                            unansweredComposerSection(questionId: q.questionId)
                        }
                    } else {
                        UsTwoEmptyStateView(
                            icon: "questionmark.bubble",
                            title: "Chưa tải được câu hỏi hôm nay",
                            subtitle: errorMessage ?? "Kiểm tra kết nối mạng rồi thử tải lại.",
                            actionTitle: "Thử lại"
                        ) {
                            Task { await loadToday() }
                        }
                        .padding(.top, 48)
                    }

                    if let errorMessage, revealState != nil {
                        HStack(spacing: 10) {
                            Text(errorMessage)
                                .font(.footnote)
                                .foregroundStyle(UsTwoTheme.statusDanger)
                                .multilineTextAlignment(.leading)
                            Spacer(minLength: 6)
                            Button("Thử lại") {
                                Task { await loadToday(isRefresh: true) }
                            }
                            .font(.footnote.weight(.semibold))
                            .foregroundStyle(UsTwoPaperPalette.wine)
                            .disabled(isRefreshing)
                        }
                        .padding(12)
                        .background(UsTwoPaperPalette.controlFill)
                        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                    }
                }
                .padding(.horizontal, 24)
                .padding(.bottom, 32)
            }
            .refreshable {
                await loadToday(isRefresh: true)
            }
            .scrollDismissesKeyboard(.interactively)
        }
        .navigationTitle("Câu hỏi hôm nay")
        .navigationBarTitleDisplayMode(.inline)
        .usTwoKeyboardDismissToolbar(label: "Ẩn")
        .task { await loadToday() }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active, loadedDayKey != todayDayKey {
                Task { await loadToday(isRefresh: true) }
            }
        }
    }

    // MARK: - State 1: Unanswered (F02)

    private func unansweredComposerSection(questionId: Int) -> some View {
        VStack(spacing: 16) {
            VStack(spacing: 6) {
                TextField("Viết câu trả lời của bạn…", text: $answerDraft, axis: .vertical)
                    .font(.body)
                    .foregroundStyle(UsTwoPaperPalette.textPrimary)
                    .lineLimit(2...6)
                    .padding(.vertical, 8)
                Divider().overlay(UsTwoPaperPalette.divider)
            }
            .padding(.top, 8)

            Text("Cùng mở khi cả hai đã trả lời.")
                .font(.caption)
                .foregroundStyle(UsTwoPaperPalette.textSecondary)

            UsTwoPrimaryButton("Gửi câu trả lời", isLoading: isSubmitting) {
                Task { await submitAnswer(questionId: questionId) }
            }
            .disabled(isSubmitting || answerDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            .padding(.top, 4)
        }
    }

    // MARK: - State 2: Self Submitted, Waiting Partner

    private func waitingForPartnerSection(myAnswer: String) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text("Đã gửi · Chờ \(env.partnerDisplayLabel)")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(UsTwoPaperPalette.wine)
                Spacer()
                Button {
                    Task { await loadToday(isRefresh: true) }
                } label: {
                    HStack(spacing: 4) {
                        if isRefreshing {
                            ProgressView().controlSize(.mini).tint(UsTwoPaperPalette.wine)
                        }
                        Text(isRefreshing ? "Đang làm mới…" : "Làm mới")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(UsTwoPaperPalette.wine)
                    }
                    .frame(minHeight: 36)
                }
                .disabled(isRefreshing)
            }

            VStack(alignment: .leading, spacing: 6) {
                Text("Câu trả lời của bạn")
                    .font(.caption)
                    .foregroundStyle(UsTwoPaperPalette.textSecondary)
                Text(myAnswer)
                    .font(UsTwoTheme.editorialBody(17))
                    .foregroundStyle(UsTwoPaperPalette.textPrimary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .usTwoCard(cornerRadius: 14)

            Text("Câu trả lời của \(env.partnerDisplayLabel) chỉ hiển thị khi cả hai cùng gửi xong.")
                .font(.caption)
                .foregroundStyle(UsTwoPaperPalette.textSecondary)
        }
        .padding(.top, 8)
    }

    // MARK: - State 3: Both Revealed Vertically + Continue in Chat (F03)

    private func revealedAnswersSection(_ q: DailyQuestionReveal) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 6) {
                Text(env.selfDisplayLabel)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(UsTwoPaperPalette.textSecondary)
                Text(q.selfAnswer ?? "")
                    .font(UsTwoTheme.editorialBody(17))
                    .foregroundStyle(UsTwoPaperPalette.textPrimary)
                    .lineSpacing(4)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .usTwoCard(cornerRadius: 14)

            VStack(alignment: .leading, spacing: 6) {
                Text(env.partnerDisplayLabel)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(UsTwoPaperPalette.wine)
                Text(q.partnerAnswer ?? "")
                    .font(UsTwoTheme.editorialBody(17))
                    .foregroundStyle(UsTwoPaperPalette.textPrimary)
                    .lineSpacing(4)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .usTwoCard(cornerRadius: 14)

            Button {
                continueInChat(with: q)
            } label: {
                HStack(spacing: 6) {
                    Text("Nói tiếp trong Chat")
                        .font(.body.weight(.semibold))
                    Image(systemName: "arrow.right")
                        .font(.subheadline)
                }
                .foregroundStyle(.white)
                .frame(maxWidth: .infinity, minHeight: 50)
                .background(UsTwoPaperPalette.wine)
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            }
            .padding(.top, 4)
        }
        .padding(.top, 8)
    }

    private func continueInChat(with q: DailyQuestionReveal) {
        if let cid = env.couple?.id, let uid = env.activeUserId {
            let summary = "Câu hỏi hôm nay: \"\(q.promptVi)\""
            env.replyingToMessage = ChatMessageItem(
                id: UUID(),
                seq: 0,
                clientMessageId: "daily-q:\(q.questionId)",
                coupleId: cid,
                senderId: uid,
                kind: "text",
                body: summary,
                mediaId: nil,
                momentId: nil,
                replyToMessageId: nil,
                stickerKey: nil,
                isPinned: false,
                isFavorite: false,
                isOneTime: false,
                disappearAfterSeconds: nil,
                expiresAt: nil,
                scheduledFor: nil,
                editedAt: nil,
                recalledAt: nil,
                reactions: [:],
                deliveryState: .sent,
                createdAt: env.clock.now
            )
        }
        env.selectedTab = .chat
    }

    // MARK: - Data

    private func loadToday(isRefresh: Bool = false) async {
        guard let cid = env.couple?.id else {
            isLoading = false
            return
        }
        guard !isRefreshing else { return }
        if isRefresh { isRefreshing = true } else { isLoading = true }
        errorMessage = nil
        defer {
            isLoading = false
            isRefreshing = false
        }
        do {
            let res = try await env.gateway.fetchDailyQuestion(coupleId: cid, date: env.clock.now)
            revealState = res
            loadedDayKey = todayDayKey
            if let existing = res.selfAnswer { answerDraft = existing }
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func submitAnswer(questionId: Int) async {
        let trimmed = answerDraft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let cid = env.couple?.id, !trimmed.isEmpty, !isSubmitting else { return }
        UsTwoKeyboard.dismiss()
        isSubmitting = true
        errorMessage = nil
        defer { isSubmitting = false }
        do {
            revealState = try await env.gateway.submitDailyAnswer(
                coupleId: cid,
                questionId: questionId,
                date: env.clock.now,
                answer: trimmed
            )
            loadedDayKey = todayDayKey
            UsTwoHaptics.success()
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}

/// Editorial fine-line vector illustration of two steaming ceramic mugs.
private struct TwoCoffeeMugsIllustration: View {
    var body: some View {
        Canvas { ctx, size in
            let ink = UsTwoPaperPalette.textPrimary.opacity(0.75)
            let warmAccent = UsTwoPaperPalette.wine.opacity(0.7)
            let thin = StrokeStyle(lineWidth: 1.5, lineCap: .round, lineJoin: .round)

            var table = Path()
            table.move(to: CGPoint(x: size.width * 0.08, y: size.height * 0.88))
            table.addLine(to: CGPoint(x: size.width * 0.92, y: size.height * 0.88))
            ctx.stroke(table, with: .color(ink.opacity(0.45)), style: thin)

            let leftMug = CGRect(x: size.width * 0.18, y: size.height * 0.44, width: size.width * 0.28, height: size.height * 0.44)
            ctx.stroke(Path(roundedRect: leftMug, cornerRadius: 7), with: .color(ink), style: thin)
            var leftHandle = Path()
            leftHandle.addArc(
                center: CGPoint(x: leftMug.minX, y: leftMug.midY),
                radius: 10,
                startAngle: .degrees(90),
                endAngle: .degrees(270),
                clockwise: false
            )
            ctx.stroke(leftHandle, with: .color(ink), style: thin)

            let rightMug = CGRect(x: size.width * 0.54, y: size.height * 0.48, width: size.width * 0.28, height: size.height * 0.40)
            ctx.stroke(Path(roundedRect: rightMug, cornerRadius: 7), with: .color(ink), style: thin)
            var rightHandle = Path()
            rightHandle.addArc(
                center: CGPoint(x: rightMug.maxX, y: rightMug.midY),
                radius: 9,
                startAngle: .degrees(-90),
                endAngle: .degrees(90),
                clockwise: false
            )
            ctx.stroke(rightHandle, with: .color(ink), style: thin)

            for xRatio in [0.29, 0.36, 0.65, 0.72] {
                var steam = Path()
                let x = size.width * xRatio
                steam.move(to: CGPoint(x: x, y: size.height * 0.38))
                steam.addCurve(
                    to: CGPoint(x: x + 2, y: size.height * 0.14),
                    control1: CGPoint(x: x - 6, y: size.height * 0.30),
                    control2: CGPoint(x: x + 8, y: size.height * 0.22)
                )
                ctx.stroke(steam, with: .color(warmAccent), style: StrokeStyle(lineWidth: 1.2, lineCap: .round))
            }
        }
    }
}
