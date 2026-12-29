#if USTWO_PREVIEW
import Foundation

/// Zero-network preview implementation of BackendGatewayProtocol backed by PreviewWorldStore (Section 2.3/2.4).
/// Enforces offline simulation, slow network, one-time send failure, blind daily answers, future letter locking, and per-role privacy!
public final class PreviewBackendGateway: BackendGatewayProtocol, @unchecked Sendable {
    public let store: PreviewWorldStore

    public init(store: PreviewWorldStore) {
        self.store = store
    }

    private func simulateNetworkChecks(isWrite: Bool = false) async throws {
        let role = await store.activeRole
        if await store.offlineRoles.contains(role) {
            throw BackendError.networkUnavailable
        }
        if await store.slowNetworkEnabled {
            try? await Task.sleep(for: .milliseconds(1200))
        }
        if isWrite, await store.failNextSendOnce {
            await setFailNextSendOnce(false)
            throw BackendError.serverError("Mô phỏng lỗi mạng 1 lần — bấm thử lại sẽ thành công (idempotent).")
        }
    }

    private func setFailNextSendOnce(_ value: Bool) async {
        await store.setFailNext(value)
    }

    public func approveCompanionPairing(shortCode: String, expectedPurpose: String) async throws {
        try await simulateNetworkChecks(isWrite: true)
        await store.approveMockCompanion(purpose: expectedPurpose)
    }

    public func approveWidgetPairing(shortCode: String, expectedPurpose: String, allowExtras: Bool) async throws {
        try await approveCompanionPairing(shortCode: shortCode, expectedPurpose: expectedPurpose)
    }

    public func widgetVisibility(coupleId: UUID, update: WidgetVisibility?) async throws -> WidgetVisibility {
        try await simulateNetworkChecks(isWrite: update != nil)
        return await store.mockWidgetVisibility(update)
    }

    public func canOpenWidgetMoment(coupleId: UUID, momentId: UUID) async throws -> Bool {
        let couple = await store.makeCoupleSummary()
        guard couple.id == coupleId else { return false }
        let moment = try await fetchMomentById(coupleId: coupleId, momentId: momentId)
        return moment?.senderId == couple.partnerId && moment?.allowWidget == true && moment?.recalledAt == nil
    }

    public func listCompanionGrants() async throws -> [CompanionGrantDTO] {
        let role = await store.activeRole
        return await store.companionGrantsByRole[role] ?? []
    }

    public func revokeCompanionGrant(grantId: UUID) async throws {
        try await simulateNetworkChecks(isWrite: true)
        await store.revokeMockCompanion(grantId: grantId)
    }

    public func restoreAuthSession() async -> AuthSessionInfo? {
        let role = await store.activeRole
        return AuthSessionInfo(userId: role.userId, email: "\(role.rawValue)@preview.local", accessToken: "preview-token", refreshToken: "preview-refresh")
    }

    public func signIn(email: String, password: String) async throws -> AuthSessionInfo {
        let role = await store.activeRole
        return AuthSessionInfo(userId: role.userId, email: "\(role.rawValue)@preview.local", accessToken: "preview-token", refreshToken: "preview-refresh")
    }

    public func sendPasswordReset(email: String) async throws {}
    public func signOut() async {}

    public func registerOrVerifyDevice(identifier: String, deviceName: String) async throws -> DeviceRegistrationResult {
        .active(sessionId: UUID())
    }

    public func replaceDevice(identifier: String, deviceName: String) async throws -> UUID { UUID() }
    public func revokeDevice(sessionId: UUID) async throws {}

    public func fetchCoupleSummary() async throws -> CoupleSummary {
        await store.makeCoupleSummary()
    }

    public func confirmPair(coupleId: UUID, displayName: String, accept: Bool) async throws -> CoupleSummary {
        try await simulateNetworkChecks(isWrite: true)
        return await store.confirmActiveRole(accept: accept)
    }

    public func disconnectPair(coupleId: UUID) async throws {
        try await simulateNetworkChecks(isWrite: true)
        await store.disconnectPreviewPair()
    }

    public func updateCoupleInfo(coupleId: UUID, name: String, startDate: Date?, timezone: String, dayCounterLabel: String?) async throws {
        try await simulateNetworkChecks(isWrite: true)
        await store.updateCoupleMeta(name: name, startDate: startDate, timezone: timezone, dayCounterLabel: dayCounterLabel)
    }

    public func fetchSharingSettings(coupleId: UUID) async throws -> SharingSettingsDTO {
        let role = await store.activeRole
        return await store.sharingByRole[role] ?? .privacyDefault
    }

    public func updateSharingSettings(coupleId: UUID, settings: SharingSettingsDTO) async throws -> Int64 {
        try await simulateNetworkChecks(isWrite: true)
        await store.updateRoleSharing(settings)
        return Int64(await store.pairVersion + 1)
    }

    public func fetchOwnProfileFields() async throws -> [ProfileFieldItem] {
        let role = await store.activeRole
        return await store.fieldsByRole[role] ?? []
    }

    public func upsertProfileField(coupleId: UUID, field: ProfileFieldItem) async throws {
        try await simulateNetworkChecks(isWrite: true)
        await store.upsertOwnField(field)
    }

    public func fetchPartnerSharedFields(coupleId: UUID) async throws -> [ProfileFieldItem] {
        let partner = await store.activeRole.partner
        // Strictly returns ONLY isShared == true (PV04 / AC02)
        return (await store.fieldsByRole[partner] ?? []).filter(\.isShared)
    }

    public func fetchPrivateNotes() async throws -> [PrivateNoteItem] {
        let role = await store.activeRole
        // Strictly owner-only notes (PV04 / AC02)
        return await store.privateNotesByRole[role] ?? []
    }

    public func savePrivateNote(_ note: PrivateNoteItem) async throws {
        try await simulateNetworkChecks(isWrite: true)
        await store.saveOwnPrivateNote(note)
    }

    public func deletePrivateNote(id: UUID) async throws {
        await store.deleteOwnPrivateNote(id: id)
    }

    public func fetchViewerOverrides() async throws -> ViewerOverrideItem {
        let role = await store.activeRole
        return await store.overridesByRole[role] ?? .default
    }

    public func saveViewerOverrides(coupleId: UUID, overrides: ViewerOverrideItem) async throws {
        await store.saveOwnOverrides(overrides)
    }

    public func updateOwnStatus(coupleId: UUID, status: PartnerStatusDTO) async throws {
        try await simulateNetworkChecks(isWrite: true)
        await store.updateOwnStatus(status)
    }

    public func clearOwnStatus(coupleId: UUID) async throws {
        try await simulateNetworkChecks(isWrite: true)
    }

    public func fetchOwnStatus(coupleId: UUID) async throws -> PartnerStatusDTO? {
        let role = await store.activeRole
        return await store.statusByRole[role]
    }

    public func updateProfileBirthday(_ birthday: Date?) async throws {
        try await simulateNetworkChecks(isWrite: true)
        await store.updateActiveRoleBirthday(birthday)
    }

    public func fetchPartnerStatus(coupleId: UUID) async throws -> PartnerStatusDTO? {
        let partner = await store.activeRole.partner
        return await store.statusByRole[partner]
    }

    public func startLiveLocation(coupleId: UUID, durationMinutes: Int, precision: LocationPrecision) async throws -> (grantVersion: Int64, expiresAt: Date) {
        try await simulateNetworkChecks(isWrite: true)
        return await store.startLiveForActiveRole(minutes: durationMinutes)
    }

    public func stopLocationSharing(coupleId: UUID, revertToPrevious: Bool, minGrantVersion: Int64?) async throws -> Int64 {
        try await simulateNetworkChecks(isWrite: true)
        return await store.stopLocationForActiveRole()
    }

    public func publishLocation(coupleId: UUID, grantVersion: Int64, lat: Double, lng: Double, accuracy: Double, measuredAt: Date, speed: Double?, heading: Double?, placeLabel: String?) async throws -> Bool {
        true
    }

    public func readPartnerLocation(coupleId: UUID) async throws -> PartnerLocationDTO {
        await store.readPartnerLocationDTO()
    }

    public func reserveAndUploadMedia(coupleId: UUID, kind: String, mimeType: String, data: Data, thumbnailData: Data?, durationSeconds: Double?, isOneTime: Bool, unlockAt: Date?) async throws -> UUID {
        try await simulateNetworkChecks(isWrite: true)
        return await store.storeMediaBlob(data, thumbnailData: thumbnailData)
    }

