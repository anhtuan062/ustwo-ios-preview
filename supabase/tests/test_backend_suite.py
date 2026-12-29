"""UsTwo Backend, RLS Contract, XcodeGen/Config & Live PostgreSQL Integration Suite."""
from __future__ import annotations

import os
import pathlib
import plistlib
import re
import subprocess
import sys

import pytest
import yaml

ROOT = pathlib.Path(__file__).resolve().parents[2]
MIGRATIONS_DIR = ROOT / "supabase" / "migrations"


def load_all_migrations() -> list[tuple[str, str]]:
    files = sorted(MIGRATIONS_DIR.glob("*.sql"))
    return [(f.name, f.read_text(encoding="utf-8")) for f in files]


def test_secret_scan_clean():
    res = subprocess.run([sys.executable, str(ROOT / "scripts" / "secret-scan.py")], capture_output=True, text=True)
    assert res.returncode == 0, res.stdout + res.stderr


def test_supabase_config_disables_public_signup_and_bucket_private():
    cfg = (ROOT / "supabase" / "config.toml").read_text(encoding="utf-8")
    assert "enable_signup = false" in cfg
    assert "enable_anonymous_sign_ins = false" in cfg
    assert "[storage.buckets.ustwo-media]" in cfg
    assert "public = false" in cfg


def test_all_public_tables_enable_rls_and_no_gps_history_table():
    sql = "\n".join(text for _, text in load_all_migrations())
    created_tables = re.findall(r"CREATE TABLE IF NOT EXISTS public\.([a-z0-9_]+)", sql)
    rls_tables = set(re.findall(r"ALTER TABLE public\.([a-z0-9_]+) ENABLE ROW LEVEL SECURITY", sql))

    assert len(created_tables) >= 25, f"Expected full P0-P2 schema, got {len(created_tables)} tables"
    missing_rls = [t for t in created_tables if t not in rls_tables]
    assert not missing_rls, f"Tables missing ENABLE ROW LEVEL SECURITY: {missing_rls}"

    # Privacy invariant: NEVER store GPS movement history table
    for t in created_tables:
        assert "location_history" not in t and "gps_history" not in t and "track" not in t, f"Forbidden GPS history table: {t}"


def test_all_security_definer_functions_set_safe_search_path_and_restrict_grants():
    sql = "\n".join(text for _, text in load_all_migrations())
    # Every SECURITY DEFINER function must set search_path = public, pg_temp
    definer_blocks = re.findall(
        r"CREATE OR REPLACE FUNCTION public\.([a-z0-9_]+)\((.*?)\)[\s\S]*?LANGUAGE (?:plpgsql|sql)[\s\S]*?SECURITY DEFINER([\s\S]*?)AS \$\$",
        sql,
    )
    assert len(definer_blocks) >= 20
    for fn_name, _args, header in definer_blocks:
        assert "SET search_path = public, pg_temp" in header, f"{fn_name} missing safe search_path"

    # Required critical RPCs from Section 8.2
    required_rpcs = [
        "confirm_pair", "replace_device", "revoke_device", "disconnect_pair",
        "update_sharing", "start_live", "stop_sharing", "publish_location", "read_partner_location",
        "reserve_media", "finalize_moment", "send_message", "mark_received", "mark_read", "recall_message",
        "schedule_letter", "cancel_letter", "read_letter", "deliver_due_items",
        "submit_daily_answer", "reveal_answers", "apply_room_action", "submit_game_move", "spend_coins",
    ]
    for rpc in required_rpcs:
        assert f"FUNCTION public.{rpc}(" in sql, f"Missing required RPC: {rpc}"
        assert f"REVOKE ALL ON FUNCTION public.{rpc}(" in sql, f"Missing REVOKE ALL on RPC: {rpc}"


def test_private_notes_has_no_partner_select_policy():
    sql = (MIGRATIONS_DIR / "20261226000002_privacy_profiles_and_notes.sql").read_text(encoding="utf-8")
    policies = re.findall(r"CREATE POLICY\s+([a-z0-9_]+)\s+ON public\.private_notes", sql)
    assert policies == ["private_notes_owner_only"], f"Unexpected policy on private_notes: {policies}"


def test_storage_rls_uses_storage_safe_helpers_and_media_table_matches_ios():
    mig = (MIGRATIONS_DIR / "20261227000012_fix_storage_rls_and_media_assets_view.sql").read_text(encoding="utf-8")
    assert "public.can_upload_storage_object(bucket_id, name)" in mig
    assert "public.can_read_storage_object(bucket_id, name)" in mig
    assert "WITH (security_invoker = true)" in mig
    assert "CREATE OR REPLACE VIEW public.media_assets" in mig
    assert "SET status = 'ready'" in mig

    gateway_src = (ROOT / "ios" / "UsTwo" / "Core" / "Network" / "SupabaseBackendGateway.swift").read_text(encoding="utf-8")
    assert '.from("media_assets")' not in gateway_src
    assert '.from("media")' in gateway_src

    date_mig = (MIGRATIONS_DIR / "20261227000013_fix_date_columns_to_timestamptz.sql").read_text(encoding="utf-8")
    for table_col in [
        "ALTER TABLE public.couples",
        "ALTER COLUMN start_date TYPE TIMESTAMPTZ",
        "ALTER TABLE public.journal_entries",
        "ALTER TABLE public.memory_pins",
        "ALTER TABLE public.shared_fund_entries",
    ]:
        assert table_col in date_mig, f"Missing TIMESTAMPTZ fix for Swift Date decoding: {table_col}"

    v7_mig = (MIGRATIONS_DIR / "20261227000014_v7_user_feedback_updates.sql").read_text(encoding="utf-8")
    for token in [
        "public.update_profile_birthday",
        "public.toggle_pin_message",
        "public.moment_reactions",
        "public.react_to_moment",
        "public.finalize_moment",
    ]:
        assert token in v7_mig, f"Missing V7 migration token: {token}"

    v8_mig = (MIGRATIONS_DIR / "20261227000015_v8_chat_status_polish.sql").read_text(encoding="utf-8")
    for token in [
        "public.recall_message",
        "is_pinned = false",
        "DELETE FROM public.message_reactions",
        "public.clear_own_status",
        "SET search_path = public, pg_temp",
    ]:
        assert token in v8_mig, f"Missing V8 migration token: {token}"

    v9_mig = (MIGRATIONS_DIR / "20261227000016_v9_games_and_memory_photos.sql").read_text(encoding="utf-8")
    for token in [
        "public.get_or_create_game_session",
        "public.reset_game_session",
        "public.update_game_state",
        "CELL_ALREADY_TAKEN",
        "public.update_memory_pin_media",
        "public.submit_stroke",
        "public.water_love_tree",
    ]:
        assert token in v9_mig, f"Missing V9 migration token: {token}"


