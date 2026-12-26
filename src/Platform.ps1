# Platform.ps1
# Every call that touches the real machine or the network goes through a
# function in this file. Tests replace these functions with fakes.
# Keep this file ASCII only: Windows PowerShell 5.1 reads scripts as ANSI.

function Test-NbAdmin {
    $id = [Security.Principal.WindowsIdentity]::GetCurrent()
    return ([Security.Principal.WindowsPrincipal]$id).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
}

function Get-NbNow { return (Get-Date) }

function Get-NbDataDir {
    if ($script:NbDataDir) { return $script:NbDataDir }
    $base = $env:LOCALAPPDATA
    if (-not $base) { $base = [IO.Path]::GetTempPath() }
    return (Join-Path $base 'NetBoost')
}

# ---------- Adapters and their DNS settings ----------

$script:NbVpnPattern = 'VPN|TAP-Windows|TAP-Win32|WireGuard|Wintun|OpenVPN|AnyConnect|Fortinet|FortiClient|GlobalProtect|PANGP|Juniper|Pulse Secure|ZeroTier|Tailscale|NordLynx|ProtonVPN|Mullvad|Check Point|SonicWall|WAN Miniport'

function Get-NbAdapters {
    # Every adapter that is up, with what kind it is and where its DNS comes from.
    $routes = @(Get-NetRoute -DestinationPrefix '0.0.0.0/0' -ErrorAction SilentlyContinue)
    $out = @()
    foreach ($a in @(Get-NetAdapter -ErrorAction SilentlyContinue | Where-Object { $_.Status -eq 'Up' })) {
        $kind = 'Other'
        if ($a.NdisPhysicalMedium -eq 9) { $kind = 'WiFi' } elseif ($a.NdisPhysicalMedium -eq 14) { $kind = 'Ethernet' }
        $v4 = @(); $v6 = @()
        foreach ($d in @(Get-DnsClientServerAddress -InterfaceIndex $a.ifIndex -ErrorAction SilentlyContinue)) {
            if ($d.AddressFamily -eq 2) { $v4 += @($d.ServerAddresses) } else { $v6 += @($d.ServerAddresses) }
        }
        $suffix = ''
        $dc = Get-DnsClient -InterfaceIndex $a.ifIndex -ErrorAction SilentlyContinue
        if ($dc) { $suffix = [string]$dc.ConnectionSpecificSuffix }
        # A static DNS list is stored in NameServer; empty means "automatic (DHCP)".
        $guid = [string]$a.InterfaceGuid
        $v4Static = $false; $v6Static = $false
        $k4 = 'HKLM:\SYSTEM\CurrentControlSet\Services\Tcpip\Parameters\Interfaces\' + $guid
        $k6 = 'HKLM:\SYSTEM\CurrentControlSet\Services\Tcpip6\Parameters\Interfaces\' + $guid
        try { $v4Static = [bool]([string](Get-ItemProperty -LiteralPath $k4 -Name NameServer -ErrorAction Stop).NameServer).Trim() } catch { }
        try { $v6Static = [bool]([string](Get-ItemProperty -LiteralPath $k6 -Name NameServer -ErrorAction Stop).NameServer).Trim() } catch { }
        $power = $null
        if (-not $a.Virtual) {
            $pm = Get-NetAdapterPowerManagement -Name $a.Name -ErrorAction SilentlyContinue
            if ($pm) { $power = [string]$pm.AllowComputerToTurnOffDevice }
        }
        $out += [pscustomobject]@{
            Index = [int]$a.ifIndex; Alias = [string]$a.Name; Description = [string]$a.InterfaceDescription
            Kind = $kind; Virtual = [bool]$a.Virtual; IsVpn = ([string]$a.InterfaceDescription -match $script:NbVpnPattern -or [string]$a.Name -match $script:NbVpnPattern)
            LinkMbps = [int64]($a.ReceiveLinkSpeed / 1000000)
            HasDefaultRoute = (@($routes | Where-Object { $_.ifIndex -eq $a.ifIndex }).Count -gt 0)
            DnsV4 = @($v4); DnsV6 = @($v6); V4Static = $v4Static; V6Static = $v6Static; Suffix = $suffix
            PowerSaving = $power
        }
    }
    return $out
}

function Test-NbDomainJoined {
    $cs = Get-CimInstance -ClassName Win32_ComputerSystem -ErrorAction SilentlyContinue
    return [bool]($cs -and $cs.PartOfDomain)
}