    public func reserveMemoryPinPhoto(coupleId: UUID, byteCount: Int64) async throws -> UUID {
        guard coupleId == store.coupleId else { throw BackendError.forbidden("Ảnh không thuộc cặp đôi hiện tại.") }
        guard byteCount > 0 else { throw BackendError.forbidden("Ảnh không có dữ liệu.") }
        try await simulateNetworkChecks(isWrite: true)
        return await store.reserveMemoryPinPhoto()
    }

    public func reserveMemoryPinMedia(coupleId: UUID, mediaKind: String, mimeType: String, byteCount: Int64, durationSeconds: Double?) async throws -> UUID {
        guard coupleId == store.coupleId else { throw BackendError.forbidden("Media không thuộc cặp đôi hiện tại.") }
        guard ["photo", "video"].contains(mediaKind), byteCount > 0,
              mediaKind != "video" || (durationSeconds.map { $0 > 0 && $0 <= 15.05 } ?? false) else {
            throw BackendError.forbidden("Ảnh hoặc video không hợp lệ.")
        }
        try await simulateNetworkChecks(isWrite: true)
        return await store.reserveMemoryPinMedia(kind: mediaKind)
    }

    public func uploadMemoryPinPhoto(coupleId: UUID, mediaId: UUID, data: Data, thumbnailData: Data) async throws {
        guard coupleId == store.coupleId else { throw BackendError.forbidden("Ảnh không thuộc cặp đôi hiện tại.") }
        try await simulateNetworkChecks(isWrite: true)
        try await store.completeMemoryPinPhotoUpload(id: mediaId, data: data, thumbnailData: thumbnailData)
    }

    public func uploadMemoryPinMedia(coupleId: UUID, mediaId: UUID, mediaKind: String, mimeType: String, data: Data, thumbnailData: Data) async throws {
        guard coupleId == store.coupleId else { throw BackendError.forbidden("Media không thuộc cặp đôi hiện tại.") }
        guard ["photo", "video"].contains(mediaKind), !data.isEmpty, !thumbnailData.isEmpty,
              mediaKind != "video" || CameraMediaProcessor.isMP4VideoData(data) else {
            throw BackendError.forbidden("Media không hợp lệ.")
        }
        try await simulateNetworkChecks(isWrite: true)
        try await store.completeMemoryPinMediaUpload(id: mediaId, kind: mediaKind, data: data, thumbnailData: thumbnailData)
    }

    public func fetchMediaData(mediaId: UUID) async throws -> Data {
        try await simulateNetworkChecks(isWrite: false)
        if await store.unavailableFullMediaIds.contains(mediaId) {
            throw BackendError.networkUnavailable
        }
        if let data = await store.mediaBlobs[mediaId] { return data }
        return PreviewAssetFactory.makeSamplePhoto(index: 0, title: "Ảnh mẫu", isLandscape: false)
    }

    public func fetchMediaThumbnailData(mediaId: UUID) async throws -> Data {
        try await simulateNetworkChecks(isWrite: false)
        if let thumbnail = await store.mediaThumbnailBlobs[mediaId] { return thumbnail }
        guard let data = await store.mediaBlobs[mediaId] else {
            throw BackendError.networkUnavailable
        }
        if CameraMediaProcessor.isMP4VideoData(data) {
            guard let poster = await Task.detached(priority: .utility, operation: {
                CameraMediaProcessor.extractVideoThumbnailData(fromMP4Data: data, maxDimension: 420)
            }).value else { throw BackendError.networkUnavailable }
            return poster
        }
        return data
    }

    public func openOneTimeMedia(messageId: UUID) async throws -> Data {
        try await simulateNetworkChecks(isWrite: true)
        return try await store.consumeOneTimeMedia(messageId: messageId)
    }

    public func finalizeMoment(coupleId: UUID, clientMomentId: String, mediaId: UUID, caption: String?, allowWidget: Bool) async throws -> (momentId: UUID, messageId: UUID?) {
        try await simulateNetworkChecks(isWrite: true)
        return await store.finalizePreviewMoment(clientMomentId: clientMomentId, mediaId: mediaId, caption: caption, allowWidget: allowWidget)
    }

    public func fetchMoments(coupleId: UUID, limit: Int) async throws -> [MomentItem] {
        Array(await store.moments.filter { $0.recalledAt == nil }.prefix(limit))
    }

    public func fetchPartnerMomentsPage(coupleId: UUID, beforeCreatedAt: Date?, beforeId: UUID?, limit: Int) async throws -> MomentPageResult {
        try await simulateNetworkChecks(isWrite: false)
        return await store.fetchPartnerMomentsPageForActiveRole(beforeCreatedAt: beforeCreatedAt, beforeId: beforeId, limit: limit)
    }

    public func fetchMomentById(coupleId: UUID, momentId: UUID) async throws -> MomentItem? {
        try await simulateNetworkChecks(isWrite: false)
        return await store.moments.first(where: { $0.id == momentId && $0.recalledAt == nil })
    }

    public func markMomentSeen(coupleId: UUID, momentId: UUID) async throws {
        try await simulateNetworkChecks(isWrite: true)
        await store.markMomentSeenForActiveRole(momentId: momentId)
    }

    public func fetchUnseenPartnerMomentsCount(coupleId: UUID) async throws -> Int {
        await store.unseenPartnerMomentsCountForActiveRole()
    }

    public func deleteMoment(momentId: UUID) async throws {
        try await simulateNetworkChecks(isWrite: true)
        await store.deletePreviewMoment(id: momentId)
    }

    public func reactToMoment(coupleId: UUID, momentId: UUID, emoji: String) async throws {
        try await simulateNetworkChecks(isWrite: true)
    }

    public func fetchMomentReactions(coupleId: UUID) async throws -> [UUID: [UUID: String]] {
        [:]
    }

    public func findMessageId(forMomentId momentId: UUID, coupleId: UUID) async throws -> UUID? {
        await store.messages.first(where: { $0.momentId == momentId && $0.recalledAt == nil })?.id
    }

    public func updateProfileAvatar(mediaId: UUID?) async throws {
        try await simulateNetworkChecks(isWrite: true)
        await store.setAvatarForActiveRole(mediaId: mediaId)
    }

    public func updateCoupleCover(coupleId: UUID, mediaId: UUID?) async throws {
        try await simulateNetworkChecks(isWrite: true)
        await store.setCoupleCover(mediaId: mediaId)
    }

    public func fetchMessages(coupleId: UUID, afterSeq: Int64, limit: Int) async throws -> [ChatMessageItem] {
        await store.visibleMessagesForActiveRole(afterSeq: afterSeq)
    }

    public func sendMessage(coupleId: UUID, clientMessageId: String, kind: String, body: String?, mediaId: UUID?, replyTo: UUID?, stickerKey: String?, isOneTime: Bool, disappearSeconds: Int?, scheduledFor: Date?) async throws -> ChatMessageItem {
        try await simulateNetworkChecks(isWrite: true)
        return await store.appendPreviewMessage(clientId: clientMessageId, kind: kind, body: body, mediaId: mediaId, replyTo: replyTo, stickerKey: stickerKey, isOneTime: isOneTime, disappearSeconds: disappearSeconds, scheduledFor: scheduledFor)
    }

    public func markMessageReceived(messageId: UUID) async throws {}
    public func markMessageRead(messageId: UUID) async throws {}

    public func togglePinMessage(messageId: UUID, isPinned: Bool) async throws {
        try await simulateNetworkChecks(isWrite: true)
        await store.setMessagePinned(id: messageId, pinned: isPinned)
    }

    public func recallMessage(messageId: UUID) async throws {
        try await simulateNetworkChecks(isWrite: true)
        await store.recallPreviewMessage(id: messageId)
    }

    public func reactToMessage(coupleId: UUID, messageId: UUID, emoji: String) async throws {
        await store.reactPreviewMessage(id: messageId, emoji: emoji)
    }

    public func registerPushToken(deviceSessionId: UUID, environment: String, token: String) async throws {}

    public func sendTouch(coupleId: UUID, clientEventId: String, kind: String, note: String?) async throws -> (matched: Bool, todayMissCount: Int) {
        try await simulateNetworkChecks(isWrite: true)
        return try await store.recordPreviewTouch(clientEventId: clientEventId, kind: kind, note: note)
    }

