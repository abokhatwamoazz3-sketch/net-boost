# Scan.ps1
# Gathers everything the checks look at into one "facts" object.

function Get-NbBenchServers {
    # The current DNS servers (in the order Windows asks them) plus one
    # address of each well-known public service.
    param([Parameter(Mandatory)]$Facts)
    $list = @()
    $seen = @{}
    $rank = 0
    foreach ($a in $Facts.Active) {
        foreach ($d in $a.DnsV4) {
            if ($seen.ContainsKey($d)) { continue }
            $seen[$d] = $true
            $prov = @($script:NbProviders | Where-Object { $_.V4 -contains $d })
            $list += [pscustomobject]@{ Label = ((Get-NbResolverLabel -Address $d -Gateway $Facts.Gateway) + ' ' + $d); Address = $d; Provider = $(if ($prov.Count) { $prov[0].Name } else { $null }); IsCurrent = $true; Rank = $rank; Family = 'IPv4' }
            $rank++
        }
    }
    foreach ($p in $script:NbProviders) {
        if ($seen.ContainsKey($p.V4[0])) { continue }
        $list += [pscustomobject]@{ Label = $p.Name; Address = $p.V4[0]; Provider = $p.Name; IsCurrent = $false; Rank = 99; Family = 'IPv4' }
    }
    if ($Facts.HasIPv6Dns) {
        foreach ($p in $script:NbProviders) {
            $list += [pscustomobject]@{ Label = ($p.Name + ' (IPv6)'); Address = $p.V6[0]; Provider = $p.Name; IsCurrent = $false; Rank = 99; Family = 'IPv6' }
        }
    }
    return $list
}

function Get-NbFacts {
    param([switch]$SkipBench)
    $adapters = @(Get-NbAdapters)
    $active = @($adapters | Where-Object { $_.HasDefaultRoute -and -not $_.IsVpn -and -not $_.Virtual })
    if ($active.Count -eq 0) { $active = @($adapters | Where-Object { $_.HasDefaultRoute -and -not $_.IsVpn }) }
    $f = [pscustomobject]@{
        IsAdmin = (Test-NbAdmin)
        Now = (Get-NbNow)
        Adapters = $adapters
        Active = $active
        DomainJoined = (Test-NbDomainJoined)
        VpnConnected = (Test-NbVpnConnected)
        Gateway = (Get-NbGateway)
        HasIPv6Dns = (@($active | ForEach-Object { $_.DnsV6 } | Where-Object { $_ -and $_ -notmatch '^fe[c-f]0:' -and $_ -notmatch '^fe80:' }).Count -gt 0)
        Tcp = (Get-NbTcpAutoTuning)
        DeliveryOptimization = (Get-NbDeliveryOptimization)
        Tests = @(Read-NbTests)
        DnsBlockers = @()
        Bench = @()
        DnsAdvice = $null
    }
    $f.DnsBlockers = @(Get-NbDnsBlocker -Facts $f)
    if (-not $SkipBench -and $f.DnsBlockers.Count -eq 0 -and $active.Count -gt 0) {
        $servers = @(Get-NbBenchServers -Facts $f)
        if (@($servers | Where-Object { $_.IsCurrent }).Count) {
            $f.Bench = @(Measure-NbResolvers -Servers $servers)
            $f.DnsAdvice = Get-NbDnsAdvice -Bench $f.Bench
        }
    }
    return $f
}
