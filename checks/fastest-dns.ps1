# fastest-dns: measures the DNS servers this PC uses against four big public
# ones, and switches only when another is clearly faster.

Register-NbCheck @{
    Id = 'fastest-dns'
    Name = 'Use the fastest DNS server for your connection'
    Impact = 'Medium'
    PickOne = $true
    Why = 'Every new website, and every new server a page or game talks to, starts with a DNS lookup. A slow or unreliable DNS server adds that delay before anything loads. The fastest server depends on where you are, so this measures instead of guessing.'
    Tradeoff = 'Lookups go to the chosen company instead of your internet provider. Names that only your router knows (rare at home) stop working until you undo.'
    Test = {
        param($f)
        if ($f.Active.Count -eq 0) { return New-NbResult -Status NotApplicable -Summary 'Not connected to a network.' }
        if ($f.DnsBlockers.Count) {
            return New-NbResult -Status Advice -Summary 'DNS left as it is on purpose:' -Details $f.DnsBlockers
        }
        if ($f.Bench.Count -eq 0 -or -not $f.DnsAdvice -or -not $f.DnsAdvice.Current) { return New-NbResult -Status NotApplicable -Summary 'The DNS servers could not be measured.' }
        $details = @()
        foreach ($b in $f.Bench) {
            $mark = ''
            if ($b.IsCurrent -and $b.Rank -eq 0) { $mark = '  <- in use now' } elseif ($b.IsCurrent) { $mark = '  <- in use now (backup)' }
            $score = 'no answer'
            if ($b.FailPercent -lt 100) { $score = ('{0} ms' -f $b.Score) }
            $parts = @()
            if ($null -ne $b.CachedMs) { $parts += ('popular sites {0} ms' -f $b.CachedMs) }
            if ($null -ne $b.UncachedMs) { $parts += ('new names {0} ms' -f $b.UncachedMs) }
            if ($b.FailPercent) { $parts += ('{0}% failed' -f $b.FailPercent) }
            $extra = ''
            if ($parts.Count) { $extra = ' (' + ($parts -join ', ') + ')' }
            $details += ('{0}: {1}{2}{3}' -f $b.Label, $score, $extra, $mark)
        }
        $a = $f.DnsAdvice
        if (-not $a.Switch) {
            return New-NbResult -Status Ok -Summary ('Your DNS is already fast: {0}.' -f $a.Reason) -Details $details
        }
        $items = @()
        foreach ($b in @($f.Bench | Where-Object { $_.Provider -and -not $_.IsCurrent -and $_.Family -ne 'IPv6' -and $_.FailPercent -lt 10 } | Sort-Object Score, Label)) {
            $items += New-NbItem -Key $b.Provider -Label $b.Provider -Detail ('{0} ms' -f $b.Score) -Suggested ($b.Provider -eq $a.Winner.Provider) -Data $b.Provider
        }
        return New-NbResult -Status Recommended -Summary ('Switch DNS to {0}: {1}.' -f $a.Winner.Provider, $a.Reason) -Details $details -Items $items
    }
    Apply = {
        param($f, $selected)
        if ($f.DnsBlockers.Count) { throw ('DNS is left alone on this PC: ' + $f.DnsBlockers[0]) }
        $name = $null
        if (@($selected).Count) { $name = [string]@($selected)[0].Data }
        if (-not $name -and $f.DnsAdvice -and $f.DnsAdvice.Winner) { $name = $f.DnsAdvice.Winner.Provider }
        $p = @($script:NbProviders | Where-Object { $_.Name -eq $name })
        if ($p.Count -eq 0) { throw "Unknown DNS service '$name'." }
        $before = @()
        foreach ($a in $f.Active) {
            $before += [pscustomobject]@{ Index = $a.Index; Alias = $a.Alias; V4Static = [bool]$a.V4Static; V6Static = [bool]$a.V6Static; DnsV4 = @($a.DnsV4); DnsV6 = @($a.DnsV6) }
            $addr = @($p[0].V4)
            $hasV6 = @($a.DnsV6 | Where-Object { $_ -and $_ -notmatch '^fe[89a-f][0-9a-f]:' }).Count -gt 0
            if ($hasV6) { $addr += $p[0].V6 }
            Set-NbDnsServers -Index $a.Index -Addresses $addr
        }
        Clear-NbDnsCache
        return [pscustomobject]@{ Provider = $p[0].Name; Adapters = $before }
    }
    Undo = {
        param($d)
        foreach ($a in @($d.Adapters)) {
            $idx = Find-NbAdapterIndex -Index ([int]$a.Index) -Alias ([string]$a.Alias)
            Reset-NbDnsServers -Index $idx
            $static = @()
            if ($a.V4Static) { $static += @($a.DnsV4) }
            if ($a.V6Static) { $static += @($a.DnsV6) }
            $static = @($static | Where-Object { $_ })
            if ($static.Count) { Set-NbDnsServers -Index $idx -Addresses $static }
        }
        Clear-NbDnsCache
    }
}