    public func syncSimultaneousTouch(coupleId: UUID, holding: Bool) async throws -> TouchPresenceDTO {
        try await simulateNetworkChecks(isWrite: true)
        return await store.updateSimultaneousTouch(holding: holding)
    }

    public func submitDrawingStroke(sessionId: UUID, stroke: DrawingStrokeItem) async throws -> Int64 {
        await store.appendStroke(stroke)
    }

    public func undoDrawingStroke(strokeId: UUID) async throws {
        await store.undoStroke(id: strokeId)
    }

    public func fetchDrawingStrokes(sessionId: UUID) async throws -> [DrawingStrokeItem] {
        await store.strokes
    }

    public func fetchJournal(coupleId: UUID) async throws -> [JournalEntryItem] { await store.journal }
    public func saveJournalEntry(coupleId: UUID, entry: JournalEntryItem) async throws { await store.addJournal(entry) }
    public func deleteJournalEntry(id: UUID) async throws {
        try await simulateNetworkChecks(isWrite: true)
        await store.removeJournal(id: id)
    }
    public func fetchMemoryPins(coupleId: UUID) async throws -> [MemoryPinItem] { await store.memoryPins }
    public func addMemoryPin(coupleId: UUID, pin: MemoryPinItem) async throws {
        _ = try await saveMemoryPinGallery(coupleId: coupleId, pin: pin, expectedRevision: nil, operationId: UUID())
    }
    public func updateMemoryPin(coupleId: UUID, pin: MemoryPinItem) async throws {
        _ = try await saveMemoryPinGallery(coupleId: coupleId, pin: pin, expectedRevision: pin.revision, operationId: UUID())
    }
    public func saveMemoryPinGallery(coupleId: UUID, pin: MemoryPinItem, expectedRevision: Int?, operationId: UUID) async throws -> MemoryPinItem {
        guard coupleId == store.coupleId else { throw BackendError.forbidden("Địa điểm không thuộc cặp đôi hiện tại.") }
        try await simulateNetworkChecks(isWrite: true)
        return try await store.saveMemoryPin(pin, expectedRevision: expectedRevision, operationId: operationId)
    }
    public func updateMemoryPinMedia(pinId: UUID, mediaId: UUID?) async throws {
        try await simulateNetworkChecks(isWrite: true)
        await store.updatePinMedia(pinId: pinId, mediaId: mediaId)
    }
    public func deleteMemoryPin(id: UUID) async throws {
        try await simulateNetworkChecks(isWrite: true)
        await store.removePin(id: id)
    }
    public func deleteMemoryPin(id: UUID, expectedRevision: Int) async throws {
        try await simulateNetworkChecks(isWrite: true)
        let pins = await store.memoryPins
        guard let current = pins.first(where: { $0.id == id }) else {
            throw BackendError.forbidden("Địa điểm này đã được gỡ.")
        }
        guard current.revision == expectedRevision else { throw BackendError.serverError("MEMORY_PIN_CONFLICT") }
        await store.removePin(id: id)
    }

    public func fetchLetters(coupleId: UUID) async throws -> [LetterItem] {
        await store.visibleLettersForActiveRole()
    }

    public func scheduleLetter(coupleId: UUID, letter: LetterItem, saveAsDraft: Bool) async throws -> UUID {
        try await simulateNetworkChecks(isWrite: true)
        return await store.addLetter(letter, asDraft: saveAsDraft)
    }

    public func cancelLetter(letterId: UUID) async throws {
        await store.cancelPreviewLetter(id: letterId)
    }

    public func readLetter(letterId: UUID) async throws -> LetterItem {
        try await store.readPreviewLetter(id: letterId)
    }

    public func redeemVoucher(letterId: UUID) async throws {
        try await store.redeemPreviewVoucher(id: letterId)
    }

    public func fetchActiveDuoSession(coupleId: UUID) async throws -> DuoSessionItem? {
        await store.fetchValidDuoSession()
    }

    public func createDuoSession(coupleId: UUID, prompt: String?) async throws -> DuoSessionItem {
        try await simulateNetworkChecks(isWrite: true)
        return await store.createPreviewDuoSession(prompt: prompt)
    }

    public func submitDuoPhoto(sessionId: UUID, mediaId: UUID) async throws -> DuoSessionItem {
        try await simulateNetworkChecks(isWrite: true)
        return try await store.submitPreviewDuoPhoto(sessionId: sessionId, mediaId: mediaId)
    }

    public func cancelDuoSession(sessionId: UUID) async throws {
        await store.cancelPreviewDuoSession(sessionId: sessionId)
    }

    public func fetchSavedPlaces() async throws -> [SavedPlaceItem] {
        try await simulateNetworkChecks()
        let role = await store.activeRole
        return await store.savedPlacesByRole[role] ?? []
    }
    public func fetchSavedPlaces(coupleId: UUID) async throws -> [SavedPlaceItem] {
        guard coupleId == store.coupleId else { throw BackendError.forbidden("Địa điểm không thuộc cặp đôi hiện tại.") }
        try await simulateNetworkChecks()
        let role = await store.activeRole
        return await store.savedPlacesByRole[role] ?? []
    }
    public func savePlace(coupleId: UUID, place: SavedPlaceItem) async throws {
        try await simulateNetworkChecks(isWrite: true)
        await store.addSavedPlace(place)
    }
    public func createSavedPlace(coupleId: UUID, place: SavedPlaceItem) async throws {
        guard coupleId == store.coupleId else { throw BackendError.forbidden("Địa điểm không thuộc cặp đôi hiện tại.") }
        try await simulateNetworkChecks(isWrite: true)
        await store.addSavedPlace(place)
    }
    public func updateSavedPlace(coupleId: UUID, place: SavedPlaceItem) async throws {
        guard coupleId == store.coupleId else { throw BackendError.forbidden("Địa điểm không thuộc cặp đôi hiện tại.") }
        try await simulateNetworkChecks(isWrite: true)
        guard await store.updateSavedPlace(place) else {
            throw BackendError.forbidden("Địa điểm đã bị xóa hoặc bạn không còn quyền chỉnh sửa.")
        }
    }
    public func deleteSavedPlace(id: UUID) async throws {
        try await simulateNetworkChecks(isWrite: true)
        guard await store.removeSavedPlace(id: id) else {
            throw BackendError.forbidden("Địa điểm không còn tồn tại.")
        }
    }
    public func deleteSavedPlace(coupleId: UUID, id: UUID) async throws {
        guard coupleId == store.coupleId else { throw BackendError.forbidden("Địa điểm không thuộc cặp đôi hiện tại.") }
        try await simulateNetworkChecks(isWrite: true)
        guard await store.removeSavedPlace(id: id) else {
            throw BackendError.forbidden("Địa điểm không còn tồn tại.")
        }
    }
    public func fetchCalendarEvents(coupleId: UUID) async throws -> [CalendarEventItem] { await store.calendarEvents }
    public func fetchAnniversaryMediaAttachments(coupleId: UUID, eventId: UUID?, counterDay: Int?) async throws -> [AnniversaryMediaAttachmentItem] {
        guard coupleId == store.coupleId, (eventId != nil) != (counterDay != nil) else {
            throw BackendError.forbidden("Không xác định được ngày kỷ niệm cần mở.")
        }
        return await store.fetchAnniversaryMediaAttachments(eventId: eventId, counterDay: counterDay)
    }
    public func addAnniversaryMediaAttachment(coupleId: UUID, eventId: UUID?, counterDay: Int?, mediaId: UUID) async throws {
        guard coupleId == store.coupleId else { throw BackendError.forbidden("Media không thuộc cặp đôi hiện tại.") }
        try await simulateNetworkChecks(isWrite: true)
        try await store.addAnniversaryMediaAttachment(eventId: eventId, counterDay: counterDay, mediaId: mediaId)
    }
    public func removeAnniversaryMediaAttachment(coupleId: UUID, eventId: UUID?, counterDay: Int?, mediaId: UUID) async throws {
        guard coupleId == store.coupleId else { throw BackendError.forbidden("Media không thuộc cặp đôi hiện tại.") }
        try await simulateNetworkChecks(isWrite: true)
        guard await store.removeAnniversaryMediaAttachment(eventId: eventId, counterDay: counterDay, mediaId: mediaId) else {
            throw BackendError.forbidden("Ảnh hoặc video đã được gỡ trước đó.")
        }
    }
    public func addCalendarEvent(coupleId: UUID, event: CalendarEventItem) async throws {
        try await simulateNetworkChecks(isWrite: true)
        await store.addCalendarEvent(event)
    }
    public func updateCalendarEvent(coupleId: UUID, event: CalendarEventItem) async throws {
        try await simulateNetworkChecks(isWrite: true)
        try await store.updateCalendarEvent(event)
    }
    public func deleteCalendarEvent(id: UUID) async throws {
        try await simulateNetworkChecks(isWrite: true)
        guard await store.removeCalendarEvent(id: id) else {
            throw BackendError.forbidden("Sự kiện đã bị xóa hoặc bạn không còn quyền xóa mục này.")
        }
    }
    public func updateCalendarRSVP(eventId: UUID, status: String) async throws {
        try await simulateNetworkChecks(isWrite: true)
        await store.updatePreviewCalendarRSVP(eventId: eventId, status: status)
    }
    public func fetchSharedLists(coupleId: UUID) async throws -> [SharedListItem] { await store.sharedLists }
    public func upsertSharedListItem(coupleId: UUID, item: SharedListItem) async throws {
        try await simulateNetworkChecks(isWrite: true)
        await store.upsertListItem(item)
    }
    public func updateSharedListItem(
        coupleId: UUID,
        itemId: UUID,
        expected: SharedListItem,
        title: String,
        category: String,
        note: String?
    ) async throws -> SharedListItem {
        try await simulateNetworkChecks(isWrite: true)
        return try await store.updateListItem(id: itemId, expected: expected, title: title, category: category, note: note)
    }
    public func deleteSharedListItem(coupleId: UUID, id: UUID) async throws {
        try await simulateNetworkChecks(isWrite: true)
        guard await store.removeListItem(id: id) else {
            throw BackendError.forbidden("Mục danh sách đã bị xóa hoặc bạn không còn quyền xóa.")
        }
    }
    public func fetchSharedFund(coupleId: UUID) async throws -> [SharedFundEntryItem] { await store.fundEntries }
    public func addFundEntry(coupleId: UUID, entry: SharedFundEntryItem) async throws { await store.addFund(entry) }

