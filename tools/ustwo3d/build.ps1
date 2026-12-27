param(
    [ValidateSet('sample','all','tree','pet','room')]
    [string]$Target = 'sample',
    [string]$BlenderPath = ''
)

$ErrorActionPreference = 'Stop'
$projectRoot = (Resolve-Path (Join-Path $PSScriptRoot '..\..')).Path
$entryPoint = Join-Path $PSScriptRoot 'main.py'

if (-not $BlenderPath) {
    if ($env:USTWO_BLENDER_PATH) { $BlenderPath = $env:USTWO_BLENDER_PATH }
    else {
        $command = Get-Command blender -ErrorAction SilentlyContinue
        if ($command) { $BlenderPath = $command.Source }
    }
}

if (-not $BlenderPath) {
    $candidates = @(
        (Join-Path $env:ProgramFiles 'Blender Foundation\Blender 5.2\blender.exe'),
        (Join-Path $env:LOCALAPPDATA 'Programs\Blender Foundation\Blender 5.2\blender.exe'),
        (Join-Path $env:LOCALAPPDATA 'CodexTools\Blender-5.2.5\blender-5.2.5-windows-x64\blender.exe')
    )
    $BlenderPath = $candidates | Where-Object { Test-Path -LiteralPath $_ } | Select-Object -First 1
}

if (-not $BlenderPath -or -not (Test-Path -LiteralPath $BlenderPath)) {
    throw 'Blender was not found. Pass -BlenderPath "C:\path with spaces\blender.exe" or set USTWO_BLENDER_PATH.'
}
$BlenderPath = (Resolve-Path -LiteralPath $BlenderPath).Path
Write-Host "Blender: $BlenderPath"
Write-Host "Target: $Target"
& $BlenderPath --background --factory-startup --python-exit-code 1 --python $entryPoint -- --target $Target --root $projectRoot
if ($LASTEXITCODE -ne 0) { throw "Blender modeling/export exited with code $LASTEXITCODE" }
