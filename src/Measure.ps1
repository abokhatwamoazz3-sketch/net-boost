# Measure.ps1
# The DNS benchmark, ping statistics and the rules that decide what counts
# as "clearly faster". Uses Send-NbDnsQuery from Platform.ps1, which the
# tests replace with a fake.

$script:NbProviders = @(
    [pscustomobject]@{ Name = 'Cloudflare'; V4 = @('1.1.1.1', '1.0.0.1'); V6 = @('2606:4700:4700::1111', '2606:4700:4700::1001') }
    [pscustomobject]@{ Name = 'Google'; V4 = @('8.8.8.8', '8.8.4.4'); V6 = @('2001:4860:4860::8888', '2001:4860:4860::8844') }
    [pscustomobject]@{ Name = 'Quad9'; V4 = @('9.9.9.9', '149.112.112.112'); V6 = @('2620:fe::fe', '2620:fe::9') }
    [pscustomobject]@{ Name = 'OpenDNS'; V4 = @('208.67.222.222', '208.67.220.220'); V6 = @('2620:119:35::35', '2620:119:53::53') }
)

# Popular names: big resolvers have these cached, so they show the round trip.
$script:NbPopularNames = @('google.com', 'youtube.com', 'facebook.com', 'amazon.com', 'wikipedia.org', 'microsoft.com', 'apple.com', 'netflix.com', 'reddit.com', 'instagram.com')
# Parents for made-up names: the resolver must ask the domain's own servers.
$script:NbUncachedParents = @('google.com', 'amazon.com', 'microsoft.com', 'wikipedia.org')

# Thresholds for recommending a switch. Both must hold, so a 3 ms win on a
# 12 ms server is not worth touching a working setup.
$script:NbDnsMinGainPct = 20
$script:NbDnsMinGainMs = 10

# DNS services that filter on purpose (family filters, ad blockers). Moving
# away from them would turn the filtering off.
$script:NbFilteringDns = @(
    @{ Name = 'Cloudflare for Families'; Pattern = '^1\.(1\.1|0\.0)\.[23]$' }
    @{ Name = 'OpenDNS FamilyShield'; Pattern = '^208\.67\.22[02]\.123$' }
    @{ Name = 'CleanBrowsing'; Pattern = '^185\.228\.16[89]\.' }
    @{ Name = 'AdGuard DNS'; Pattern = '^94\.140\.1[45]\.' }
    @{ Name = 'NextDNS'; Pattern = '^45\.90\.(28|30)\.' }
    @{ Name = 'Control D'; Pattern = '^76\.76\.(2|10)\.' }
)

# Suffixes that home routers hand out. Any other suffix means the network
# (work, school) runs its own DNS for its own names.
$script:NbHomeSuffix = '^(lan|home|local|localdomain|router|domain|gateway|modem|station|home\.arpa|fritz\.box|attlocal\.net|myfiosgateway\.com)$|\.(lan|home|home\.arpa)$|^hsd1\.[a-z]{2}\.comcast\.net$'

function Get-NbMedian {
    param([double[]]$Values)
    $v = @($Values | Sort-Object)
    if ($v.Count -eq 0) { return $null }
    if ($v.Count % 2 -eq 1) { return $v[[int](($v.Count - 1) / 2)] }
    return ($v[$v.Count / 2 - 1] + $v[$v.Count / 2]) / 2
}

function Get-NbPingStats {
    param($Result)
    if (-not $Result) { return $null }
    $loss = 0
    if ($Result.Sent -gt 0) { $loss = [math]::Round(100.0 * $Result.Lost / $Result.Sent) }
    $t = @($Result.Times)
    if ($t.Count -eq 0) { return [pscustomobject]@{ Median = $null; Jitter = $null; LossPercent = $loss } }
    $jitter = 0
    if ($t.Count -gt 1) {
        $sum = 0
        for ($i = 1; $i -lt $t.Count; $i++) { $sum += [math]::Abs($t[$i] - $t[$i - 1]) }
        $jitter = [math]::Round($sum / ($t.Count - 1), 1)
    }
    return [pscustomobject]@{ Median = (Get-NbMedian $t); Jitter = $jitter; LossPercent = $loss }
}

