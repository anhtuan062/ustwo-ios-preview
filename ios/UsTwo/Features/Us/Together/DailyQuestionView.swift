import SwiftUI

/// T09 (V2.0 / AC17): Daily Question in Vietnamese.
/// Server-enforced blind reveal: partner's answer is NEVER returned over the network until BOTH partners submit!
public struct DailyQuestionView: View {
    @Environment(AppEnvironment.self) private var env
    @State private var revealState: DailyQuestionReveal?
    @State private var answerDraft = ""
    @State private var isSubmitting = false
    @State private var errorMessage: String?

    public var body: some View {
        ScrollView {
            VStack(spacing: UsTwoTheme.spacingMD) {
                if let q = revealState {
                    VStack(alignment: .leading, spacing: 12) {
                        Text("Câu hỏi hôm nay")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(UsTwoTheme.accent)
                        Text(q.promptVi)
                            .font(.title3.weight(.bold))

                        if q.revealed {
                            Divider()
                            VStack(alignment: .leading, spacing: 8) {
                                Text("Câu trả lời của bạn").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                                Text(q.selfAnswer ?? "").padding(12).frame(maxWidth: .infinity, alignment: .leading).background(UsTwoTheme.surfaceElevated).clipShape(RoundedRectangle(cornerRadius: 10))
                                Text("Câu trả lời của người ấy").font(.caption.weight(.semibold)).foregroundStyle(UsTwoTheme.accent)
                                Text(q.partnerAnswer ?? "").padding(12).frame(maxWidth: .infinity, alignment: .leading).background(UsTwoTheme.accentSoft).clipShape(RoundedRectangle(cornerRadius: 10))
                            }
                        } else {
                            TextField("Viết câu trả lời của riêng bạn...", text: $answerDraft, axis: .vertical)
                                .lineLimit(3...6)
                                .padding(12)
                                .background(UsTwoTheme.surfaceElevated)
                                .clipShape(RoundedRectangle(cornerRadius: 10))

                            UsTwoPrimaryButton(q.selfAnswer == nil ? "Gửi câu trả lời" : "Cập nhật câu trả lời", isLoading: isSubmitting) {
                                Task { await submitAnswer(questionId: q.questionId) }
                            }

                            Text("Đáp án của người ấy chỉ được máy chủ mở khóa sau khi cả hai cùng gửi bài.")
                                .font(.caption)
                                .foregroundStyle(UsTwoTheme.textSecondary)
                        }
                    }
                    .usTwoCard()
                } else {
                    ProgressView("Đang tải câu hỏi hôm nay...")
                }

                if let errorMessage {
                    Text(errorMessage).font(.footnote).foregroundStyle(UsTwoTheme.statusDanger)
                }
            }
            .padding(16)
        }
        .background(UsTwoTheme.background.ignoresSafeArea())
        .navigationTitle("Câu hỏi trong ngày")
        .task { await loadToday() }
    }

    private func loadToday() async {
        guard let cid = env.couple?.id else { return }
        do {
            let res = try await env.gateway.fetchDailyQuestion(coupleId: cid, date: env.clock.now)
            revealState = res
            if let existing = res.selfAnswer { answerDraft = existing }
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func submitAnswer(questionId: Int) async {
        guard let cid = env.couple?.id, !answerDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        isSubmitting = true
        defer { isSubmitting = false }
        do {
            revealState = try await env.gateway.submitDailyAnswer(coupleId: cid, questionId: questionId, date: env.clock.now, answer: answerDraft)
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}
