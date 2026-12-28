import Foundation
import Supabase

/// Production backend adapter powered by the official `supabase-swift` SDK (v2.25.0).
/// Automatically attaches `x-ustwo-device-session` on every PostgREST / RPC call so revoked devices fail immediately (AC03).
public final class SupabaseBackendGateway: BackendGatewayProtocol, @unchecked Sendable {
    private let config: AppConfig
    private let secureStore: SecureStoreProtocol
    private let clientLock = NSLock()
    private var cachedClient: SupabaseClient?
    private var cachedClientKey: String?

    public init(config: AppConfig, secureStore: SecureStoreProtocol) {
        self.config = config
        self.secureStore = secureStore
    }

    private func client() throws -> SupabaseClient {
        let effective = config.applyingRuntimeOverride(from: secureStore)
        guard effective.isConfigured, let url = effective.supabaseURL else {
            throw BackendError.notConfigured
        }
        let deviceSessionId = secureStore.getString(forKey: KeychainStore.Key.deviceSessionId) ?? ""
        let cacheKey = "\(url.absoluteString)|\(effective.supabasePublishableKey)|\(deviceSessionId)"

        clientLock.lock()
        defer { clientLock.unlock() }
        if let existing = cachedClient, cachedClientKey == cacheKey {
            return existing
        }

        let options = SupabaseClientOptions(
            global: .init(headers: deviceSessionId.isEmpty ? [:] : ["x-ustwo-device-session": deviceSessionId])
        )
        let client = SupabaseClient(supabaseURL: url, supabaseKey: effective.supabasePublishableKey, options: options)
        self.cachedClient = client
        self.cachedClientKey = cacheKey
        return client
    }

    private func mapError(_ error: Error) -> BackendError {
        let desc = error.localizedDescription
        if desc.contains("ACTIVE_DEVICE_SESSION_REQUIRED") || desc.contains("device_session") {
            return .deviceRevoked
        }
        if desc.contains("RATE_LIMITED") {
            return .rateLimited
        }
        if desc.contains("FORBIDDEN") || desc.contains("LOCKED") {
            return .forbidden(desc)
        }
        if desc.contains("permission denied for function") || desc.contains("JWT expired") || desc.contains("invalid JWT") {
            return .unauthenticated
        }
        if (error as NSError).domain == NSURLErrorDomain {
            return .networkUnavailable
        }
        return .serverError(desc)
    }

    public func approveCompanionPairing(shortCode: String, expectedPurpose: String) async throws {
        struct Params: Encodable { let p_short_code: String; let p_expected_purpose: String }
        let supa = try client()
        do {
            try await supa.rpc("approve_companion_pairing", params: Params(p_short_code: shortCode, p_expected_purpose: expectedPurpose)).execute()
        } catch {
            throw mapError(error)
        }
    }

    public func listCompanionGrants() async throws -> [CompanionGrantDTO] {
        struct Row: Decodable {
            let id: UUID; let companion_type: String; let device_label: String
            let is_active: Bool; let last_used_at: Date?; let expires_at: Date
        }
        let supa = try client()
        let rows: [Row] = (try? await supa.rpc("list_companion_grants").execute().value) ?? []
        return rows.map {
            CompanionGrantDTO(
                id: $0.id, companionType: $0.companion_type, deviceLabel: $0.device_label,
                isActive: $0.is_active, lastUsedAt: $0.last_used_at, expiresAt: $0.expires_at
            )
        }
    }

    public func revokeCompanionGrant(grantId: UUID) async throws {
        let supa = try client()
        do {
            try await supa.rpc("revoke_companion_grant", params: ["p_grant_id": grantId.uuidString]).execute()
        } catch {
            throw mapError(error)
        }
    }

    public func restoreAuthSession() async -> AuthSessionInfo? {
        guard let supa = try? client() else { return nil }
        // 1. Prefer supabase-swift's managed session (automatically refreshes expired JWTs via refresh_token)
        if let session = try? await supa.auth.session {
            try? secureStore.setString(session.accessToken, forKey: KeychainStore.Key.accessToken)
            try? secureStore.setString(session.refreshToken, forKey: KeychainStore.Key.refreshToken)
            try? secureStore.setString(session.user.id.uuidString, forKey: KeychainStore.Key.userId)
            return AuthSessionInfo(
                userId: session.user.id,
                email: session.user.email ?? "",
                accessToken: session.accessToken,
                refreshToken: session.refreshToken
            )
        }
        // 2. Fallback: rehydrate SDK auth state from KeychainStore tokens (e.g. after reinstall / upgrade)
        if let access = secureStore.getString(forKey: KeychainStore.Key.accessToken),
           let refresh = secureStore.getString(forKey: KeychainStore.Key.refreshToken),
           !access.isEmpty, !refresh.isEmpty,
           let session = try? await supa.auth.setSession(accessToken: access, refreshToken: refresh) {
            try? secureStore.setString(session.accessToken, forKey: KeychainStore.Key.accessToken)
            try? secureStore.setString(session.refreshToken, forKey: KeychainStore.Key.refreshToken)
            try? secureStore.setString(session.user.id.uuidString, forKey: KeychainStore.Key.userId)
            return AuthSessionInfo(
                userId: session.user.id,
                email: session.user.email ?? "",
                accessToken: session.accessToken,
                refreshToken: session.refreshToken
            )
        }
        // 3. Stale/expired session — clear local tokens so launch lands cleanly on Login instead of calling RPC as anon
        secureStore.delete(forKey: KeychainStore.Key.accessToken)
        secureStore.delete(forKey: KeychainStore.Key.refreshToken)
        secureStore.delete(forKey: KeychainStore.Key.deviceSessionId)
        clientLock.lock()
        cachedClient = nil
        cachedClientKey = nil
        clientLock.unlock()
        return nil
    }

    public func signIn(email: String, password: String) async throws -> AuthSessionInfo {
        let supa = try client()
        do {
            let session = try await supa.auth.signIn(email: email, password: password)
            try secureStore.setString(session.accessToken, forKey: KeychainStore.Key.accessToken)
            try secureStore.setString(session.refreshToken, forKey: KeychainStore.Key.refreshToken)
            try secureStore.setString(session.user.id.uuidString, forKey: KeychainStore.Key.userId)
            return AuthSessionInfo(
                userId: session.user.id,
                email: session.user.email ?? email,
                accessToken: session.accessToken,
                refreshToken: session.refreshToken
            )
        } catch {
            throw mapError(error)
        }
    }

    public func sendPasswordReset(email: String) async throws {
        let supa = try client()
        do {
            try await supa.auth.resetPasswordForEmail(email, redirectTo: URL(string: "ustwo://auth-callback"))
        } catch {
            throw mapError(error)
        }
    }

    public func signOut() async {
        if let supa = try? client() {
            try? await supa.auth.signOut()
        }
        secureStore.delete(forKey: KeychainStore.Key.accessToken)
        secureStore.delete(forKey: KeychainStore.Key.refreshToken)
        secureStore.delete(forKey: KeychainStore.Key.deviceSessionId)
        clientLock.lock()
        cachedClient = nil
        cachedClientKey = nil
        clientLock.unlock()
    }

    public func registerOrVerifyDevice(identifier: String, deviceName: String) async throws -> DeviceRegistrationResult {
        struct Payload: Encodable {
            let p_device_identifier: String
            let p_device_name: String
        }
        struct Response: Decodable {
            let status: String
            let device_session_id: UUID?
            let existing_device_name: String?
            let existing_last_seen_at: Date?
        }
        let supa = try client()
        do {
            let res: Response = try await supa
                .rpc("register_or_verify_device", params: Payload(p_device_identifier: identifier, p_device_name: deviceName))
                .execute()
                .value
            if res.status == "active", let sid = res.device_session_id {
                try secureStore.setString(sid.uuidString, forKey: KeychainStore.Key.deviceSessionId)
                return .active(sessionId: sid)
            }
            return .replacementRequired(
                existingDeviceName: res.existing_device_name ?? "iPhone khác",
                lastSeenAt: res.existing_last_seen_at
            )
        } catch {
            throw mapError(error)
        }
    }

    public func replaceDevice(identifier: String, deviceName: String) async throws -> UUID {
        struct Payload: Encodable {
            let p_device_identifier: String
            let p_device_name: String
            let p_confirm: Bool
        }
        struct Response: Decodable {
            let device_session_id: UUID
        }
        let supa = try client()
        do {
            let res: Response = try await supa
                .rpc("replace_device", params: Payload(p_device_identifier: identifier, p_device_name: deviceName, p_confirm: true))
                .execute()
                .value
            try secureStore.setString(res.device_session_id.uuidString, forKey: KeychainStore.Key.deviceSessionId)
            return res.device_session_id
        } catch {
            throw mapError(error)
        }
    }

    public func revokeDevice(sessionId: UUID) async throws {
        let supa = try client()
        do {
            try await supa.rpc("revoke_device", params: ["p_device_session_id": sessionId.uuidString]).execute()
        } catch {
            throw mapError(error)
        }
    }

    public func fetchCoupleSummary() async throws -> CoupleSummary {
        struct CoupleRow: Decodable {
            let id: UUID
            let status: String
            let pair_version: Int
            let relationship_name: String
            let start_date: Date?
            let day_counter_label: String?
            let timezone: String
            let cover_media_id: UUID?
        }
        struct MemberRow: Decodable {
            let couple_id: UUID
            let user_id: UUID
            let confirmed_at: Date?
        }
        struct ProfileRow: Decodable {
            let id: UUID
            let display_name: String
            let avatar_media_id: UUID?
            let birthday: Date?
        }
        let supa = try client()
        guard let uidStr = secureStore.getString(forKey: KeychainStore.Key.userId),
              let uid = UUID(uuidString: uidStr) else {
            throw BackendError.unauthenticated
        }
        do {
            let couples: [CoupleRow] = try await supa.from("couples").select().limit(1).execute().value
            guard let c = couples.first else { throw BackendError.forbidden("Chưa được gán vào cặp đôi.") }
            let members: [MemberRow] = try await supa.from("couple_members").select().eq("couple_id", value: c.id.uuidString).execute().value
            let profiles: [ProfileRow] = try await supa.from("profiles").select("id,display_name,avatar_media_id,birthday").execute().value

            let selfMember = members.first(where: { $0.user_id == uid })
            let partnerMember = members.first(where: { $0.user_id != uid })
            let selfProfile = profiles.first(where: { $0.id == uid })
            let partnerProfile = profiles.first(where: { $0.id == partnerMember?.user_id })

            let localCounterFallback = UserDefaults.standard.string(forKey: "ustwo.counterLabel.\(c.id.uuidString)")
            let resolvedCounterLabel = CoupleCalendarMath.normalizedCounterLabel(c.day_counter_label ?? localCounterFallback)

            return CoupleSummary(
                id: c.id,
                status: c.status,
                pairVersion: c.pair_version,
                relationshipName: c.relationship_name,
                startDate: c.start_date,
                dayCounterLabel: resolvedCounterLabel,
                timezone: c.timezone,
                selfConfirmed: selfMember?.confirmed_at != nil,
                partnerConfirmed: partnerMember?.confirmed_at != nil,
                partnerId: partnerMember?.user_id ?? UUID(),
                partnerDisplayName: partnerProfile?.display_name ?? "Người ấy",
                selfDisplayName: selfProfile?.display_name ?? "Bạn",
                selfAvatarMediaId: selfProfile?.avatar_media_id,
                partnerAvatarMediaId: partnerProfile?.avatar_media_id,
                coverMediaId: c.cover_media_id,
                selfBirthday: selfProfile?.birthday,
                partnerBirthday: partnerProfile?.birthday
            )
        } catch {
            throw mapError(error)
        }
    }

    public func confirmPair(coupleId: UUID, displayName: String, accept: Bool) async throws -> CoupleSummary {
        struct Params: Encodable {
            let p_couple_id: UUID
            let p_display_name: String
            let p_accept: Bool
        }
        let supa = try client()
        do {
            try await supa.rpc("confirm_pair", params: Params(p_couple_id: coupleId, p_display_name: displayName, p_accept: accept)).execute()
            return try await fetchCoupleSummary()
        } catch {
            throw mapError(error)
        }
    }

    public func disconnectPair(coupleId: UUID) async throws {
        struct Params: Encodable { let p_couple_id: UUID; let p_confirm: Bool }
        let supa = try client()
        do {
            try await supa.rpc("disconnect_pair", params: Params(p_couple_id: coupleId, p_confirm: true)).execute()
        } catch {
            throw mapError(error)
        }
    }

