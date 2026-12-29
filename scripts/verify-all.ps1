<#
.SYNOPSIS
  Run all local automated checks available on Windows (secret scan, YAML/plist/Swift audit, Node Edge Function tests, Pytest backend & SQL contract tests).
#>
$ErrorActionPreference = "Stop"
$RepoRoot = Split-Path -Parent $PSScriptRoot
Set-Location $RepoRoot

Write-Host "=== [1/3] Secret Scan ===" -ForegroundColor Cyan
python scripts/secret-scan.py
if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }

if (Test-Path "supabase/tests/test_functions.mjs") {
    Write-Host "=== [2/3] Edge Function & Domain Logic Tests (Node) ===" -ForegroundColor Cyan
    node --test supabase/tests/test_functions.mjs supabase/tests/test_widgets.mjs
    if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
}

if (Test-Path "supabase/tests/test_backend_suite.py") {
    Write-Host "=== [3/3] Backend Schema, RLS, XcodeGen & Swift Contract Tests (Pytest) ===" -ForegroundColor Cyan
    python -m pytest -v supabase/tests/test_backend_suite.py
    if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
}

Write-Host "=== ALL LOCAL CHECKS PASSED ===" -ForegroundColor Green