function Test-NbPrivateAddress {
    param([string]$Address)
    return ($Address -match '^(10\.|192\.168\.|172\.(1[6-9]|2[0-9]|3[01])\.|127\.|169\.254\.)')
}

function Get-NbFilteringDnsName {
    param([string]$Address)
    foreach ($f in $script:NbFilteringDns) { if ($Address -match $f.Pattern) { return $f.Name } }
    return $null
}

function Get-NbResolverLabel {
    param([string]$Address, [string]$Gateway)
    foreach ($p in $script:NbProviders) { if ($p.V4 -contains $Address -or $p.V6 -contains $Address) { return $p.Name } }
    $f = Get-NbFilteringDnsName $Address
    if ($f) { return $f }
    if ($Gateway -and $Address -eq $Gateway) { return 'Your router' }
    if (Test-NbPrivateAddress $Address) { return 'A DNS server on your network' }
    return 'Your internet provider'
}

function Measure-NbResolvers {
    # Asks every server the same names, in mixed order so a slow moment on
    # the network hits all of them alike. A timeout counts as $TimeoutMs.
    param([Parameter(Mandatory)][object[]]$Servers, [int]$UncachedCount = 8, [int]$TimeoutMs = 1000, [string[]]$Popular = $script:NbPopularNames)
    $plan = @()
    foreach ($n in $Popular) { $plan += [pscustomobject]@{ Name = $n; Cached = $true } }
    for ($i = 0; $i -lt $UncachedCount; $i++) {
        $parent = $script:NbUncachedParents[$i % $script:NbUncachedParents.Count]
        $plan += [pscustomobject]@{ Name = (New-NbRandomName -Parent $parent); Cached = $false }
    }
    $plan = @($plan | Get-Random -Count $plan.Count)
    $samples = @{}
    foreach ($s in $Servers) { $samples[$s.Address] = New-Object System.Collections.ArrayList }
    foreach ($q in $plan) {
        foreach ($s in @($Servers | Get-Random -Count $Servers.Count)) {
            $r = Send-NbDnsQuery -Server $s.Address -Name $q.Name -TimeoutMs $TimeoutMs
            # NXDOMAIN (3) is a real answer for a made-up name; SERVFAIL and REFUSED are not.
            $ok = $r.Ok -and ($r.Rcode -eq 0 -or $r.Rcode -eq 3)
            [void]$samples[$s.Address].Add([pscustomobject]@{ Ok = $ok; Ms = $r.Ms; Cached = $q.Cached })
        }
    }
    $out = @()
    foreach ($s in $Servers) {
        $all = @($samples[$s.Address])
        $good = @($all | Where-Object { $_.Ok })
        $scoreList = @($all | ForEach-Object { if ($_.Ok) { [double]$_.Ms } else { [double]$TimeoutMs } })
        $fail = 0
        if ($all.Count) { $fail = [math]::Round(100.0 * ($all.Count - $good.Count) / $all.Count) }
        $cm = Get-NbMedian @($good | Where-Object { $_.Cached } | ForEach-Object { [double]$_.Ms })
        $um = Get-NbMedian @($good | Where-Object { -not $_.Cached } | ForEach-Object { [double]$_.Ms })
        $out += [pscustomobject]@{
            Label = $s.Label; Address = $s.Address; Provider = $s.Provider; IsCurrent = [bool]$s.IsCurrent; Rank = [int]$s.Rank; Family = [string]$s.Family
            Score = [math]::Round((Get-NbMedian $scoreList), 1); FailPercent = $fail
            CachedMs = $(if ($null -ne $cm) { [math]::Round($cm, 1) } else { $null })
            UncachedMs = $(if ($null -ne $um) { [math]::Round($um, 1) } else { $null })
        }
    }
    return @($out | Sort-Object Score, Label)
}