    public func fetchDailyQuestion(coupleId: UUID, date: Date) async throws -> DailyQuestionReveal {
        await store.fetchDailyQuestionReveal()
    }

    public func submitDailyAnswer(coupleId: UUID, questionId: Int, date: Date, answer: String) async throws -> DailyQuestionReveal {
        await store.submitDailyAnswerForActiveRole(answer)
    }

    public func getOrCreateGameSession(coupleId: UUID, gameType: String) async throws -> GameSessionDTO {
        await store.previewGetOrCreateGameSession(gameType: gameType)
    }

    public func resetGameSession(coupleId: UUID, gameType: String) async throws -> GameSessionDTO {
        await store.previewResetGameSession(gameType: gameType)
    }

    public func updateGameState(
        sessionId: UUID,
        publicState: [String: String]?,
        nextTurnUserId: UUID?,
        roundNumber: Int?,
        winnerUserId: UUID?,
        status: String?
    ) async throws -> GameSessionDTO {
        await store.previewUpdateGameState(
            sessionId: sessionId,
            publicState: publicState,
            nextTurnUserId: nextTurnUserId,
            roundNumber: roundNumber,
            winnerUserId: winnerUserId,
            status: status
        )
    }

    public func fetchGameMoves(sessionId: UUID, round: Int?) async throws -> [GameMoveRecord] {
        await store.previewFetchGameMoves(sessionId: sessionId, round: round)
    }

    public func submitGameMove(sessionId: UUID, round: Int, moveIndex: Int, payload: [String: String]) async throws -> Bool {
        try await simulateNetworkChecks(isWrite: true)
        return try await store.submitPreviewGameMove(sessionId: sessionId, round: round, moveIndex: moveIndex, payload: payload)
    }

    public func fetchGameRoundReveal(sessionId: UUID, round: Int) async throws -> GameRoundRevealDTO {
        await store.fetchPreviewGameRoundReveal(sessionId: sessionId, round: round)
    }
}

// MARK: - PreviewWorldStore Mutating Helpers

extension PreviewWorldStore {
    func setFailNext(_ val: Bool) { failNextSendOnce = val }

    func mockWidgetVisibility(_ update: WidgetVisibility?) -> WidgetVisibility {
        if let update { widgetVisibilityByRole[activeRole] = update }
        return widgetVisibilityByRole[activeRole] ?? WidgetVisibility()
    }

    func approveMockCompanion(purpose: String) {
        let grant = CompanionGrantDTO(id: UUID(), companionType: purpose, deviceLabel: "iPhone Preview (Mô phỏng)", isActive: true, lastUsedAt: clock.now, expiresAt: clock.now.addingTimeInterval(86400 * 90))
        companionGrantsByRole[activeRole, default: []].insert(grant, at: 0)
    }

    func revokeMockCompanion(grantId: UUID) {
        companionGrantsByRole[activeRole]?.removeAll { $0.id == grantId }
    }

    func makeCoupleSummary() -> CoupleSummary {
        CoupleSummary(
            id: coupleId, status: coupleStatus, pairVersion: pairVersion,
            relationshipName: relationshipName, startDate: startDate, dayCounterLabel: dayCounterLabel, timezone: timezone,
            selfConfirmed: confirmedRoles.contains(activeRole),
            partnerConfirmed: confirmedRoles.contains(activeRole.partner),
            partnerId: activeRole.partner.userId,
            partnerDisplayName: activeRole.partner.displayName,
            selfDisplayName: activeRole.displayName,
            selfAvatarMediaId: avatarMediaByRole[activeRole],
            partnerAvatarMediaId: avatarMediaByRole[activeRole.partner],
            coverMediaId: coupleCoverMediaId,
            selfBirthday: birthdaysByRole[activeRole],
            partnerBirthday: birthdaysByRole[activeRole.partner]
        )
    }

    func updateActiveRoleBirthday(_ birthday: Date?) {
        if let birthday {
            birthdaysByRole[activeRole] = birthday
        } else {
            birthdaysByRole.removeValue(forKey: activeRole)
        }
    }

    func fetchPartnerMomentsPageForActiveRole(beforeCreatedAt: Date?, beforeId: UUID?, limit: Int) -> MomentPageResult {
        let partnerId = activeRole.partner.userId
        let seenSet = seenMomentIdsByRole[activeRole] ?? []
        let allPartner = moments
            .filter { $0.senderId == partnerId && $0.recalledAt == nil }
            .sorted {
                if $0.createdAt != $1.createdAt { return $0.createdAt > $1.createdAt }
                return $0.id.uuidString > $1.id.uuidString
            }

        let filtered: [MomentItem]
        if let beforeCreatedAt {
            let cursorId = beforeId?.uuidString ?? "ffffffff-ffff-ffff-ffff-ffffffffffff"
            filtered = allPartner.filter {
                if $0.createdAt < beforeCreatedAt { return true }
                if $0.createdAt == beforeCreatedAt { return $0.id.uuidString < cursorId }
                return false
            }
        } else {
            filtered = allPartner
        }

        let hasMore = filtered.count > limit
        let page = Array(filtered.prefix(limit)).map { item -> MomentItem in
            var copy = item
            copy.isSeenByViewer = seenSet.contains(item.id)
            return copy
        }
        let unseenTotal = allPartner.filter { !seenSet.contains($0.id) }.count
        return MomentPageResult(items: page, hasMore: hasMore, unseenTotalCount: unseenTotal)
    }

    func markMomentSeenForActiveRole(momentId: UUID) {
        seenMomentIdsByRole[activeRole, default: []].insert(momentId)
    }

    func unseenPartnerMomentsCountForActiveRole() -> Int {
        let partnerId = activeRole.partner.userId
        let seenSet = seenMomentIdsByRole[activeRole] ?? []
        return moments.filter { $0.senderId == partnerId && $0.recalledAt == nil && !seenSet.contains($0.id) }.count
    }

    func setAvatarForActiveRole(mediaId: UUID?) {
        if let mediaId {
            avatarMediaByRole[activeRole] = mediaId
        } else {
            avatarMediaByRole.removeValue(forKey: activeRole)
        }
    }

    func setCoupleCover(mediaId: UUID?) {
        coupleCoverMediaId = mediaId
    }