def test_memory_pin_gallery_schema_gateway_and_legacy_cover_contract():
    migration = (MIGRATIONS_DIR / "20261229000006_memory_pin_gallery.sql").read_text(encoding="utf-8")
    gateway = (ROOT / "ios" / "UsTwo" / "Core" / "Network" / "SupabaseBackendGateway.swift").read_text(encoding="utf-8")
    model = (ROOT / "ios" / "UsTwo" / "Core" / "Network" / "BackendGateway.swift").read_text(encoding="utf-8")
    views = (ROOT / "ios" / "UsTwo" / "Features" / "Us" / "Memories" / "MemoryPinGalleryViews.swift").read_text(encoding="utf-8")

    for token in [
        "CREATE TABLE IF NOT EXISTS public.memory_pin_photos",
        "REFERENCES public.memory_pins(id) ON DELETE CASCADE",
        "REFERENCES public.media(id) ON DELETE RESTRICT",
        "UNIQUE (pin_id, position) DEFERRABLE",
        "ENABLE ROW LEVEL SECURITY",
        "ON CONFLICT (pin_id, media_id) DO NOTHING",
        "public.save_memory_pin_gallery",
        "memory_pin_write_receipts",
        "MEMORY_PIN_CONFLICT",
        "MEMORY_PIN_MEDIA_UPLOAD_INCOMPLETE",
        "public.delete_memory_pin",
        "CREATE OR REPLACE FUNCTION public.update_memory_pin_media",
    ]:
        assert token in migration, f"Missing gallery migration contract: {token}"
    assert "DELETE FROM storage.objects" not in migration
    assert "photoMediaIds: [UUID]?" in model and "orderedPhotoMediaIds" in model
    assert "saveMemoryPinGallery" in model and "expectedRevision" in model
    assert '"memory_pin_photos"' in gateway and '"save_memory_pin_gallery"' in gateway
    assert "prefix(12)" not in views
    for token in [
        "Lưu thay đổi",
        "Quản lý media",
        "Album chung",
        "Chọn ảnh hoặc video từ iPhone",
        "Thử lại media lỗi",
        "Gỡ địa điểm",
        "Dùng bản mới trên thiết bị kia",
        "Ghi đè bằng bản nháp này",
        "revision:\\(baseRevision ?? -1)",
    ]:
        assert token in views, f"Missing real gallery UI state: {token}"


def test_anniversary_media_counter_days_and_pin_video_contract():
    migration = (MIGRATIONS_DIR / "20261229000007_anniversary_media_and_pin_video.sql").read_text(encoding="utf-8")
    gateway = (ROOT / "ios" / "UsTwo" / "Core" / "Network" / "BackendGateway.swift").read_text(encoding="utf-8")
    supabase = (ROOT / "ios" / "UsTwo" / "Core" / "Network" / "SupabaseBackendGateway.swift").read_text(encoding="utf-8")
    preview = (ROOT / "ios" / "UsTwoPreviewSupport" / "PreviewBackendGateway.swift").read_text(encoding="utf-8")
    pin_views = (ROOT / "ios" / "UsTwo" / "Features" / "Us" / "Memories" / "MemoryPinGalleryViews.swift").read_text(encoding="utf-8")
    anniversary_views = (ROOT / "ios" / "UsTwo" / "Features" / "Us" / "Activities" / "AnniversaryMediaGallerySheet.swift").read_text(encoding="utf-8")
    milestone_views = (ROOT / "ios" / "UsTwo" / "Features" / "Us" / "Memories" / "MilestonesView.swift").read_text(encoding="utf-8")
    playback = (ROOT / "ios" / "UsTwo" / "Features" / "Capture" / "MomentVideoPlayback.swift").read_text(encoding="utf-8")

    for token in [
        "public.anniversary_media_attachments",
        "anniversary_media_exact_target",
        "public.add_anniversary_media_attachment",
        "public.remove_anniversary_media_attachment",
        "public.is_active_couple_member(p_couple_id)",
        "counter_day > 0",
        "v_media.media_kind NOT IN (''photo'', ''video'')",
        "''media_kind'', v_media.media_kind",
        "ANNIVERSARY_MEDIA_LIMIT",
    ]:
        assert token in migration, f"Missing anniversary/video migration contract: {token}"
    for token in [
        "fetchAnniversaryMediaAttachments",
        "addAnniversaryMediaAttachment",
        "removeAnniversaryMediaAttachment",
        "reserveMemoryPinMedia",
        "uploadMemoryPinMedia",
    ]:
        assert token in gateway and token in supabase and token in preview, f"Missing gateway implementation: {token}"
    assert ".any(of: [.images, .videos])" in pin_views
    assert "maxDurationSeconds: 15" in pin_views and "VideoPlayer(player: videoPlayer)" in pin_views
    assert "extractVideoThumbnailData(fromMP4Data: original" in supabase and "VIDEO_POSTER_UNAVAILABLE" in supabase
    assert "Thêm ảnh hoặc video" in anniversary_views and "addAnniversaryMediaAttachment" in anniversary_views
    assert "player.isMuted = isMuted" in anniversary_views
    assert "Ảnh và video cho ngày thứ" in milestone_views and "counterDay: milestoneDays" in milestone_views

    mute_body = playback.split("public func setMuted", 1)[1].split("public func togglePlayback", 1)[0]
    assert "syncPlayback()" in mute_body and "pause()" not in mute_body and "setActive(false)" not in mute_body


