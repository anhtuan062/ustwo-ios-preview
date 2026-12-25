<#
.SYNOPSIS
  Một lệnh duy nhất trên Windows 11 để kích hoạt GitHub Actions build IPA (Core/Full/Both) + Companions,
  theo dõi đúng run theo request_id, tải về dist/<run-id>/ và đối chiếu SHA-256.
.EXAMPLE
  ./scripts/Build-UsTwo.ps1 -Variant both
#>
param(
    [ValidateSet("both", "full", "core")]
    [string]$Variant = "both",
    [string]$Repo = "",
    [string]$Ref = "",
    [int]$PollTimeoutMinutes = 40
)

$ErrorActionPreference = "Stop"
$RepoRoot = Split-Path -Parent $PSScriptRoot
Set-Location $RepoRoot

Write-Host "=== UsTwo Windows -> GitHub Actions IPA Builder ===" -ForegroundColor Cyan

# 1. Verify GitHub CLI & authentication (never requires PAT in repo)
if (-not (Get-Command gh -ErrorAction SilentlyContinue)) {
    Write-Error "Chưa cài GitHub CLI (gh). Cài đặt tại https://cli.github.com/ rồi chạy 'gh auth login'."
    exit 1
}

$authCheck = gh auth status 2>&1
if ($LASTEXITCODE -ne 0) {
    Write-Host "Bạn chưa đăng nhập GitHub CLI. Hãy chạy: gh auth login --web" -ForegroundColor Yellow
    Write-Error "Chưa xác thực GitHub CLI."
    exit 1
}

# 2. Auto-detect Repo & Ref if omitted
if ([string]::IsNullOrWhiteSpace($Repo)) {
    $remoteUrl = (git remote get-url origin 2>$null)
    if ($remoteUrl -match "github\.com[:/]([^/]+/[^/.]+)(?:\.git)?$") {
        $Repo = $Matches[1]
    } else {
        Write-Error "Không tự phát hiện được GitHub repo từ origin. Hãy truyền -Repo owner/name."
        exit 1
    }
}

if ([string]::IsNullOrWhiteSpace($Ref)) {
    $Ref = (git rev-parse --abbrev-ref HEAD).Trim()
}

$RequestId = "req-$(Get-Date -Format 'yyyyMMdd-HHmmss')-$([guid]::NewGuid().ToString().Substring(0,6))"
Write-Host "Repo: $Repo | Ref: $Ref | Variant: $Variant | RequestId: $RequestId" -ForegroundColor Green

# 3. Dispatch workflow with unique RequestId
gh workflow run ios-ipa.yml --repo $Repo --ref $Ref -f variant=$Variant -f request_id=$RequestId
if ($LASTEXITCODE -ne 0) {
    Write-Error "Không thể kích hoạt workflow ios-ipa.yml. Kiểm tra xem workflow đã có trên nhánh $Ref và token có quyền 'workflow' chưa."
    exit 1
}

# 4. Locate exact run by RequestId in displayTitle (never blindly pick latest run!)
$RunId = $null
$RunUrl = ""
for ($i = 0; $i -lt 24; $i++) {
    Start-Sleep -Seconds 5
    $runsJson = gh run list --repo $Repo --workflow ios-ipa.yml --limit 15 --json databaseId,displayTitle,headBranch,url,status | ConvertFrom-Json
    $match = $runsJson | Where-Object { $_.displayTitle -like "*$RequestId*" } | Select-Object -First 1
    if ($match) {
        $RunId = $match.databaseId
        $RunUrl = $match.url
        break
    }
}

if (-not $RunId) {
    Write-Error "Không tìm thấy run khớp RequestId=$RequestId sau 120 giây."
    exit 1
}

Write-Host "Đã tìm thấy Run #$RunId : $RunUrl" -ForegroundColor Cyan

# 5. Watch run until completion
gh run watch $RunId --repo $Repo --exit-status
$WatchExit = $LASTEXITCODE
if ($WatchExit -ne 0) {
    Write-Host "Một số job trong Run #$RunId thất bại. Xem tóm tắt lỗi:" -ForegroundColor Yellow
    gh run view $RunId --repo $Repo --log-failed
}

# 6. Download available artifacts into isolated subdirectories under dist/<run-id>/
$TargetDir = Join-Path $RepoRoot "dist\$RunId"
New-Item -ItemType Directory -Force -Path $TargetDir | Out-Null

$artifacts = (gh api "repos/$Repo/actions/runs/$RunId/artifacts" | ConvertFrom-Json).artifacts
if (-not $artifacts -or $artifacts.Count -eq 0) {
    Write-Error "Run #$RunId không có artifact nào để tải."
    exit 1
}

$VerifiedCount = 0
$FailedChecks = @()

foreach ($art in $artifacts) {
    $subDir = Join-Path $TargetDir $art.name
    New-Item -ItemType Directory -Force -Path $subDir | Out-Null
    Write-Host "Đang tải artifact: $($art.name)..." -ForegroundColor Cyan
    gh run download $RunId --repo $Repo -n $art.name -D $subDir
    if ($LASTEXITCODE -ne 0) {
        $FailedChecks += "Không tải được artifact $($art.name)"
        continue
    }

    $sumFile = Join-Path $subDir "SHA256SUMS.txt"
    if (Test-Path $sumFile) {
        $lines = Get-Content $sumFile | Where-Object { $_.Trim() -ne "" }
        foreach ($line in $lines) {
            if ($line -match "^([0-9a-fA-F]{64})\s+\*?(.+)$") {
                $expectedHash = $Matches[1].ToLower()
                $fileName = $Matches[2].Trim()
                $filePath = Join-Path $subDir $fileName
                if (-not (Test-Path $filePath)) {
                    $FailedChecks += "Thiếu file $fileName trong $($art.name)"
                    continue
                }
                $actualHash = (Get-FileHash -Path $filePath -Algorithm SHA256).Hash.ToLower()
                if ($actualHash -ne $expectedHash) {
                    $FailedChecks += "SAI SHA-256 cho $filePath (kỳ vọng $expectedHash, thực tế $actualHash)"
                } else {
                    Write-Host "[PASS SHA-256] $filePath" -ForegroundColor Green
                    Write-Host "               SHA-256: $actualHash" -ForegroundColor Gray
                    $VerifiedCount++
                }
            }
        }
    }
}

Write-Host ""
Write-Host "=== TỔNG KẾT TẢI ARTIFACT ===" -ForegroundColor Cyan
Write-Host "Run URL      : $RunUrl"
Write-Host "Thư mục lưu  : $TargetDir"
Write-Host "File hợp lệ  : $VerifiedCount"

if ($FailedChecks.Count -gt 0 -or $WatchExit -ne 0) {
    foreach ($f in $FailedChecks) { Write-Host "[FAIL] $f" -ForegroundColor Red }
    exit 1
}

Write-Host "Sẵn sàng chép tệp .ipa vào iPhone và ký lại bằng SideStore (xem docs/WINDOWS-SIDESTORE.md)." -ForegroundColor Green