    func recordPreviewTouch(clientEventId: String, kind: String, note: String?) throws -> (matched: Bool, todayMissCount: Int) {
        let allowed: Set<String> = ["miss", "hug", "kiss", "heart", "poke", "pat", "makeup", "note", "date_invite", "cheer", "goodnight", "goodmorning"]
        guard allowed.contains(kind) else {
            throw BackendError.serverError("Loại tương tác không hợp lệ: \(kind)")
        }
        if let existing = touchEvents.first(where: { $0.sender == activeRole && $0.clientEventId == clientEventId }) {
            let todayMiss = countTodayMiss()
            return (existing.matched, todayMiss)
        }
        let now = clock.now
        var matched = false
        if kind == "miss" {
            let partner = activeRole.partner
            if let idx = touchEvents.firstIndex(where: {
                $0.sender == partner && $0.kind == "miss" && !$0.matched &&
                now.timeIntervalSince($0.createdAt) >= 0 && now.timeIntervalSince($0.createdAt) <= 30.0
            }) {
                touchEvents[idx].matched = true
                matched = true
            }
        }
        touchEvents.append(PreviewTouchRecord(
            id: UUID(), sender: activeRole, clientEventId: clientEventId,
            kind: kind, note: note, createdAt: now, matched: matched
        ))
        return (matched, countTodayMiss())
    }

    private func countTodayMiss() -> Int {
        let cal = Calendar.current
        return touchEvents.filter { $0.kind == "miss" && cal.isDate($0.createdAt, inSameDayAs: clock.now) }.count
    }

    func confirmActiveRole(accept: Bool) -> CoupleSummary {
        if accept { confirmedRoles.insert(activeRole) } else { confirmedRoles.remove(activeRole) }
        if confirmedRoles.count == 2 { coupleStatus = "active" }
        return makeCoupleSummary()
    }

    func disconnectPreviewPair() {
        coupleStatus = "disconnected"
        confirmedRoles = []
        pairVersion += 1
        locationByRole.removeAll()
    }

    func updateCoupleMeta(name: String, startDate: Date?, timezone: String, dayCounterLabel: String?) {
        self.relationshipName = name
        self.startDate = startDate
        self.timezone = timezone
        if let dayCounterLabel {
            self.dayCounterLabel = CoupleCalendarMath.normalizedCounterLabel(dayCounterLabel)
        }
    }

    func updateRoleSharing(_ settings: SharingSettingsDTO) {
        sharingByRole[activeRole] = settings
        if settings.locationMode == .private {
            locationByRole.removeValue(forKey: activeRole)
        }
    }

    func upsertOwnField(_ field: ProfileFieldItem) {
        var list = fieldsByRole[activeRole] ?? []
        if let idx = list.firstIndex(where: { $0.id == field.id }) { list[idx] = field } else { list.append(field) }
        fieldsByRole[activeRole] = list
    }

    func saveOwnPrivateNote(_ note: PrivateNoteItem) {
        var list = privateNotesByRole[activeRole] ?? []
        if let idx = list.firstIndex(where: { $0.id == note.id }) { list[idx] = note } else { list.insert(note, at: 0) }
        privateNotesByRole[activeRole] = list
    }

    func deleteOwnPrivateNote(id: UUID) {
        privateNotesByRole[activeRole]?.removeAll { $0.id == id }
    }

    func saveOwnOverrides(_ ov: ViewerOverrideItem) {
        overridesByRole[activeRole] = ov
    }

    func updateOwnStatus(_ st: PartnerStatusDTO) {
        statusByRole[activeRole] = st
    }

    func startLiveForActiveRole(minutes: Int) -> (Int64, Date) {
        let exp = clock.now.addingTimeInterval(Double(minutes * 60))
        let existing = locationByRole[activeRole]
        locationByRole[activeRole] = (existing?.lat ?? 21.0384, existing?.lng ?? 105.8336, 10.0, existing?.place ?? "Ba Đình", clock.now, .live, exp)
        sharingByRole[activeRole]?.locationMode = .live
        return (Int64(pairVersion + 2), exp)
    }

    func stopLocationForActiveRole() -> Int64 {
        locationByRole.removeValue(forKey: activeRole)
        sharingByRole[activeRole]?.locationMode = .private
        return Int64(pairVersion + 3)
    }

    func readPartnerLocationDTO() -> PartnerLocationDTO {
        let partner = activeRole.partner
        guard coupleStatus == "active",
              let loc = locationByRole[partner],
              let settings = sharingByRole[partner],
              settings.locationMode != .private else {
            return PartnerLocationDTO(shared: false, hasFix: false, mode: .private, precisionLevel: nil, latitude: nil, longitude: nil, accuracyMeters: nil, speedMps: nil, headingDeg: nil, placeLabel: nil, measuredAt: nil, receivedAt: nil, expiresAt: nil, liveExpiresAt: nil)
        }
        if loc.mode == .live, let exp = loc.liveExp, clock.now >= exp {
            locationByRole.removeValue(forKey: partner)
            sharingByRole[partner]?.locationMode = .private
            return PartnerLocationDTO(shared: false, hasFix: false, mode: .private, precisionLevel: nil, latitude: nil, longitude: nil, accuracyMeters: nil, speedMps: nil, headingDeg: nil, placeLabel: nil, measuredAt: nil, receivedAt: nil, expiresAt: nil, liveExpiresAt: nil)
        }
        let matchedPlaceName = SavedPlaceMatcher.match(
            latitude: loc.lat,
            longitude: loc.lng,
            accuracyMeters: loc.acc,
            measuredAt: loc.measuredAt,
            precisionLevel: settings.locationPrecision,
            now: clock.now,
            places: savedPlacesByRole[partner] ?? []
        )
        return PartnerLocationDTO(
            shared: true, hasFix: true, mode: loc.mode, precisionLevel: settings.locationPrecision,
            latitude: loc.lat, longitude: loc.lng, accuracyMeters: loc.acc, speedMps: nil, headingDeg: nil,
            placeLabel: loc.place, measuredAt: loc.measuredAt, receivedAt: clock.now,
            expiresAt: clock.now.addingTimeInterval(1800), liveExpiresAt: loc.liveExp,
            matchedPlaceName: matchedPlaceName
        )
    }

    func storeMediaBlob(_ data: Data, thumbnailData: Data? = nil) -> UUID {
        let id = UUID()
        mediaBlobs[id] = data
        if let thumbnailData { mediaThumbnailBlobs[id] = thumbnailData }
        return id
    }

    func reserveMemoryPinPhoto() -> UUID {
        let id = UUID()
        memoryPinPhotoReservations.insert(id)
        return id
    }

    func reserveMemoryPinMedia(kind: String) -> UUID {
        let id = reserveMemoryPinPhoto()
        memoryPinMediaKindsById[id] = kind == "video" ? "video" : "photo"
        return id
    }

    func completeMemoryPinPhotoUpload(id: UUID, data: Data, thumbnailData: Data) throws {
        guard memoryPinPhotoReservations.contains(id) else {
            throw BackendError.forbidden("Reservation ảnh không còn khả dụng.")
        }
        mediaBlobs[id] = data
        mediaThumbnailBlobs[id] = thumbnailData
        memoryPinPhotoReservations.remove(id)
        memoryPinUploadedPhotoIds.insert(id)
        memoryPinMediaKindsById[id] = "photo"
    }

    func completeMemoryPinMediaUpload(id: UUID, kind: String, data: Data, thumbnailData: Data) throws {
        guard memoryPinPhotoReservations.contains(id) else {
            throw BackendError.forbidden("Reservation media không còn khả dụng.")
        }
        mediaBlobs[id] = data
        mediaThumbnailBlobs[id] = thumbnailData
        memoryPinPhotoReservations.remove(id)
        memoryPinUploadedPhotoIds.insert(id)
        memoryPinMediaKindsById[id] = kind == "video" ? "video" : "photo"
    }

    func fetchAnniversaryMediaAttachments(eventId: UUID?, counterDay: Int?) -> [AnniversaryMediaAttachmentItem] {
        anniversaryMediaRecords
            .filter { $0.coupleId == coupleId && $0.eventId == eventId && $0.counterDay == counterDay }
            .map(\.item)
            .sorted { $0.position < $1.position }
    }

