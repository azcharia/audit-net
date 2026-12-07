<#
.SYNOPSIS
  audit-net Phases 1-3 Sequential Collector for Windows (PowerShell 5.1+ / 7+).

.DESCRIPTION
  Runs strictly sequential, non-overlapping network diagnostics (Phases 1-3):
    Phase 1: Wi-Fi link, NIC stats, advanced properties, fresh WlanScan & RF channel map
    Phase 2: Hop-by-hop idle latency (Gateway 30 pkt, upstream Hop 2 if Double-NAT, 1.1.1.1 30 pkt,
             IPv6 check, 5-hop tracert), ARP locally-administered MAC check, VPN/proxy, idle load,
             and WLAN AutoConfig disconnect/roam events
    Phase 3: DNS uncached & cached latency comparison (Current/GW, Upstream Router, 1.1.1.1, 8.8.8.8,
             OS DoH resolver), plus ISP transparent UDP/53 hijacking check and TCP Global stack audit

  Run Phase 4 (`node scripts/net_bench.mjs`) AFTER this script completes so idle latency is never polluted.

.PARAMETER PingCount
  Number of ICMP echo requests per host (default: 30).

.PARAMETER SkipWlanScan
  Skip triggering fresh WlanScan P/Invoke call.

.PARAMETER InterfaceName
  Wi-Fi adapter alias (default: "Wi-Fi").
#>

param(
    [int]$PingCount = 30,
    [switch]$SkipWlanScan,
    [string]$InterfaceName = "Wi-Fi"
)

$ErrorActionPreference = "Continue"

function Write-Section([string]$Title) {
    Write-Output ""
    Write-Output ("=" * 68)
    Write-Output "  $Title"
    Write-Output ("=" * 68)
}

function Test-LocallyAdministeredMac([string]$Mac) {
    if ([string]::IsNullOrWhiteSpace($Mac)) { return $false }
    $clean = ($Mac -replace '[:-]', '').ToUpper()
    if ($clean.Length -lt 2) { return $false }
    $secondNibble = $clean.Substring(1, 1)
    return $secondNibble -in @('2', '6', 'A', 'E')
}

# ============================================================================
# PHASE 1: WI-FI LINK, ADAPTER CONFIG & RF CONGESTION
# ============================================================================
Write-Section "PHASE 1: WI-FI LINK, ADAPTER PROPERTIES & RF SCAN"

$activeAdapter = Get-NetAdapter | Where-Object { $_.Status -eq 'Up' } | Select-Object -First 1
$wifiAdapter = Get-NetAdapter -Name $InterfaceName -ErrorAction SilentlyContinue

Write-Output "--- Active Network Adapters ---"
Get-NetAdapter | Format-Table Name, InterfaceDescription, Status, LinkSpeed, MacAddress -AutoSize

if ($wifiAdapter) {
    Write-Output "--- Adapter Packet Statistics ($InterfaceName) ---"
    Get-NetAdapterStatistics -Name $InterfaceName |
        Select-Object Name, ReceivedBytes, SentBytes, ReceivedUnicastPackets, SentUnicastPackets,
                      ReceivedDiscardedPackets, ReceivedPacketErrors, OutboundDiscardedPackets, OutboundPacketErrors |
        Format-List

    Write-Output "--- Key Advanced Properties ($InterfaceName) ---"
    Get-NetAdapterAdvancedProperty -Name $InterfaceName -ErrorAction SilentlyContinue |
        Where-Object { $_.RegistryKeyword -match 'Band|ChannelWidth|Roam|IEEE11|WirelessMode|Power|Throughput|MIMO' } |
        Format-Table DisplayName, DisplayValue, RegistryKeyword -AutoSize
}

Write-Output "--- WLAN Interface Details ---"
$wlanIfOutput = netsh wlan show interfaces 2>&1
$wlanIfOutput | ForEach-Object { Write-Output $_ }