    public func updateCoupleInfo(coupleId: UUID, name: String, startDate: Date?, timezone: String, dayCounterLabel: String?) async throws {
        let normalizedLabel = CoupleCalendarMath.normalizedCounterLabel(dayCounterLabel)
        var dateFormatter = DateFormatter()
        dateFormatter.calendar = Calendar(identifier: .gregorian)
        dateFormatter.locale = Locale(identifier: "en_US_POSIX")
        dateFormatter.timeZone = TimeZone(identifier: timezone) ?? .current
        dateFormatter.dateFormat = "yyyy-MM-dd"
        let startDateValue = startDate.map { dateFormatter.string(from: $0) }

        struct FullUpdate: Encodable {
            let relationship_name: String
            let start_date: String?
            let timezone: String
            let day_counter_label: String

            enum CodingKeys: String, CodingKey {
                case relationship_name, start_date, timezone, day_counter_label
            }

            func encode(to encoder: Encoder) throws {
                var c = encoder.container(keyedBy: CodingKeys.self)
                try c.encode(relationship_name, forKey: .relationship_name)
                try c.encode(start_date, forKey: .start_date)
                try c.encode(timezone, forKey: .timezone)
                try c.encode(day_counter_label, forKey: .day_counter_label)
            }
        }
        struct LegacyUpdate: Encodable {
            let relationship_name: String
            let start_date: String?
            let timezone: String

            enum CodingKeys: String, CodingKey {
                case relationship_name, start_date, timezone
            }

            func encode(to encoder: Encoder) throws {
                var c = encoder.container(keyedBy: CodingKeys.self)
                try c.encode(relationship_name, forKey: .relationship_name)
                try c.encode(start_date, forKey: .start_date)
                try c.encode(timezone, forKey: .timezone)
            }
        }
        struct UpdatedCouple: Decodable {
            let id: UUID
            let start_date: Date?
        }

        let supa = try client()
        let updated: UpdatedCouple
        do {
            updated = try await supa.from("couples")
                .update(FullUpdate(relationship_name: name, start_date: startDateValue, timezone: timezone, day_counter_label: normalizedLabel))
                .eq("id", value: coupleId.uuidString)
                .select("id,start_date")
                .single()
                .execute()
                .value
        } catch {
            // Backward compatibility if Supabase migration 000019 has not been pushed yet
            let lower = error.localizedDescription.lowercased()
            if lower.contains("day_counter_label") || lower.contains("column") {
                do {
                    updated = try await supa.from("couples")
                        .update(LegacyUpdate(relationship_name: name, start_date: startDateValue, timezone: timezone))
                        .eq("id", value: coupleId.uuidString)
                        .select("id,start_date")
                        .single()
                        .execute()
                        .value
                } catch {
                    throw mapError(error)
                }
            } else {
                throw mapError(error)
            }
        }

        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: timezone) ?? .current
        let startDateMatches: Bool
        if let startDate, let persistedDate = updated.start_date {
            startDateMatches = calendar.isDate(startDate, inSameDayAs: persistedDate)
        } else {
            startDateMatches = startDate == nil && updated.start_date == nil
        }
        guard updated.id == coupleId, startDateMatches else {
            throw BackendError.serverError("Máy chủ chưa xác nhận ngày bắt đầu đã lưu. Hãy thử lưu lại.")
        }