    func addAnniversaryMediaAttachment(eventId: UUID?, counterDay: Int?, mediaId: UUID) throws {
        guard (eventId != nil) != (counterDay != nil), counterDay.map({ $0 > 0 }) ?? true else {
            throw BackendError.forbidden("Không xác định được ngày kỷ niệm cần lưu.")
        }
        if let eventId {
            guard calendarEvents.contains(where: { $0.id == eventId && $0.eventKind == "anniversary" }) else {
                throw BackendError.forbidden("Ngày kỷ niệm không còn khả dụng.")
            }
        }
        guard memoryPinUploadedPhotoIds.contains(mediaId) || moments.contains(where: { $0.mediaId == mediaId && $0.recalledAt == nil }) else {
            throw BackendError.forbidden("Media chưa được tải lên hoặc chia sẻ.")
        }
        guard !anniversaryMediaRecords.contains(where: { $0.eventId == eventId && $0.counterDay == counterDay && $0.item.mediaId == mediaId }) else { return }
        let count = anniversaryMediaRecords.filter { $0.eventId == eventId && $0.counterDay == counterDay }.count
        guard count < 20 else { throw BackendError.forbidden("Một ngày kỷ niệm có thể có tối đa 20 mục media.") }
        anniversaryMediaRecords.append(PreviewAnniversaryMediaRecord(
            coupleId: coupleId, eventId: eventId, counterDay: counterDay,
            item: AnniversaryMediaAttachmentItem(
                id: UUID(), mediaId: mediaId,
                mediaKind: memoryPinMediaKindsById[mediaId] ?? (moments.first(where: { $0.mediaId == mediaId })?.mediaKind ?? "photo"),
                position: count, addedBy: activeRole.userId
            )
        ))
    }

    func removeAnniversaryMediaAttachment(eventId: UUID?, counterDay: Int?, mediaId: UUID) -> Bool {
        let oldCount = anniversaryMediaRecords.count
        anniversaryMediaRecords.removeAll { $0.eventId == eventId && $0.counterDay == counterDay && $0.item.mediaId == mediaId }
        let removed = anniversaryMediaRecords.count < oldCount
        if removed {
            let indexes = anniversaryMediaRecords.indices.filter { anniversaryMediaRecords[$0].eventId == eventId && anniversaryMediaRecords[$0].counterDay == counterDay }
            for (position, index) in indexes.enumerated() {
                let old = anniversaryMediaRecords[index]
                anniversaryMediaRecords[index] = PreviewAnniversaryMediaRecord(
                    coupleId: old.coupleId, eventId: old.eventId, counterDay: old.counterDay,
                    item: AnniversaryMediaAttachmentItem(id: old.item.id, mediaId: old.item.mediaId, mediaKind: old.item.mediaKind, position: position, addedBy: old.item.addedBy)
                )
            }
        }
        return removed
    }

    func finalizePreviewMoment(clientMomentId: String, mediaId: UUID, caption: String?, allowWidget: Bool) -> (UUID, UUID?) {
        if let existing = moments.first(where: { $0.mediaId == mediaId }) {
            return (existing.id, messages.first(where: { $0.momentId == existing.id })?.id)
        }
        let mediaData = mediaBlobs[mediaId] ?? Data()
        let mom = MomentItem(
            id: UUID(), coupleId: coupleId, senderId: activeRole.userId, mediaId: mediaId,
            mediaKind: CameraMediaProcessor.isMP4VideoData(mediaData) ? "video" : "photo",
            durationSeconds: nil,
            caption: caption, allowWidget: allowWidget, recalledAt: nil, createdAt: clock.now,
            localThumbnailData: mediaThumbnailBlobs[mediaId] ?? mediaBlobs[mediaId]
        )
        moments.insert(mom, at: 0)
        return (mom.id, nil)
    }

    func visibleMessagesForActiveRole(afterSeq: Int64) -> [ChatMessageItem] {
        let now = clock.now
        return messages.filter { msg in
            guard msg.seq > afterSeq else { return false }
            if msg.senderId == activeRole.userId { return true }
            if let sched = msg.scheduledFor, sched > now { return false }
            if let exp = msg.expiresAt, exp <= now { return false }
            return true
        }
    }

    func appendPreviewMessage(clientId: String, kind: String, body: String?, mediaId: UUID?, replyTo: UUID?, stickerKey: String?, isOneTime: Bool, disappearSeconds: Int?, scheduledFor: Date?) -> ChatMessageItem {
        if let existing = messages.first(where: { $0.clientMessageId == clientId }) {
            return existing
        }
        seqCounter += 1
        let msg = ChatMessageItem(
            id: UUID(), seq: seqCounter, clientMessageId: clientId, coupleId: coupleId, senderId: activeRole.userId,
            kind: kind, body: body, mediaId: mediaId, momentId: nil, replyToMessageId: replyTo, stickerKey: stickerKey,
            isPinned: false, isFavorite: false, isOneTime: isOneTime, disappearAfterSeconds: disappearSeconds,
            expiresAt: disappearSeconds.map { clock.now.addingTimeInterval(Double($0)) },
            scheduledFor: scheduledFor, editedAt: nil, recalledAt: nil, reactions: [:],
            deliveryState: .sent, createdAt: clock.now
        )
        messages.append(msg)
        scheduleAutoReplyIfEnabled(triggerRole: activeRole, replyText: "Mình vừa nhận được tin nhắn rồi nè ❤️")
        return msg
    }

    func recallPreviewMessage(id: UUID) {
        if let idx = messages.firstIndex(where: { $0.id == id && $0.senderId == activeRole.userId }) {
            messages[idx].recalledAt = clock.now
            messages[idx].body = nil
            if let mid = messages[idx].momentId, let mIdx = moments.firstIndex(where: { $0.id == mid }) {
                moments.remove(at: mIdx)
            }
        }
    }

    func reactPreviewMessage(id: UUID, emoji: String) {
        if let idx = messages.firstIndex(where: { $0.id == id }) {
            messages[idx].reactions[activeRole.userId] = emoji
        }
    }

    func appendStroke(_ stroke: DrawingStrokeItem) -> Int64 {
        if !strokes.contains(where: { $0.clientStrokeId == stroke.clientStrokeId }) {
            strokes.append(stroke)
        }
        return Int64(strokes.count)
    }

    func undoStroke(id: UUID) {
        if let idx = strokes.firstIndex(where: { $0.id == id && $0.authorId == activeRole.userId }) {
            strokes[idx].undoneAt = clock.now
        }
    }