def test_xcodegen_and_core_full_entitlements_separation():
    spec = yaml.safe_load((ROOT / "ios" / "project.yml").read_text(encoding="utf-8"))
    assert spec["options"]["deploymentTarget"]["iOS"] == "18.0"
    assert spec["packages"]["Supabase"]["exactVersion"] == "2.25.0"

    core_deps = spec["targets"]["UsTwoCore"]["dependencies"]
    assert not any(d.get("target") == "UsTwoWidgets" for d in core_deps), "Core must NOT embed widget extension"
    full_deps = spec["targets"]["UsTwoFull"]["dependencies"]
    assert any(d.get("target") == "UsTwoWidgets" and d.get("embed") is True for d in full_deps)

    core_ent = plistlib.loads((ROOT / "ios" / "Config" / "UsTwo-Core.entitlements").read_bytes())
    assert "aps-environment" not in core_ent
    assert "com.apple.security.application-groups" not in core_ent

    # Section 5.5.2 / 9.3: Default Full build for SideStore MUST NOT require paid APNs or App Groups!
    full_ent = plistlib.loads((ROOT / "ios" / "Config" / "UsTwo-Full.entitlements").read_bytes())
    assert "aps-environment" not in full_ent
    assert "com.apple.security.application-groups" not in full_ent

    # Optional Paid entitlements remain available as template
    paid_ent = plistlib.loads((ROOT / "ios" / "Config" / "UsTwo-FullPaid.entitlements.example").read_bytes())
    assert "aps-environment" in paid_ent
    assert "com.apple.security.application-groups" in paid_ent

    info = plistlib.loads((ROOT / "ios" / "Config" / "UsTwo-Info.plist").read_bytes())
    for key in [
        "NSCameraUsageDescription",
        "NSMicrophoneUsageDescription",
        "NSFaceIDUsageDescription",
        "NSLocationWhenInUseUsageDescription",
        "NSLocationAlwaysAndWhenInUseUsageDescription",
        "NSPhotoLibraryUsageDescription",
    ]:
        assert key in info and len(info[key]) > 15, f"Missing Vietnamese permission description: {key}"


