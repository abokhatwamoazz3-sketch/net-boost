# Profiles.ps1
# Made-up PCs and networks. Addresses are private (192.168.x.x) or from the
# ranges set aside for examples (192.0.2.x, 198.51.100.x, 203.0.113.x,
# 2001:db8::). The four public DNS services are real, well-known addresses.

$script:NbFakeLatency = @{ '1.1.1.1' = 12; '8.8.8.8' = 18; '9.9.9.9' = 25; '208.67.222.222' = 30; '2606:4700:4700::1111' = 13; '2001:4860:4860::8888' = 19; '2620:fe::fe' = 26; '2620:119:35::35' = 31 }

function Get-NbProfile {
    param([Parameter(Mandatory)][string]$Name)
    $lat = $script:NbFakeLatency.Clone()
    switch ($Name) {
        'slow-router-dns' {
            # The router forwards to a slow provider DNS: Cloudflare should win clearly.
            $lat['192.168.1.1'] = 60
            return @{ Adapters = @(New-NbFakeAdapter @{}); Latency = $lat }
        }
        'fast-already' {
            $lat['192.168.1.1'] = 9
            return @{ Adapters = @(New-NbFakeAdapter @{}); Latency = $lat }
        }
        'close-call' {
            # 20 ms vs 12 ms: 40% faster but only 8 ms, below the 10 ms bar.
            $lat['192.168.1.1'] = 20
            return @{ Adapters = @(New-NbFakeAdapter @{}); Latency = $lat }
        }
        'flaky-dns' {
            $lat['192.168.1.1'] = 14
            return @{ Adapters = @(New-NbFakeAdapter @{}); Latency = $lat; FailPercent = @{ '192.168.1.1' = 30 } }
        }
        'static-isp-dns' {
            # Someone typed in the provider's DNS by hand; undo must put exactly that back.
            $lat['203.0.113.53'] = 70
            $lat['203.0.113.54'] = 72
            return @{ Adapters = @(New-NbFakeAdapter @{ Alias = 'Ethernet'; Index = 7; Kind = 'Ethernet'; Description = 'Example Gigabit Ethernet'; LinkMbps = 1000; DnsV4 = @('203.0.113.53', '203.0.113.54'); V4Static = $true; DhcpV4 = @('192.168.1.1') }); Latency = $lat }
        }
        'ipv6-home' {
            $lat['192.168.1.1'] = 55
            return @{ Adapters = @(New-NbFakeAdapter @{ DnsV6 = @('2001:db8::1') }); Latency = $lat }
        }
        'old-tweaks' {
            # An old "speed-up" guide was followed: auto-tuning off, sharing with the internet,
            # adapter power saving on, and a gigabit port stuck at 100 Mbit/s.
            $lat['192.168.1.1'] = 10
            return @{
                Adapters = @(New-NbFakeAdapter @{ Alias = 'Ethernet'; Index = 7; Kind = 'Ethernet'; Description = 'Intel(R) Ethernet Connection (7) I219-V'; LinkMbps = 100; PowerSaving = 'Enabled' })
                Latency = $lat
                Tcp = @{ Level = 'Disabled'; FromPolicy = $false }
                Do = @{ Mode = 'Internet'; Provider = 'Default Provider' }
            }
        }
        'vpn-on' {
            $lat['192.168.1.1'] = 60
            $vpn = New-NbFakeAdapter @{ Alias = 'Example VPN'; Index = 30; Kind = 'Other'; Description = 'WireGuard Tunnel'; Virtual = $true; IsVpn = $true; HasDefaultRoute = $true; DnsV4 = @('10.64.0.1'); PowerSaving = $null }
            return @{ Adapters = @((New-NbFakeAdapter @{}), $vpn); Latency = $lat }
        }
        'domain-pc' {
            $lat['192.168.1.1'] = 60
            return @{ Adapters = @(New-NbFakeAdapter @{}); Latency = $lat; DomainJoined = $true }
        }
        'pihole' {
            $lat['192.168.1.5'] = 40
            return @{ Adapters = @(New-NbFakeAdapter @{ DnsV4 = @('192.168.1.5') }); Latency = $lat }
        }
        'family-filter' {
            $lat['1.1.1.3'] = 60
            return @{ Adapters = @(New-NbFakeAdapter @{ DnsV4 = @('1.1.1.3', '1.0.0.3'); V4Static = $true }); Latency = $lat }
        }
        'work-network' {
            $lat['198.51.100.10'] = 60
            return @{ Adapters = @(New-NbFakeAdapter @{ DnsV4 = @('198.51.100.10'); Suffix = 'corp.example.com' }); Latency = $lat }
        }
        'comcast-home' {
            $lat['192.168.1.1'] = 60
            return @{ Adapters = @(New-NbFakeAdapter @{ Suffix = 'hsd1.ca.comcast.net' }); Latency = $lat }
        }
    }
    throw "No profile '$Name'."
}