        UserDefaults.standard.set(normalizedLabel, forKey: "ustwo.counterLabel.\(coupleId.uuidString)")
    }

    public func fetchSharingSettings(coupleId: UUID) async throws -> SharingSettingsDTO {
        struct Row: Decodable {
            let location_mode: String
            let location_precision: String
            let share_battery: Bool
            let share_charging: Bool
            let share_activity: Bool
            let share_last_active: Bool
            let share_read_receipts: Bool
            let allow_widget_photos: Bool
            let notify_preview: Bool
            let quiet_hours_start: String?
            let quiet_hours_end: String?
            let muted_types: [String]?
        }
        let supa = try client()
        guard let uid = secureStore.getString(forKey: KeychainStore.Key.userId) else { throw BackendError.unauthenticated }
        let rows: [Row] = (try? await supa.from("sharing_settings").select().eq("user_id", value: uid).limit(1).execute().value) ?? []
        guard let r = rows.first else { return .privacyDefault }
        return SharingSettingsDTO(
            locationMode: LocationSharingMode(rawValue: r.location_mode) ?? .private,
            locationPrecision: LocationPrecision(rawValue: r.location_precision) ?? .approximate,
            shareBattery: r.share_battery,
            shareCharging: r.share_charging,
            shareActivity: r.share_activity,
            shareLastActive: r.share_last_active,
            shareReadReceipts: r.share_read_receipts,
            allowWidgetPhotos: r.allow_widget_photos,
            notifyPreview: r.notify_preview,
            quietHoursStart: r.quiet_hours_start,
            quietHoursEnd: r.quiet_hours_end,
            mutedTypes: r.muted_types ?? []
        )
    }

    public func updateSharingSettings(coupleId: UUID, settings: SharingSettingsDTO) async throws -> Int64 {
        struct Params: Encodable {
            let p_couple_id: UUID
            let p_mode: String
            let p_precision: String
            let p_share_battery: Bool
            let p_share_charging: Bool
            let p_share_activity: Bool
            let p_share_last_active: Bool
            let p_share_read_receipts: Bool
            let p_allow_widget_photos: Bool
            let p_notify_preview: Bool
        }
        struct Res: Decodable { let grant_version: Int64 }
        let mode = settings.locationMode == .live ? "smart" : settings.locationMode.rawValue
        let supa = try client()
        do {
            let res: Res = try await supa.rpc("update_sharing", params: Params(
                p_couple_id: coupleId,
                p_mode: mode,
                p_precision: settings.locationPrecision.rawValue,
                p_share_battery: settings.shareBattery,
                p_share_charging: settings.shareCharging,
                p_share_activity: settings.shareActivity,
                p_share_last_active: settings.shareLastActive,
                p_share_read_receipts: settings.shareReadReceipts,
                p_allow_widget_photos: settings.allowWidgetPhotos,
                p_notify_preview: settings.notifyPreview
            )).execute().value
            return res.grant_version
        } catch {
            throw mapError(error)
        }
    }

    public func fetchOwnProfileFields() async throws -> [ProfileFieldItem] {
        struct Row: Decodable { let id: UUID; let field_key: String; let field_label: String; let field_value: String; let is_shared: Bool }
        let supa = try client()
        guard let uid = secureStore.getString(forKey: KeychainStore.Key.userId) else { throw BackendError.unauthenticated }
        let rows: [Row] = try await supa.from("profile_fields").select().eq("owner_id", value: uid).order("sort_order").execute().value
        return rows.map { ProfileFieldItem(id: $0.id, fieldKey: $0.field_key, fieldLabel: $0.field_label, fieldValue: $0.field_value, isShared: $0.is_shared) }
    }

    public func upsertProfileField(coupleId: UUID, field: ProfileFieldItem) async throws {
        struct Row: Encodable {
            let id: UUID; let owner_id: UUID; let couple_id: UUID
            let field_key: String; let field_label: String; let field_value: String; let is_shared: Bool
        }
        let supa = try client()
        guard let uidStr = secureStore.getString(forKey: KeychainStore.Key.userId), let uid = UUID(uuidString: uidStr) else {
            throw BackendError.unauthenticated
        }
        try await supa.from("profile_fields").upsert(Row(
            id: field.id, owner_id: uid, couple_id: coupleId,
            field_key: field.fieldKey, field_label: field.fieldLabel, field_value: field.fieldValue, is_shared: field.isShared
        )).execute()
    }

    public func fetchPartnerSharedFields(coupleId: UUID) async throws -> [ProfileFieldItem] {
        struct SharedField: Decodable { let field_key: String; let field_label: String; let field_value: String }
        struct Res: Decodable { let shared_fields: [SharedField] }
        let supa = try client()
        let res: Res = try await supa.rpc("get_partner_profile", params: ["p_couple_id": coupleId.uuidString]).execute().value
        return res.shared_fields.map { ProfileFieldItem(id: UUID(), fieldKey: $0.field_key, fieldLabel: $0.field_label, fieldValue: $0.field_value, isShared: true) }
    }

    public func fetchPrivateNotes() async throws -> [PrivateNoteItem] {
        struct Row: Decodable { let id: UUID; let owner_id: UUID; let title: String; let body: String; let updated_at: Date }
        let supa = try client()
        let rows: [Row] = try await supa.from("private_notes").select().order("updated_at", ascending: false).execute().value
        return rows.map { PrivateNoteItem(id: $0.id, ownerId: $0.owner_id, title: $0.title, body: $0.body, updatedAt: $0.updated_at) }
    }

    public func savePrivateNote(_ note: PrivateNoteItem) async throws {
        struct Row: Encodable { let id: UUID; let owner_id: UUID; let title: String; let body: String }
        let supa = try client()
        try await supa.from("private_notes").upsert(Row(id: note.id, owner_id: note.ownerId, title: note.title, body: note.body)).execute()
    }

    public func deletePrivateNote(id: UUID) async throws {
        let supa = try client()
        try await supa.from("private_notes").delete().eq("id", value: id.uuidString).execute()
    }

    public func fetchViewerOverrides() async throws -> ViewerOverrideItem {
        struct Row: Decodable {
            let partner_nickname: String?; let self_pronoun: String?; let partner_pronoun: String?
            let partner_accent_hex: String?; let home_card_order: [String]?; let hidden_home_cards: [String]?
            let hide_v2_world: Bool?; let custom_partner_avatar_media_id: UUID?
        }
        let supa = try client()
        let rows: [Row] = (try? await supa.from("viewer_overrides").select().limit(1).execute().value) ?? []
        guard let r = rows.first else { return .default }
        return ViewerOverrideItem(
            partnerNickname: r.partner_nickname, selfPronoun: r.self_pronoun, partnerPronoun: r.partner_pronoun,
            partnerAccentHex: r.partner_accent_hex, homeCardOrder: r.home_card_order ?? ViewerOverrideItem.default.homeCardOrder,
            hiddenHomeCards: r.hidden_home_cards ?? [], hideV2World: r.hide_v2_world ?? false,
            customPartnerAvatarMediaId: r.custom_partner_avatar_media_id
        )
    }

    public func saveViewerOverrides(coupleId: UUID, overrides: ViewerOverrideItem) async throws {
        struct Row: Encodable {
            let viewer_id: UUID; let couple_id: UUID; let partner_nickname: String?; let self_pronoun: String?
            let partner_pronoun: String?; let partner_accent_hex: String?; let home_card_order: [String]
            let hidden_home_cards: [String]; let hide_v2_world: Bool; let custom_partner_avatar_media_id: UUID?

            enum CodingKeys: String, CodingKey {
                case viewer_id, couple_id, partner_nickname, self_pronoun, partner_pronoun
                case partner_accent_hex, home_card_order, hidden_home_cards, hide_v2_world, custom_partner_avatar_media_id
            }

            func encode(to encoder: Encoder) throws {
                var c = encoder.container(keyedBy: CodingKeys.self)
                try c.encode(viewer_id, forKey: .viewer_id)
                try c.encode(couple_id, forKey: .couple_id)
                try c.encode(partner_nickname, forKey: .partner_nickname)
                try c.encode(self_pronoun, forKey: .self_pronoun)
                try c.encode(partner_pronoun, forKey: .partner_pronoun)
                try c.encode(partner_accent_hex, forKey: .partner_accent_hex)
                try c.encode(home_card_order, forKey: .home_card_order)
                try c.encode(hidden_home_cards, forKey: .hidden_home_cards)
                try c.encode(hide_v2_world, forKey: .hide_v2_world)
                try c.encode(custom_partner_avatar_media_id, forKey: .custom_partner_avatar_media_id)
            }
        }
        let supa = try client()
        guard let uidStr = secureStore.getString(forKey: KeychainStore.Key.userId), let uid = UUID(uuidString: uidStr) else {
            throw BackendError.unauthenticated
        }
        try await supa.from("viewer_overrides").upsert(Row(
            viewer_id: uid, couple_id: coupleId, partner_nickname: overrides.partnerNickname,
            self_pronoun: overrides.selfPronoun, partner_pronoun: overrides.partnerPronoun,
            partner_accent_hex: overrides.partnerAccentHex, home_card_order: overrides.homeCardOrder,
            hidden_home_cards: overrides.hiddenHomeCards, hide_v2_world: overrides.hideV2World,
            custom_partner_avatar_media_id: overrides.customPartnerAvatarMediaId
        )).execute()
    }

    public func updateOwnStatus(coupleId: UUID, status: PartnerStatusDTO) async throws {
        // Custom Encodable so nil fields (like cleared custom_text / expires_at) explicitly encode as JSON null
        // instead of being omitted by Swift's default encodeIfPresent (which caused deleted notes to persist on upsert!).
        struct Row: Encodable {
            let user_id: UUID
            let couple_id: UUID
            let preset: String
            let custom_text: String?
            let mood_emoji: String?
            let expires_at: Date?
            let battery_level: Int?
            let is_charging: Bool?
            let battery_measured_at: Date?
            let activity_label: String?
            let last_active_at: Date?

            enum CodingKeys: String, CodingKey {
                case user_id, couple_id, preset, custom_text, mood_emoji, expires_at
                case battery_level, is_charging, battery_measured_at, activity_label, last_active_at
            }

            func encode(to encoder: Encoder) throws {
                var c = encoder.container(keyedBy: CodingKeys.self)
                try c.encode(user_id, forKey: .user_id)
                try c.encode(couple_id, forKey: .couple_id)
                try c.encode(preset, forKey: .preset)
                try c.encode(custom_text, forKey: .custom_text)
                try c.encode(mood_emoji, forKey: .mood_emoji)
                try c.encode(expires_at, forKey: .expires_at)
                try c.encode(battery_level, forKey: .battery_level)
                try c.encode(is_charging, forKey: .is_charging)
                try c.encode(battery_measured_at, forKey: .battery_measured_at)
                try c.encode(activity_label, forKey: .activity_label)
                try c.encode(last_active_at, forKey: .last_active_at)
            }
        }
        let supa = try client()
        guard let uidStr = secureStore.getString(forKey: KeychainStore.Key.userId), let uid = UUID(uuidString: uidStr) else {
            throw BackendError.unauthenticated
        }
        try await supa.from("statuses").upsert(Row(
            user_id: uid, couple_id: coupleId, preset: status.preset.rawValue, custom_text: status.customText,
            mood_emoji: status.moodEmoji, expires_at: status.expiresAt, battery_level: status.batteryLevel,
            is_charging: status.isCharging, battery_measured_at: status.batteryMeasuredAt,
            activity_label: status.activityLabel, last_active_at: status.lastActiveAt
        )).execute()
    }

    public func clearOwnStatus(coupleId: UUID) async throws {
        let supa = try client()
        try await supa.rpc("clear_own_status", params: ["p_couple_id": coupleId.uuidString]).execute()
    }

    public func fetchOwnStatus(coupleId: UUID) async throws -> PartnerStatusDTO? {
        struct Row: Decodable {
            let user_id: UUID; let preset: String?; let custom_text: String?; let mood_emoji: String?
            let expires_at: Date?; let battery_level: Int?; let is_charging: Bool?; let battery_measured_at: Date?
            let activity_label: String?; let last_active_at: Date?; let updated_at: Date
        }
        let supa = try client()
        guard let uid = secureStore.getString(forKey: KeychainStore.Key.userId) else { throw BackendError.unauthenticated }
        let rows: [Row] = try await supa.from("statuses").select().eq("couple_id", value: coupleId.uuidString).eq("user_id", value: uid).limit(1).execute().value
        guard let r = rows.first else { return nil }
        return PartnerStatusDTO(
            preset: StatusPreset(rawValue: r.preset ?? "free") ?? .free, customText: r.custom_text, moodEmoji: r.mood_emoji,
            expiresAt: r.expires_at, batteryLevel: r.battery_level, isCharging: r.is_charging,
            batteryMeasuredAt: r.battery_measured_at, activityLabel: r.activity_label,
            lastActiveAt: r.last_active_at, updatedAt: r.updated_at
        )
    }

    public func updateProfileBirthday(_ birthday: Date?) async throws {
        struct Params: Encodable {
            let p_birthday: Date?
            enum CodingKeys: String, CodingKey { case p_birthday }
            func encode(to encoder: Encoder) throws {
                var c = encoder.container(keyedBy: CodingKeys.self)
                try c.encode(p_birthday, forKey: .p_birthday)
            }
        }
        let supa = try client()
        try await supa.rpc("update_profile_birthday", params: Params(p_birthday: birthday)).execute()
    }

    public func fetchPartnerStatus(coupleId: UUID) async throws -> PartnerStatusDTO? {
        struct Row: Decodable {
            let user_id: UUID; let preset: String?; let custom_text: String?; let mood_emoji: String?
            let expires_at: Date?; let battery_level: Int?; let is_charging: Bool?; let battery_measured_at: Date?
            let activity_label: String?; let last_active_at: Date?; let updated_at: Date
        }
        let supa = try client()
        guard let uid = secureStore.getString(forKey: KeychainStore.Key.userId) else { throw BackendError.unauthenticated }
        let rows: [Row] = try await supa.from("statuses").select().eq("couple_id", value: coupleId.uuidString).neq("user_id", value: uid).limit(1).execute().value
        guard let r = rows.first else { return nil }
        return PartnerStatusDTO(
            preset: StatusPreset(rawValue: r.preset ?? "free") ?? .free, customText: r.custom_text, moodEmoji: r.mood_emoji,
            expiresAt: r.expires_at, batteryLevel: r.battery_level, isCharging: r.is_charging,
            batteryMeasuredAt: r.battery_measured_at, activityLabel: r.activity_label,
            lastActiveAt: r.last_active_at, updatedAt: r.updated_at
        )
    }

    public func startLiveLocation(coupleId: UUID, durationMinutes: Int, precision: LocationPrecision) async throws -> (grantVersion: Int64, expiresAt: Date) {
        struct Params: Encodable { let p_couple_id: UUID; let p_duration_minutes: Int; let p_precision: String }
        struct Res: Decodable { let grant_version: Int64; let live_expires_at: Date }
        let supa = try client()
        let res: Res = try await supa.rpc("start_live", params: Params(p_couple_id: coupleId, p_duration_minutes: durationMinutes, p_precision: precision.rawValue)).execute().value
        return (res.grant_version, res.live_expires_at)
    }

    public func stopLocationSharing(coupleId: UUID, revertToPrevious: Bool, minGrantVersion: Int64?) async throws -> Int64 {
        struct Params: Encodable { let p_couple_id: UUID; let p_revert_to_previous: Bool; let p_min_grant_version: Int64? }
        struct Res: Decodable { let grant_version: Int64 }
        let supa = try client()
        let res: Res = try await supa.rpc("stop_sharing", params: Params(p_couple_id: coupleId, p_revert_to_previous: revertToPrevious, p_min_grant_version: minGrantVersion)).execute().value
        return res.grant_version
    }

    public func publishLocation(coupleId: UUID, grantVersion: Int64, lat: Double, lng: Double, accuracy: Double, measuredAt: Date, speed: Double?, heading: Double?, placeLabel: String?) async throws -> Bool {
        struct Params: Encodable {
            let p_couple_id: UUID; let p_grant_version: Int64; let p_latitude: Double; let p_longitude: Double
            let p_accuracy_meters: Double; let p_measured_at: Date; let p_speed_mps: Double?; let p_heading_deg: Double?; let p_place_label: String?
        }
        struct Res: Decodable {
            let accepted: Bool
            let reason: String?
            let current_grant_version: Int64?
        }
        let supa = try client()
        let res: Res = try await supa.rpc("publish_location", params: Params(
            p_couple_id: coupleId, p_grant_version: grantVersion, p_latitude: lat, p_longitude: lng,
            p_accuracy_meters: accuracy, p_measured_at: measuredAt, p_speed_mps: speed, p_heading_deg: heading, p_place_label: placeLabel
        )).execute().value
        if !res.accepted, res.reason == "STALE_GRANT_VERSION", let currentVersion = res.current_grant_version, currentVersion > grantVersion {
            let retry: Res = try await supa.rpc("publish_location", params: Params(
                p_couple_id: coupleId, p_grant_version: currentVersion, p_latitude: lat, p_longitude: lng,
                p_accuracy_meters: accuracy, p_measured_at: measuredAt, p_speed_mps: speed, p_heading_deg: heading, p_place_label: placeLabel
            )).execute().value
            return retry.accepted
        }
        return res.accepted
    }

    public func readPartnerLocation(coupleId: UUID) async throws -> PartnerLocationDTO {
        struct Res: Decodable {
            let shared: Bool; let has_fix: Bool?; let mode: String?; let precision_level: String?
            let latitude: Double?; let longitude: Double?; let accuracy_meters: Double?
            let speed_mps: Double?; let heading_deg: Double?; let place_label: String?
            let measured_at: Date?; let received_at: Date?; let expires_at: Date?; let live_expires_at: Date?
            let matched_place_name: String?
        }
        let supa = try client()
        let r: Res = try await supa.rpc("read_partner_location", params: ["p_couple_id": coupleId.uuidString]).execute().value
        return PartnerLocationDTO(
            shared: r.shared, hasFix: r.has_fix ?? false, mode: LocationSharingMode(rawValue: r.mode ?? "private") ?? .private,
            precisionLevel: r.precision_level.flatMap(LocationPrecision.init(rawValue:)),
            latitude: r.latitude, longitude: r.longitude, accuracyMeters: r.accuracy_meters,
            speedMps: r.speed_mps, headingDeg: r.heading_deg, placeLabel: r.place_label,
            measuredAt: r.measured_at, receivedAt: r.received_at, expiresAt: r.expires_at, liveExpiresAt: r.live_expires_at,
            matchedPlaceName: r.matched_place_name
        )
    }

    public func reserveAndUploadMedia(coupleId: UUID, kind: String, mimeType: String, data: Data, thumbnailData: Data?, durationSeconds: Double?, isOneTime: Bool, unlockAt: Date?) async throws -> UUID {
        struct Params: Encodable {
            let p_couple_id: UUID; let p_media_kind: String; let p_mime_type: String
            let p_byte_size: Int64; let p_duration_seconds: Double?; let p_is_one_time: Bool; let p_unlock_at: Date?
        }
        struct Res: Decodable { let media_id: UUID; let storage_path: String; let thumbnail_path: String? }
        let supa = try client()
        let res: Res = try await supa.rpc("reserve_media", params: Params(
            p_couple_id: coupleId, p_media_kind: kind, p_mime_type: mimeType,
            p_byte_size: Int64(data.count), p_duration_seconds: durationSeconds, p_is_one_time: isOneTime, p_unlock_at: unlockAt
        )).execute().value

        try await supa.storage.from("ustwo-media").upload(res.storage_path, data: data, options: FileOptions(contentType: mimeType, upsert: false))
        if let thumbPath = res.thumbnail_path, let thumb = thumbnailData {
            try await supa.storage.from("ustwo-media").upload(thumbPath, data: thumb, options: FileOptions(contentType: "image/jpeg", upsert: false))
        }
        return res.media_id
    }

    public func fetchMediaData(mediaId: UUID) async throws -> Data {
        struct MediaRow: Decodable { let storage_path: String; let is_one_time: Bool }
        let supa = try client()
        let rows: [MediaRow] = try await supa.from("media").select("storage_path,is_one_time").eq("id", value: mediaId.uuidString).limit(1).execute().value
        guard let row = rows.first else { throw BackendError.forbidden("Nội dung không còn khả dụng.") }
        guard !row.is_one_time else { throw BackendError.forbidden("Nội dung chỉ xem 1 lần phải mở bằng xác nhận riêng.") }
        // This loader is for display/export assets. A missing main asset must not silently
        // return a small poster and contaminate the full-resolution cache.
        guard !row.storage_path.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw BackendError.forbidden("Tệp ảnh hoặc video gốc không còn khả dụng.")
        }
        return try await supa.storage.from("ustwo-media").download(path: row.storage_path)
    }

    public func fetchMediaThumbnailData(mediaId: UUID) async throws -> Data {
        struct MediaRow: Decodable { let storage_path: String; let thumbnail_path: String?; let is_one_time: Bool }
        let supa = try client()
        let rows: [MediaRow] = try await supa.from("media")
            .select("storage_path,thumbnail_path,is_one_time")
            .eq("id", value: mediaId.uuidString)
            .limit(1).execute().value
        guard let row = rows.first else { throw BackendError.forbidden("Nội dung không còn khả dụng.") }
        guard !row.is_one_time else { throw BackendError.forbidden("Nội dung chỉ xem 1 lần phải mở bằng xác nhận riêng.") }
        let path = row.thumbnail_path.flatMap { $0.isEmpty ? nil : $0 } ?? row.storage_path
        return try await supa.storage.from("ustwo-media").download(path: path)
    }

    public func openOneTimeMedia(messageId: UUID) async throws -> Data {
        struct MsgRow: Decodable { let media_id: UUID? }
        struct AccessRes: Decodable { let signed_url: String }
        let supa = try client()
        let rows: [MsgRow] = try await supa.from("messages")
            .select("media_id")
            .eq("id", value: messageId.uuidString)
            .limit(1)
            .execute()
            .value
        guard let mediaId = rows.first?.media_id else {
            throw BackendError.forbidden("Không tìm thấy nội dung chỉ xem 1 lần.")
        }

        let effective = config.applyingRuntimeOverride(from: secureStore)
        guard let baseURL = effective.supabaseURL else {
            throw BackendError.notConfigured
        }
        let accessToken = (try? await supa.auth.session.accessToken)
            ?? secureStore.getString(forKey: KeychainStore.Key.accessToken)
            ?? ""
        let deviceSessionId = secureStore.getString(forKey: KeychainStore.Key.deviceSessionId) ?? ""
        guard !accessToken.isEmpty, !deviceSessionId.isEmpty else {
            throw BackendError.unauthenticated
        }

        var req = URLRequest(url: baseURL.appendingPathComponent("functions/v1/media-access"))
        req.httpMethod = "POST"
        req.timeoutInterval = 20
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue("Bearer \(accessToken)", forHTTPHeaderField: "Authorization")
        req.setValue(effective.supabasePublishableKey, forHTTPHeaderField: "apikey")
        req.setValue(deviceSessionId, forHTTPHeaderField: "x-ustwo-device-session")
        req.httpBody = try JSONSerialization.data(withJSONObject: [
            "media_id": mediaId.uuidString,
            "variant": "original"
        ])

        let (data, resp) = try await URLSession.shared.data(for: req)
        guard let http = resp as? HTTPURLResponse else {
            throw BackendError.networkUnavailable
        }
        guard http.statusCode == 200 else {
            let msg = (try? JSONSerialization.jsonObject(with: data) as? [String: Any])?["error"] as? String
            throw BackendError.forbidden(msg ?? "Nội dung chỉ xem 1 lần đã được mở hoặc không còn khả dụng.")
        }

        let contentType = (http.value(forHTTPHeaderField: "Content-Type") ?? "").lowercased()
        if contentType.contains("application/json") {
            let res = try JSONDecoder().decode(AccessRes.self, from: data)
            guard let url = URL(string: res.signed_url) else {
                throw BackendError.serverError("Liên kết media không hợp lệ.")
            }
            let (imgData, _) = try await URLSession.shared.data(from: url)
            return imgData
        }
        // Recipient one-time stream returns raw image bytes directly
        return data
    }

    private func triggerNotificationDispatch() {
        let effective = config.applyingRuntimeOverride(from: secureStore)
        guard effective.isConfigured, let baseURL = effective.supabaseURL,
              let token = secureStore.getString(forKey: KeychainStore.Key.accessToken), !token.isEmpty else {
            return
        }
        let endpoint = baseURL.appendingPathComponent("functions/v1/dispatch-notifications")
        let apiKey = effective.supabasePublishableKey
        Task.detached(priority: .utility) {
            var req = URLRequest(url: endpoint)
            req.httpMethod = "POST"
            req.timeoutInterval = 8
            req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
            if !apiKey.isEmpty {
                req.setValue(apiKey, forHTTPHeaderField: "apikey")
            }
            _ = try? await URLSession.shared.data(for: req)
        }
    }

    public func finalizeMoment(coupleId: UUID, clientMomentId: String, mediaId: UUID, caption: String?, allowWidget: Bool) async throws -> (momentId: UUID, messageId: UUID?) {
        struct Params: Encodable { let p_couple_id: UUID; let p_client_moment_id: String; let p_media_id: UUID; let p_caption: String?; let p_allow_widget: Bool }
        struct Res: Decodable { let moment_id: UUID; let message_id: UUID? }
        let supa = try client()
        let res: Res = try await supa.rpc("finalize_moment", params: Params(
            p_couple_id: coupleId, p_client_moment_id: clientMomentId, p_media_id: mediaId, p_caption: caption, p_allow_widget: allowWidget
        )).execute().value
        triggerNotificationDispatch()
        return (res.moment_id, res.message_id)
    }

    public func fetchMoments(coupleId: UUID, limit: Int) async throws -> [MomentItem] {
        struct MediaMeta: Decodable { let media_kind: String; let duration_seconds: Double? }
        struct Row: Decodable {
            let id: UUID; let couple_id: UUID; let sender_id: UUID; let media_id: UUID
            let caption: String?; let allow_widget: Bool; let recalled_at: Date?; let created_at: Date
            let media: MediaMeta?
        }
        let supa = try client()
        let rows: [Row] = try await supa.from("moments")
            .select("id,couple_id,sender_id,media_id,caption,allow_widget,recalled_at,created_at,media(media_kind,duration_seconds)")
            .eq("couple_id", value: coupleId.uuidString)
            .order("created_at", ascending: false)
            .limit(limit).execute().value
        return rows.map {
            MomentItem(id: $0.id, coupleId: $0.couple_id, senderId: $0.sender_id, mediaId: $0.media_id,
                       mediaKind: $0.media?.media_kind, durationSeconds: $0.media?.duration_seconds,
                       caption: $0.caption, allowWidget: $0.allow_widget, recalledAt: $0.recalled_at, createdAt: $0.created_at)
        }
    }

    public func fetchPartnerMomentsPage(coupleId: UUID, beforeCreatedAt: Date?, beforeId: UUID?, limit: Int) async throws -> MomentPageResult {
        struct Params: Encodable {
            let p_couple_id: UUID
            let p_before_created_at: Date?
            let p_before_id: UUID?
            let p_limit: Int
        }
        struct Row: Decodable {
            let id: UUID; let couple_id: UUID; let sender_id: UUID; let media_id: UUID
            let caption: String?; let allow_widget: Bool; let recalled_at: Date?; let created_at: Date
            let is_seen: Bool?
            let media_kind: String?
            let duration_seconds: Double?
        }
        let supa = try client()
        let rows: [Row] = try await supa.rpc(
            "fetch_partner_moments_page",
            params: Params(p_couple_id: coupleId, p_before_created_at: beforeCreatedAt, p_before_id: beforeId, p_limit: limit + 1)
        ).execute().value
        let hasMore = rows.count > limit
        let trimmed = Array(rows.prefix(limit)).map {
            MomentItem(
                id: $0.id, coupleId: $0.couple_id, senderId: $0.sender_id, mediaId: $0.media_id,
                mediaKind: $0.media_kind, durationSeconds: $0.duration_seconds,
                caption: $0.caption, allowWidget: $0.allow_widget, recalledAt: $0.recalled_at,
                createdAt: $0.created_at, isSeenByViewer: $0.is_seen
            )
        }
        let unseenTotal = (try? await fetchUnseenPartnerMomentsCount(coupleId: coupleId))
            ?? trimmed.filter { $0.isSeenByViewer != true }.count
        return MomentPageResult(items: trimmed, hasMore: hasMore, unseenTotalCount: unseenTotal)
    }

    public func fetchPartnerMomentSummary(coupleId: UUID) async throws -> PartnerMomentSummary {
        struct Row: Decodable {
            let total_count: Int
            let photo_count: Int
            let video_count: Int
        }
        let supa = try client()
        let rows: [Row] = try await supa.rpc(
            "fetch_partner_moment_summary",
            params: ["p_couple_id": coupleId.uuidString]
        ).execute().value
        let row = rows.first
        return PartnerMomentSummary(
            totalCount: row?.total_count ?? 0,
            photoCount: row?.photo_count ?? 0,
            videoCount: row?.video_count ?? 0
        )
    }

    public func fetchOwnMomentsPage(coupleId: UUID, senderId: UUID, beforeCreatedAt: Date?, beforeId: UUID?, limit: Int) async throws -> MomentPageResult {
        struct Params: Encodable {
            let p_couple_id: UUID
            let p_sender_id: UUID
            let p_before_created_at: Date?
            let p_before_id: UUID?
            let p_limit: Int
        }
        struct Row: Decodable {
            let id: UUID; let couple_id: UUID; let sender_id: UUID; let media_id: UUID
            let caption: String?; let allow_widget: Bool; let recalled_at: Date?; let created_at: Date
            let media_kind: String?; let duration_seconds: Double?
        }
        let supa = try client()
        let rows: [Row] = try await supa.rpc(
            "fetch_own_moments_page",
            params: Params(p_couple_id: coupleId, p_sender_id: senderId, p_before_created_at: beforeCreatedAt, p_before_id: beforeId, p_limit: limit + 1)
        ).execute().value
        let hasMore = rows.count > limit
        let items = Array(rows.prefix(limit)).map {
            MomentItem(
                id: $0.id, coupleId: $0.couple_id, senderId: $0.sender_id, mediaId: $0.media_id,
                mediaKind: $0.media_kind, durationSeconds: $0.duration_seconds,
                caption: $0.caption, allowWidget: $0.allow_widget, recalledAt: $0.recalled_at, createdAt: $0.created_at
            )
        }
        return MomentPageResult(items: items, hasMore: hasMore, unseenTotalCount: 0)
    }

    public func fetchMomentById(coupleId: UUID, momentId: UUID) async throws -> MomentItem? {
        struct MediaMeta: Decodable { let media_kind: String; let duration_seconds: Double? }
        struct Row: Decodable {
            let id: UUID; let couple_id: UUID; let sender_id: UUID; let media_id: UUID
            let caption: String?; let allow_widget: Bool; let recalled_at: Date?; let created_at: Date
            let media: MediaMeta?
        }
        let supa = try client()
        let rows: [Row] = try await supa.from("moments")
            .select("id,couple_id,sender_id,media_id,caption,allow_widget,recalled_at,created_at,media(media_kind,duration_seconds)")
            .eq("couple_id", value: coupleId.uuidString)
            .eq("id", value: momentId.uuidString)
            .limit(1).execute().value
        guard let r = rows.first, r.recalled_at == nil else { return nil }
        return MomentItem(id: r.id, coupleId: r.couple_id, senderId: r.sender_id, mediaId: r.media_id,
                          mediaKind: r.media?.media_kind, durationSeconds: r.media?.duration_seconds,
                          caption: r.caption, allowWidget: r.allow_widget, recalledAt: r.recalled_at, createdAt: r.created_at)
    }

    public func markMomentSeen(coupleId: UUID, momentId: UUID) async throws {
        struct Params: Encodable { let p_couple_id: UUID; let p_moment_id: UUID }
        let supa = try client()
        try await supa.rpc("mark_moment_seen", params: Params(p_couple_id: coupleId, p_moment_id: momentId)).execute()
    }

    public func fetchUnseenPartnerMomentsCount(coupleId: UUID) async throws -> Int {
        let supa = try client()
        let count: Int = try await supa.rpc("fetch_unseen_partner_moments_count", params: ["p_couple_id": coupleId.uuidString]).execute().value
        return count
    }

    public func deleteMoment(momentId: UUID) async throws {
        let supa = try client()
        try await supa.rpc("delete_own_moment", params: ["p_moment_id": momentId.uuidString]).execute()
    }

    public func reactToMoment(coupleId: UUID, momentId: UUID, emoji: String) async throws {
        struct Params: Encodable { let p_couple_id: UUID; let p_moment_id: UUID; let p_emoji: String }
        let supa = try client()
        try await supa.rpc("react_to_moment", params: Params(p_couple_id: coupleId, p_moment_id: momentId, p_emoji: emoji)).execute()
    }

    public func fetchMomentReactions(coupleId: UUID) async throws -> [UUID: [UUID: String]] {
        struct Row: Decodable { let moment_id: UUID; let user_id: UUID; let emoji: String }
        let supa = try client()
        let rows: [Row] = (try? await supa.from("moment_reactions")
            .select("moment_id,user_id,emoji")
            .eq("couple_id", value: coupleId.uuidString)
            .execute().value) ?? []
        var grouped: [UUID: [UUID: String]] = [:]
        for r in rows {
            grouped[r.moment_id, default: [:]][r.user_id] = r.emoji
        }
        return grouped
    }

    public func findMessageId(forMomentId momentId: UUID, coupleId: UUID) async throws -> UUID? {
        struct Params: Encodable { let p_couple_id: UUID; let p_moment_id: UUID }
        let supa = try client()
        let res: UUID? = try await supa.rpc("find_message_by_moment", params: Params(p_couple_id: coupleId, p_moment_id: momentId)).execute().value
        return res
    }

    public func updateProfileAvatar(mediaId: UUID?) async throws {
        struct Params: Encodable {
            let p_media_id: UUID?
            enum CodingKeys: String, CodingKey { case p_media_id }
            func encode(to encoder: Encoder) throws {
                var c = encoder.container(keyedBy: CodingKeys.self)
                try c.encode(p_media_id, forKey: .p_media_id)
            }
        }
        let supa = try client()
        try await supa.rpc("update_profile_avatar", params: Params(p_media_id: mediaId)).execute()
    }

    public func updateCoupleCover(coupleId: UUID, mediaId: UUID?) async throws {
        struct Params: Encodable {
            let p_couple_id: UUID
            let p_media_id: UUID?
            enum CodingKeys: String, CodingKey { case p_couple_id, p_media_id }
            func encode(to encoder: Encoder) throws {
                var c = encoder.container(keyedBy: CodingKeys.self)
                try c.encode(p_couple_id, forKey: .p_couple_id)
                try c.encode(p_media_id, forKey: .p_media_id)
            }
        }
        let supa = try client()
        try await supa.rpc("update_couple_cover", params: Params(p_couple_id: coupleId, p_media_id: mediaId)).execute()
    }

    public func fetchMessages(coupleId: UUID, afterSeq: Int64, limit: Int) async throws -> [ChatMessageItem] {
        struct Row: Decodable {
            let id: UUID; let seq: Int64; let client_message_id: String; let couple_id: UUID; let sender_id: UUID
            let kind: String; let body: String?; let media_id: UUID?; let moment_id: UUID?; let reply_to_message_id: UUID?
            let sticker_key: String?; let is_pinned: Bool; let is_one_time: Bool; let disappear_after_seconds: Int?
            let expires_at: Date?; let scheduled_for: Date?; let edited_at: Date?; let recalled_at: Date?; let created_at: Date
        }
        struct ReactionRow: Decodable {
            let message_id: UUID; let user_id: UUID; let emoji: String
        }
        let supa = try client()
        let rows: [Row]
        if afterSeq == 0 {
            let latestDesc: [Row] = try await supa.from("messages").select()
                .eq("couple_id", value: coupleId.uuidString)
                .order("seq", ascending: false)
                .limit(limit)
                .execute().value
            rows = latestDesc.reversed()
        } else {
            rows = try await supa.from("messages").select()
                .eq("couple_id", value: coupleId.uuidString)
                .gt("seq", value: Int(afterSeq))
                .order("seq", ascending: true)
                .limit(limit)
                .execute().value
        }

        let reactionRows: [ReactionRow] = (try? await supa.from("message_reactions")
            .select("message_id,user_id,emoji")
            .eq("couple_id", value: coupleId.uuidString)
            .execute().value) ?? []
        var reactionsByMsg: [UUID: [UUID: String]] = [:]
        for r in reactionRows {
            reactionsByMsg[r.message_id, default: [:]][r.user_id] = r.emoji
        }

        return rows.map {
            ChatMessageItem(
                id: $0.id, seq: $0.seq, clientMessageId: $0.client_message_id, coupleId: $0.couple_id,
                senderId: $0.sender_id, kind: $0.kind, body: $0.body, mediaId: $0.media_id, momentId: $0.moment_id,
                replyToMessageId: $0.reply_to_message_id, stickerKey: $0.sticker_key, isPinned: $0.is_pinned,
                isFavorite: false, isOneTime: $0.is_one_time, disappearAfterSeconds: $0.disappear_after_seconds,
                expiresAt: $0.expires_at, scheduledFor: $0.scheduled_for, editedAt: $0.edited_at,
                recalledAt: $0.recalled_at, reactions: reactionsByMsg[$0.id] ?? [:], deliveryState: .sent, createdAt: $0.created_at
            )
        }
    }

    public func sendMessage(coupleId: UUID, clientMessageId: String, kind: String, body: String?, mediaId: UUID?, replyTo: UUID?, stickerKey: String?, isOneTime: Bool, disappearSeconds: Int?, scheduledFor: Date?) async throws -> ChatMessageItem {
        struct Params: Encodable {
            let p_couple_id: UUID; let p_client_message_id: String; let p_kind: String; let p_body: String?
            let p_media_id: UUID?; let p_reply_to_message_id: UUID?; let p_sticker_key: String?
            let p_is_one_time: Bool; let p_disappear_after_seconds: Int?; let p_scheduled_for: Date?
        }
        struct Res: Decodable { let message_id: UUID; let seq: Int64; let created_at: Date }
        let supa = try client()
        guard let uidStr = secureStore.getString(forKey: KeychainStore.Key.userId), let uid = UUID(uuidString: uidStr) else {
            throw BackendError.unauthenticated
        }
        let res: Res = try await supa.rpc("send_message", params: Params(
            p_couple_id: coupleId, p_client_message_id: clientMessageId, p_kind: kind, p_body: body,
            p_media_id: mediaId, p_reply_to_message_id: replyTo, p_sticker_key: stickerKey,
            p_is_one_time: isOneTime, p_disappear_after_seconds: disappearSeconds, p_scheduled_for: scheduledFor
        )).execute().value
        if scheduledFor == nil {
            triggerNotificationDispatch()
        }
        return ChatMessageItem(
            id: res.message_id, seq: res.seq, clientMessageId: clientMessageId, coupleId: coupleId, senderId: uid,
            kind: kind, body: body, mediaId: mediaId, momentId: nil, replyToMessageId: replyTo,
            stickerKey: stickerKey, isPinned: false, isFavorite: false, isOneTime: isOneTime,
            disappearAfterSeconds: disappearSeconds, expiresAt: nil, scheduledFor: scheduledFor,
            editedAt: nil, recalledAt: nil, reactions: [:], deliveryState: .sent, createdAt: res.created_at
        )
    }

    public func markMessageReceived(messageId: UUID) async throws {
        let supa = try client()
        try await supa.rpc("mark_received", params: ["p_message_id": messageId.uuidString]).execute()
    }

    public func markMessageRead(messageId: UUID) async throws {
        let supa = try client()
        try await supa.rpc("mark_read", params: ["p_message_id": messageId.uuidString]).execute()
    }

    public func togglePinMessage(messageId: UUID, isPinned: Bool) async throws {
        struct Params: Encodable { let p_message_id: UUID; let p_is_pinned: Bool }
        let supa = try client()
        try await supa.rpc("toggle_pin_message", params: Params(p_message_id: messageId, p_is_pinned: isPinned)).execute()
    }

    public func recallMessage(messageId: UUID) async throws {
        let supa = try client()
        try await supa.rpc("recall_message", params: ["p_message_id": messageId.uuidString]).execute()
    }

    public func reactToMessage(coupleId: UUID, messageId: UUID, emoji: String) async throws {
        struct Row: Encodable { let message_id: UUID; let user_id: UUID; let couple_id: UUID; let emoji: String }
        let supa = try client()
        guard let uidStr = secureStore.getString(forKey: KeychainStore.Key.userId), let uid = UUID(uuidString: uidStr) else {
            throw BackendError.unauthenticated
        }
        try await supa.from("message_reactions").upsert(Row(message_id: messageId, user_id: uid, couple_id: coupleId, emoji: emoji)).execute()
    }

    public func registerPushToken(deviceSessionId: UUID, environment: String, token: String) async throws {
        struct Row: Encodable { let user_id: UUID; let device_session_id: UUID; let environment: String; let token: String; let is_active: Bool }
        let supa = try client()
        guard let uidStr = secureStore.getString(forKey: KeychainStore.Key.userId), let uid = UUID(uuidString: uidStr) else {
            throw BackendError.unauthenticated
        }
        try await supa.from("push_tokens").upsert(Row(user_id: uid, device_session_id: deviceSessionId, environment: environment, token: token, is_active: true)).execute()
    }

    public func sendTouch(coupleId: UUID, clientEventId: String, kind: String, note: String?) async throws -> (matched: Bool, todayMissCount: Int) {
        struct Params: Encodable { let p_couple_id: UUID; let p_client_event_id: String; let p_kind: String; let p_note: String? }
        struct Res: Decodable { let matched: Bool; let today_miss_count: Int? }
        let supa = try client()
        let res: Res = try await supa.rpc("send_touch", params: Params(p_couple_id: coupleId, p_client_event_id: clientEventId, p_kind: kind, p_note: note)).execute().value
        triggerNotificationDispatch()
        return (res.matched, res.today_miss_count ?? 1)
    }

    public func fetchRecentTouches(coupleId: UUID, limit: Int) async throws -> [TouchEventItem] {
        struct Row: Decodable {
            let id: UUID
            let sender_id: UUID
            let kind: String
            let note: String?
            let matched_with_id: UUID?
            let created_at: Date
        }
        let supa = try client()
        let rows: [Row] = try await supa.from("touch_events")
            .select("id, sender_id, kind, note, matched_with_id, created_at")
            .eq("couple_id", value: coupleId.uuidString)
            .order("created_at", ascending: false)
            .limit(limit)
            .execute()
            .value
        return rows.map {
            TouchEventItem(
                id: $0.id,
                senderId: $0.sender_id,
                kind: $0.kind,
                note: $0.note,
                matchedWithId: $0.matched_with_id,
                createdAt: $0.created_at
            )
        }
    }

    public func syncSimultaneousTouch(coupleId: UUID, holding: Bool) async throws -> TouchPresenceDTO {
        struct Params: Encodable { let p_couple_id: UUID; let p_holding: Bool; let p_ttl_seconds: Int }
        struct Res: Decodable { let partner_holding: Bool; let matched: Bool; let updated_at: Date? }
        let supa = try client()
        let res: Res = try await supa.rpc(
            "set_touch_presence",
            params: Params(p_couple_id: coupleId, p_holding: holding, p_ttl_seconds: 15)
        ).execute().value
        return TouchPresenceDTO(partnerHolding: res.partner_holding, matched: res.matched, updatedAt: res.updated_at ?? Date())
    }

    public func submitDrawingStroke(sessionId: UUID, stroke: DrawingStrokeItem) async throws -> Int64 {
        struct Params: Encodable { let p_session_id: UUID; let p_client_stroke_id: String; let p_color_hex: String; let p_line_width: Double; let p_points: [NormalizedPoint] }
        struct Res: Decodable { let seq: Int64 }
        let supa = try client()
        let res: Res = try await supa.rpc("submit_stroke", params: Params(
            p_session_id: sessionId, p_client_stroke_id: stroke.clientStrokeId,
            p_color_hex: stroke.colorHex, p_line_width: stroke.lineWidth, p_points: stroke.points
        )).execute().value
        return res.seq
    }

    public func undoDrawingStroke(strokeId: UUID) async throws {
        let supa = try client()
        try await supa.rpc("undo_stroke", params: ["p_stroke_id": strokeId.uuidString]).execute()
    }

    public func fetchDrawingStrokes(sessionId: UUID) async throws -> [DrawingStrokeItem] {
        struct Row: Decodable { let id: UUID; let seq: Int64; let client_stroke_id: String; let author_id: UUID; let color_hex: String; let line_width: Double; let points: [NormalizedPoint]; let undone_at: Date? }
        let supa = try client()
        let rows: [Row] = try await supa.from("drawing_strokes").select().eq("session_id", value: sessionId.uuidString).order("seq").execute().value
        return rows.map { DrawingStrokeItem(id: $0.id, seq: $0.seq, clientStrokeId: $0.client_stroke_id, authorId: $0.author_id, colorHex: $0.color_hex, lineWidth: $0.line_width, points: $0.points, undoneAt: $0.undone_at) }
    }

    public func fetchJournal(coupleId: UUID) async throws -> [JournalEntryItem] {
        struct Row: Decodable { let id: UUID; let author_id: UUID; let title: String; let entry_date: Date; let body: String; let media_id: UUID?; let place_name: String?; let is_reference: Bool }
        let supa = try client()
        let rows: [Row] = try await supa.from("journal_entries").select().eq("couple_id", value: coupleId.uuidString).order("entry_date", ascending: false).execute().value
        return rows.map { JournalEntryItem(id: $0.id, authorId: $0.author_id, title: $0.title, entryDate: $0.entry_date, body: $0.body, mediaId: $0.media_id, placeName: $0.place_name, isReference: $0.is_reference) }
    }

    public func saveJournalEntry(coupleId: UUID, entry: JournalEntryItem) async throws {
        struct Row: Encodable { let id: UUID; let couple_id: UUID; let author_id: UUID; let title: String; let entry_date: Date; let body: String; let media_id: UUID?; let place_name: String?; let is_reference: Bool }
        let supa = try client()
        try await supa.from("journal_entries").upsert(Row(
            id: entry.id, couple_id: coupleId, author_id: entry.authorId, title: entry.title,
            entry_date: entry.entryDate, body: entry.body, media_id: entry.mediaId,
            place_name: entry.placeName, is_reference: entry.isReference
        )).execute()
    }

    public func deleteJournalEntry(id: UUID) async throws {
        let supa = try client()
        try await supa.from("journal_entries").delete().eq("id", value: id.uuidString).execute()
    }

    public func fetchMemoryPins(coupleId: UUID) async throws -> [MemoryPinItem] {
        struct Row: Decodable {
            let id: UUID; let title: String; let note: String?; let status: String
            let latitude: Double; let longitude: Double; let visited_date: Date?; let media_id: UUID?
        }
        let supa = try client()
        let rows: [Row] = try await supa.from("memory_pins").select().eq("couple_id", value: coupleId.uuidString).order("created_at", ascending: false).execute().value
        return rows.map {
            MemoryPinItem(
                id: $0.id, title: $0.title, note: $0.note, status: $0.status,
                latitude: $0.latitude, longitude: $0.longitude, visitedDate: $0.visited_date, mediaId: $0.media_id
            )
        }
    }

    public func addMemoryPin(coupleId: UUID, pin: MemoryPinItem) async throws {
        struct Row: Encodable {
            let id: UUID; let couple_id: UUID; let created_by: UUID; let title: String; let note: String?
            let status: String; let latitude: Double; let longitude: Double; let visited_date: Date?; let media_id: UUID?
        }
        let supa = try client()
        guard let uidStr = secureStore.getString(forKey: KeychainStore.Key.userId), let uid = UUID(uuidString: uidStr) else { throw BackendError.unauthenticated }
        try await supa.from("memory_pins").upsert(Row(
            id: pin.id, couple_id: coupleId, created_by: uid, title: pin.title, note: pin.note,
            status: pin.status, latitude: pin.latitude, longitude: pin.longitude,
            visited_date: pin.visitedDate, media_id: pin.mediaId
        )).execute()
    }

    public func updateMemoryPinMedia(pinId: UUID, mediaId: UUID?) async throws {
        struct Params: Encodable {
            let p_pin_id: UUID
            let p_media_id: UUID?
            enum CodingKeys: String, CodingKey { case p_pin_id, p_media_id }
            func encode(to encoder: Encoder) throws {
                var c = encoder.container(keyedBy: CodingKeys.self)
                try c.encode(p_pin_id, forKey: .p_pin_id)
                try c.encode(p_media_id, forKey: .p_media_id)
            }
        }
        let supa = try client()
        try await supa.rpc("update_memory_pin_media", params: Params(p_pin_id: pinId, p_media_id: mediaId)).execute()
    }

    public func deleteMemoryPin(id: UUID) async throws {
        let supa = try client()
        try await supa.from("memory_pins").delete().eq("id", value: id.uuidString).execute()
    }

    public func fetchLetters(coupleId: UUID) async throws -> [LetterItem] {
        struct Row: Decodable {
            let id: UUID; let sender_id: UUID; let recipient_id: UUID; let letter_type: String; let status: String
            let title: String; let open_when_prompt: String?; let body: String; let unlock_at: Date?; let display_timezone: String
            let require_biometric: Bool; let is_one_time: Bool; let opened_at: Date?; let voucher_redeemed_at: Date?; let created_at: Date
        }
        let supa = try client()
        let rows: [Row] = try await supa.from("letters").select().eq("couple_id", value: coupleId.uuidString).order("created_at", ascending: false).execute().value
        return rows.map {
            LetterItem(
                id: $0.id, senderId: $0.sender_id, recipientId: $0.recipient_id, letterType: $0.letter_type,
                status: $0.status, title: $0.title, openWhenPrompt: $0.open_when_prompt, body: $0.body,
                unlockAt: $0.unlock_at, displayTimezone: $0.display_timezone, requireBiometric: $0.require_biometric,
                isOneTime: $0.is_one_time, openedAt: $0.opened_at, voucherRedeemedAt: $0.voucher_redeemed_at, createdAt: $0.created_at
            )
        }
    }

    public func scheduleLetter(coupleId: UUID, letter: LetterItem, saveAsDraft: Bool) async throws -> UUID {
        struct Params: Encodable {
            let p_couple_id: UUID; let p_letter_type: String; let p_title: String; let p_body: String
            let p_unlock_at: Date?; let p_display_timezone: String; let p_open_when_prompt: String?
            let p_require_biometric: Bool; let p_is_one_time: Bool; let p_save_as_draft: Bool
        }
        struct Res: Decodable { let letter_id: UUID }
        let supa = try client()
        let res: Res = try await supa.rpc("schedule_letter", params: Params(
            p_couple_id: coupleId, p_letter_type: letter.letterType, p_title: letter.title, p_body: letter.body,
            p_unlock_at: letter.unlockAt, p_display_timezone: letter.displayTimezone, p_open_when_prompt: letter.openWhenPrompt,
            p_require_biometric: letter.requireBiometric, p_is_one_time: letter.isOneTime, p_save_as_draft: saveAsDraft
        )).execute().value
        return res.letter_id
    }

    public func cancelLetter(letterId: UUID) async throws {
        let supa = try client()
        try await supa.rpc("cancel_letter", params: ["p_letter_id": letterId.uuidString]).execute()
    }

    public func readLetter(letterId: UUID) async throws -> LetterItem {
        struct Row: Decodable {
            let id: UUID; let sender_id: UUID; let recipient_id: UUID; let letter_type: String; let status: String
            let title: String; let open_when_prompt: String?; let body: String; let unlock_at: Date?; let display_timezone: String
            let require_biometric: Bool; let is_one_time: Bool; let opened_at: Date?; let voucher_redeemed_at: Date?; let created_at: Date
        }
        let supa = try client()
        let r: Row = try await supa.rpc("read_letter", params: ["p_letter_id": letterId.uuidString]).execute().value
        return LetterItem(
            id: r.id, senderId: r.sender_id, recipientId: r.recipient_id, letterType: r.letter_type, status: r.status,
            title: r.title, openWhenPrompt: r.open_when_prompt, body: r.body, unlockAt: r.unlock_at,
            displayTimezone: r.display_timezone, requireBiometric: r.require_biometric, isOneTime: r.is_one_time,
            openedAt: r.opened_at, voucherRedeemedAt: r.voucher_redeemed_at, createdAt: r.created_at
        )
    }

    public func redeemVoucher(letterId: UUID) async throws {
        let supa = try client()
        try await supa.rpc("redeem_voucher", params: ["p_letter_id": letterId.uuidString]).execute()
    }

    public func fetchActiveDuoSession(coupleId: UUID) async throws -> DuoSessionItem? {
        struct Res: Decodable {
            let id: UUID; let initiator_id: UUID; let prompt_text: String?; let status: String
            let seat1_author_id: UUID?; let seat1_media_id: UUID?; let seat2_author_id: UUID?; let seat2_media_id: UUID?; let expires_at: Date
        }
        let supa = try client()
        let rows: [Res] = (try? await supa.from("duo_sessions").select().eq("couple_id", value: coupleId.uuidString).order("created_at", ascending: false).limit(1).execute().value) ?? []
        guard let r = rows.first, r.status != "cancelled" else { return nil }
        return DuoSessionItem(
            id: r.id, initiatorId: r.initiator_id, promptText: r.prompt_text, status: r.status,
            seat1AuthorId: r.seat1_author_id, seat1MediaId: r.seat1_media_id,
            seat2AuthorId: r.seat2_author_id, seat2MediaId: r.seat2_media_id, expiresAt: r.expires_at
        )
    }

    public func createDuoSession(coupleId: UUID, prompt: String?) async throws -> DuoSessionItem {
        struct CoupleVer: Decodable { let pair_version: Int }
        struct Row: Encodable { let couple_id: UUID; let pair_version: Int; let initiator_id: UUID; let prompt_text: String? }
        struct Res: Decodable { let id: UUID; let initiator_id: UUID; let prompt_text: String?; let status: String; let seat1_media_id: UUID?; let seat2_media_id: UUID?; let expires_at: Date }
        let supa = try client()
        guard let uidStr = secureStore.getString(forKey: KeychainStore.Key.userId), let uid = UUID(uuidString: uidStr) else { throw BackendError.unauthenticated }
        let vers: [CoupleVer] = (try? await supa.from("couples").select("pair_version").eq("id", value: coupleId.uuidString).limit(1).execute().value) ?? []
        let activeVersion = vers.first?.pair_version ?? 1
        let res: Res = try await supa.from("duo_sessions").insert(Row(couple_id: coupleId, pair_version: activeVersion, initiator_id: uid, prompt_text: prompt)).select().single().execute().value
        return DuoSessionItem(id: res.id, initiatorId: res.initiator_id, promptText: res.prompt_text, status: res.status, seat1AuthorId: nil, seat1MediaId: res.seat1_media_id, seat2AuthorId: nil, seat2MediaId: res.seat2_media_id, expiresAt: res.expires_at)
    }

    public func submitDuoPhoto(sessionId: UUID, mediaId: UUID) async throws -> DuoSessionItem {
        struct Params: Encodable { let p_session_id: UUID; let p_media_id: UUID }
        struct Res: Decodable {
            let session_id: UUID
            let initiator_id: UUID?
            let prompt_text: String?
            let status: String
            let seat1_author_id: UUID?
            let seat1_media_id: UUID?
            let seat2_author_id: UUID?
            let seat2_media_id: UUID?
            let expires_at: Date?
        }
        let supa = try client()
        guard let uidStr = secureStore.getString(forKey: KeychainStore.Key.userId), let uid = UUID(uuidString: uidStr) else { throw BackendError.unauthenticated }
        let res: Res = try await supa.rpc("submit_duo_photo", params: Params(p_session_id: sessionId, p_media_id: mediaId)).execute().value
        return DuoSessionItem(
            id: res.session_id,
            initiatorId: res.initiator_id ?? uid,
            promptText: res.prompt_text,
            status: res.status,
            seat1AuthorId: res.seat1_author_id,
            seat1MediaId: res.seat1_media_id,
            seat2AuthorId: res.seat2_author_id,
            seat2MediaId: res.seat2_media_id,
            expiresAt: res.expires_at ?? Date().addingTimeInterval(1800)
        )
    }

    public func cancelDuoSession(sessionId: UUID) async throws {
        struct Update: Encodable { let status: String }
        let supa = try client()
        try await supa.from("duo_sessions").update(Update(status: "cancelled")).eq("id", value: sessionId.uuidString).execute()
    }

    public func fetchSavedPlaces() async throws -> [SavedPlaceItem] {
        struct Row: Decodable { let id: UUID; let name: String; let latitude: Double; let longitude: Double; let radius_meters: Double; let notify_on_arrive: Bool; let notify_on_depart: Bool; let arrive_note: String?; let depart_note: String? }
        let supa = try client()
        let rows: [Row] = try await supa.from("saved_places").select().execute().value
        return rows.map { SavedPlaceItem(id: $0.id, name: $0.name, latitude: $0.latitude, longitude: $0.longitude, radiusMeters: $0.radius_meters, notifyOnArrive: $0.notify_on_arrive, notifyOnDepart: $0.notify_on_depart, arriveNote: $0.arrive_note, departNote: $0.depart_note) }
    }

    public func fetchSavedPlaces(coupleId: UUID) async throws -> [SavedPlaceItem] {
        struct Row: Decodable { let id: UUID; let name: String; let latitude: Double; let longitude: Double; let radius_meters: Double; let notify_on_arrive: Bool; let notify_on_depart: Bool; let arrive_note: String?; let depart_note: String? }
        let supa = try client()
        guard let uidStr = secureStore.getString(forKey: KeychainStore.Key.userId), let uid = UUID(uuidString: uidStr) else { throw BackendError.unauthenticated }
        let rows: [Row] = try await supa.from("saved_places").select()
            .eq("couple_id", value: coupleId.uuidString)
            .eq("owner_id", value: uid.uuidString)
            .order("name")
            .execute().value
        return rows.map { SavedPlaceItem(id: $0.id, name: $0.name, latitude: $0.latitude, longitude: $0.longitude, radiusMeters: $0.radius_meters, notifyOnArrive: $0.notify_on_arrive, notifyOnDepart: $0.notify_on_depart, arriveNote: $0.arrive_note, departNote: $0.depart_note) }
    }

    public func savePlace(coupleId: UUID, place: SavedPlaceItem) async throws {
        try await createSavedPlace(coupleId: coupleId, place: place)
    }

    public func createSavedPlace(coupleId: UUID, place: SavedPlaceItem) async throws {
        struct Row: Encodable {
            let id: UUID; let owner_id: UUID; let couple_id: UUID; let name: String
            let latitude: Double; let longitude: Double; let radius_meters: Double
            let notify_on_arrive: Bool; let notify_on_depart: Bool
            let arrive_note: String?; let depart_note: String?
        }
        let supa = try client()
        guard let uidStr = secureStore.getString(forKey: KeychainStore.Key.userId), let uid = UUID(uuidString: uidStr) else { throw BackendError.unauthenticated }
        try await supa.from("saved_places").upsert(Row(
            id: place.id, owner_id: uid, couple_id: coupleId, name: place.name, latitude: place.latitude,
            longitude: place.longitude, radius_meters: place.radiusMeters, notify_on_arrive: false,
            notify_on_depart: false, arrive_note: nil, depart_note: nil
        ), onConflict: "id", ignoreDuplicates: true).execute()
    }

    public func updateSavedPlace(coupleId: UUID, place: SavedPlaceItem) async throws {
        struct Update: Encodable { let name: String; let latitude: Double; let longitude: Double; let radius_meters: Double }
        struct IdRow: Decodable { let id: UUID }
        let supa = try client()
        guard let uidStr = secureStore.getString(forKey: KeychainStore.Key.userId), let uid = UUID(uuidString: uidStr) else { throw BackendError.unauthenticated }
        let rows: [IdRow] = try await supa.from("saved_places").update(Update(
            name: place.name, latitude: place.latitude, longitude: place.longitude, radius_meters: place.radiusMeters
        )).eq("id", value: place.id.uuidString)
            .eq("couple_id", value: coupleId.uuidString)
            .eq("owner_id", value: uid.uuidString)
            .select("id").execute().value
        guard rows.contains(where: { $0.id == place.id }) else {
            throw BackendError.forbidden("Địa điểm đã bị xóa hoặc bạn không còn quyền chỉnh sửa.")
        }
    }

    public func deleteSavedPlace(id: UUID) async throws {
        let supa = try client()
        try await supa.from("saved_places").delete().eq("id", value: id.uuidString).execute()
    }

    public func deleteSavedPlace(coupleId: UUID, id: UUID) async throws {
        struct IdRow: Decodable { let id: UUID }
        struct OwnerRow: Decodable { let id: UUID; let owner_id: UUID }
        let supa = try client()
        guard let uidStr = secureStore.getString(forKey: KeychainStore.Key.userId), let uid = UUID(uuidString: uidStr) else { throw BackendError.unauthenticated }
        let rows: [IdRow] = try await supa.from("saved_places").delete()
            .eq("id", value: id.uuidString)
            .eq("couple_id", value: coupleId.uuidString)
            .eq("owner_id", value: uid.uuidString)
            .select("id").execute().value
        guard rows.contains(where: { $0.id == id }) else {
            let existing: [OwnerRow] = try await supa.from("saved_places").select("id,owner_id")
                .eq("id", value: id.uuidString).eq("couple_id", value: coupleId.uuidString).execute().value
            if existing.isEmpty { throw BackendError.forbidden("Địa điểm không còn tồn tại.") }
            throw BackendError.forbidden("Bạn không còn quyền xóa địa điểm này.")
        }
    }

    public func fetchCalendarEvents(coupleId: UUID) async throws -> [CalendarEventItem] {
        struct Row: Decodable { let id: UUID; let title: String; let notes: String?; let place_name: String?; let starts_at: Date; let ends_at: Date; let event_kind: String; let rsvp_status: String; let timezone: String? }
        let supa = try client()
        let rows: [Row] = try await supa.from("calendar_events").select().eq("couple_id", value: coupleId.uuidString).order("starts_at").execute().value
        return rows.map { CalendarEventItem(id: $0.id, title: $0.title, notes: $0.notes, placeName: $0.place_name, startsAt: $0.starts_at, endsAt: $0.ends_at, eventKind: $0.event_kind, rsvpStatus: $0.rsvp_status, timeZoneIdentifier: $0.timezone) }
    }

    public func addCalendarEvent(coupleId: UUID, event: CalendarEventItem) async throws {
        struct Existing: Decodable { let id: UUID }
        struct Insert: Encodable { let id: UUID; let couple_id: UUID; let created_by: UUID; let title: String; let notes: String?; let place_name: String?; let starts_at: Date; let ends_at: Date; let event_kind: String; let rsvp_status: String; let timezone: String }
        struct Update: Encodable { let title: String; let notes: String?; let place_name: String?; let starts_at: Date; let ends_at: Date; let event_kind: String; let timezone: String }
        let supa = try client()
        let existing: [Existing] = try await supa.from("calendar_events")
            .select("id")
            .eq("id", value: event.id.uuidString)
            .eq("couple_id", value: coupleId.uuidString)
            .limit(1)
            .execute()
            .value
        let timeZone = event.timeZoneIdentifier ?? "Asia/Ho_Chi_Minh"

        if existing.isEmpty {
            guard let uidStr = secureStore.getString(forKey: KeychainStore.Key.userId),
                  let uid = UUID(uuidString: uidStr) else { throw BackendError.unauthenticated }
            try await supa.from("calendar_events").insert(Insert(
                id: event.id,
                couple_id: coupleId,
                created_by: uid,
                title: event.title,
                notes: event.notes,
                place_name: event.placeName,
                starts_at: event.startsAt,
                ends_at: event.endsAt,
                event_kind: event.eventKind,
                rsvp_status: event.rsvpStatus,
                timezone: timeZone
            )).execute()
        } else {
            try await supa.from("calendar_events").update(Update(
                title: event.title,
                notes: event.notes,
                place_name: event.placeName,
                starts_at: event.startsAt,
                ends_at: event.endsAt,
                event_kind: event.eventKind,
                timezone: timeZone
            )).eq("id", value: event.id.uuidString).eq("couple_id", value: coupleId.uuidString).execute()
        }
    }

    public func updateCalendarEvent(coupleId: UUID, event: CalendarEventItem) async throws {
        struct Existing: Decodable { let id: UUID }
        struct Update: Encodable { let title: String; let notes: String?; let place_name: String?; let starts_at: Date; let ends_at: Date; let event_kind: String; let timezone: String }
        let supa = try client()
        let updated: [Existing] = try await supa.from("calendar_events").update(Update(
            title: event.title,
            notes: event.notes,
            place_name: event.placeName,
            starts_at: event.startsAt,
            ends_at: event.endsAt,
            event_kind: event.eventKind,
            timezone: event.timeZoneIdentifier ?? "Asia/Ho_Chi_Minh"
        )).eq("id", value: event.id.uuidString)
            .eq("couple_id", value: coupleId.uuidString)
            .select("id")
            .execute()
            .value
        guard !updated.isEmpty else {
            throw BackendError.forbidden("Sự kiện đã bị xóa hoặc bạn không còn quyền chỉnh sửa.")
        }
    }

    public func deleteCalendarEvent(id: UUID) async throws {
        struct Deleted: Decodable { let id: UUID }
        let supa = try client()
        let rows: [Deleted] = try await supa.from("calendar_events")
            .delete()
            .eq("id", value: id.uuidString)
            .select("id")
            .execute()
            .value
        guard !rows.isEmpty else {
            throw BackendError.forbidden("Sự kiện đã bị xóa hoặc bạn không còn quyền xóa mục này.")
        }
    }

    public func updateCalendarRSVP(eventId: UUID, status: String) async throws {
        struct Update: Encodable { let rsvp_status: String }
        let supa = try client()
        try await supa.from("calendar_events").update(Update(rsvp_status: status)).eq("id", value: eventId.uuidString).execute()
    }

    public func fetchSharedLists(coupleId: UUID) async throws -> [SharedListItem] {
        struct Row: Decodable { let id: UUID; let category: String; let title: String; let note: String?; let is_completed: Bool }
        let supa = try client()
        let rows: [Row] = try await supa.from("shared_lists").select().eq("couple_id", value: coupleId.uuidString).order("created_at", ascending: false).execute().value
        return rows.map { SharedListItem(id: $0.id, category: $0.category, title: $0.title, note: $0.note, isCompleted: $0.is_completed) }
    }

    public func upsertSharedListItem(coupleId: UUID, item: SharedListItem) async throws {
        struct Existing: Decodable { let id: UUID }
        struct Insert: Encodable { let id: UUID; let couple_id: UUID; let created_by: UUID; let category: String; let title: String; let note: String?; let is_completed: Bool }
        struct Update: Encodable { let category: String; let title: String; let note: String?; let is_completed: Bool }
        let supa = try client()
        let existing: [Existing] = try await supa.from("shared_lists")
            .select("id")
            .eq("id", value: item.id.uuidString)
            .eq("couple_id", value: coupleId.uuidString)
            .limit(1)
            .execute()
            .value
        if existing.isEmpty {
            guard let uidStr = secureStore.getString(forKey: KeychainStore.Key.userId),
                  let uid = UUID(uuidString: uidStr) else { throw BackendError.unauthenticated }
            try await supa.from("shared_lists").insert(Insert(
                id: item.id,
                couple_id: coupleId,
                created_by: uid,
                category: item.category,
                title: item.title,
                note: item.note,
                is_completed: item.isCompleted
            )).execute()
        } else {
            let updated: [Existing] = try await supa.from("shared_lists")
                .update(Update(category: item.category, title: item.title, note: item.note, is_completed: item.isCompleted))
                .eq("id", value: item.id.uuidString)
                .eq("couple_id", value: coupleId.uuidString)
                .select("id")
                .execute()
                .value
            guard !updated.isEmpty else {
                throw BackendError.forbidden("Mục danh sách đã bị xóa hoặc bạn không còn quyền chỉnh sửa.")
            }
        }
    }

    public func updateSharedListItem(
        coupleId: UUID,
        itemId: UUID,
        expected: SharedListItem,
        title: String,
        category: String,
        note: String?
    ) async throws -> SharedListItem {
        struct Row: Decodable {
            let id: UUID
            let category: String
            let title: String
            let note: String?
            let is_completed: Bool
        }
        struct Update: Encodable {
            let title: String
            let category: String
            let note: String?

            enum CodingKeys: String, CodingKey { case title, category, note }

            func encode(to encoder: Encoder) throws {
                var container = encoder.container(keyedBy: CodingKeys.self)
                try container.encode(title, forKey: .title)
                try container.encode(category, forKey: .category)
                if let note {
                    try container.encode(note, forKey: .note)
                } else {
                    try container.encodeNil(forKey: .note)
                }
            }
        }
        struct Existing: Decodable {
            let id: UUID
            let category: String
            let title: String
            let note: String?
            let is_completed: Bool
        }

        guard expected.id == itemId else { throw SharedListItemUpdateError.itemNotFound }
        let supa = try client()
        let base = try supa.from("shared_lists")
            .update(Update(title: title, category: category, note: note))
            .eq("id", value: itemId.uuidString)
            .eq("couple_id", value: coupleId.uuidString)
            .eq("title", value: expected.title)
            .eq("category", value: expected.category)

        let updated: [Row]
        if let expectedNote = expected.note {
            updated = try await base
                .eq("note", value: expectedNote)
                .select("id,category,title,note,is_completed")
                .execute()
                .value
        } else {
            let withoutNote = base.is("note", value: nil)
            updated = try await withoutNote
                .select("id,category,title,note,is_completed")
                .execute()
                .value
        }

        if let row = updated.first {
            return SharedListItem(
                id: row.id,
                category: row.category,
                title: row.title,
                note: row.note,
                isCompleted: row.is_completed
            )
        }

        let latest: [Existing] = try await supa.from("shared_lists")
            .select("id,category,title,note,is_completed")
            .eq("id", value: itemId.uuidString)
            .eq("couple_id", value: coupleId.uuidString)
            .limit(1)
            .execute()
            .value
        guard let current = latest.first else { throw SharedListItemUpdateError.itemNotFound }
        throw SharedListItemUpdateError.conflict(SharedListItem(
            id: current.id,
            category: current.category,
            title: current.title,
            note: current.note,
            isCompleted: current.is_completed
        ))
    }

    public func deleteSharedListItem(coupleId: UUID, id: UUID) async throws {
        struct Deleted: Decodable { let id: UUID }
        let supa = try client()
        let rows: [Deleted] = try await supa.from("shared_lists")
            .delete()
            .eq("id", value: id.uuidString)
            .eq("couple_id", value: coupleId.uuidString)
            .select("id")
            .execute()
            .value
        guard !rows.isEmpty else {
            throw BackendError.forbidden("Mục danh sách đã bị xóa hoặc bạn không còn quyền xóa.")
        }
    }

    public func fetchSharedFund(coupleId: UUID) async throws -> [SharedFundEntryItem] {
        struct Row: Decodable { let id: UUID; let recorded_by: UUID; let entry_type: String; let amount_vnd: Int64; let category: String; let note: String?; let entry_date: Date }
        let supa = try client()
        let rows: [Row] = try await supa.from("shared_fund_entries").select().eq("couple_id", value: coupleId.uuidString).order("entry_date", ascending: false).execute().value
        return rows.map { SharedFundEntryItem(id: $0.id, recordedBy: $0.recorded_by, entryType: $0.entry_type, amountVnd: $0.amount_vnd, category: $0.category, note: $0.note, entryDate: $0.entry_date) }
    }

    public func addFundEntry(coupleId: UUID, entry: SharedFundEntryItem) async throws {
        struct Row: Encodable { let id: UUID; let couple_id: UUID; let recorded_by: UUID; let entry_type: String; let amount_vnd: Int64; let category: String; let note: String?; let entry_date: Date }
        let supa = try client()
        try await supa.from("shared_fund_entries").insert(Row(
            id: entry.id, couple_id: coupleId, recorded_by: entry.recordedBy, entry_type: entry.entryType,
            amount_vnd: entry.amountVnd, category: entry.category, note: entry.note, entry_date: entry.entryDate
        )).execute()
    }

    public func fetchCoinBalance(coupleId: UUID) async throws -> Int {
        struct Row: Decodable { let balance: Int }
        let supa = try client()
        let rows: [Row] = (try? await supa.from("coin_wallets").select("balance").eq("couple_id", value: coupleId.uuidString).execute().value) ?? []
        return rows.first?.balance ?? 100
    }

    public func fetchCoinLedger(coupleId: UUID) async throws -> [CoinLedgerEntryItem] {
        struct Row: Decodable { let id: UUID; let actor_id: UUID?; let delta: Int; let reason: String; let created_at: Date }
        let supa = try client()
        let rows: [Row] = (try? await supa.from("coin_ledger").select("id,actor_id,delta,reason,created_at").eq("couple_id", value: coupleId.uuidString).order("created_at", ascending: false).limit(30).execute().value) ?? []
        return rows.map { CoinLedgerEntryItem(id: $0.id, actorId: $0.actor_id, delta: $0.delta, reason: $0.reason, createdAt: $0.created_at) }
    }

    public func awardCoins(coupleId: UUID, idempotencyKey: String, amount: Int, reason: String) async throws -> Int {
        struct Params: Encodable { let p_couple_id: UUID; let p_idempotency_key: String; let p_amount: Int; let p_reason: String }
        struct Res: Decodable { let balance: Int }
        let supa = try client()
        let res: Res = try await supa.rpc("award_coins", params: Params(p_couple_id: coupleId, p_idempotency_key: idempotencyKey, p_amount: amount, p_reason: reason)).execute().value
        return res.balance
    }

    public func spendCoins(coupleId: UUID, idempotencyKey: String, itemCode: String) async throws -> Int {
        struct Params: Encodable { let p_couple_id: UUID; let p_idempotency_key: String; let p_item_code: String }
        struct Res: Decodable { let balance: Int }
        let supa = try client()
        let res: Res = try await supa.rpc("spend_coins", params: Params(p_couple_id: coupleId, p_idempotency_key: idempotencyKey, p_item_code: itemCode)).execute().value
        return res.balance
    }

    public func fetchRoomState(coupleId: UUID) async throws -> (placements: [RoomPlacementItem], framedMomentId: UUID?, ownedCodes: Set<String>, catalog: [RoomCatalogItem], isInitialized: Bool) {
        struct RoomRow: Decodable { let placements: [RoomPlacementItem]; let framed_moment_id: UUID? }
        struct InvRow: Decodable { let item_code: String }
        struct CatRow: Decodable { let item_code: String; let title_vi: String; let category: String; let price_coins: Int }
        let supa = try client()
        let rooms: [RoomRow] = try await supa.from("rooms").select("placements,framed_moment_id").eq("couple_id", value: coupleId.uuidString).execute().value
        let inv: [InvRow] = (try? await supa.from("room_inventory").select("item_code").eq("couple_id", value: coupleId.uuidString).execute().value) ?? []
        let cat: [CatRow] = (try? await supa.from("room_catalog").select().execute().value) ?? []
        return (
            rooms.first?.placements ?? [],
            rooms.first?.framed_moment_id,
            Set(inv.map(\.item_code)),
            cat.map { RoomCatalogItem(itemCode: $0.item_code, titleVi: $0.title_vi, category: $0.category, priceCoins: $0.price_coins) },
            rooms.first != nil
        )
    }

    public func saveRoomPlacements(coupleId: UUID, placements: [RoomPlacementItem], framedMomentId: UUID?) async throws {
        struct Params: Encodable { let p_couple_id: UUID; let p_framed_moment_id: UUID?; let p_placements: [RoomPlacementItem] }
        let supa = try client()
        try await supa.rpc("apply_room_action", params: Params(p_couple_id: coupleId, p_framed_moment_id: framedMomentId, p_placements: placements)).execute()
    }

    public func fetchPet(coupleId: UUID) async throws -> VirtualPetState {
        struct Row: Decodable { let species: String; let name: String; let stage: Int; let xp: Int; let happiness: Int; let fullness: Int; let cleanliness: Int; let is_sleeping: Bool; let equipped_outfit: String? }
        let supa = try client()
        let rows: [Row] = (try? await supa.from("pets").select().eq("couple_id", value: coupleId.uuidString).execute().value) ?? []
        guard let r = rows.first else {
            return VirtualPetState(species: "cat", name: "Mochi", stage: 1, xp: 0, happiness: 85, fullness: 80, cleanliness: 85, isSleeping: false, equippedOutfit: nil)
        }
        return VirtualPetState(species: r.species, name: r.name, stage: r.stage, xp: r.xp, happiness: r.happiness, fullness: r.fullness, cleanliness: r.cleanliness, isSleeping: r.is_sleeping, equippedOutfit: r.equipped_outfit)
    }

    public func updatePet(coupleId: UUID, pet: VirtualPetState) async throws {
        struct Row: Encodable {
            let couple_id: UUID; let species: String; let name: String; let stage: Int; let xp: Int
            let happiness: Int; let fullness: Int; let cleanliness: Int; let is_sleeping: Bool; let equipped_outfit: String?

            enum CodingKeys: String, CodingKey {
                case couple_id, species, name, stage, xp, happiness, fullness, cleanliness, is_sleeping, equipped_outfit
            }

            func encode(to encoder: Encoder) throws {
                var c = encoder.container(keyedBy: CodingKeys.self)
                try c.encode(couple_id, forKey: .couple_id)
                try c.encode(species, forKey: .species)
                try c.encode(name, forKey: .name)
                try c.encode(stage, forKey: .stage)
                try c.encode(xp, forKey: .xp)
                try c.encode(happiness, forKey: .happiness)
                try c.encode(fullness, forKey: .fullness)
                try c.encode(cleanliness, forKey: .cleanliness)
                try c.encode(is_sleeping, forKey: .is_sleeping)
                try c.encode(equipped_outfit, forKey: .equipped_outfit)
            }
        }
        let supa = try client()
        try await supa.from("pets").upsert(Row(
            couple_id: coupleId, species: pet.species, name: pet.name, stage: pet.stage, xp: pet.xp,
            happiness: pet.happiness, fullness: pet.fullness, cleanliness: pet.cleanliness,
            is_sleeping: pet.isSleeping, equipped_outfit: pet.equippedOutfit
        )).execute()
    }

    public func fetchLoveTree(coupleId: UUID) async throws -> LoveTreeState {
        struct Row: Decodable { let level: Int; let growth_points: Int; let is_blooming: Bool; let attached_moment_ids: [UUID] }
        let supa = try client()
        let rows: [Row] = (try? await supa.from("love_trees").select().eq("couple_id", value: coupleId.uuidString).execute().value) ?? []
        guard let r = rows.first else { return LoveTreeState(level: 1, growthPoints: 0, isBlooming: false, attachedMomentIds: []) }
        return LoveTreeState(level: r.level, growthPoints: r.growth_points, isBlooming: r.is_blooming, attachedMomentIds: r.attached_moment_ids)
    }

    public func waterLoveTree(coupleId: UUID, idempotencyKey: String) async throws -> (balance: Int, tree: LoveTreeState, alreadyWatered: Bool) {
        struct Params: Encodable { let p_couple_id: UUID; let p_idempotency_key: String }
        struct Res: Decodable {
            let balance: Int; let level: Int; let growth_points: Int
            let is_blooming: Bool; let attached_moment_ids: [UUID]?; let idempotent_replay: Bool
        }
        let supa = try client()
        let res: Res = try await supa.rpc(
            "water_love_tree",
            params: Params(p_couple_id: coupleId, p_idempotency_key: idempotencyKey)
        ).execute().value
        let state = LoveTreeState(
            level: res.level,
            growthPoints: res.growth_points,
            isBlooming: res.is_blooming,
            attachedMomentIds: res.attached_moment_ids ?? []
        )
        return (balance: res.balance, tree: state, alreadyWatered: res.idempotent_replay)
    }

    public func fetchDailyQuestion(coupleId: UUID, date: Date) async throws -> DailyQuestionReveal {
        struct QRow: Decodable { let id: Int; let prompt_vi: String }
        struct RevealAns: Decodable { let user_id: UUID; let answer_text: String }
        struct RevealRes: Decodable { let revealed: Bool; let self_answer: String?; let answers: [RevealAns]? }
        let supa = try client()
        let questions: [QRow] = try await supa.from("daily_questions").select().order("id").execute().value
        let dayIndex = Calendar(identifier: .gregorian).ordinality(of: .day, in: .year, for: date) ?? 1
        let q = questions.isEmpty ? QRow(id: 1, prompt_vi: "Điều nhỏ xíu nào hôm nay khiến bạn nhớ người ấy?") : questions[(dayIndex - 1) % questions.count]

        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withFullDate]
        let dateStr = formatter.string(from: date)

        struct Params: Encodable { let p_couple_id: UUID; let p_question_id: Int; let p_answer_date: String }
        let res: RevealRes = try await supa.rpc("reveal_answers", params: Params(p_couple_id: coupleId, p_question_id: q.id, p_answer_date: dateStr)).execute().value
        let uidStr = secureStore.getString(forKey: KeychainStore.Key.userId)
        let selfAns = res.revealed ? res.answers?.first(where: { $0.user_id.uuidString.lowercased() == uidStr?.lowercased() })?.answer_text : res.self_answer
        let partnerAns = res.revealed ? res.answers?.first(where: { $0.user_id.uuidString.lowercased() != uidStr?.lowercased() })?.answer_text : nil
        return DailyQuestionReveal(questionId: q.id, promptVi: q.prompt_vi, revealed: res.revealed, selfAnswer: selfAns, partnerAnswer: partnerAns)
    }

    public func submitDailyAnswer(coupleId: UUID, questionId: Int, date: Date, answer: String) async throws -> DailyQuestionReveal {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withFullDate]
        let dateStr = formatter.string(from: date)
        struct Params: Encodable { let p_couple_id: UUID; let p_question_id: Int; let p_answer_date: String; let p_answer_text: String }
        let supa = try client()
        try await supa.rpc("submit_daily_answer", params: Params(p_couple_id: coupleId, p_question_id: questionId, p_answer_date: dateStr, p_answer_text: answer)).execute()
        return try await fetchDailyQuestion(coupleId: coupleId, date: date)
    }

    private struct GameSessionRPCRow: Decodable {
        let id: UUID
        let game_type: String
        let status: String
        let current_turn_user_id: UUID?
        let round_number: Int
        let public_state: [String: String]?
        let winner_user_id: UUID?
        let created_by: UUID?

        var dto: GameSessionDTO {
            GameSessionDTO(
                id: id,
                gameType: game_type,
                status: status,
                currentTurnUserId: current_turn_user_id,
                roundNumber: round_number,
                publicState: public_state ?? [:],
                winnerUserId: winner_user_id,
                createdBy: created_by
            )
        }
    }

    public func getOrCreateGameSession(coupleId: UUID, gameType: String) async throws -> GameSessionDTO {
        struct Params: Encodable { let p_couple_id: UUID; let p_game_type: String }
        let supa = try client()
        let row: GameSessionRPCRow = try await supa.rpc(
            "get_or_create_game_session",
            params: Params(p_couple_id: coupleId, p_game_type: gameType)
        ).execute().value
        return row.dto
    }

    public func resetGameSession(coupleId: UUID, gameType: String) async throws -> GameSessionDTO {
        struct Params: Encodable { let p_couple_id: UUID; let p_game_type: String }
        let supa = try client()
        let row: GameSessionRPCRow = try await supa.rpc(
            "reset_game_session",
            params: Params(p_couple_id: coupleId, p_game_type: gameType)
        ).execute().value
        return row.dto
    }

    public func updateGameState(
        sessionId: UUID,
        publicState: [String: String]?,
        nextTurnUserId: UUID?,
        roundNumber: Int?,
        winnerUserId: UUID?,
        status: String?
    ) async throws -> GameSessionDTO {
        struct Params: Encodable {
            let p_session_id: UUID
            let p_public_state: [String: String]?
            let p_next_turn_user_id: UUID?
            let p_round_number: Int?
            let p_winner_user_id: UUID?
            let p_status: String?
        }
        let supa = try client()
        let row: GameSessionRPCRow = try await supa.rpc(
            "update_game_state",
            params: Params(
                p_session_id: sessionId,
                p_public_state: publicState,
                p_next_turn_user_id: nextTurnUserId,
                p_round_number: roundNumber,
                p_winner_user_id: winnerUserId,
                p_status: status
            )
        ).execute().value
        return row.dto
    }

    public func fetchGameMoves(sessionId: UUID, round: Int?) async throws -> [GameMoveRecord] {
        struct MoveRow: Decodable {
            let id: UUID; let player_id: UUID; let round_number: Int; let move_index: Int
            let move_payload: [String: String]; let created_at: Date
        }
        let supa = try client()
        var query = supa.from("game_moves")
            .select("id,player_id,round_number,move_index,move_payload,created_at")
            .eq("session_id", value: sessionId.uuidString)
        if let round {
            query = query.eq("round_number", value: round)
        }
        let rows: [MoveRow] = try await query
            .order("move_index", ascending: true)
            .order("created_at", ascending: true)
            .execute().value
        return rows.map {
            GameMoveRecord(
                id: $0.id, playerId: $0.player_id, roundNumber: $0.round_number,
                moveIndex: $0.move_index, payload: $0.move_payload, createdAt: $0.created_at
            )
        }
    }

    public func submitGameMove(sessionId: UUID, round: Int, moveIndex: Int, payload: [String: String]) async throws -> Bool {
        struct Params: Encodable { let p_session_id: UUID; let p_round_number: Int; let p_move_index: Int; let p_move_payload: [String: String] }
        struct Res: Decodable { let round_revealed: Bool? }
        let supa = try client()
        let res: Res = try await supa.rpc("submit_game_move", params: Params(p_session_id: sessionId, p_round_number: round, p_move_index: moveIndex, p_move_payload: payload)).execute().value
        return res.round_revealed ?? false
    }

    public func fetchGameRoundReveal(sessionId: UUID, round: Int) async throws -> GameRoundRevealDTO {
        struct MoveRow: Decodable { let player_id: UUID; let move_payload: [String: String] }
        let supa = try client()
        guard let uidStr = secureStore.getString(forKey: KeychainStore.Key.userId), let uid = UUID(uuidString: uidStr) else {
            throw BackendError.unauthenticated
        }
        let rows: [MoveRow] = (try? await supa.from("game_moves")
            .select("player_id,move_payload")
            .eq("session_id", value: sessionId.uuidString)
            .eq("round_number", value: round)
            .execute().value) ?? []
        let selfMove = rows.first(where: { $0.player_id == uid })?.move_payload
        let partnerMove = rows.first(where: { $0.player_id != uid })?.move_payload
        let both = (selfMove != nil && partnerMove != nil)
        return GameRoundRevealDTO(revealed: both, selfPayload: selfMove, partnerPayload: both ? partnerMove : nil)
    }
}
