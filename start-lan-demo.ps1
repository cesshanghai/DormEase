param(
  [int]$WebPort = 8085,
  [int]$FunctionsPort = 5001,
  [string]$LanIp = ''
)

$ErrorActionPreference = 'Stop'
$RepoRoot = Split-Path -Parent $MyInvocation.MyCommand.Path
$FunctionsDir = Join-Path $RepoRoot 'functions'
$EnvLocalPath = Join-Path $FunctionsDir '.env.local'
$DemoConfigPath = Join-Path $RepoRoot 'firebase.demo-lan.json'

function Get-LaptopLanIpv4 {
  $candidates = Get-NetIPAddress -AddressFamily IPv4 -ErrorAction SilentlyContinue |
    Where-Object {
      $_.IPAddress -match '^(192\.168\.|10\.|172\.(1[6-9]|2[0-9]|3[0-1])\.)' -and
      $_.InterfaceAlias -notmatch 'vEthernet|WSL|Hyper-V|Loopback|VirtualBox|VMware|Tailscale'
    } |
    Sort-Object InterfaceMetric
  if ($candidates) {
    return ($candidates | Select-Object -First 1).IPAddress
  }
  $fallback = Get-NetIPAddress -AddressFamily IPv4 -ErrorAction SilentlyContinue |
    Where-Object { $_.IPAddress -match '^(192\.168\.|10\.|172\.(1[6-9]|2[0-9]|3[0-1])\.)' } |
    Select-Object -First 1
  if ($fallback) { return $fallback.IPAddress }
  throw 'Could not detect a private LAN IPv4 address. Pass -LanIp <your-ip> explicitly.'
}

if ([string]::IsNullOrWhiteSpace($LanIp)) {
  $LanIp = Get-LaptopLanIpv4
}

$AdminWebUrl = "http://${LanIp}:${WebPort}"
$FunctionsEndpoint = "http://${LanIp}:${FunctionsPort}"

# Preserve all existing .env.local keys and update only demo base URL + opt-in flag.
$envLines = if (Test-Path $EnvLocalPath) { Get-Content $EnvLocalPath } else { @() }
$updated = [System.Collections.Generic.List[string]]::new()
$sawBaseUrl = $false
$sawLanFlag = $false
foreach ($line in $envLines) {
  if ($line -match '^GUEST_APPLICATION_CONFIRMATION_BASE_URL=') {
    $updated.Add("GUEST_APPLICATION_CONFIRMATION_BASE_URL=$AdminWebUrl")
    $sawBaseUrl = $true
  } elseif ($line -match '^GUEST_EMAIL_ALLOW_LAN_DEMO_BASE_URL=') {
    $updated.Add('GUEST_EMAIL_ALLOW_LAN_DEMO_BASE_URL=true')
    $sawLanFlag = $true
  } else {
    $updated.Add($line)
  }
}
if (-not $sawBaseUrl) {
  $updated.Add("GUEST_APPLICATION_CONFIRMATION_BASE_URL=$AdminWebUrl")
}
if (-not $sawLanFlag) {
  $updated.Add('GUEST_EMAIL_ALLOW_LAN_DEMO_BASE_URL=true')
}
Set-Content -Path $EnvLocalPath -Value $updated -Encoding UTF8

Write-Host ''
Write-Host '========================================================' -ForegroundColor Cyan
Write-Host ' DormEase Presentation LAN Demo Launcher' -ForegroundColor Cyan
Write-Host '========================================================' -ForegroundColor Cyan
Write-Host " Laptop LAN IP          : $LanIp"
Write-Host " Admin Web URL (Phone)  : $AdminWebUrl"
Write-Host " Functions Emulator LAN : $FunctionsEndpoint"
Write-Host " Confirmation Base URL  : $AdminWebUrl"
Write-Host ' Firebase Mode          : Live Auth + Live Firestore (dormease-1e968) + Local Functions Emulator'
Write-Host ' Production Deploy      : DISABLED (no deploy commands run)'
Write-Host '========================================================' -ForegroundColor Cyan

# Check minimal Windows Firewall rules for ports 8085 and 5001.
$missingPorts = @()
foreach ($p in @($WebPort, $FunctionsPort)) {
  $rule = Get-NetFirewallPortFilter -Protocol TCP -ErrorAction SilentlyContinue |
    Where-Object { $_.LocalPort -eq "$p" } |
    Select-Object -First 1
  if (-not $rule) { $missingPorts += $p }
}
if ($missingPorts.Count -gt 0) {
  Write-Host ''
  Write-Host "NOTE: If your phone cannot connect, allow inbound TCP ports ($($missingPorts -join ', ')) on your Private Wi-Fi profile (Admin PowerShell):" -ForegroundColor Yellow
  foreach ($p in $missingPorts) {
    Write-Host "  New-NetFirewallRule -DisplayName `"DormEase Demo TCP $p`" -Direction Inbound -Protocol TCP -LocalPort $p -Action Allow -Profile Private"
  }
}

Write-Host ''
Write-Host 'Starting Firebase Functions Emulator (0.0.0.0:5001) in a new PowerShell window...' -ForegroundColor Green
$emuCmd = "Set-Location '$RepoRoot'; firebase emulators:start --only functions --config '$DemoConfigPath' --project dormease-1e968"
Start-Process powershell -ArgumentList '-NoExit', '-Command', $emuCmd

Start-Sleep -Seconds 3
Write-Host "Starting Flutter Admin Web Server (0.0.0.0:$WebPort)..." -ForegroundColor Green
Set-Location $RepoRoot
flutter run -d web-server `
  --web-hostname=0.0.0.0 `
  --web-port=$WebPort `
  -t lib/main_admin.dart `
  --dart-define=CONFIRM_LIVE_FIREBASE_PROJECT_ID=dormease-1e968 `
  --dart-define=USE_FIREBASE_FUNCTIONS_EMULATOR=true `
  --dart-define=ROOM_QR_BASE_URL=$AdminWebUrl `
  --dart-define=FIREBASE_FUNCTIONS_EMULATOR_HOST=$LanIp `
  --dart-define=FIREBASE_FUNCTIONS_EMULATOR_PORT=$FunctionsPort