def test_ios_swift_sources_structural_integrity_and_no_placeholders():
    swift_files = sorted((ROOT / "ios").rglob("*.swift"))
    assert len(swift_files) >= 25, f"Expected complete iOS codebase, found only {len(swift_files)} Swift files"

    combined_source = ""
    for sf in swift_files:
        text = sf.read_text(encoding="utf-8")
        combined_source += "\n" + text
        assert "TODO" not in text and "FIXME" not in text, f"Placeholder TODO/FIXME found in {sf.relative_to(ROOT)}"
        assert "fatalError(" not in text, f"fatalError found in {sf.relative_to(ROOT)}"

        # Lex comments and string literals accurately (including Swift multiline """...""" strings)
        token_re = re.compile(r'//[^\n]*|/\*[\s\S]*?\*/|"""[\s\S]*?"""|"(?:\\.|[^"\\])*"')
        def _mask(match: re.Match[str]) -> str:
            s = match.group(0)
            return "" if s.startswith("//") or s.startswith("/*") else '""'
        stripped = token_re.sub(_mask, text)
        opens = stripped.count("{")
        closes = stripped.count("}")
        assert opens == closes, f"Unbalanced braces in {sf.relative_to(ROOT)}: {opens} '{{' vs {closes} '}}'"

    # Verify exact 5-tab navigation order (V10: Hôm nay -> Bản đồ -> Khoảnh khắc -> Chat -> Hai đứa)
    root_src = (ROOT / "ios" / "UsTwo" / "App" / "RootView.swift").read_text(encoding="utf-8")
    tab_labels = re.findall(r'Label\("([^"]+)",\s*systemImage:', root_src)
    assert tab_labels == ["Hôm nay", "Bản đồ", "Khoảnh khắc", "Chat", "Hai đứa"], f"Unexpected tab order: {tab_labels}"

    # Verify WidgetSnapshot never stores secrets or raw GPS coordinates (check non-comment code)
    widget_snap_raw = (ROOT / "ios" / "Shared" / "WidgetSnapshot.swift").read_text(encoding="utf-8")
    widget_snap_code = re.sub(r"//[^\n]*", "", widget_snap_raw)
    for forbidden in ["accessToken", "refreshToken", "latitude", "longitude", "password"]:
        assert forbidden not in widget_snap_code, f"Forbidden sensitive field '{forbidden}' in WidgetSnapshot.swift"

    # Verify M05 Hai đứa hub + gear Cài đặt and all active feature destinations.
    us_tab_src = (ROOT / "ios" / "UsTwo" / "Features" / "Us" / "UsTabView.swift").read_text(encoding="utf-8")
    for row_title in ["Album ảnh", "Lịch chung", "Góc vui", "Cài đặt"]:
        assert f'"{row_title}"' in us_tab_src, f"Missing M05 hub label '{row_title}' in UsTabView.swift"
    assert "NavigationLink(value: UsRoute.journal)" not in us_tab_src, "Journal row must stay out of the Hai đứa hub"
    assert "NavigationLink(value: UsRoute.letters)" not in us_tab_src, "Letters row must stay out of the Hai đứa hub"

    required_feature_views = [
        "AlbumAndMemoryMapView",
        "JournalView",
        "LettersHubView",
        "SharedDrawingView",
        "DuoPhotoView",
        "SavedPlacesView",
        "DateAndSleepView",
        "CalendarAndListsView",
        "DailyQuestionView",
        "MiniGamesHubView",
        "ProfileHubView",
        "WidgetAndNotifySettingsView",
        "PrivacySettingsView",
    ]
    for view_name in required_feature_views:
        assert f"{view_name}(" in us_tab_src, f"Destination route missing in UsTabView.swift: {view_name}"
        assert f"struct {view_name}:" in combined_source, f"Feature view struct missing: {view_name}"

    for removed_view in ["SharedRoomView", "VirtualPetView", "LoveTreeView", "Interactive3DCompanionView"]:
        assert removed_view not in combined_source, f"Removed R01-R11 view still referenced: {removed_view}"
    assert not (ROOT / "ios" / "UsTwo" / "Resources" / "RealityKit").exists(), "Removed R01-R11 RealityKit USDZ resources must not exist"

    # Capture defaults to moments-only with widget enabled (approved user preference)
    capture_src = (ROOT / "ios" / "UsTwo" / "Features" / "Capture" / "CaptureTabView.swift").read_text(encoding="utf-8")
    assert "allowWidget = true" in capture_src, "Capture allowWidget must default to true per user specification"

    duo_src = (ROOT / "ios" / "UsTwo" / "Features" / "Us" / "Activities" / "DuoPhotoView.swift").read_text(encoding="utf-8")
    assert "isReadyToCompose" in duo_src, "B02 violation: DuoPhotoView must require session.isReadyToCompose"

    drawing_src = (ROOT / "ios" / "UsTwo" / "Features" / "Us" / "Interactions" / "SharedDrawingView.swift").read_text(encoding="utf-8")
    assert "env.sharedDrawingSessionId" in drawing_src, "B07 violation: SharedDrawingView must use shared couple sessionId"

    games_src = (ROOT / "ios" / "UsTwo" / "Features" / "Us" / "Together" / "MiniGamesHubView.swift").read_text(encoding="utf-8")
    assert "struct DrawAndGuessGameView:" in games_src, "U62 violation: Vẽ và đoán must have a dedicated game view"

    for feat_file in (ROOT / "ios" / "UsTwo" / "Features").rglob("*.swift"):
        feat_text = re.sub(r"//[^\n]*", "", feat_file.read_text(encoding="utf-8"))
        assert "10.7769" not in feat_text and "106.7009" not in feat_text, f"B03 violation: hardcoded fallback coordinate in {feat_file.name}"
        assert "bitcoinsign" not in feat_text, f"U57/U59 violation: Bitcoin icon found in {feat_file.name}"

    # V6 structural & asset isolation guards (Section 3.2, 4.1, 7.1, 7.2)
    home_src = re.sub(r"//[^\n]*", "", (ROOT / "ios" / "UsTwo" / "Features" / "Home" / "HomeTabView.swift").read_text(encoding="utf-8"))
    assert "quickTouchRow" not in home_src, "V6-01 violation: quickTouchRow must be removed from HomeTabView"
    assert "home_unseen_button" in home_src, "V6-02 violation: Home must expose unseen counter button"

    env_src = (ROOT / "ios" / "UsTwo" / "App" / "AppEnvironment.swift").read_text(encoding="utf-8")
    touch_route = env_src.split("case .touch(kind: _):", 1)[1].split("case .letter", 1)[0]
    assert "selectedTab = .home" in touch_route, "Removed touch notifications must fall back to Home"
    assert "quickInteractions" not in touch_route, "Removed touch notifications must not open deleted quick-touch UI"

    icons_root = ROOT / "ios" / "UsTwo" / "Resources" / "V6Icons.xcassets"
    for icon_name in ["us_icon_album", "us_icon_journal", "us_icon_letters", "us_icon_calendar", "us_icon_fun"]:
        png = icons_root / f"{icon_name}.imageset" / f"{icon_name}.png"
        assert png.is_file() and png.read_bytes().startswith(b"\x89PNG\r\n\x1a\n"), f"Missing bespoke V6 artwork PNG: {icon_name}"

    preview_assets = ROOT / "ios" / "UsTwoPreviewSupport" / "PreviewAssets.xcassets"
    assert preview_assets.is_dir(), "PreviewAssets.xcassets must live exclusively under UsTwoPreviewSupport"
    assert not (ROOT / "ios" / "UsTwo" / "PreviewAssets.xcassets").exists(), "Preview photos must NEVER be bundled into UsTwoCore/UsTwoFull"


def test_required_deliverable_docs_present():
    required_docs = [
        "README.md",
        "docs/SETUP.md",
        "docs/IOS-INSTALL.md",
        "docs/WINDOWS-SIDESTORE.md",
        "docs/WIDGETS-AND-NOTIFY.md",
        "docs/ARCHITECTURE.md",
        "docs/DATA.md",
        "docs/API.md",
        "docs/PRIVACY.md",
        "docs/DECISIONS.md",
        "docs/TRACEABILITY.md",
        "docs/TESTING.md",
        "docs/DEVICE-CHECKLIST.md",
    ]
    for rel in required_docs:
        path = ROOT / rel
        assert path.is_file() and path.stat().st_size > 400, f"Missing or incomplete deliverable doc: {rel}"


