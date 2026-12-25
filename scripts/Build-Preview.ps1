<#
.SYNOPSIS
  Một lệnh trên Windows 11 để build hoặc tải UsTwo-Simulator.app.zip cho Appetize từ GitHub Actions,
  đối chiếu SHA-256 và in đường dẫn tuyệt đối sẵn sàng upload lên https://appetize.io/upload.
.EXAMPLE
  ./scripts/Build-Preview.ps1
  ./scripts/Build-Preview.ps1 -RunId 123456789
#>
param(
    [string]$Repo = "",
    [string]$Ref = "",
    [string]$RunId = ""
)

$ErrorActionPreference = "Stop"
$RepoRoot = Split-Path -Parent $PSScriptRoot
Set-Location $RepoRoot

Write-Host "=== UsTwo Preview (Appetize) Windows Downloader & Builder ===" -ForegroundColor Cyan

if (-not (Get-Command gh -ErrorAction SilentlyContinue)) {
    Write-Error "Chưa cài GitHub CLI (gh)."
    exit 1
}
gh auth status 2>&1 | Out-Null
if ($LASTEXITCODE -ne 0) {
    Write-Error "Chưa đăng nhập GitHub CLI. Hãy chạy: gh auth login --web"
    exit 1
}

if ([string]::IsNullOrWhiteSpace($Repo)) {
    $remoteUrl = (git remote get-url origin 2>$null)
    if ($remoteUrl -match "github\.com[:/]([^/]+/[^/.]+)(?:\.git)?$") {
        $Repo = $Matches[1]
    } else {
        Write-Error "Không xác định được GitHub repo. Truyền -Repo owner/name."
        exit 1
    }
}

if ([string]::IsNullOrWhiteSpace($Ref)) {
    $Ref = (git rev-parse --abbrev-ref HEAD).Trim()
}

$RunUrl = ""
if ([string]::IsNullOrWhiteSpace($RunId)) {
    $RequestId = "prev-$(Get-Date -Format 'yyyyMMdd-HHmmss')-$([guid]::NewGuid().ToString().Substring(0,6))"
    Write-Host "Dispatching ios-simulator-preview.yml (Repo=$Repo, Ref=$Ref, RequestId=$RequestId)..." -ForegroundColor Cyan
    gh workflow run ios-simulator-preview.yml --repo $Repo --ref $Ref -f request_id=$RequestId
    if ($LASTEXITCODE -ne 0) {
        Write-Error "Không dispatch được ios-simulator-preview.yml (workflow cần tồn tại trên nhánh mặc định hoặc dùng tag ustwo-preview-*)."
        exit 1
    }

    for ($i = 0; $i -lt 24; $i++) {
        Start-Sleep -Seconds 5
        $runs = gh run list --repo $Repo --workflow ios-simulator-preview.yml --limit 15 --json databaseId,displayTitle,url | ConvertFrom-Json
        $match = $runs | Where-Object { $_.displayTitle -like "*$RequestId*" } | Select-Object -First 1
        if ($match) {
            $RunId = "$($match.databaseId)"
            $RunUrl = $match.url
            break
        }
    }
    if ([string]::IsNullOrWhiteSpace($RunId)) {
        Write-Error "Không tìm thấy run khớp RequestId=$RequestId."
        exit 1
    }
    Write-Host "Theo dõi Run #$RunId : $RunUrl" -ForegroundColor Cyan
    gh run watch $RunId --repo $Repo --exit-status
    if ($LASTEXITCODE -ne 0) {
        gh run view $RunId --repo $Repo --log-failed
        exit 1
    }
} else {
    $meta = gh run view $RunId --repo $Repo --json url | ConvertFrom-Json
    $RunUrl = $meta.url
}

$TargetDir = Join-Path $RepoRoot "dist\preview\$RunId"
New-Item -ItemType Directory -Force -Path $TargetDir | Out-Null

$ArtifactName = "UsTwo-Appetize-$RunId"
Write-Host "Đang tải artifact $ArtifactName về $TargetDir..." -ForegroundColor Cyan
gh run download $RunId --repo $Repo -n $ArtifactName -D $TargetDir
if ($LASTEXITCODE -ne 0) {
    Write-Error "Không tải được artifact $ArtifactName."
    exit 1
}

$ZipPath = Join-Path $TargetDir "UsTwo-Simulator.app.zip"
$SumPath = Join-Path $TargetDir "SHA256SUMS.txt"
if (-not (Test-Path $ZipPath) -or -not (Test-Path $SumPath)) {
    Write-Error "Thiếu UsTwo-Simulator.app.zip hoặc SHA256SUMS.txt trong $TargetDir."
    exit 1
}

$ExpectedLine = (Get-Content $SumPath | Select-Object -First 1).Trim()
if ($ExpectedLine -match "^([0-9a-fA-F]{64})\s+") {
    $ExpectedHash = $Matches[1].ToLower()
    $ActualHash = (Get-FileHash -Path $ZipPath -Algorithm SHA256).Hash.ToLower()
    if ($ActualHash -ne $ExpectedHash) {
        Write-Error "SAI SHA-256! Kỳ vọng $ExpectedHash, thực tế $ActualHash."
        exit 1
    }
    Write-Host "[PASS SHA-256] $ZipPath" -ForegroundColor Green
    Write-Host "               SHA-256 : $ActualHash" -ForegroundColor Gray
}

Write-Host ""
Write-Host "=== SẴN SÀNG TẢI LÊN APPETIZE ===" -ForegroundColor Green
Write-Host "Đường dẫn ZIP : $ZipPath"
Write-Host "Run URL       : $RunUrl"
Write-Host "Trang upload  : https://appetize.io/upload"
Write-Host "Lưu ý         : KHÔNG giải nén hay nén lại UsTwo-Simulator.app.zip trên Windows." -ForegroundColor Yellow