function Test-NbVpnConnected {
    # Windows' own VPN connections (Settings > VPN). Other VPN apps show up as adapters.
    $v = @(Get-VpnConnection -ErrorAction SilentlyContinue | Where-Object { $_.ConnectionStatus -eq 'Connected' })
    return ($v.Count -gt 0)
}

function Get-NbGateway {
    $r = @(Get-NetRoute -DestinationPrefix '0.0.0.0/0' -ErrorAction SilentlyContinue | Sort-Object RouteMetric)
    if ($r.Count -eq 0) { return $null }
    return [string]$r[0].NextHop
}

function Set-NbDnsServers {
    param([Parameter(Mandatory)][int]$Index, [Parameter(Mandatory)][string[]]$Addresses)
    Set-DnsClientServerAddress -InterfaceIndex $Index -ServerAddresses $Addresses -ErrorAction Stop
}

function Reset-NbDnsServers {
    # Back to "Obtain DNS server address automatically" for IPv4 and IPv6.
    param([Parameter(Mandatory)][int]$Index)
    Set-DnsClientServerAddress -InterfaceIndex $Index -ResetServerAddresses -ErrorAction Stop
}

function Find-NbAdapterIndex {
    # Adapter numbers can change; the name usually does not.
    param([int]$Index, [string]$Alias)
    $a = Get-NetAdapter -InterfaceIndex $Index -ErrorAction SilentlyContinue
    if ($a -and $a.Name -eq $Alias) { return $Index }
    $b = Get-NetAdapter -Name $Alias -ErrorAction SilentlyContinue
    if ($b) { return [int]$b.ifIndex }
    return $Index
}

function Clear-NbDnsCache { Clear-DnsClientCache -ErrorAction SilentlyContinue }

# ---------- DNS queries (plain .NET; also works on Linux for the tests) ----------

function Send-NbDnsQuery {
    # One UDP query. Returns how long the answer took, or Ok = $false on timeout.
    param([Parameter(Mandatory)][string]$Server, [Parameter(Mandatory)][string]$Name, [string]$Type = 'A', [int]$TimeoutMs = 1000)
    $id = Get-Random -Minimum 1 -Maximum 65535
    $packet = New-NbDnsQuery -Id $id -Name $Name -Type $Type
    $ip = [System.Net.IPAddress]::Parse($Server)
    $udp = New-Object System.Net.Sockets.UdpClient($ip.AddressFamily)
    try {
        $udp.Client.ReceiveTimeout = $TimeoutMs
        $endpoint = New-Object System.Net.IPEndPoint($ip, 53)
        $watch = [Diagnostics.Stopwatch]::StartNew()
        [void]$udp.Send($packet, $packet.Length, $endpoint)
        $from = New-Object System.Net.IPEndPoint($ip, 0)
        while ($true) {
            $data = $udp.Receive([ref]$from)
            $r = ConvertFrom-NbDnsResponse -Bytes $data
            if ($r.Id -eq $id -and $r.IsResponse) { break }
            if ($watch.ElapsedMilliseconds -gt $TimeoutMs) { throw 'timeout' }
        }
        $watch.Stop()
        return [pscustomobject]@{ Ok = $true; Ms = [math]::Round($watch.Elapsed.TotalMilliseconds, 1); Rcode = $r.Rcode }
    } catch {
        return [pscustomobject]@{ Ok = $false; Ms = $null; Rcode = $null }
    } finally { $udp.Close() }
}

# ---------- TCP receive window auto-tuning ----------

function Get-NbTcpAutoTuning {
    # Level: Disabled, HighlyRestricted, Restricted, Normal or Experimental.
    # FromPolicy: an organization set it with Group Policy.
    $s = Get-NetTCPSetting -SettingName Internet -ErrorAction SilentlyContinue
    if ($s -and $s.AutoTuningLevelLocal) {
        $policy = [string]$s.AutoTuningLevelGroupPolicy
        return [pscustomobject]@{ Level = [string]$s.AutoTuningLevelLocal; FromPolicy = ($policy -and $policy -ne 'NotConfigured') }
    }
    # Older builds: read netsh (English text only).
    $out = (& netsh.exe interface tcp show global 2>&1) -join "`n"
    $m = [regex]::Match($out, 'Auto-Tuning Level\s*:\s*(\w+)')
    if ($m.Success) { return [pscustomobject]@{ Level = $m.Groups[1].Value; FromPolicy = $false } }
    return $null
}

function Set-NbTcpAutoTuning {
    # netsh keywords are the same in every Windows language.
    param([Parameter(Mandatory)][ValidateSet('disabled', 'highlyrestricted', 'restricted', 'normal', 'experimental')][string]$Level)
    $out = & netsh.exe interface tcp set global ("autotuninglevel=" + $Level) 2>&1
    if ($LASTEXITCODE -ne 0) { throw ("netsh failed: " + ($out -join ' ')) }
}

