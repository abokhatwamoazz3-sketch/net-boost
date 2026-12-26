# FakePlatform.ps1
# Replaces every function in src/Platform.ps1 with a made-up network, so the
# tests run on any machine (Windows, macOS, Linux) and never touch real
# settings. The DNS packet code in src/Dns.ps1 is real and tested on its own.

function Reset-NbFake {
    param([Parameter(Mandatory)][hashtable]$Values)
    $script:Fake = @{
        Admin = $true
        Adapters = @()
        DomainJoined = $false
        VpnConnected = $false
        Gateway = '192.168.1.1'
        Tcp = @{ Level = 'Normal'; FromPolicy = $false }
        Do = @{ Mode = 'Lan'; Provider = 'Default Provider' }
        Latency = @{}
        FailPercent = @{}
        Counters = @{}
        Calls = New-Object System.Collections.ArrayList
        Queries = New-Object System.Collections.ArrayList
        Ping = @{ Router = 3; Internet = 15; Loaded = 20; Mbps = 300 }
    }
    foreach ($k in $Values.Keys) { $script:Fake[$k] = $Values[$k] }
    # Each adapter remembers what DHCP would give, for "reset to automatic".
    foreach ($a in $script:Fake.Adapters) {
        if (-not $a.ContainsKey('DhcpV4')) { $a.DhcpV4 = @($a.DnsV4) }
        if (-not $a.ContainsKey('DhcpV6')) { $a.DhcpV6 = @($a.DnsV6) }
    }
}

function New-NbFakeAdapter {
    param([hashtable]$Values)
    $a = @{
        Index = 12; Alias = 'Wi-Fi'; Description = 'Example Wireless AX200'; Kind = 'WiFi'; Virtual = $false; IsVpn = $false
        LinkMbps = 866; HasDefaultRoute = $true; DnsV4 = @('192.168.1.1'); DnsV6 = @(); V4Static = $false; V6Static = $false
        Suffix = ''; PowerSaving = 'Disabled'
    }
    foreach ($k in $Values.Keys) { $a[$k] = $Values[$k] }
    return $a
}

function Test-NbAdmin { return [bool]$script:Fake.Admin }

function Get-NbAdapters {
    return @($script:Fake.Adapters | ForEach-Object {
            $h = $_
            [pscustomobject]@{
                Index = $h.Index; Alias = $h.Alias; Description = $h.Description; Kind = $h.Kind; Virtual = $h.Virtual; IsVpn = $h.IsVpn
                LinkMbps = $h.LinkMbps; HasDefaultRoute = $h.HasDefaultRoute; DnsV4 = @($h.DnsV4); DnsV6 = @($h.DnsV6)
                V4Static = $h.V4Static; V6Static = $h.V6Static; Suffix = $h.Suffix; PowerSaving = $h.PowerSaving
            }
        })
}

function Get-NbFakeAdapter { param([int]$Index); return @($script:Fake.Adapters | Where-Object { $_.Index -eq $Index })[0] }

function Test-NbDomainJoined { return [bool]$script:Fake.DomainJoined }
function Test-NbVpnConnected { return [bool]$script:Fake.VpnConnected }
function Get-NbGateway { return $script:Fake.Gateway }

function Set-NbDnsServers {
    # Like Windows: only the address families given are changed.
    param([int]$Index, [string[]]$Addresses)
    [void]$script:Fake.Calls.Add(('set dns {0} {1}' -f $Index, ($Addresses -join ',')))
    $a = Get-NbFakeAdapter $Index
    $v4 = @($Addresses | Where-Object { $_ -notmatch ':' })
    $v6 = @($Addresses | Where-Object { $_ -match ':' })
    if ($v4.Count) { $a.DnsV4 = $v4; $a.V4Static = $true }
    if ($v6.Count) { $a.DnsV6 = $v6; $a.V6Static = $true }
}

