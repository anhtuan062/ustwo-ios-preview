<#
.SYNOPSIS
  Một lệnh trên Windows 11 để build hoặc tải UsTwo-Simulator.app.zip cho Appetize từ GitHub Actions,
  đối chiếu SHA-256 và in đường dẫn tuyệt đối sẵn sàng upload lên https://appetize.io/upload.
.EXAMPLE
  ./scripts/Build-Preview.ps1
  ./scripts/Build-Preview.ps1 -RunId 51834678710
  ./scripts/Build-Preview.ps1 -VerifyDir dist\preview\51834678710
#>
param(
    [string]$Repo = "",
    [string]$Ref = "",
    [string]$RunId = "",
    [string]$VerifyDir = ""
)

$ErrorActionPreference = "Stop"
$RepoRoot = Split-Path -Parent $PSScriptRoot
Set-Location $RepoRoot

function Assert-PreviewChecksum {
    param(
        [Parameter(Mandatory = $true)][string]$ZipFile,
        [Parameter(Mandatory = $true)][string]$SumFile
    )
    if (-not (Test-Path $ZipFile)) {
        Write-Error "Thiếu tệp ZIP ứng dụng: $ZipFile"
        exit 1
    }
    if (-not (Test-Path $SumFile)) {
        Write-Error "Thiếu tệp SHA256SUMS.txt: $SumFile"
        exit 1
    }
    $expectedLine = (Get-Content $SumFile | Select-Object -First 1).Trim()
    if ($expectedLine -notmatch "^([0-9a-fA-F]{64})\s+") {
        Write-Error "Định dạng SHA256SUMS.txt không hợp lệ: $expectedLine"
        exit 1
    }
    $expectedHash = $Matches[1].ToLower()
    $actualHash = (Get-FileHash -Path $ZipFile -Algorithm SHA256).Hash.ToLower()
    if ($actualHash -ne $expectedHash) {
        Write-Error "SAI SHA-256! Từ chối tệp $ZipFile (kỳ vọng $expectedHash, thực tế $actualHash)."
        exit 1
    }
    return $actualHash
}

if (-not [string]::IsNullOrWhiteSpace($VerifyDir)) {
    $resolvedDir = (Resolve-Path $VerifyDir).Path
    $zip = Join-Path $resolvedDir "UsTwo-Simulator.app.zip"
    $sum = Join-Path $resolvedDir "SHA256SUMS.txt"
    $hash = Assert-PreviewChecksum -ZipFile $zip -SumFile $sum
    Write-Host "[PASS SHA-256] $zip ($hash)" -ForegroundColor Green
    exit 0
}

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
$RunCommit = ""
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
        $runs = gh run list --repo $Repo --workflow ios-simulator-preview.yml --limit 15 --json databaseId,displayTitle,url,headSha | ConvertFrom-Json
        $match = $runs | Where-Object { $_.displayTitle -like "*$RequestId*" } | Select-Object -First 1
        if ($match) {
            $RunId = "$($match.databaseId)"
            $RunUrl = $match.url
            $RunCommit = $match.headSha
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
    $meta = gh run view $RunId --repo $Repo --json url,headSha,conclusion | ConvertFrom-Json
    if ($LASTEXITCODE -ne 0) {
        Write-Error "Không đọc được thông tin RunId=$RunId."
        exit 1
    }
    $RunUrl = $meta.url
    $RunCommit = $meta.headSha
    if ($meta.conclusion -ne "success") {
        Write-Error "Run #$RunId chưa thành công (conclusion=$($meta.conclusion)). Xem log tại $RunUrl"
        exit 1
    }
}

$TargetDir = Join-Path $RepoRoot "dist\preview\$RunId"
$DownloadStage = Join-Path $TargetDir "_artifact"
if (Test-Path $DownloadStage) {
    Remove-Item -Recurse -Force $DownloadStage
}
New-Item -ItemType Directory -Force -Path $DownloadStage | Out-Null

$ArtifactName = "UsTwo-Appetize-$RunId"
Write-Host "Đang tải artifact $ArtifactName về $TargetDir..." -ForegroundColor Cyan
gh run download $RunId --repo $Repo -n $ArtifactName -D $DownloadStage
if ($LASTEXITCODE -ne 0) {
    Write-Error "Không tải được artifact $ArtifactName."
    exit 1
}

# Locate UsTwo-Simulator.app.zip and SHA256SUMS.txt regardless of nested artifact subpath (without unzipping the .app!)
$FoundZip = Get-ChildItem -Path $DownloadStage -Recurse -Filter "UsTwo-Simulator.app.zip" | Select-Object -First 1
$FoundSum = Get-ChildItem -Path $DownloadStage -Recurse -Filter "SHA256SUMS.txt" | Select-Object -First 1
$FoundInfo = Get-ChildItem -Path $DownloadStage -Recurse -Filter "build-info.json" | Select-Object -First 1

if (-not $FoundZip -or -not $FoundSum) {
    Write-Error "Thiếu UsTwo-Simulator.app.zip hoặc SHA256SUMS.txt trong artifact $ArtifactName."
    exit 1
}

$ZipPath = Join-Path $TargetDir "UsTwo-Simulator.app.zip"
$SumPath = Join-Path $TargetDir "SHA256SUMS.txt"
$InfoPath = Join-Path $TargetDir "build-info.json"

Copy-Item -Force $FoundZip.FullName $ZipPath
Copy-Item -Force $FoundSum.FullName $SumPath
if ($FoundInfo) {
    Copy-Item -Force $FoundInfo.FullName $InfoPath
}

$ActualHash = Assert-PreviewChecksum -ZipFile $ZipPath -SumFile $SumPath

if (Test-Path $InfoPath) {
    $info = Get-Content $InfoPath -Raw | ConvertFrom-Json
    if ($RunCommit -and $info.commit_sha -and ($info.commit_sha -ne $RunCommit)) {
        Write-Error "Commit SHA trong build-info.json ($($info.commit_sha)) không khớp GitHub run ($RunCommit)!"
        exit 1
    }
}

Write-Host "[PASS SHA-256] $ZipPath" -ForegroundColor Green
Write-Host "               SHA-256 : $ActualHash" -ForegroundColor Gray
Write-Host "               Commit  : $RunCommit" -ForegroundColor Gray
Write-Host ""
Write-Host "=== SẴN SÀNG TẢI LÊN APPETIZE ===" -ForegroundColor Green
Write-Host "Đường dẫn ZIP : $ZipPath"
Write-Host "Run URL       : $RunUrl"
Write-Host "Trang upload  : https://appetize.io/upload"
Write-Host "Lưu ý         : KHÔNG giải nén hay nén lại UsTwo-Simulator.app.zip trên Windows." -ForegroundColor Yellow
