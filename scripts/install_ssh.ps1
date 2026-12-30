param(
    [string]$Serial = "",
    [string]$Password = "",
    [switch]$SkipPassword,
    [switch]$RegenKey
)

$ErrorActionPreference = "Stop"

$RepoDir = Split-Path -Parent $PSScriptRoot
$Bundle  = Join-Path $RepoDir "bundle\dropbear_armhf.tar.gz"
$SumFile = Join-Path $RepoDir "bundle\SHA256SUMS"
$Unit    = Join-Path $RepoDir "systemd\dropbear.service"
$Setup   = Join-Path $RepoDir "scripts\device_setup.sh"

if (-not (Get-Command adb -ErrorAction SilentlyContinue)) {
    throw "adb not found in PATH. Install Android Platform Tools first."
}

if (-not (Test-Path $Bundle)) {
    throw "Bundle not found at $Bundle. Run scripts/build_bundle.sh first."
}

# Verify checksum when SHA256SUMS exists
if (Test-Path $SumFile) {
    $expected = (Get-Content $SumFile | Select-Object -First 1).Split(" ", [System.StringSplitOptions]::RemoveEmptyEntries)[0].ToUpper()
    $actual   = (Get-FileHash $Bundle -Algorithm SHA256).Hash.ToUpper()
    if ($expected -ne $actual) {
        throw "SHA256 mismatch for dropbear_armhf.tar.gz!`nExpected: $expected`nActual:   $actual"
    }
    Write-Host "Bundle SHA256 verified OK." -ForegroundColor Green
}

$adbArgs = @()
if ($Serial -ne "") {
    $adbArgs += @("-s", $Serial)
}

Write-Host "Checking connected ADB device..." -ForegroundColor Cyan
$uid = (& adb @adbArgs shell "id -u" 2>&1).Trim()
if ($LASTEXITCODE -ne 0) {
    throw "Failed to communicate with ADB device. Check 'adb devices'."
}
if ($uid -ne "0") {
    throw "ADB shell must be root (got uid=$uid)."
}

# Handle password input
$pwToSet = ""
if (-not $SkipPassword) {
    if ($Password -ne "") {
        $pwToSet = $Password
    } else {
        $sec = Read-Host "Enter new root SSH password (leave blank to keep current password)" -AsSecureString
        $bstr = [Runtime.InteropServices.Marshal]::SecureStringToBSTR($sec)
        try {
            $pwToSet = [Runtime.InteropServices.Marshal]::PtrToStringAuto($bstr)
        } finally {
            [Runtime.InteropServices.Marshal]::ZeroFreeBSTR($bstr)
        }
    }
}

Write-Host "Pushing Dropbear bundle and setup files..." -ForegroundColor Cyan
& adb @adbArgs push $Bundle /tmp/dropbear_armhf.tar.gz
if ($LASTEXITCODE -ne 0) { throw "Failed to push Dropbear bundle." }

if (Test-Path $Unit) {
    & adb @adbArgs push $Unit /tmp/dropbear.service
    if ($LASTEXITCODE -ne 0) { throw "Failed to push dropbear.service." }
}

# Normalize device_setup.sh to LF before pushing
$tmpSetup = [System.IO.Path]::GetTempFileName()
$tmpPw = $null
try {
    $setupText = [System.IO.File]::ReadAllText($Setup) -replace "`r`n", "`n"
    [System.IO.File]::WriteAllText($tmpSetup, $setupText, (New-Object System.Text.UTF8Encoding($false)))
    & adb @adbArgs push $tmpSetup /tmp/device_setup.sh
    if ($LASTEXITCODE -ne 0) { throw "Failed to push device_setup.sh." }

    if ($pwToSet -ne "") {
        $tmpPw = [System.IO.Path]::GetTempFileName()
        [System.IO.File]::WriteAllText($tmpPw, $pwToSet, (New-Object System.Text.UTF8Encoding($false)))
        & adb @adbArgs push $tmpPw /tmp/.ssh_pw_input
        if ($LASTEXITCODE -ne 0) { throw "Failed to push password file." }
        & adb @adbArgs shell "chmod 0600 /tmp/.ssh_pw_input"
    }

    $regenArg = ""
    if ($RegenKey) { $regenArg = "--regen-key" }

    Write-Host "Running setup on device..." -ForegroundColor Cyan
    & adb @adbArgs shell "sh /tmp/device_setup.sh $regenArg; RC=`$?; rm -f /tmp/device_setup.sh /tmp/.ssh_pw_input; exit `$RC"
    if ($LASTEXITCODE -ne 0) { throw "device_setup.sh failed on the device." }
} finally {
    if (Test-Path $tmpSetup) { Remove-Item -Force $tmpSetup }
    if ($tmpPw -and (Test-Path $tmpPw)) { Remove-Item -Force $tmpPw }
}

Write-Host ""
Write-Host "Done! Connect with:" -ForegroundColor Green
Write-Host "  ssh root@192.168.225.1"
Write-Host "If SSH reports a changed host key, run first:" -ForegroundColor Yellow
Write-Host "  ssh-keygen -R 192.168.225.1"