    func addJournal(_ entry: JournalEntryItem) {
        if let idx = journal.firstIndex(where: { $0.id == entry.id }) {
            journal[idx] = entry
        } else {
            journal.insert(entry, at: 0)
        }
    }
    func removeJournal(id: UUID) { journal.removeAll { $0.id == id } }
    func addPin(_ pin: MemoryPinItem) {
        if let idx = memoryPins.firstIndex(where: { $0.id == pin.id }) {
            memoryPins[idx] = pin
        } else {
            memoryPins.append(pin)
        }
    }
    func saveMemoryPin(_ pin: MemoryPinItem, expectedRevision: Int?, operationId: UUID) throws -> MemoryPinItem {
        let receiptKey = "\(pin.id.uuidString):\(operationId.uuidString)"
        let ids = pin.orderedPhotoMediaIds
        let payload = [
            pin.id.uuidString, pin.title, pin.note ?? "", pin.status,
            String(format: "%.7f", pin.latitude), String(format: "%.7f", pin.longitude),
            pin.visitedDate?.timeIntervalSince1970.description ?? "", pin.addressText ?? "",
            expectedRevision.map(String.init) ?? "new",
            ids.map { "\($0.uuidString):\(pin.mediaKind(for: $0))" }.joined(separator: ",")
        ].joined(separator: "|")
        if let receipt = memoryPinWriteReceipts[receiptKey] {
            guard receipt.payload == payload else { throw BackendError.forbidden("MEMORY_PIN_OPERATION_PAYLOAD_MISMATCH") }
            return receipt.snapshot
        }
        let existing = memoryPins.first { $0.id == pin.id }
        if let existing, expectedRevision != existing.revision {
            throw BackendError.serverError("MEMORY_PIN_CONFLICT")
        }
        if existing == nil, expectedRevision != nil {
            throw BackendError.serverError("MEMORY_PIN_CONFLICT")
        }
        let title = pin.title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard (1...100).contains(title.count), (pin.note?.count ?? 0) <= 500,
              (-90...90).contains(pin.latitude), (-180...180).contains(pin.longitude),
              pin.status == "visited" || pin.status == "planned" else {
            throw BackendError.forbidden("Thông tin địa điểm chưa hợp lệ.")
        }
        if pin.status == "planned", pin.visitedDate != nil {
            throw BackendError.forbidden("Địa điểm muốn đi không thể có ngày đã đến.")
        }
        if let visitedDate = pin.visitedDate, visitedDate > clock.now {
            throw BackendError.forbidden("Ngày đã đến không thể ở tương lai.")
        }
        guard Set(ids).count == ids.count else { throw BackendError.forbidden("Ảnh bị trùng.") }
        let existingIds = Set(existing?.orderedPhotoMediaIds ?? [])
        if let existing, existing.orderedPhotoMediaIds.count > 10 {
            guard ids.count <= existing.orderedPhotoMediaIds.count, Set(ids).isSubset(of: existingIds) else {
                throw BackendError.forbidden("Địa điểm cũ có hơn 10 ảnh. Hãy gỡ ảnh trước khi thêm ảnh mới.")
            }
        } else {
            guard ids.count <= 10 else { throw BackendError.forbidden("Địa điểm đã đủ ảnh.") }
        }
        let availablePhotos = Set(moments.filter { $0.recalledAt == nil && ($0.mediaKind == "photo" || $0.mediaKind == "video") }.map(\.mediaId))
            .union(existingIds)
            .union(memoryPinUploadedPhotoIds)
        guard ids.allSatisfy(availablePhotos.contains) else { throw BackendError.forbidden("Ảnh này không nằm trong Album chung.") }
        guard ids.allSatisfy({ pin.mediaKind(for: $0) == "photo" || pin.mediaKind(for: $0) == "video" }) else {
            throw BackendError.forbidden("Loại media địa điểm không hợp lệ.")
        }
        var saved = pin
        saved.title = title
        let normalizedNote = pin.note?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        saved.note = normalizedNote.isEmpty ? nil : normalizedNote
        saved.photoMediaIds = ids
        saved.mediaKindsById = Dictionary(uniqueKeysWithValues: ids.map { ($0.uuidString, pin.mediaKind(for: $0)) })
        saved.mediaId = ids.first
        saved.revision = (existing?.revision ?? 0) + 1
        addPin(saved)
        memoryPinWriteReceipts[receiptKey] = (payload, saved)
        return saved
    }
    func removePin(id: UUID) { memoryPins.removeAll { $0.id == id } }
    func deletePreviewMoment(id: UUID) {
        moments.removeAll { $0.id == id && $0.senderId == activeRole.userId }
        for idx in messages.indices where messages[idx].momentId == id && messages[idx].senderId == activeRole.userId {
            messages[idx].recalledAt = clock.now
            messages[idx].body = nil
            messages[idx].isPinned = false
        }
    }

    func visibleLettersForActiveRole() -> [LetterItem] {
        let uid = activeRole.userId
        let now = clock.now
        // Strict server-equivalent lock: hides drafts of partner AND future letters before clock.now >= unlockAt (PV04/PV07)
        return letters.filter { l in
            if l.senderId == uid { return true }
            if l.status == "draft" || l.status == "cancelled" { return false }
            if let unlock = l.unlockAt, now < unlock { return false }
            return true
        }
    }

    func addLetter(_ letter: LetterItem, asDraft: Bool) -> UUID {
        letters.insert(letter, at: 0)
        return letter.id
    }

    func cancelPreviewLetter(id: UUID) {
        if let idx = letters.firstIndex(where: { $0.id == id && $0.senderId == activeRole.userId }) {
            letters[idx].status = "cancelled"
        }
    }

    func readPreviewLetter(id: UUID) throws -> LetterItem {
        guard let idx = letters.firstIndex(where: { $0.id == id }) else { throw BackendError.forbidden("Không tìm thấy thư.") }
        let l = letters[idx]
        if l.senderId != activeRole.userId {
            if l.status == "draft" || l.status == "cancelled" { throw BackendError.forbidden("Thư không khả dụng.") }
            if let unlock = l.unlockAt, clock.now < unlock { throw BackendError.forbidden("Chưa đến thời gian mở thư.") }
            if l.isOneTime && l.openedAt != nil { throw BackendError.forbidden("Thư xem 1 lần đã được mở.") }
            letters[idx].openedAt = clock.now
        }
        return letters[idx]
    }

    func redeemPreviewVoucher(id: UUID) throws {
        guard let idx = letters.firstIndex(where: { $0.id == id }) else { throw BackendError.forbidden("Không tìm thấy phiếu.") }
        if letters[idx].voucherRedeemedAt != nil { throw BackendError.forbidden("Phiếu này đã được đổi 1 lần rồi.") }
        letters[idx].voucherRedeemedAt = clock.now
    }

    func addSavedPlace(_ place: SavedPlaceItem) {
        guard !savedPlacesByRole[activeRole, default: []].contains(where: { $0.id == place.id }) else { return }
        savedPlaces.append(place)
        savedPlacesByRole[activeRole] = savedPlaces
    }

    func updateSavedPlace(_ place: SavedPlaceItem) -> Bool {
        guard let index = savedPlaces.firstIndex(where: { $0.id == place.id }) else { return false }
        savedPlaces[index] = place
        savedPlacesByRole[activeRole] = savedPlaces
        return true
    }
    func addCalendarEvent(_ ev: CalendarEventItem) {
        if let idx = calendarEvents.firstIndex(where: { $0.id == ev.id }) {
            calendarEvents[idx] = ev
        } else {
            calendarEvents.append(ev)
        }
    }
    func updateCalendarEvent(_ ev: CalendarEventItem) throws {
        guard let idx = calendarEvents.firstIndex(where: { $0.id == ev.id }) else {
            throw BackendError.forbidden("Sự kiện đã bị xóa hoặc không còn khả dụng.")
        }
        calendarEvents[idx] = ev
    }
    @discardableResult
    func removeCalendarEvent(id: UUID) -> Bool {
        let oldCount = calendarEvents.count
        calendarEvents.removeAll { $0.id == id }
        anniversaryMediaRecords.removeAll { $0.eventId == id }
        return calendarEvents.count < oldCount
    }
    func upsertListItem(_ item: SharedListItem) {
        if let idx = sharedLists.firstIndex(where: { $0.id == item.id }) { sharedLists[idx] = item } else { sharedLists.insert(item, at: 0) }
    }
    func updateListItem(id: UUID, expected: SharedListItem, title: String, category: String, note: String?) throws -> SharedListItem {
        guard let idx = sharedLists.firstIndex(where: { $0.id == id }) else {
            throw SharedListItemUpdateError.itemNotFound
        }
        let current = sharedLists[idx]
        guard current.title == expected.title, current.category == expected.category, current.note == expected.note else {
            throw SharedListItemUpdateError.conflict(current)
        }
        let updated = SharedListItem(id: current.id, category: category, title: title, note: note, isCompleted: current.isCompleted)
        sharedLists[idx] = updated
        return updated
    }
    @discardableResult
    func removeListItem(id: UUID) -> Bool {
        let oldCount = sharedLists.count
        sharedLists.removeAll { $0.id == id }
        return sharedLists.count < oldCount
    }
    func addFund(_ entry: SharedFundEntryItem) { fundEntries.insert(entry, at: 0) }

    func fetchDailyQuestionReveal() -> DailyQuestionReveal {
        let both = dailyAnswers.count == 2
        return DailyQuestionReveal(
            questionId: 1,
            promptVi: "Khoảnh khắc nhỏ nào gần đây khiến bạn mỉm cười vì nhớ đến người ấy?",
            revealed: both,
            selfAnswer: dailyAnswers[activeRole],
            partnerAnswer: both ? dailyAnswers[activeRole.partner] : nil
        )
    }

    func submitDailyAnswerForActiveRole(_ answer: String) -> DailyQuestionReveal {
        dailyAnswers[activeRole] = answer
        return fetchDailyQuestionReveal()
    }

    func updatePinMedia(pinId: UUID, mediaId: UUID?) {
        if let idx = memoryPins.firstIndex(where: { $0.id == pinId }) {
            var ids = memoryPins[idx].orderedPhotoMediaIds
            if let mediaId {
                ids.removeAll { $0 == mediaId }
                ids.insert(mediaId, at: 0)
            } else if let oldCover = memoryPins[idx].mediaId {
                ids.removeAll { $0 == oldCover }
            }
            memoryPins[idx].photoMediaIds = ids
            memoryPins[idx].mediaId = ids.first
            memoryPins[idx].revision = (memoryPins[idx].revision ?? 0) + 1
        }
    }