def test_companions_scriptable_notify_and_ci_pipeline_files():
    import json
    import hashlib

    # 1. Scriptable backup
    sc = (ROOT / "scriptable" / "UsTwoPhoto.js").read_text(encoding="utf-8")
    for api in ["ListWidget", "Request", "Keychain", "Script.setWidget", "Script.complete", "config.runsInWidget"]:
        assert api in sc, f"Missing official Scriptable API '{api}' in UsTwoPhoto.js"

    # 2. UsTwo Notify PWA
    manifest = json.loads((ROOT / "web" / "notify" / "manifest.webmanifest").read_text(encoding="utf-8"))
    assert manifest["display"] == "standalone"
    assert manifest["id"] and manifest["scope"] and manifest["start_url"]
    for icon in manifest["icons"]:
        icon_file = ROOT / "web" / "notify" / icon["src"]
        assert icon_file.is_file() and icon_file.read_bytes().startswith(b"\x89PNG\r\n\x1a\n")
    auth_source = ROOT / "AuthArtwork.xcassets"
    auth_bundle = ROOT / "ios" / "UsTwo" / "Resources" / "AuthArtwork.xcassets"
    auth_imagesets = sorted(auth_source.glob("*.imageset"))
    assert len(auth_imagesets) == 6
    assert sorted(path.name for path in auth_imagesets) == sorted(path.name for path in auth_bundle.glob("*.imageset"))
    for imageset in auth_imagesets:
        source = next(imageset.glob("*.png"))
        bundled = auth_bundle / imageset.name / source.name
        assert bundled.is_file()
        assert hashlib.sha256(source.read_bytes()).digest() == hashlib.sha256(bundled.read_bytes()).digest()
    notify_art = ROOT / "web" / "notify" / "art"
    assert len(list(notify_art.glob("*.png"))) == 5
    for image in notify_art.glob("*.png"):
        assert image.read_bytes().startswith(b"\x89PNG\r\n\x1a\n")
    notify_assets = ROOT / "ios" / "UsTwo" / "Resources" / "NotifyArtwork.xcassets"
    for asset_name in ("notify-bell", "notify-connected"):
        source = notify_art / f"{asset_name}.png"
        bundled = notify_assets / f"{asset_name}.imageset" / f"{asset_name}.png"
        assert bundled.is_file()
        assert hashlib.sha256(source.read_bytes()).digest() == hashlib.sha256(bundled.read_bytes()).digest()
    for icon_name in ("apple-touch-icon.png", "icon-192.png", "icon-512.png"):
        icon_file = ROOT / "web" / "notify" / "icons" / icon_name
        assert icon_file.is_file() and icon_file.read_bytes().startswith(b"\x89PNG\r\n\x1a\n")
    sw = (ROOT / "web" / "notify" / "sw.js").read_text(encoding="utf-8")
    assert "showNotification" in sw and "notificationclick" in sw and "event.waitUntil" in sw

    # 3. GitHub Actions IPA workflow & scripts (Section 9)
    wf = yaml.safe_load((ROOT / ".github" / "workflows" / "ios-ipa.yml").read_text(encoding="utf-8"))
    assert "workflow_dispatch" in wf[True] or "workflow_dispatch" in wf.get("on", {})
    for rel in [
        "scripts/ci/build-ipa.sh",
        "scripts/ci/verify-ipa.sh",
        "scripts/ci/build-companions.sh",
        "scripts/Build-UsTwo.ps1",
        "scripts/webpush/generate-vapid.mjs",
        "scripts/webpush/check-config.mjs",
        "supabase/functions/widget-api/index.ts",
        "supabase/functions/web-push-api/index.ts",
    ]:
        assert (ROOT / rel).is_file(), f"Missing required Section 5.5/9 file: {rel}"


@pytest.fixture(scope="module")
def migrated_postgresql():
    dsn = os.environ.get("USTWO_TEST_PG_DSN")
    if not dsn:
        pytest.skip("USTWO_TEST_PG_DSN not set (start local Postgres/Docker to run live SQL RLS assertions)")

    import psycopg

    with psycopg.connect(dsn, autocommit=True) as conn:
        with conn.cursor() as cur:
            cur.execute("DROP SCHEMA IF EXISTS public CASCADE; CREATE SCHEMA public;")
            cur.execute("CREATE SCHEMA IF NOT EXISTS auth;")
            cur.execute("""
                DO $$
                BEGIN
                  IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'anon') THEN CREATE ROLE anon NOLOGIN; END IF;
                  IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'authenticated') THEN CREATE ROLE authenticated NOLOGIN; END IF;
                  IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'service_role') THEN CREATE ROLE service_role NOLOGIN BYPASSRLS; END IF;
                END $$;
            """)
            cur.execute(
                "CREATE TABLE IF NOT EXISTS auth.users (id UUID PRIMARY KEY, email TEXT UNIQUE);"
                    "ALTER TABLE auth.users ADD COLUMN IF NOT EXISTS encrypted_password TEXT, "
                    "ADD COLUMN IF NOT EXISTS email_confirmed_at TIMESTAMPTZ;"
                "CREATE OR REPLACE FUNCTION auth.uid() RETURNS UUID LANGUAGE sql STABLE AS $$ "
                "SELECT NULLIF(current_setting('request.jwt.claim.sub', true), '')::uuid; $$;"
            )
            cur.execute("TRUNCATE auth.users CASCADE;")
            for name, sql in load_all_migrations():
                cur.execute(sql)
    return dsn


def test_live_postgresql_migrations_and_rls_ac01_to_ac18(migrated_postgresql):
    import psycopg

    with psycopg.connect(migrated_postgresql, autocommit=True) as conn:
        with conn.cursor() as cur:
            ac_sql = (ROOT / "supabase" / "tests" / "pgtap" / "01_ac_rls_and_rpcs.sql").read_text(encoding="utf-8")
            cur.execute(ac_sql)
            gallery_sql = (ROOT / "supabase" / "tests" / "pgtap" / "02_memory_pin_gallery.sql").read_text(encoding="utf-8")
            cur.execute(gallery_sql)
            gallery_migration = (ROOT / "supabase" / "migrations" / "20261229000006_memory_pin_gallery.sql").read_text(encoding="utf-8")
            cur.execute(gallery_migration)
            assert cur.execute("SELECT to_regclass('public.memory_pin_photos')").fetchone()[0] == "memory_pin_photos"
            anniversary_migration = (ROOT / "supabase" / "migrations" / "20261229000007_anniversary_media_and_pin_video.sql").read_text(encoding="utf-8")
            cur.execute(anniversary_migration)
            assert cur.execute("SELECT to_regclass('public.anniversary_media_attachments')").fetchone()[0] == "anniversary_media_attachments"


