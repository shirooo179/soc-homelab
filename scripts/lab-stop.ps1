# lab-stop.ps1 - Stop SOC lab VMs on GCP and close the Kibana, RDP and SSH windows
# Usage: .\lab-stop.ps1            (asks for confirmation)
#        .\lab-stop.ps1 -Force     (no confirmation)

param(
    [string]$Project = "",                  # empty = use gcloud's default project
    [string]$Zone = "asia-southeast1-c",
    [string]$ElkVm = "elk-bots",
    [string]$WinVm = "windows-testing",
    [string]$LinuxVm = "linux-victim",
    [int]$LocalPort = 5601,
    [switch]$Force
)

$ErrorActionPreference = "Stop"

if (-not (Get-Command gcloud -ErrorAction SilentlyContinue)) {
    Write-Host "gcloud not found. Install Google Cloud SDK first." -ForegroundColor Red
    exit 1
}

$projArgs = @()
if ($Project) { $projArgs = @("--project", $Project) }

# 1. Confirm
if (-not $Force) {
    $answer = Read-Host "Stop VMs $ElkVm, $WinVm and $LinuxVm in $Zone? (y/N)"
    if ($answer -notmatch '^(y|yes)$') {
        Write-Host "Cancelled. Nothing was stopped." -ForegroundColor Yellow
        exit 0
    }
}

# 2. Close the tunnel window(s) opened by lab-start.ps1 and lab-connect.ps1
Write-Host "[1/3] Closing Kibana/RDP/SSH windows ..." -ForegroundColor Cyan
$closed = 0

# a) The PowerShell window running "gcloud compute ssh <ElkVm> ... -L <LocalPort>:..."
$tunnelProcs = Get-CimInstance Win32_Process -Filter "Name='powershell.exe' OR Name='pwsh.exe'" |
    Where-Object {
        $_.ProcessId -ne $PID -and
        $_.CommandLine -like "*gcloud compute ssh $ElkVm*" -and
        $_.CommandLine -like "*-L ${LocalPort}:*"
    }
foreach ($p in $tunnelProcs) {
    # /T also kills child processes (gcloud, plink/ssh)
    & taskkill.exe /PID $p.ProcessId /T /F | Out-Null
    $closed++
}

# b) Anything still listening on the local tunnel port (plink.exe / ssh.exe)
$listeners = Get-NetTCPConnection -LocalPort $LocalPort -State Listen -ErrorAction SilentlyContinue |
    Select-Object -ExpandProperty OwningProcess -Unique
foreach ($procId in $listeners) {
    $proc = Get-Process -Id $procId -ErrorAction SilentlyContinue
    if ($proc -and $proc.ProcessName -match '^(plink|ssh|putty)$') {
        Stop-Process -Id $procId -Force
        $closed++
    } elseif ($proc) {
        Write-Host "  Port $LocalPort is held by '$($proc.ProcessName)' (PID $procId) - not a tunnel, left alone." -ForegroundColor Yellow
    }
}

# c) Windows opened by lab-connect.ps1: RDP tunnel to WinVm and SSH session to LinuxVm
$connectProcs = Get-CimInstance Win32_Process -Filter "Name='powershell.exe' OR Name='pwsh.exe'" |
    Where-Object {
        $_.ProcessId -ne $PID -and
        ($_.CommandLine -like "*gcloud compute start-iap-tunnel $WinVm*" -or
         $_.CommandLine -like "*gcloud compute ssh $LinuxVm*")
    }
foreach ($p in $connectProcs) {
    & taskkill.exe /PID $p.ProcessId /T /F | Out-Null
    $closed++
}

if ($closed -gt 0) { Write-Host "  Closed $closed tunnel process(es)." }
else { Write-Host "  No tunnel was open." }

# 3. Stop all lab VMs
Write-Host "[2/3] Stopping VMs $ElkVm, $WinVm, $LinuxVm ..." -ForegroundColor Cyan
& gcloud compute instances stop $ElkVm $WinVm $LinuxVm --zone $Zone @projArgs
if ($LASTEXITCODE -ne 0) {
    Write-Host "gcloud reported an error while stopping VMs." -ForegroundColor Red
}

# 4. Show status
Write-Host "[3/3] VM status:" -ForegroundColor Cyan
& gcloud compute instances list --filter "name=($ElkVm,$WinVm,$LinuxVm)" @projArgs `
    --format "table(name,status,zone.basename())"