function Get-NbDnsAdvice {
    # Decides whether a switch is worth it. Returns the winner and why.
    param([Parameter(Mandatory)][object[]]$Bench)
    # Windows asks the first server in the list, so that is the one to beat.
    $current = @($Bench | Where-Object { $_.IsCurrent -and $_.Family -ne 'IPv6' } | Sort-Object Rank)
    $candidates = @($Bench | Where-Object { $_.Provider -and -not $_.IsCurrent -and $_.Family -ne 'IPv6' -and $_.FailPercent -lt 10 } | Sort-Object Score, Label)
    if ($current.Count -eq 0 -or $candidates.Count -eq 0) { return [pscustomobject]@{ Switch = $false; Winner = $null; Current = $null; Reason = 'nothing to compare' } }
    $cur = $current[0]
    $win = $candidates[0]
    if ($cur.FailPercent -ge 20) {
        return [pscustomobject]@{ Switch = $true; Winner = $win; Current = $cur; Reason = ('{0}% of lookups to your current DNS failed or timed out' -f $cur.FailPercent) }
    }
    $gainMs = $cur.Score - $win.Score
    $gainPct = 0
    if ($cur.Score -gt 0) { $gainPct = [math]::Round(100 * $gainMs / $cur.Score) }
    if ($gainMs -ge $script:NbDnsMinGainMs -and $gainPct -ge $script:NbDnsMinGainPct) {
        return [pscustomobject]@{ Switch = $true; Winner = $win; Current = $cur; Reason = ('{0} answers in {1} ms, your current DNS in {2} ms ({3}% faster)' -f $win.Label, $win.Score, $cur.Score, $gainPct) }
    }
    return [pscustomobject]@{ Switch = $false; Winner = $win; Current = $cur; Reason = ('the fastest other choice, {0} at {1} ms, is not clearly faster than your {2} ms' -f $win.Label, $win.Score, $cur.Score) }
}

function Get-NbDnsBlocker {
    # Reasons not to touch DNS at all. Returns plain sentences.
    param([Parameter(Mandatory)]$Facts)
    $why = @()
    if ($Facts.DomainJoined) { $why += 'This PC is joined to a work or school domain, which needs its own DNS servers to find its computers.' }
    $vpn = @($Facts.Adapters | Where-Object { $_.IsVpn })
    if ($Facts.VpnConnected -or $vpn.Count) {
        $n = 'a VPN'
        if ($vpn.Count) { $n = $vpn[0].Description }
        $why += ("A VPN is connected ({0}). VPNs set their own DNS on purpose; changing it can leak lookups or break the VPN's names." -f $n)
    }
    foreach ($a in $Facts.Active) {
        if ($a.Suffix -and $a.Suffix -notmatch $script:NbHomeSuffix) {
            $why += ("The network on {0} names itself '{1}', which looks like a work or school network with its own DNS." -f $a.Alias, $a.Suffix)
        }
        foreach ($d in $a.DnsV4) {
            $f = Get-NbFilteringDnsName $d
            if ($f) { $why += ("You use {0} ({1}), a DNS that filters on purpose. Switching would turn the filtering off." -f $f, $d) }
            elseif ((Test-NbPrivateAddress $d) -and $Facts.Gateway -and $d -ne $Facts.Gateway -and $d -notmatch '^127\.') {
                $why += ("Your DNS is {0}, a server on your own network that is not the router, often an ad blocker such as Pi-hole or AdGuard Home. Switching would go around it." -f $d)
            }
            elseif ($d -match '^127\.') { $why += ("Your DNS is {0}, a program on this PC (an ad blocker, VPN or DNS proxy). Switching would go around it." -f $d) }
        }
    }
    return @($why | Select-Object -Unique)
}
