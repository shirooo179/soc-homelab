# lab-start.ps1 - Start SOC lab VMs on GCP, open SSH tunnel and Kibana
# Usage: .\lab-start.ps1            (tunnel through IAP - default)
#        .\lab-start.ps1 -NoIap     (plain SSH to external IP; needs a firewall rule for tcp:22
#                                    from your IP - default-allow-ssh is currently disabled)

param(
    [string]$Project = "",                  # empty = use gcloud's default project
    [string]$Zone = "asia-southeast1-c",
    [string]$ElkVm = "elk-bots",
    [string]$WinVm = "windows-testing",
    [string]$LinuxVm = "linux-victim",
    [int]$LocalPort = 5601,
    [int]$RemotePort = 5601,
    [switch]$NoIap
)

$ErrorActionPreference = "Stop"

if (-not (Get-Command gcloud -ErrorAction SilentlyContinue)) {
    Write-Host "gcloud not found. Install Google Cloud SDK first." -ForegroundColor Red
    exit 1
}

$projArgs = @()
if ($Project) { $projArgs = @("--project", $Project) }

# 1. Start all lab VMs
Write-Host "[1/4] Starting VMs $ElkVm, $WinVm, $LinuxVm in $Zone ..." -ForegroundColor Cyan
& gcloud compute instances start $ElkVm $WinVm $LinuxVm --zone $Zone @projArgs
if ($LASTEXITCODE -ne 0) {
    Write-Host "Failed to start VMs." -ForegroundColor Red
    exit 1
}

# 2. Wait until all VMs are RUNNING
Write-Host "[2/4] Waiting for VMs to be RUNNING ..." -ForegroundColor Cyan
foreach ($vm in @($ElkVm, $WinVm, $LinuxVm)) {
    for ($i = 0; $i -lt 30; $i++) {
        $status = & gcloud compute instances describe $vm --zone $Zone @projArgs --format "value(status)"
        if ($status -eq "RUNNING") { break }
        Start-Sleep -Seconds 5
    }
    Write-Host "  $vm : $status"
}

# Show external IPs (handy for RDP to windows-testing)
& gcloud compute instances list --filter "name=($ElkVm,$WinVm,$LinuxVm)" @projArgs `
    --format "table(name,status,networkInterfaces[0].networkIP:label=INTERNAL_IP,networkInterfaces[0].accessConfigs[0].natIP:label=EXTERNAL_IP)"

# 3. Open SSH tunnel to Kibana in a separate window
Write-Host "[3/4] Opening SSH tunnel localhost:$LocalPort -> ${ElkVm}:$RemotePort ..." -ForegroundColor Cyan
$tunnelCmd = "gcloud compute ssh $ElkVm --zone $Zone"
if ($Project) { $tunnelCmd += " --project $Project" }
if (-not $NoIap) { $tunnelCmd += " --tunnel-through-iap" }
$tunnelCmd += " --ssh-flag='-N' --ssh-flag='-L ${LocalPort}:localhost:${RemotePort}'"

# Run inside a new PowerShell window so Windows doesn't open gcloud.ps1 in Notepad
Start-Process powershell -ArgumentList "-NoExit", "-Command", $tunnelCmd -WindowStyle Normal

# 4. Wait for the tunnel + Kibana, then open the browser
Write-Host "[4/4] Waiting for Kibana on http://localhost:$LocalPort ..." -ForegroundColor Cyan
$ready = $false
for ($i = 0; $i -lt 60; $i++) {
    try {
        $r = Invoke-WebRequest -Uri "http://localhost:$LocalPort/api/status" -UseBasicParsing -TimeoutSec 5
        if ($r.StatusCode -lt 500) { $ready = $true; break }
    } catch {
        # 401 means Kibana is up but needs login - that's fine
        if ($_.Exception.Response -and [int]$_.Exception.Response.StatusCode -eq 401) { $ready = $true; break }
    }
    Start-Sleep -Seconds 5
}

if ($ready) {
    Write-Host "Kibana is up. Opening browser..." -ForegroundColor Green
} else {
    Write-Host "Kibana not responding yet (may still be booting). Opening browser anyway." -ForegroundColor Yellow
}
Start-Process "http://localhost:$LocalPort"

Write-Host "Done. Close the tunnel window to disconnect." -ForegroundColor Green