def test_private_invitation_claim_pair_confirmation_and_device_serialization(migrated_postgresql):
    from concurrent.futures import ThreadPoolExecutor
    from uuid import uuid4

    import psycopg

    inviter, invitee = (uuid4() for _ in range(2))
    invited_device = uuid4()
    invitation_email = f"{uuid4()}@auth.test"

    with psycopg.connect(migrated_postgresql, autocommit=True) as conn:
        def scalar(sql, params=()):
            return conn.execute(sql, params).fetchone()[0]

        conn.execute(
            "INSERT INTO auth.users(id,email,email_confirmed_at) VALUES (%s,%s,now())",
                (inviter, f"{inviter}@auth.test"),
        )
        conn.execute("INSERT INTO public.profiles(id,display_name) VALUES (%s,'An')", (inviter,))
        conn.execute("INSERT INTO public.couple_invite_hosts(user_id) VALUES (%s)", (inviter,))

        def scope(user, device=None):
            scalar("SELECT set_config('request.jwt.claim.sub', %s, false)", (str(user),))
            scalar("SELECT set_config('app.device_session_id', %s, false)", (str(device) if device else "",))

        def register_concurrently(name):
            with psycopg.connect(migrated_postgresql, autocommit=True) as other:
                other.execute("SELECT set_config('request.jwt.claim.sub', %s, false)", (str(inviter),))
                other.execute("SELECT set_config('app.device_session_id', '', false)")
                return other.execute(
                    "SELECT public.register_or_verify_device(%s,%s)",
                    (name + "-device", name),
                ).fetchone()[0]

        with ThreadPoolExecutor(max_workers=2) as pool:
            registrations = list(pool.map(register_concurrently, ["Phone A", "Phone B"]))
        assert sum(item["status"] == "active" for item in registrations) == 1
        assert sum(item["status"] == "replacement_required" for item in registrations) == 1
        active_inviter_device = next(item["device_session_id"] for item in registrations if item["status"] == "active")

        scope(inviter, active_inviter_device)
        prepared = scalar(
            "SELECT public.prepare_couple_invitation(%s,NULL)",
            (invitation_email,),
        )
        invitation_id = prepared["id"]
        assert scalar(
            "SELECT public.invitation_auth_identity(%s)->>'exists'",
            (invitation_id,),
        ) == "false"
        assert scalar("SELECT public.complete_invitation_email(%s,true)", (invitation_id,)) is True
        conn.execute(
            "INSERT INTO auth.users(id,email,email_confirmed_at) VALUES (%s,%s,now())",
            (invitee, invitation_email),
        )
        scope(invitee)
        inspected = scalar("SELECT public.inspect_couple_invitation(%s)", (invitation_id,))
        assert inspected["email"] == invitation_email
        assert inspected["requires_password"] is True
        conn.execute(
            "UPDATE auth.users SET encrypted_password='test-hash' WHERE id=%s",
            (invitee,),
        )
        assert scalar(
            "SELECT public.prepare_invited_profile(%s,'Bình')",
            (invitation_id,),
        ) is True
        scalar(
            "SELECT set_config('app.device_session_id', %s, false)",
            (str(invited_device),),
        )
        conn.execute(
            "INSERT INTO public.device_sessions(id,user_id,device_identifier,device_name) VALUES (%s,%s,%s,'iPhone')",
            (invited_device, invitee, str(invited_device)),
        )
        pair_id = scalar("SELECT public.claim_couple_invitation(%s)", (invitation_id,))
        assert scalar("SELECT public.claim_couple_invitation(%s)", (invitation_id,)) == pair_id

        pair_version = scalar("SELECT pair_version FROM public.couples WHERE id=%s", (pair_id,))
        assert scalar(
            "SELECT public.confirm_pair_version(%s,'Bình',true,%s)->>'status'",
            (pair_id, pair_version),
        ) == "pending"
        scope(inviter, active_inviter_device)
        assert scalar(
            "SELECT public.confirm_pair_version(%s,'An',true,%s)->>'status'",
            (pair_id, pair_version),
        ) == "active"
        assert scalar("SELECT status FROM public.couples WHERE id=%s", (pair_id,)) == "active"

        disconnected = scalar("SELECT public.disconnect_pair(%s,true)", (pair_id,))
        repeated = scalar("SELECT public.disconnect_pair(%s,true)", (pair_id,))
        assert repeated["pair_version"] == disconnected["pair_version"]
        assert scalar("SELECT status FROM public.couples WHERE id=%s", (pair_id,)) == "disconnected"