function Reset-NbDnsServers {
    param([int]$Index)
    [void]$script:Fake.Calls.Add(('reset dns {0}' -f $Index))
    $a = Get-NbFakeAdapter $Index
    $a.DnsV4 = @($a.DhcpV4); $a.V4Static = $false
    $a.DnsV6 = @($a.DhcpV6); $a.V6Static = $false
}

function Find-NbAdapterIndex { param([int]$Index, [string]$Alias); return $Index }
function Clear-NbDnsCache { [void]$script:Fake.Calls.Add('clear dns cache') }

function Send-NbDnsQuery {
    # Latency per server from the profile, a little spread by the name, and a
    # failure every so often when the profile says the server is flaky.
    param([string]$Server, [string]$Name, [string]$Type = 'A', [int]$TimeoutMs = 1000)
    [void]$script:Fake.Queries.Add($Server)
    $n = 0
    if ($script:Fake.Counters.ContainsKey($Server)) { $n = $script:Fake.Counters[$Server] }
    $n++
    $script:Fake.Counters[$Server] = $n
    $fail = 0
    if ($script:Fake.FailPercent.ContainsKey($Server)) { $fail = $script:Fake.FailPercent[$Server] }
    if ($fail -gt 0 -and (($n * $fail) % 100) -lt $fail) { return [pscustomobject]@{ Ok = $false; Ms = $null; Rcode = $null } }
    $base = 500
    if ($script:Fake.Latency.ContainsKey($Server)) { $base = $script:Fake.Latency[$Server] }
    $uncached = $Name -like 'nb*'
    $ms = [double]$base + ($Name.Length % 3)
    if ($uncached) { $ms += 20 }
    $rcode = 0
    if ($uncached) { $rcode = 3 }
    return [pscustomobject]@{ Ok = $true; Ms = $ms; Rcode = $rcode }
}

function Get-NbTcpAutoTuning { return [pscustomobject]@{ Level = $script:Fake.Tcp.Level; FromPolicy = $script:Fake.Tcp.FromPolicy } }
function Set-NbTcpAutoTuning {
    param([string]$Level)
    [void]$script:Fake.Calls.Add('autotuning ' + $Level)
    $names = @{ disabled = 'Disabled'; highlyrestricted = 'HighlyRestricted'; restricted = 'Restricted'; normal = 'Normal'; experimental = 'Experimental' }
    $script:Fake.Tcp.Level = $names[$Level]
}

function Get-NbDeliveryOptimization {
    if (-not $script:Fake.Do) { return $null }
    return [pscustomobject]@{ Mode = $script:Fake.Do.Mode; Provider = $script:Fake.Do.Provider }
}
function Set-NbDeliveryOptimization { param([string]$Mode); [void]$script:Fake.Calls.Add('do ' + $Mode); $script:Fake.Do.Mode = $Mode }

function Set-NbAdapterPowerSaving {
    param([string]$Adapter, [string]$Value)
    [void]$script:Fake.Calls.Add(('power {0} {1}' -f $Adapter, $Value))
    foreach ($a in $script:Fake.Adapters) { if ($a.Alias -eq $Adapter) { $a.PowerSaving = $Value } }
}

function Invoke-NbPing {
    param([string]$Target, [int]$Count = 20, [int]$TimeoutMs = 1000)
    $base = $script:Fake.Ping.Internet
    if ($Target -eq $script:Fake.Gateway) { $base = $script:Fake.Ping.Router }
    return [pscustomobject]@{ Target = $Target; Times = @(1..$Count | ForEach-Object { $base + ($_ % 3) }); Lost = 0; Sent = $Count }
}

function Invoke-NbLoadTest {
    param([string]$PingTarget = '1.1.1.1', [int]$Seconds = 8)
    $l = $script:Fake.Ping.Loaded
    return [pscustomobject]@{ Mbps = $script:Fake.Ping.Mbps; Times = @(1..30 | ForEach-Object { $l + ($_ % 4) }); Lost = 0; Sent = 30 }
}
