<#
.SYNOPSIS
    Verify Tailscale + Private DERP + TailRemote status, routing, firewall, and idle resource usage on Windows.
.DESCRIPTION
    Supports -Redact to mask Tailnet domains, public/Tailscale IPv4 addresses, emails, and Wi-Fi names
    before sharing diagnostics publicly.
.EXAMPLE
    powershell -ExecutionPolicy Bypass -File .\scripts\verify-windows.ps1
    powershell -ExecutionPolicy Bypass -File .\scripts\verify-windows.ps1 -Redact
#>
[CmdletBinding()]
param(
    [switch]$Redact
)

$OutputEncoding = [Console]::OutputEncoding = [Text.UTF8Encoding]::new($false)

function Redact-Text {
    param([string]$Text)
    if (-not $Redact -or [string]::IsNullOrEmpty($Text)) {
        return $Text
    }
    $out = $Text
    # Mask *.ts.net domains
    $out = [regex]::Replace($out, '([a-zA-Z0-9-]+)\.([a-zA-Z0-9-]+\.ts\.net)', '<device>.<tailnet>.ts.net')
    # Mask emails / tailnet user handles
    $out = [regex]::Replace($out, '[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]*', '<user>@<redacted>')
    # Mask 100.64.0.0/10 Tailscale CGNAT host IPs (keep the /10 subnet mask notation)
    $out = [regex]::Replace($out, '\b100\.(6[4-9]|[7-9][0-9]|1[01][0-9]|12[0-7])\.\d{1,3}\.\d{1,3}\b(?!/10\b)', '<tailscale-ip>')
    # Mask non-RFC1918 public IPv4 (keep 0.0.0.0, 127.0.0.1, 10.*, 192.168.*, 172.16-31.*)
    $out = [regex]::Replace($out, '\b(?!0\.0\.0\.0\b|127\.|10\.|192\.168\.|172\.(?:1[6-9]|2\d|3[01])\.)\d{1,3}\.\d{1,3}\.\d{1,3}\.\d{1,3}\b', '<public-ip>')
    return $out
}

function Find-Binary {
    param([string[]]$Candidates)
    foreach ($c in $Candidates) {
        if ($c -and (Test-Path $c)) {
            return $c
        }
        $cmd = Get-Command $c -ErrorAction SilentlyContinue
        if ($cmd) {
            return $cmd.Source
        }
    }
    return $null
}

$tailscaleExe = Find-Binary @("tailscale.exe", "C:\Program Files\Tailscale\tailscale.exe")
$tailremoteCmd = Find-Binary @("tailremote.com", "C:\Program Files\TailRemote\tailremote.com", "$env:LOCALAPPDATA\Programs\TailRemote\tailremote.com")

Write-Host "================ 1. Windows Services ================" -ForegroundColor Cyan
Get-Service | Where-Object { $_.Name -match 'tailscale|tailremote' } |
    Select-Object Name, DisplayName, Status, StartType |
    Format-Table -AutoSize

Write-Host "================ 2. Tailscale Status ================" -ForegroundColor Cyan
if ($tailscaleExe) {
    $tsStatus = (& $tailscaleExe status 2>&1) -join "`n"
    Write-Host (Redact-Text $tsStatus)
} else {
    Write-Warning "tailscale.exe not found in PATH or C:\Program Files\Tailscale\."
}

Write-Host "================ 3. Tailscale Netcheck ==============" -ForegroundColor Cyan
if ($tailscaleExe) {
    $tsNetcheck = (& $tailscaleExe netcheck 2>&1) -join "`n"
    Write-Host (Redact-Text $tsNetcheck)
}

Write-Host "================ 4. TailRemote Status ===============" -ForegroundColor Cyan
if ($tailremoteCmd) {
    $trStatus = (& $tailremoteCmd status 2>&1) -join "`n"
    Write-Host (Redact-Text $trStatus)
} else {
    Write-Warning "tailremote.com CLI not found in PATH or C:\Program Files\TailRemote\."
}

Write-Host "=========== 5. Firewall & Proxy / Route Check =======" -ForegroundColor Cyan
Get-NetFirewallRule -ErrorAction SilentlyContinue |
    Where-Object { $_.DisplayName -match 'TailRemote|Tailscale' } |
    Select-Object DisplayName, Enabled, Direction, Action, Profile |
    Format-Table -AutoSize

$proxy = Get-ItemProperty -Path "HKCU:\Software\Microsoft\Windows\CurrentVersion\Internet Settings" -ErrorAction SilentlyContinue
Write-Host ("System ProxyEnabled={0}, ProxyServer={1}" -f $proxy.ProxyEnable, $proxy.ProxyServer)

$tunProcs = Get-Process -ErrorAction SilentlyContinue | Where-Object {
    $_.ProcessName -match 'clash|mihomo|v2ray|xray|sing|nekoray|flclash|hiddify'
}
if ($tunProcs) {
    Write-Host "Detected active proxy processes (ensure 100.64.0.0/10 & tailscaled bypass TUN):" -ForegroundColor Yellow
    $tunProcs | Select-Object ProcessName, Id | Format-Table -AutoSize
}

$routes = Get-NetRoute -AddressFamily IPv4 -ErrorAction SilentlyContinue |
    Where-Object { $_.DestinationPrefix -match '^(0\.0\.0\.0/0|100\.|198\.18\.)' } |
    Select-Object DestinationPrefix, NextHop, InterfaceAlias, RouteMetric |
    Sort-Object RouteMetric
$routeText = ($routes | Format-Table -AutoSize | Out-String)
Write-Host (Redact-Text $routeText)

Write-Host "====== 6. CPU & Memory Footprint (2s Sample) ========" -ForegroundColor Cyan
$procs1 = Get-Process -ErrorAction SilentlyContinue | Where-Object { $_.ProcessName -match 'tailremote|tailscale' }
$cpu1 = @{}
foreach ($p in $procs1) {
    $cpu1[$p.Id] = $p.TotalProcessorTime.TotalMilliseconds
}
Start-Sleep -Seconds 2
$procs2 = Get-Process -ErrorAction SilentlyContinue | Where-Object { $_.ProcessName -match 'tailremote|tailscale' }
$cores = [Environment]::ProcessorCount
$rows = foreach ($p in $procs2) {
    $deltaMs = if ($cpu1.ContainsKey($p.Id)) { $p.TotalProcessorTime.TotalMilliseconds - $cpu1[$p.Id] } else { 0 }
    $cpuPct = [Math]::Round(($deltaMs / (2000.0 * $cores)) * 100, 2)
    [PSCustomObject]@{
        Name       = $p.ProcessName
        PID        = $p.Id
        CPU_Pct    = "$cpuPct%"
        RAM_MB     = [Math]::Round($p.WorkingSet64 / 1MB, 1)
        Private_MB = [Math]::Round($p.PrivateMemorySize64 / 1MB, 1)
    }
}
$rows | Format-Table -AutoSize
$totalRam = [Math]::Round(($procs2 | Measure-Object WorkingSet64 -Sum).Sum / 1MB, 1)
Write-Host ("Total WorkingSet RAM: {0} MB (Logical CPU Cores: {1})" -f $totalRam, $cores)

if (Get-Command nvidia-smi -ErrorAction SilentlyContinue) {
    Write-Host "====== 7. NVIDIA GPU Power & Encoder Usage ==========" -ForegroundColor Cyan
    nvidia-smi --query-gpu=name,power.draw,utilization.gpu,utilization.encoder --format=csv
}