# ---------- Delivery Optimization (Windows Update sharing) ----------

function Get-NbDeliveryOptimization {
    # Get-DODownloadMode / Set-DODownloadMode are Microsoft's documented cmdlets.
    if (-not (Get-Command Get-DODownloadMode -ErrorAction SilentlyContinue)) { return $null }
    $mode = [string](Get-DODownloadMode -ErrorAction SilentlyContinue)
    $provider = ''
    try { $provider = [string](Get-DOConfig -ErrorAction Stop).DownloadModeProvider } catch { }
    return [pscustomobject]@{ Mode = $mode.Trim(); Provider = $provider }
}

function Set-NbDeliveryOptimization {
    param([Parameter(Mandatory)][ValidateSet('CdnOnly', 'Lan', 'Internet')][string]$Mode)
    Set-DODownloadMode -DownloadMode $Mode -ErrorAction Stop
}

# ---------- Adapter power saving ----------

function Set-NbAdapterPowerSaving {
    param([Parameter(Mandatory)][string]$Adapter, [Parameter(Mandatory)][string]$Value)
    $p = Get-NetAdapterPowerManagement -Name $Adapter -ErrorAction Stop
    $p.AllowComputerToTurnOffDevice = $Value
    $p | Set-NetAdapterPowerManagement -ErrorAction Stop
}

# ---------- Speed and latency (plain .NET) ----------

function Invoke-NbPing {
    param([Parameter(Mandatory)][string]$Target, [int]$Count = 20, [int]$TimeoutMs = 1000)
    $p = New-Object System.Net.NetworkInformation.Ping
    $times = @()
    $lost = 0
    for ($i = 0; $i -lt $Count; $i++) {
        try {
            $r = $p.Send($Target, $TimeoutMs)
            if ($r.Status -eq 'Success') { $times += [int]$r.RoundtripTime } else { $lost++ }
        } catch { $lost++ }
        Start-Sleep -Milliseconds 100
    }
    return [pscustomobject]@{ Target = $Target; Times = $times; Lost = $lost; Sent = $Count }
}

function Invoke-NbLoadTest {
    # Downloads from Cloudflare's public speed test for about $Seconds while
    # pinging $PingTarget every 250 ms, so latency under load can be compared
    # with idle latency (bufferbloat). One connection, like most real downloads.
    param([string]$PingTarget = '1.1.1.1', [int]$Seconds = 8)
    Add-Type -AssemblyName System.Net.Http
    $client = New-Object System.Net.Http.HttpClient
    $client.Timeout = [TimeSpan]::FromSeconds($Seconds + 20)
    $tasks = New-Object System.Collections.ArrayList
    $total = [int64]0
    $buf = New-Object byte[] 65536
    $watch = [Diagnostics.Stopwatch]::StartNew()
    $nextPing = 0
    try {
        while ($watch.Elapsed.TotalSeconds -lt $Seconds) {
            $stream = $client.GetStreamAsync('https://speed.cloudflare.com/__down?bytes=25000000').GetAwaiter().GetResult()
            try {
                while (($n = $stream.Read($buf, 0, $buf.Length)) -gt 0) {
                    $total += $n
                    if ($watch.ElapsedMilliseconds -ge $nextPing) {
                        # A new Ping object per request: one Ping can only send one at a time.
                        $p = New-Object System.Net.NetworkInformation.Ping
                        [void]$tasks.Add($p.SendPingAsync($PingTarget, 2000))
                        $nextPing = $watch.ElapsedMilliseconds + 250
                    }
                    if ($watch.Elapsed.TotalSeconds -ge $Seconds) { break }
                }
            } finally { $stream.Dispose() }
        }
    } finally { $client.Dispose(); $watch.Stop() }
    $times = @(); $lost = 0
    foreach ($t in $tasks) {
        try {
            $r = $t.GetAwaiter().GetResult()
            if ($r.Status -eq 'Success') { $times += [int]$r.RoundtripTime } else { $lost++ }
        } catch { $lost++ }
    }
    $mbps = 0
    if ($watch.Elapsed.TotalSeconds -gt 0) { $mbps = [math]::Round(($total * 8 / 1000000) / $watch.Elapsed.TotalSeconds, 1) }
    return [pscustomobject]@{ Mbps = $mbps; Times = $times; Lost = $lost; Sent = $tasks.Count }
}