def test_widget_live_permissions_locations_pairing_and_seen(migrated_postgresql):
    from concurrent.futures import ThreadPoolExecutor
    from uuid import uuid4

    import psycopg

    a, b, c, d = (uuid4() for _ in range(4))
    pair, other_pair, device_a, device_b = (uuid4() for _ in range(4))
    photo, video, seen, future, one_time, hidden, recalled, chat, old_pair, cross_pair = (uuid4() for _ in range(10))
    with psycopg.connect(migrated_postgresql, autocommit=True) as conn:
        def execute(sql, params=()):
            return conn.execute(sql, params)

        def scalar(sql, params=()):
            return execute(sql, params).fetchone()[0]

        def scope(user, device):
            scalar("SELECT set_config('request.jwt.claim.sub', %s, false)", (str(user),))
            scalar("SELECT set_config('request.headers', json_build_object('x-ustwo-device-session', %s::text)::text, false)", (str(device),))

        for user, name in [(a, 'Anh'), (b, 'Bình'), (c, 'Cúc'), (d, 'Dung')]:
            execute('INSERT INTO auth.users(id, email) VALUES (%s, %s)', (user, f'{user}@widget.test'))
            execute('INSERT INTO public.profiles(id, display_name) VALUES (%s, %s)', (user, name))
        for couple_id, first, second in [(pair, a, b), (other_pair, c, d)]:
            execute("""INSERT INTO public.couples(id, status, pair_version, timezone, start_date, day_counter_label)
                VALUES (%s, 'active', 2, 'Asia/Ho_Chi_Minh', date_trunc('day', now() AT TIME ZONE 'Asia/Ho_Chi_Minh')
                AT TIME ZONE 'Asia/Ho_Chi_Minh', 'ngày đồng hành')""", (couple_id,))
            execute("INSERT INTO public.couple_members(couple_id, user_id, seat, confirmed_at) VALUES (%s, %s, 1, now()), (%s, %s, 2, now())",
                    (couple_id, first, couple_id, second))
        for user, device in [(a, device_a), (b, device_b)]:
            execute("INSERT INTO public.device_sessions(id, user_id, device_identifier, device_name) VALUES (%s,%s,%s,'Fixture')",
                    (device, user, str(device)))
            execute("INSERT INTO public.sharing_settings(user_id, couple_id) VALUES (%s, %s)", (user, pair))

        def start(code, purpose):
            return scalar("SELECT public.start_widget_pairing('local-test', %s, %s, 'secret-a', 'Fixture')", (purpose, code))

        def claim(pairing, token, cancel=False):
            return scalar("SELECT public.claim_widget_pairing(%s, 'secret-a', %s, %s)", (pairing, token, cancel))

        def approve(code, purpose, extras=False):
            return scalar("SELECT public.approve_companion_pairing(%s,%s,%s)", (code, purpose, extras))

        pairing_id = start('AQ2W3E', 'widgetkit')['pairing_id']
        assert start('AQ2W3E', 'scriptable')['error'] == 'CODE_COLLISION'
        assert claim(pairing_id, 'pre-approval') == {'status': 'pending_approval'}
        assert scalar("SELECT public.claim_widget_pairing(%s, 'wrong', 'test', false)", (pairing_id,))['error'] == 'INVALID_SECRET'
        scope(b, device_a)
        assert approve('AQ2W3E', 'widgetkit')['error'] == 'ACTIVE_DEVICE_SESSION_REQUIRED'
        scope(b, device_b)
        assert approve('AQ2W3E', 'scriptable')['error'] == 'PAIRING_PURPOSE_MISMATCH'
        assert approve('AQ2W3E', 'widgetkit', True)['status'] == 'approved'
        assert approve('AQ2W3E', 'widgetkit')['error'] == 'PAIRING_CODE_ALREADY_USED'

        def concurrent_claim(token):
            with psycopg.connect(migrated_postgresql, autocommit=True) as second:
                return token, second.execute("SELECT public.claim_widget_pairing(%s, 'secret-a', %s, false)", (pairing_id, token)).fetchone()[0]

        with ThreadPoolExecutor(max_workers=2) as pool:
            outcomes = list(pool.map(concurrent_claim, ['widget-test-first', 'widget-test-second']))
        assert sum('grant_id' in result for _, result in outcomes) == 1
        assert sum(result.get('error') == 'PAIRING_NOT_CLAIMABLE' for _, result in outcomes) == 1
        widget_token, widget_grant = next((token, result['grant_id']) for token, result in outcomes if 'grant_id' in result)

        cancelled = start('AQ2W3F', 'scriptable')['pairing_id']
        assert claim(cancelled, 'no-grant', True) == {'status': 'cancelled'}
        assert approve('AQ2W3F', 'scriptable')['error'] == 'PAIRING_CODE_CANCELLED'
        expires = start('AQ2W3G', 'scriptable')['pairing_id']
        execute("UPDATE public.companion_pairings SET expires_at = now() - interval '1 second' WHERE id = %s", (expires,))
        assert approve('AQ2W3G', 'scriptable')['error'] == 'PAIRING_CODE_EXPIRED'
        assert claim(expires, 'expired')['error'] == 'PAIRING_EXPIRED'

        script_pair = start('AQ2W3H', 'scriptable')['pairing_id']
        assert approve('AQ2W3H', 'scriptable')['status'] == 'approved'
        assert claim(script_pair, 'scriptable-test')['companion_type'] == 'scriptable'
        notify_pair = start('AQ2W3J', 'notify')['pairing_id']
        assert approve('AQ2W3J', 'notify')['status'] == 'approved'
        assert claim(notify_pair, 'notify-test')['companion_type'] == 'notify'

        def add_moment(mid, *, couple_id=pair, viewer_version=2, person=a, kind='photo', age=0,
                       unlocked=True, once=False, allowed=True, removed=False, thumbnail=True, chat_only=False):
            media = uuid4()
            path = f'{couple_id}/{media}'
            execute("""INSERT INTO public.media(id,couple_id,owner_id,pair_version,storage_path,thumbnail_path,media_kind,
                mime_type,byte_size,status,is_one_time,unlock_at) VALUES (%s,%s,%s,%s,%s,%s,%s,'image/jpeg',50,'ready',%s,
                CASE WHEN %s THEN NULL ELSE now() + interval '1 day' END)""",
                    (media, couple_id, person, viewer_version, path + '/original', path + '/thumb.jpg' if thumbnail else None, kind, once, unlocked))
            if chat_only:
                execute("""INSERT INTO public.messages(id,couple_id,sender_id,pair_version,client_message_id,kind,media_id)
                    VALUES (%s,%s,%s,%s,%s,'photo',%s)""", (mid, couple_id, person, viewer_version, str(mid), media))
            else:
                execute("""INSERT INTO public.moments(id,couple_id,sender_id,pair_version,client_moment_id,media_id,caption,allow_widget,recalled_at,created_at)
                    VALUES (%s,%s,%s,%s,%s,%s,'[style:serif:#FFFFFF] Hoàng hôn',%s,CASE WHEN %s THEN now() ELSE NULL END,
                            now() - make_interval(secs => %s))""",
                        (mid, couple_id, person, viewer_version, str(mid), media, allowed, removed, age))

        add_moment(video, kind='video', age=10, thumbnail=False)
        add_moment(photo, age=20)
        add_moment(seen, age=25)
        add_moment(future, unlocked=False)
        add_moment(one_time, once=True)
        add_moment(hidden, allowed=False)
        add_moment(recalled, removed=True)
        add_moment(chat, chat_only=True)
        add_moment(old_pair, viewer_version=1)
        add_moment(cross_pair, couple_id=other_pair, person=c)
        execute("INSERT INTO public.moment_views(viewer_id,couple_id,pair_version,moment_id) VALUES (%s,%s,2,%s),(%s,%s,2,%s)",
                (b, pair, seen, a, pair, photo))

        def read(moment=None, token=widget_token):
            return scalar('SELECT public.read_widget_content(%s,%s)', (token, moment))

        latest = read()
        assert latest['moment_id'] == str(video) and latest['media_kind'] == 'video'
        assert 'thumbnail_path' not in latest and latest['caption'] == 'Hoàng hôn'
        assert latest['additional_unseen_count'] == 1 and latest['love_days_count'] == 1
        assert latest['day_counter_label'] == 'ngày đồng hành'
        assert read(photo)['storage_thumbnail_path'].endswith('/thumb.jpg')
        for blocked in [future, one_time, hidden, recalled, chat, old_pair, cross_pair]:
            assert read(blocked)['error'] == 'MOMENT_FORBIDDEN'
        assert read(token='notify-test')['error'] == 'UNAUTHORIZED_OR_REVOKED'
        assert 'love_days_count' not in read(token='scriptable-test')
        assert scalar('SELECT count(*) FROM public.moment_views') == 2
        assert scalar('SELECT public.can_open_widget_moment(%s,%s)', (pair, video))
        assert not scalar('SELECT public.can_open_widget_moment(%s,%s)', (pair, future))
        execute("SELECT public.mark_moment_seen(%s,%s)", (pair, photo))
        assert read()['additional_unseen_count'] == 0

        for user, device, lat in [(a, device_a, 21.0), (b, device_b, 21.02)]:
            execute("""INSERT INTO public.location_grants(user_id,couple_id,pair_version,mode,precision_level)
                VALUES (%s,%s,2,'smart','precise')""", (user, pair))
            execute("""INSERT INTO public.latest_locations(user_id,couple_id,pair_version,grant_version,device_session_id,
                latitude,longitude,accuracy_meters,precision_level,place_label,measured_at,expires_at)
                VALUES (%s,%s,2,1,%s,%s,105,24,'precise','Địa chỉ hợp lệ',now(),now()+interval '2 hours')""",
                    (user, pair, device, lat))
        execute("INSERT INTO public.saved_places(owner_id,couple_id,name,latitude,longitude) VALUES (%s,%s,'Trường học',21,105),(%s,%s,'Nhãn nhầm người',21,105)",
                (a, pair, b, pair))
        latest = read()
        assert latest['partner_location_label'] == 'Trường học' and 2100 < latest['distance_meters'] < 2300
        assert 'latitude' not in latest and 'longitude' not in latest
        assert scalar('SELECT public.read_partner_location(%s)', (pair,))['matched_place_name'] == 'Trường học'
        execute("UPDATE public.latest_locations SET measured_at = now() - interval '31 minutes' WHERE user_id = %s", (b,))
        assert 'distance_meters' not in read()
        execute("UPDATE public.latest_locations SET measured_at = now() - interval '31 minutes' WHERE user_id = %s", (a,))
        assert read()['location_state'] == 'stale'
        execute("UPDATE public.latest_locations SET accuracy_meters = 301 WHERE user_id = %s", (a,))
        assert 'partner_location_label' not in read()
        execute("UPDATE public.latest_locations SET accuracy_meters = 24, expires_at = now() WHERE user_id = %s", (a,))
        assert 'location_state' not in read()
        execute("UPDATE public.latest_locations SET measured_at = now(), expires_at = now() + interval '2 hours' WHERE couple_id = %s", (pair,))
        scope(a, device_a)
        visibility = scalar('SELECT public.widget_visibility(%s,NULL,false,NULL,false)', (pair,))
        assert visibility == {'photos': True, 'caption': False, 'location': True, 'distance': False}
        latest = read()
        assert 'caption' not in latest and 'distance_meters' not in latest and latest['partner_location_label'] == 'Trường học'
        scalar('SELECT public.widget_visibility(%s,NULL,NULL,false,NULL)', (pair,))
        assert 'partner_location_label' not in read()
        assert scalar("SELECT mode FROM public.location_grants WHERE user_id = %s", (a,)) == 'smart'

        scope(b, device_b)
        scalar('SELECT public.widget_visibility(%s,false)', (pair,))
        assert read()['moment_id'] is None and 'additional_unseen_count' not in read()
        assert read(photo)['error'] == 'MOMENT_FORBIDDEN'
        assert not scalar('SELECT public.can_open_widget_moment(%s,%s)', (pair, photo))
        scalar('SELECT public.widget_visibility(%s,true)', (pair,))
        execute('UPDATE public.moments SET allow_widget = false WHERE id = %s', (video,))
        assert read()['moment_id'] == str(photo) and read(video)['error'] == 'MOMENT_FORBIDDEN'

        execute("UPDATE public.widget_grants SET expires_at = now() WHERE token_hash = 'scriptable-test'")
        assert read(token='scriptable-test')['error'] == 'UNAUTHORIZED_OR_REVOKED'
        execute('UPDATE public.couples SET pair_version = 3 WHERE id = %s', (pair,))
        assert read()['error'] == 'UNAUTHORIZED_OR_REVOKED'
        execute('UPDATE public.couples SET pair_version = 2 WHERE id = %s', (pair,))
        assert scalar('SELECT public.revoke_companion_grant(%s)', (widget_grant,))['revoked']
        assert read()['error'] == 'UNAUTHORIZED_OR_REVOKED'
        assert not scalar('SELECT public.can_open_widget_moment(%s,%s)', (pair, photo))
        assert scalar("SELECT is_active FROM public.widget_grants WHERE token_hash = 'notify-test'")
        assert scalar("SELECT public.revoke_widget_token('notify-test')")
        assert not scalar("SELECT is_active FROM public.widget_grants WHERE token_hash = 'notify-test'")

        execute('SET ROLE authenticated')
        with pytest.raises(psycopg.errors.InsufficientPrivilege):
            read()
        execute('RESET ROLE')
