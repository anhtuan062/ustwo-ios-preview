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
    for row_title in ["Album ảnh", "Nhật ký", "Thư", "Lịch chung", "Góc vui", "Cài đặt"]:
        assert f'"{row_title}"' in us_tab_src, f"Missing M05 hub label '{row_title}' in UsTabView.swift"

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
        "STATUS.md",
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


def test_live_postgresql_migrations_and_rls_ac01_to_ac18():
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
                "CREATE OR REPLACE FUNCTION auth.uid() RETURNS UUID LANGUAGE sql STABLE AS $$ "
                "SELECT NULLIF(current_setting('request.jwt.claim.sub', true), '')::uuid; $$;"
            )
            for name, sql in load_all_migrations():
                cur.execute(sql)
            ac_sql = (ROOT / "supabase" / "tests" / "pgtap" / "01_ac_rls_and_rpcs.sql").read_text(encoding="utf-8")
            cur.execute(ac_sql)
