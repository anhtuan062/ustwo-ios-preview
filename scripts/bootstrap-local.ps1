<#
.SYNOPSIS
  Bootstrap local UsTwo backend & run verification on Windows 11 / WSL2.
#>
param(
    [switch]$StartSupabase,
    [switch]$RunTests
)

$ErrorActionPreference = "Stop"
$RepoRoot = Split-Path -Parent $PSScriptRoot
Set-Location $RepoRoot

Write-Host "=== UsTwo Local Bootstrap (Windows) ===" -ForegroundColor Cyan

# 1. Check basic tooling
$tools = @("node", "python", "docker", "git")
foreach ($t in $tools) {
    $cmd = Get-Command $t -ErrorAction SilentlyContinue
    if ($cmd) {
        Write-Host "[OK] $t -> $($cmd.Source)" -ForegroundColor Green
    } else {
        Write-Host "[MISSING] $t" -ForegroundColor Yellow
    }
}

# 2. Validate .env.example existence
if (-not (Test-Path "$RepoRoot\supabase\.env.example")) {
    Write-Host "[WARN] supabase/.env.example chưa tồn tại." -ForegroundColor Yellow
} else {
    Write-Host "[OK] supabase/.env.example sẵn sàng." -ForegroundColor Green
}

# 3. Optional Supabase local start
if ($StartSupabase) {
    $supa = Get-Command supabase -ErrorAction SilentlyContinue
    if ($supa) {
        Write-Host "Khởi chạy Supabase local..." -ForegroundColor Cyan
        supabase start
    } else {
        Write-Host "Chưa cài Supabase CLI. Dùng: npx supabase start (yêu cầu Docker Desktop đang chạy)." -ForegroundColor Yellow
    }
}

# 4. Run verification
if ($RunTests -or -not $StartSupabase) {
    & "$PSScriptRoot\verify-all.ps1"
}