if ($wlanIfOutput -match 'location permission|error 5') {
    Write-Output "[NOTICE] Windows Location Services blocked netsh wlan details (error 5)."
    Write-Output "         Enable temporarily at: ms-settings:privacy-location (Location services + Desktop apps)."
} elseif (-not $SkipWlanScan -and $wifiAdapter) {
    try {
        Add-Type -TypeDefinition @"
using System;
using System.Runtime.InteropServices;
public class AuditNetWlan {
    [DllImport("wlanapi.dll")] public static extern uint WlanOpenHandle(uint ver, IntPtr res, out uint neg, out IntPtr h);
    [DllImport("wlanapi.dll")] public static extern uint WlanCloseHandle(IntPtr h, IntPtr res);
    [DllImport("wlanapi.dll")] public static extern uint WlanScan(IntPtr h, ref Guid g, IntPtr ssid, IntPtr raw, IntPtr res);
}
"@ -ErrorAction SilentlyContinue
        $guidLine = ($wlanIfOutput | Select-String 'GUID\s*:\s*([0-9a-fA-F-]+)' | Select-Object -First 1)
        if ($guidLine) {
            $guidStr = $guidLine.Matches[0].Groups[1].Value
            $neg = [uint32]0
            $handle = [IntPtr]::Zero
            $r1 = [AuditNetWlan]::WlanOpenHandle(2, [IntPtr]::Zero, [ref]$neg, [ref]$handle)
            if ($r1 -eq 0) {
                $g = [Guid]$guidStr
                $r2 = [AuditNetWlan]::WlanScan($handle, [ref]$g, [IntPtr]::Zero, [IntPtr]::Zero, [IntPtr]::Zero)
                [void][AuditNetWlan]::WlanCloseHandle($handle, [IntPtr]::Zero)
                Write-Output "[INFO] Triggered fresh WlanScan (rc=$r2); waiting 4s for beacons..."
                Start-Sleep -Seconds 4
            }
        }
    } catch {
        Write-Output "[WARN] Could not trigger fresh WlanScan: $($_.Exception.Message)"
    }
}

Write-Output "`n--- Nearby Wi-Fi Networks (BSSID & Channels) ---"
$scanLines = netsh wlan show networks mode=bssid 2>&1
$scanLines | ForEach-Object { Write-Output $_ }

# Summarize AP count per Band/Channel
$channelCounts = @{}
$curBand = "Unknown"
foreach ($line in $scanLines) {
    if ($line -match '^\s*Band\s*:\s*(.+)$') { $curBand = $Matches[1].Trim() }
    elseif ($line -match '^\s*Channel\s*:\s*(\d+)') {
        $key = "$curBand | Ch $($Matches[1].Trim())"
        if (-not $channelCounts.ContainsKey($key)) { $channelCounts[$key] = 0 }
        $channelCounts[$key]++
    }
}
if ($channelCounts.Count -gt 0) {
    Write-Output "`n--- Competing AP Count by Band/Channel ---"
    $channelCounts.GetEnumerator() | Sort-Object Name | Format-Table @{N='Band & Channel';E={$_.Name}}, @{N='AP Count';E={$_.Value}} -AutoSize
}

# ============================================================================
# PHASE 2: HOP-BY-HOP IDLE LATENCY, TOPOLOGY & STABILITY
# ============================================================================
Write-Section "PHASE 2: HOP-BY-HOP IDLE LATENCY, TOPOLOGY & STABILITY"

$ipCfg = Get-NetIPConfiguration -Detailed | Where-Object { $_.NetAdapter.Status -eq 'Up' -and $_.IPv4DefaultGateway } | Select-Object -First 1
$gatewayIp = $ipCfg.IPv4DefaultGateway.NextHop
$activeIfAlias = $ipCfg.InterfaceAlias

Write-Output "Active Interface : $activeIfAlias"
Write-Output "IPv4 Address     : $($ipCfg.IPv4Address.IPAddress)"
Write-Output "Default Gateway  : $gatewayIp"
Write-Output "IPv6 Connectivity: $($ipCfg.NetProfile.IPv6Connectivity)"
Write-Output "Configured DNS   : $(($ipCfg.DNSServer.ServerAddresses) -join ', ')"

if ($gatewayIp) {
    $arpLine = (arp -a | Select-String ([regex]::Escape($gatewayIp)) | Select-Object -First 1).ToString()
    if ($arpLine -match '([0-9a-fA-F]{2}(?:-[0-9a-fA-F]{2}){5})') {
        $gwMac = $Matches[1]
        $isLocalMac = Test-LocallyAdministeredMac $gwMac
        Write-Output "Gateway MAC (ARP): $gwMac | Locally-Administered/Randomized: $isLocalMac"
        if ($isLocalMac) {
            Write-Output "[HINT] Locally-administered MAC on Hop 1 often indicates a phone hotspot, Wi-Fi sharing relay, or soft-AP."
        }
    }

    Write-Output "`n--- Idle Ping to Default Gateway ($gatewayIp, $PingCount packets) ---"
    ping -n $PingCount $gatewayIp
}

Write-Output "`n--- Idle Ping to 1.1.1.1 ($PingCount packets) ---"
ping -n $PingCount 1.1.1.1

