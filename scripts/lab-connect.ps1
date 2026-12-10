# lab-connect.ps1 - Open RDP (windows-testing) and SSH (linux-victim) through IAP
# Run AFTER lab-start.ps1 (VMs must be RUNNING).
# Usage: .\lab-connect.ps1             (RDP + SSH)
#        .\lab-connect.ps1 -NoSsh      (RDP only)
#        .\lab-connect.ps1 -NoRdp      (SSH only)
#        .\lab-connect.ps1 -NoReset    (RDP without resetting the password)
# Every run resets the RDP user's password, prints it and copies it to the clipboard.

param(
    [string]$Project = "",                  # empty = use gcloud's default project
    [string]$Zone = "asia-southeast1-c",
    [string]$WinVm = "windows-testing",
    [string]$LinuxVm = "linux-victim",
    [int]$RdpPort = 3389,                   # local port for the RDP tunnel
    [string]$RdpUser = "labadmin",          # Windows local admin whose password gets reset
    [switch]$NoRdp,
    [switch]$NoSsh,
    [switch]$NoReset
)

$ErrorActionPreference = "Stop"

if (-not (Get-Command gcloud -ErrorAction SilentlyContinue)) {
    Write-Host "gcloud not found. Install Google Cloud SDK first." -ForegroundColor Red
    exit 1
}

$projArgs = @()
$projFlag = ""
if ($Project) { $projArgs = @("--project", $Project); $projFlag = " --project $Project" }

# 0. Check the VMs we need are RUNNING
$need = @()
if (-not $NoRdp) { $need += $WinVm }
if (-not $NoSsh) { $need += $LinuxVm }
foreach ($vm in $need) {
    $status = & gcloud compute instances describe $vm --zone $Zone @projArgs --format "value(status)"
    if ($status -ne "RUNNING") {
        Write-Host "$vm is $status, not RUNNING. Run .\lab-start.ps1 first." -ForegroundColor Red
        exit 1
    }
}

# 1. RDP: open the IAP tunnel in its own window, wait for the port, launch mstsc
if (-not $NoRdp) {
    # 1a. Reset the RDP password so it is always known (takes ~10-60s)
    $rdpPassword = $null
    if (-not $NoReset) {
        Write-Host "[RDP] Resetting password for $RdpUser on $WinVm ..." -ForegroundColor Cyan
        $rdpPassword = & gcloud compute reset-windows-password $WinVm --zone $Zone --user $RdpUser --quiet @projArgs --format "value(password)"
        if ($LASTEXITCODE -ne 0 -or -not $rdpPassword) {
            Write-Host "[RDP] Password reset failed. Continuing without it (use -NoReset to skip this step)." -ForegroundColor Yellow
            $rdpPassword = $null
        }
    }

    Write-Host "[RDP] Opening IAP tunnel localhost:$RdpPort -> ${WinVm}:3389 ..." -ForegroundColor Cyan
    $rdpCmd = "gcloud compute start-iap-tunnel $WinVm 3389 --local-host-port=localhost:$RdpPort --zone $Zone$projFlag"
    Start-Process powershell -ArgumentList "-NoExit", "-Command", $rdpCmd -WindowStyle Normal

    $ready = $false
    for ($i = 0; $i -lt 30; $i++) {
        try {
            $c = New-Object System.Net.Sockets.TcpClient
            $c.Connect("127.0.0.1", $RdpPort)
            $c.Close()
            $ready = $true
            break
        } catch {
            Start-Sleep -Seconds 2
        }
    }
    if ($ready) {
        Write-Host "[RDP] Tunnel is up. Launching mstsc ..." -ForegroundColor Green
        Write-Host "      User    : $RdpUser" -ForegroundColor Green
        if ($rdpPassword) {
            Write-Host "      Password: $rdpPassword" -ForegroundColor Yellow
            Set-Clipboard -Value $rdpPassword
            Write-Host "      (password copied to clipboard - just Ctrl+V in the RDP login box)" -ForegroundColor Green
        }
        Start-Process mstsc -ArgumentList "/v:localhost:$RdpPort"
    } else {
        Write-Host "[RDP] Tunnel did not come up in 60s. Check the tunnel window for errors." -ForegroundColor Yellow
    }
}

# 2. SSH: open a new window that runs gcloud compute ssh through IAP
if (-not $NoSsh) {
    Write-Host "[SSH] Opening SSH session to $LinuxVm ..." -ForegroundColor Cyan
    $sshCmd = "gcloud compute ssh $LinuxVm --zone $Zone --tunnel-through-iap$projFlag"
    Start-Process powershell -ArgumentList "-NoExit", "-Command", $sshCmd -WindowStyle Normal
}

Write-Host "Done. lab-stop.ps1 will close these windows for you." -ForegroundColor Green