    func previewGetOrCreateGameSession(gameType: String) -> GameSessionDTO {
        if let existing = gameSessionsByType[gameType], existing.status == "active" {
            return existing
        }
        let created = GameSessionDTO(
            id: UUID(),
            gameType: gameType,
            status: "active",
            currentTurnUserId: activeRole.userId,
            roundNumber: 1,
            publicState: [:],
            winnerUserId: nil,
            createdBy: activeRole.userId
        )
        gameSessionsByType[gameType] = created
        return created
    }

    func previewResetGameSession(gameType: String) -> GameSessionDTO {
        let created = GameSessionDTO(
            id: UUID(),
            gameType: gameType,
            status: "active",
            currentTurnUserId: activeRole.userId,
            roundNumber: 1,
            publicState: [:],
            winnerUserId: nil,
            createdBy: activeRole.userId
        )
        gameSessionsByType[gameType] = created
        gameMovesBySession[created.id] = []
        return created
    }

    func previewUpdateGameState(
        sessionId: UUID,
        publicState: [String: String]?,
        nextTurnUserId: UUID?,
        roundNumber: Int?,
        winnerUserId: UUID?,
        status: String?
    ) -> GameSessionDTO {
        if let (k, existing) = gameSessionsByType.first(where: { $0.value.id == sessionId }) {
            var s = existing
            if let publicState {
                for (key, value) in publicState {
                    s.publicState[key] = value
                }
            }
            if let nextTurnUserId { s.currentTurnUserId = nextTurnUserId }
            if let roundNumber { s.roundNumber = roundNumber }
            if let winnerUserId { s.winnerUserId = winnerUserId }
            if let status { s.status = status }
            gameSessionsByType[k] = s
            return s
        }
        return GameSessionDTO(
            id: sessionId, gameType: "caro", status: status ?? "active",
            currentTurnUserId: nextTurnUserId, roundNumber: roundNumber ?? 1,
            publicState: publicState ?? [:], winnerUserId: winnerUserId, createdBy: activeRole.userId
        )
    }

    func previewFetchGameMoves(sessionId: UUID, round: Int?) -> [GameMoveRecord] {
        let all = gameMovesBySession[sessionId] ?? []
        guard let round else { return all }
        return all.filter { $0.roundNumber == round }
    }

    func submitPreviewGameMove(sessionId: UUID, round: Int, moveIndex: Int, payload: [String: String]) throws -> Bool {
        if let (k, existing) = gameSessionsByType.first(where: { $0.value.id == sessionId }), existing.gameType == "caro" {
            var s = existing
            if let turn = s.currentTurnUserId, turn != activeRole.userId {
                throw BackendError.forbidden("Chưa đến lượt của bạn.")
            }
            if let cell = payload["cell"], (gameMovesBySession[sessionId] ?? []).contains(where: { $0.roundNumber == round && $0.payload["cell"] == cell }) {
                throw BackendError.forbidden("Ô này đã có quân.")
            }
            s.currentTurnUserId = activeRole.partner.userId
            gameSessionsByType[k] = s
        }
        let rec = GameMoveRecord(
            id: UUID(), playerId: activeRole.userId, roundNumber: round,
            moveIndex: moveIndex, payload: payload, createdAt: clock.now
        )
        gameMovesBySession[sessionId, default: []].append(rec)
        return submitSecretGamePayload(sessionId: sessionId, round: round, payload: payload)
    }

    func submitSecretGamePayload(sessionId: UUID, round: Int, payload: [String: String]) -> Bool {
        let key = "\(sessionId.uuidString):\(round)"
        var map = gamePayloadsByRound[key] ?? [:]
        map[activeRole] = payload
        gamePayloadsByRound[key] = map
        if let choice = payload["choice"] {
            var cMap = secretGameChoices[key] ?? [:]
            cMap[activeRole] = choice
            secretGameChoices[key] = cMap
        }
        return map.count == 2
    }

    func fetchPreviewGameRoundReveal(sessionId: UUID, round: Int) -> GameRoundRevealDTO {
        let key = "\(sessionId.uuidString):\(round)"
        let map = gamePayloadsByRound[key] ?? [:]
        let selfP = map[activeRole]
        let partnerP = map[activeRole.partner]
        let both = (selfP != nil && partnerP != nil)
        return GameRoundRevealDTO(revealed: both, selfPayload: selfP, partnerPayload: both ? partnerP : nil)
    }

    func consumeOneTimeMedia(messageId: UUID) throws -> Data {
        guard !consumedOneTimeMessageIds.contains(messageId) else {
            throw BackendError.forbidden("Nội dung xem 1 lần này đã được mở trước đó.")
        }
        guard let msg = messages.first(where: { $0.id == messageId }), msg.isOneTime else {
            throw BackendError.forbidden("Không tìm thấy nội dung xem 1 lần hợp lệ.")
        }
        consumedOneTimeMessageIds.insert(messageId)
        if let mid = msg.mediaId, let blob = mediaBlobs[mid] {
            return blob
        }
        return PreviewAssetFactory.makeSamplePhoto(index: 3, title: "Ảnh xem 1 lần", isLandscape: false)
    }

    func setMessagePinned(id: UUID, pinned: Bool) {
        if let idx = messages.firstIndex(where: { $0.id == id }) {
            messages[idx].isPinned = pinned
        }
    }

    func updateSimultaneousTouch(holding: Bool) -> TouchPresenceDTO {
        let now = clock.now
        if holding {
            touchPresenceExpiryByRole[activeRole] = now.addingTimeInterval(15)
        } else {
            touchPresenceExpiryByRole.removeValue(forKey: activeRole)
        }
        let partnerExp = touchPresenceExpiryByRole[activeRole.partner]
        let partnerHolding = partnerExp.map { $0 > now } ?? false
        let matched = holding && partnerHolding
        return TouchPresenceDTO(partnerHolding: partnerHolding, matched: matched, updatedAt: now)
    }

    func fetchValidDuoSession() -> DuoSessionItem? {
        guard var s = activeDuoSession else { return nil }
        if clock.now > s.expiresAt && s.status != "completed" {
            s.status = "expired"
            activeDuoSession = s
        }
        return s.status == "cancelled" ? nil : s
    }

    func createPreviewDuoSession(prompt: String?) -> DuoSessionItem {
        let s = DuoSessionItem(
            id: UUID(), initiatorId: activeRole.userId, promptText: prompt,
            status: "invited", seat1AuthorId: nil, seat1MediaId: nil,
            seat2AuthorId: nil, seat2MediaId: nil, expiresAt: clock.now.addingTimeInterval(1800)
        )
        activeDuoSession = s
        return s
    }

    func submitPreviewDuoPhoto(sessionId: UUID, mediaId: UUID) throws -> DuoSessionItem {
        guard var s = activeDuoSession, s.id == sessionId else {
            throw BackendError.forbidden("Phiên ảnh đôi không còn tồn tại.")
        }
        guard clock.now <= s.expiresAt else {
            s.status = "expired"
            activeDuoSession = s
            throw BackendError.forbidden("Phiên ảnh đôi đã hết hạn.")
        }
        let uid = activeRole.userId
        if s.seat1AuthorId == uid || s.seat2AuthorId == uid {
            throw BackendError.forbidden("Bạn đã gửi ảnh phần của mình trong phiên này rồi.")
        }
        if s.seat1AuthorId == nil {
            s.seat1AuthorId = uid
            s.seat1MediaId = mediaId
            s.status = "waiting_partner"
        } else if s.seat2AuthorId == nil {
            s.seat2AuthorId = uid
            s.seat2MediaId = mediaId
            s.status = "completed"
        }
        activeDuoSession = s
        return s
    }

    func cancelPreviewDuoSession(sessionId: UUID) {
        if activeDuoSession?.id == sessionId {
            activeDuoSession?.status = "cancelled"
        }
    }

    func removeSavedPlace(id: UUID) -> Bool {
        let oldCount = savedPlaces.count
        savedPlaces.removeAll { $0.id == id }
        savedPlacesByRole[activeRole] = savedPlaces
        return savedPlaces.count != oldCount
    }

    func updatePreviewCalendarRSVP(eventId: UUID, status: String) {
        if let idx = calendarEvents.firstIndex(where: { $0.id == eventId }) {
            calendarEvents[idx].rsvpStatus = status
        }
    }
}
#endif