$ipv6Addrs = Get-NetIPAddress -InterfaceAlias $activeIfAlias -AddressFamily IPv6 -ErrorAction SilentlyContinue |
    Where-Object { $_.PrefixOrigin -ne 'WellKnown' -and $_.IPAddress -notlike 'fe80*' }
if ($ipv6Addrs) {
    Write-Output "`n--- IPv6 Global Addresses Found; Pinging 2606:4700:4700::1111 (10 packets) ---"
    ping -6 -n 10 2606:4700:4700::1111
} else {
    Write-Output "`n--- IPv6 Status: No global IPv6 address assigned ---"
}

Write-Output "`n--- 5-Hop Traceroute to 1.1.1.1 ---"
$tracertOut = tracert -d -h 5 -w 1500 1.1.1.1
$tracertOut | ForEach-Object { Write-Output $_ }

# Detect Double-NAT (Hop 2 is private RFC1918 or CGNAT-local router)
$hop2Ip = $null
foreach ($tline in $tracertOut) {
    if ($tline -match '^\s*2\s+.*?(\d{1,3}(?:\.\d{1,3}){3})') {
        $cand = $Matches[1]
        if ($cand -match '^(192\.168\.|10\.|172\.(1[6-9]|2[0-9]|3[0-1])\.)' -and $cand -ne $gatewayIp) {
            $hop2Ip = $cand
        }
    }
}
if ($hop2Ip) {
    Write-Output "`n[DOUBLE-NAT DETECTED] Private Hop 2 router detected: $hop2Ip"
    Write-Output "--- Idle Ping to Upstream Router Hop 2 ($hop2Ip, 10 packets) ---"
    ping -n 10 $hop2Ip
}

Write-Output "`n--- Proxy, VPN & Idle Bandwidth Check ---"
netsh winhttp show proxy
Get-ItemProperty -Path 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Internet Settings' |
    Select-Object ProxyEnable, ProxyServer, AutoConfigURL | Format-List
$vpns = @(Get-VpnConnection -AllUserConnection -ErrorAction SilentlyContinue) + @(Get-VpnConnection -ErrorAction SilentlyContinue)
if ($vpns.Count -gt 0) { $vpns | Format-Table Name, ConnectionStatus, TunnelType -AutoSize } else { Write-Output "VPN Profiles: None active" }

if ($activeIfAlias) {
    $s1 = Get-NetAdapterStatistics -Name $activeIfAlias
    Start-Sleep -Seconds 2
    $s2 = Get-NetAdapterStatistics -Name $activeIfAlias
    $rxKbps = [math]::Round((($s2.ReceivedBytes - $s1.ReceivedBytes) * 8) / 2000, 1)
    $txKbps = [math]::Round((($s2.SentBytes - $s1.SentBytes) * 8) / 2000, 1)
    Write-Output "Idle Interface Traffic (2s sample): RX $rxKbps kbps | TX $txKbps kbps"
}

Write-Output "`n--- Top Processes by Established TCP Connections ---"
Get-NetTCPConnection -State Established -ErrorAction SilentlyContinue |
    Group-Object OwningProcess | Sort-Object Count -Descending | Select-Object -First 8 |
    ForEach-Object {
        $p = Get-Process -Id $_.Name -ErrorAction SilentlyContinue
        [PSCustomObject]@{ PID = $_.Name; Process = $p.ProcessName; Connections = $_.Count }
    } | Format-Table -AutoSize

Write-Output "--- Recent WLAN Disconnect / Connect / Fail Events (Last 10) ---"
Get-WinEvent -LogName 'Microsoft-Windows-WLAN-AutoConfig/Operational' -MaxEvents 60 -ErrorAction SilentlyContinue |
    Where-Object { $_.Id -in @(8001, 8002, 8003) } | Select-Object -First 10 |
    ForEach-Object {
        $cleanMsg = ($_.Message -replace "`r`n", " | ")
        $snippet = $cleanMsg.Substring(0, [Math]::Min(220, $cleanMsg.Length))
        Write-Output ("[{0}] Event {1} ({2}): {3}" -f $_.TimeCreated, $_.Id, $_.LevelDisplayName, $snippet)
    }

# ============================================================================
# PHASE 3: DNS LATENCY, HIJACKING CHECK & WINDOWS TCP STACK AUDIT
# ============================================================================
Write-Section "PHASE 3: DNS LATENCY, HIJACKING CHECK & TCP STACK AUDIT"

$resolvers = @()
if ($gatewayIp) { $resolvers += @{ Name = "Gateway ($gatewayIp)"; IP = $gatewayIp } }
if ($hop2Ip)    { $resolvers += @{ Name = "Hop 2 Router ($hop2Ip)"; IP = $hop2Ip } }
$resolvers += @{ Name = "Cloudflare (1.1.1.1)"; IP = "1.1.1.1" }
$resolvers += @{ Name = "Google (8.8.8.8)"; IP = "8.8.8.8" }

