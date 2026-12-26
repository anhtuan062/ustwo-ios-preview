import SwiftUI

/// M11 — Câu hỏi hôm nay (U36)
/// - Exact M11 editorial layout: fine-line two coffee mugs illustration, large New York serif question,
///   bottom-bordered input, muted "Cùng mở khi cả hai đã trả lời.", full-width burgundy "Gửi câu trả lời".
/// - Explicit 3 states: Unanswered / "Đã gửi · Chờ <Partner>" / Both revealed vertically + "Nói tiếp trong Chat".
public struct DailyQuestionView: View {
    @Environment(AppEnvironment.self) private var env
    @State private var revealState: DailyQuestionReveal?
    @State private var answerDraft = ""
    @State private var isSubmitting = false
    @State private var isLoading = true
    @State private var errorMessage: String?

    public var body: some View {
        ZStack {
            UsTwoTheme.background.ignoresSafeArea()

            ScrollView(showsIndicators: false) {
                VStack(spacing: 24) {
                    if isLoading && revealState == nil {
                        ProgressView()
                            .padding(.top, 80)
                    } else if let q = revealState {
                        // Fine-line editorial two coffee mugs illustration (M11)
                        TwoCoffeeMugsIllustration()
                            .frame(width: 150, height: 112)
                            .padding(.top, 18)
                            .accessibilityHidden(true)

                        // Large centered New York serif question
                        Text(q.promptVi)
                            .font(UsTwoTheme.editorialTitle(24))
                            .foregroundStyle(UsTwoTheme.textPrimary)
                            .multilineTextAlignment(.center)
                            .lineSpacing(5)
                            .padding(.horizontal, 12)

                        if q.revealed {
                            revealedAnswersSection(q)
                        } else if let myAnswer = q.selfAnswer, !myAnswer.isEmpty {
                            waitingForPartnerSection(myAnswer: myAnswer, questionId: q.questionId)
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
                        Text(errorMessage)
                            .font(.footnote)
                            .foregroundStyle(UsTwoTheme.statusDanger)
                            .multilineTextAlignment(.center)
                    }
                }
                .padding(.horizontal, 24)
                .padding(.bottom, 32)
            }
            .scrollDismissesKeyboard(.interactively)
        }
        .navigationTitle("Câu hỏi hôm nay")
        .navigationBarTitleDisplayMode(.inline)
        .usTwoKeyboardDismissToolbar(label: "Xong")
        .task { await loadToday() }
    }

    // MARK: - State 1: Unanswered (Exact M11)

    private func unansweredComposerSection(questionId: Int) -> some View {
        VStack(spacing: 16) {
            VStack(spacing: 6) {
                TextField("Viết câu trả lời của bạn…", text: $answerDraft, axis: .vertical)
                    .font(.body)
                    .foregroundStyle(UsTwoTheme.textPrimary)
                    .lineLimit(2...6)
                    .padding(.vertical, 8)
                Divider().overlay(UsTwoTheme.divider)
            }
            .padding(.top, 8)

            Text("Cùng mở khi cả hai đã trả lời.")
                .font(.caption)
                .foregroundStyle(UsTwoTheme.textSecondary)

            UsTwoPrimaryButton("Gửi câu trả lời", isLoading: isSubmitting) {
                Task { await submitAnswer(questionId: questionId) }
            }
            .disabled(answerDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            .padding(.top, 4)
        }
    }

    // MARK: - State 2: Self Submitted, Waiting Partner

    private func waitingForPartnerSection(myAnswer: String, questionId: Int) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text("Đã gửi · Chờ \(env.partnerDisplayLabel)")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(UsTwoTheme.accent)
                Spacer()
                Button("Làm mới") {
                    Task { await loadToday() }
                }
                .font(.caption.weight(.semibold))
                .foregroundStyle(UsTwoTheme.textSecondary)
            }

            VStack(alignment: .leading, spacing: 6) {
                Text("Câu trả lời của bạn")
                    .font(.caption)
                    .foregroundStyle(UsTwoTheme.textSecondary)
                Text(myAnswer)
                    .font(UsTwoTheme.editorialBody(17))
                    .foregroundStyle(UsTwoTheme.textPrimary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .usTwoCard(cornerRadius: 14)

            Text("Câu trả lời của \(env.partnerDisplayLabel) chỉ hiển thị khi cả hai cùng gửi xong.")
                .font(.caption)
                .foregroundStyle(UsTwoTheme.textSecondary)
        }
        .padding(.top, 8)
    }

    // MARK: - State 3: Both Revealed Vertically + Continue in Chat

    private func revealedAnswersSection(_ q: DailyQuestionReveal) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 6) {
                Text(env.selfDisplayLabel)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(UsTwoTheme.textSecondary)
                Text(q.selfAnswer ?? "")
                    .font(UsTwoTheme.editorialBody(17))
                    .foregroundStyle(UsTwoTheme.textPrimary)
                    .lineSpacing(4)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .usTwoCard(cornerRadius: 14)

            VStack(alignment: .leading, spacing: 6) {
                Text(env.partnerDisplayLabel)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(UsTwoTheme.accent)
                Text(q.partnerAnswer ?? "")
                    .font(UsTwoTheme.editorialBody(17))
                    .foregroundStyle(UsTwoTheme.textPrimary)
                    .lineSpacing(4)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .usTwoCard(cornerRadius: 14)

            Button {
                env.selectedTab = .chat
            } label: {
                HStack(spacing: 6) {
                    Text("Nói tiếp trong Chat")
                        .font(.body.weight(.semibold))
                    Image(systemName: "arrow.right")
                        .font(.subheadline)
                }
                .foregroundStyle(UsTwoTheme.onAccent)
                .frame(maxWidth: .infinity, minHeight: 50)
                .background(UsTwoTheme.accent)
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            }
            .padding(.top, 4)
        }
        .padding(.top, 8)
    }

    // MARK: - Data

    private func loadToday() async {
        guard let cid = env.couple?.id else {
            isLoading = false
            return
        }
        isLoading = true
        errorMessage = nil
        defer { isLoading = false }
        do {
            let res = try await env.gateway.fetchDailyQuestion(coupleId: cid, date: env.clock.now)
            revealState = res
            if let existing = res.selfAnswer { answerDraft = existing }
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func submitAnswer(questionId: Int) async {
        let trimmed = answerDraft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let cid = env.couple?.id, !trimmed.isEmpty else { return }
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
            UsTwoHaptics.success()
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}

/// Editorial fine-line vector illustration of two steaming ceramic mugs (M11).
private struct TwoCoffeeMugsIllustration: View {
    var body: some View {
        Canvas { ctx, size in
            let ink = UsTwoTheme.textPrimary.opacity(0.75)
            let warmAccent = UsTwoTheme.accent.opacity(0.65)
            let thin = StrokeStyle(lineWidth: 1.5, lineCap: .round, lineJoin: .round)

            // Subtle table line
            var table = Path()
            table.move(to: CGPoint(x: size.width * 0.08, y: size.height * 0.88))
            table.addLine(to: CGPoint(x: size.width * 0.92, y: size.height * 0.88))
            ctx.stroke(table, with: .color(ink.opacity(0.45)), style: thin)

            // Left mug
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

            // Right mug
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

            // Gentle rising steam wisps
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
