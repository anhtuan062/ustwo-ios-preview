#!/usr/bin/env python3
"""Scan repository for accidentally committed secrets, keys, or personal Apple IDs."""
from __future__ import annotations

import pathlib
import re
import sys

ROOT = pathlib.Path(__file__).resolve().parent.parent

FORBIDDEN_FILENAMES = {
    ".env",
    "Secrets.xcconfig",
    "ExportOptions.plist",
}
FORBIDDEN_EXTENSIONS = {".p8", ".p12", ".cer", ".mobileprovision", ".provisionprofile"}

SECRET_PATTERNS = [
    ("Private Key Block", re.compile(r"-----BEGIN (?:EC |RSA |)PRIVATE KEY-----")),
    ("Supabase Service Role JWT", re.compile(r"eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9\.[A-Za-z0-9_-]{30,}\.[A-Za-z0-9_-]{20,}")),
    ("Hardcoded APNs Key ID", re.compile(r"APNS_KEY_ID\s*=\s*[A-Z0-9]{10}\b")),
    ("Hardcoded Real Apple Team ID", re.compile(r"USTWO_DEVELOPMENT_TEAM\s*=\s*[A-Z0-9]{10}\b")),
]

IGNORE_DIRS = {".git", "node_modules", ".pytest_cache", "__pycache__", "build", "DerivedData", ".build"}


def main() -> int:
    findings: list[str] = []
    for path in ROOT.rglob("*"):
        if any(part in IGNORE_DIRS for part in path.parts):
            continue
        if not path.is_file():
            continue
        rel = path.relative_to(ROOT).as_posix()
        if path.name in FORBIDDEN_FILENAMES:
            findings.append(f"Forbidden secret file committed/present: {rel}")
        if path.suffix.lower() in FORBIDDEN_EXTENSIONS:
            findings.append(f"Forbidden signing credential file: {rel}")
        if path.name == "secret-scan.py" or path.suffix.lower() in {".png", ".jpg", ".jpeg", ".xcarchive", ".ipa"}:
            continue
        try:
            text = path.read_text(encoding="utf-8", errors="ignore")
        except OSError:
            continue
        for label, pattern in SECRET_PATTERNS:
            for match in pattern.finditer(text):
                snippet = match.group(0)[:24]
                if "YOUR_" in snippet or "EXAMPLE" in snippet or "test-jwt" in snippet:
                    continue
                findings.append(f"{label} in {rel}: {snippet}...")

    if findings:
        print("SECRET SCAN FAILED:")
        for item in findings:
            print(f"  - {item}")
        return 1
    print("SECRET SCAN PASS: 0 secrets or signing credentials detected.")
    return 0


if __name__ == "__main__":
    sys.exit(main())