foreach ($r in $resolvers) {
    $uncached = @()
    for ($i = 1; $i -le 5; $i++) {
        $q = "audit-" + [guid]::NewGuid().ToString("N").Substring(0, 10) + ".github.io"
        $sw = [System.Diagnostics.Stopwatch]::StartNew()
        try {
            $null = Resolve-DnsName -Name $q -Server $r.IP -Type A -DnsOnly -ErrorAction Stop
            $sw.Stop()
            $uncached += [math]::Round($sw.Elapsed.TotalMilliseconds, 1)
        } catch {
            $sw.Stop()
            $uncached += "ERR(" + [math]::Round($sw.Elapsed.TotalMilliseconds, 1) + ")"
        }
        Start-Sleep -Milliseconds 150
    }
    $cached = @()
    for ($i = 1; $i -le 5; $i++) {
        $sw = [System.Diagnostics.Stopwatch]::StartNew()
        try {
            $null = Resolve-DnsName -Name "google.com" -Server $r.IP -Type A -DnsOnly -ErrorAction Stop
            $sw.Stop()
            $cached += [math]::Round($sw.Elapsed.TotalMilliseconds, 1)
        } catch {
            $sw.Stop()
            $cached += "ERR"
        }
        Start-Sleep -Milliseconds 150
    }
    $uNums = $uncached | Where-Object { $_ -is [double] }
    $cNums = $cached | Where-Object { $_ -is [double] }
    $uAvg = if ($uNums.Count -gt 0) { [math]::Round(($uNums | Measure-Object -Average).Average, 1) } else { "N/A" }
    $uMin = if ($uNums.Count -gt 0) { ($uNums | Measure-Object -Minimum).Minimum } else { "N/A" }
    $uMax = if ($uNums.Count -gt 0) { ($uNums | Measure-Object -Maximum).Maximum } else { "N/A" }
    $cAvg = if ($cNums.Count -gt 0) { [math]::Round(($cNums | Measure-Object -Average).Average, 1) } else { "N/A" }
    Write-Output ("{0,-26} | Uncached Avg: {1,6} ms (Min {2} / Max {3}) | Cached Avg: {4,6} ms" -f $r.Name, $uAvg, $uMin, $uMax, $cAvg)
}

# OS System Resolver check (reflects DoH if enabled)
$sysTimes = @()
for ($i = 1; $i -le 5; $i++) {
    $q = "sys-" + [guid]::NewGuid().ToString("N").Substring(0, 10) + ".github.io"
    $sw = [System.Diagnostics.Stopwatch]::StartNew()
    try {
        $null = [System.Net.Dns]::GetHostAddresses($q)
        $sw.Stop()
        $sysTimes += [math]::Round($sw.Elapsed.TotalMilliseconds, 1)
    } catch {
        $sw.Stop()
    }
    Start-Sleep -Milliseconds 150
}
if ($sysTimes.Count -gt 0) {
    $sysAvg = [math]::Round(($sysTimes | Measure-Object -Average).Average, 1)
    Write-Output ("{0,-26} | Uncached Avg: {1,6} ms [{2}]" -f "OS System Resolver (DoH)", $sysAvg, ($sysTimes -join ', '))
}

Write-Output "`n--- Transparent UDP/53 DNS Hijacking Check (whoami.ds.akahelp.net) ---"
Write-Output "[1.1.1.1]"
nslookup -type=txt whoami.ds.akahelp.net 1.1.1.1 2>&1 | Select-String "Server:|Address:|text|`"ns`"|\d+\.\d+\.\d+\.\d+"
Write-Output "[8.8.8.8]"
nslookup -type=txt whoami.ds.akahelp.net 8.8.8.8 2>&1 | Select-String "Server:|Address:|text|`"ns`"|\d+\.\d+\.\d+\.\d+"
Write-Output "[NOTE] If 1.1.1.1 and 8.8.8.8 both return the SAME non-Cloudflare/non-Google ISP IP, UDP/53 is hijacked; enable DoH/DoT."

Write-Output "`n--- Windows TCP Global Parameters & Congestion Control ---"
netsh interface tcp show global
Get-NetTCPSetting | Format-Table SettingName, CongestionProvider, EcnCapability, AutoTuningLevelLocal -AutoSize

Write-Output "`n[DONE] Phases 1-3 complete. Run Phase 4 next: node scripts/net_bench.mjs"
