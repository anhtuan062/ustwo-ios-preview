# Implementation plan · Hôm nay / Nhóm 01

## Primary goal

Ship the approved warm editorial Home experience on iPhone: a clear Today header, shared cover and day counter, separate weather/location for each person, compact upcoming agenda, selectable calendar dates with day details, and complete event/couple sheets, packaged as an unsigned full IPA.

## Phase 0 — Documentation and source discovery

**How this serves the primary goal:** The design must use the app’s real routes, permissions, time zone and stored fields so the new screen remains safe and connected to the current couple data.

- Confirmed sources: `docs/ui-group01/home-today-design.md`, `docs/ui-group01/home-today-mockups.html`, `ios/UsTwo/Features/Home/HomeTabView.swift`, `ios/UsTwo/App/AppEnvironment.swift`, `ios/UsTwo/Features/Us/UsTabView.swift`, `ios/UsTwo/Features/Us/Activities/CalendarAndListsView.swift`, `ios/UsTwo/Core/Network/BackendGateway.swift`, `ios/UsTwo/Core/Network/SupabaseBackendGateway.swift`, `ios/UsTwo/Core/Services/HomeWeatherService.swift`, `ios/UsTwo/Core/Services/LocationPrivacyService.swift`, `ios/UsTwo/Core/Services/NotificationService.swift`, and `supabase/migrations/20261226000007_v13_activities.sql`.
- Allowed current routes/APIs: `AppEnvironment.navigateToUs(_:)`, `.widgetAndNotify`, `.privacySettings`, `fetchCalendarEvents(coupleId:)`, `addCalendarEvent(coupleId:event:)`, `deleteCalendarEvent(id:)`, `updateCoupleInfo(...)`, `updateCoupleCoverMedia(imageData:)`, location service freshness/privacy helpers, and existing moments loader/count.
- Guard: no invented Supabase table/RPC, no per-user name edit, no location permission change, no quick-interaction/status UI, no public sharing or outside attendees.
- Verification: compare exact source signatures and policy scope before modifying any existing data action.

## Phase 1 — Home header and shared hero

**How this serves the primary goal:** The top of Home gives the couple a quick, calm read of today while preserving the cover, avatars, counter, individual weather and privacy-safe distance.

- In `HomeTabView.swift`, replace the greeting/large-date plus “Đổi bìa” header with small Vietnamese date, large “Hôm nay”, and a 44 pt bell. Route the bell to existing `navigateToUs(.widgetAndNotify)`.
- Move cover selection to a small photo action on the cover. Use existing cover media, actual self/partner avatars, `CoupleCalendarMath`, `HomeWeatherService`, `LocationPrivacyService.safeDistanceMeters`, and neutral missing-data states.
- Layout: 16 pt outer gutter; editorial cover around 343 × 235 pt; two photo frames and centered paper-like counter; weather and near place in balanced columns; distance only when valid. Do not show display names or activity-presence states in the hero.
- Remove continuous glints/pulse and keep a short reduce-motion-aware press/sheet response.
- Verification: inspect 375 pt layout, keep Dynamic Type expansion and accessibility labels, confirm there are no state/status strings or fake location/temperature.
- Anti-pattern guards: do not change cover/avatar upload authorization, do not use app status as a substitute for weather, do not animate continuously.

## Phase 2 — Agenda, calendar and event details

**How this serves the primary goal:** People can see the nearest plan, choose any date and open the correct event without leaving Home or losing the existing full calendar.

- Keep `homeUpcomingActivitiesSection`, compact today-empty CTA, week row, holiday/special markers, and `homeSelectedDayDetails`; restyle around ivory, burgundy and hairline spacing.
- Month control continues opening the Home month sheet; choosing a day closes the sheet and refreshes selected-day detail. Full month remains available from `Hai đứa → Lịch chung`.
- Add a read-only event detail sheet using only `CalendarEventItem`’s current title, time, place and note. Reuse `QuickAddCalendarEventSheet` for edit, existing `pendingDeleteCalendarEvent` confirmation for deletion and gateway persistence/reminders.
- Verification: add/edit/delete from Home, validate the date/time in the couple timezone, confirm deletion is still confirmed and a failed save keeps the form data.
- Anti-pattern guards: no new event columns/types, invitations, public share, or date-time normalization outside current model.

## Phase 3 — Couple sheet, edge states and accessibility

**How this serves the primary goal:** The couple information sheet and data gaps stay understandable while respecting ownership and existing sync/permission behavior.

- Refine `CoupleHeroEditSheet` with couple-cover preview, read-only member/avatar summary, shared relationship name, start date, counter label/toggle and save/error feedback. Preserve single-member avatar ownership; do not add editing for the partner’s avatar or individual name.
- Show loading, empty, weather unavailable, denied/unshared location, no distance, offline/stale, expired session and save failure with concise copy and existing routes/services.
- Keep VoiceOver date/event/holiday labels, 44 × 44 pt targets, long text wrapping, Dynamic Type, iOS sheet motion and Reduce Motion.
- Verification: inspect each state and route against the design spec; no fake temperatures, coordinates, event rows or unread counts.
- Anti-pattern guards: no schema migration or RLS changes; no new status/online badge; no Dark Mode styling on this Home design.

## Phase 4 — Verify and build

**How this serves the primary goal:** The design becomes an installable iPhone artifact from the exact reviewed source revision.

- Review only app files, generated RealityKit assets/source and the approved Home design files for staging. Leave unrelated ZIPs, prompt files and local editor settings unstaged.
- Run whitespace/secret checks and build the `full` unsigned IPA with `.github/workflows/ios-ipa.yml`; verify the workflow’s IPA structure, arm64 iOS platform, WidgetKit extension and SHA-256; download the artifact to `dist/`.
- Verification: report workflow run, commit SHA, signed/unsigned status, artifact path, build metadata and hash; fix compile/verification failures before reporting completion.
- Anti-pattern guards: never claim SideStore signing or device installation for an unsigned IPA; do not deploy Supabase because this UI uses current schema/APIs.
