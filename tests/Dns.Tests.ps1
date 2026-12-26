# DNS packets, the benchmark maths and the "is it clearly faster" rule.

function ConvertTo-NbHex { param([byte[]]$Bytes); return (($Bytes | ForEach-Object { $_.ToString('x2') }) -join ' ') }

function New-NbTestResponse {
    # example.com, a CNAME, two A records and one AAAA, names compressed.
    $h = '12 34 81 80 00 01 00 04 00 00 00 00 07 65 78 61 6d 70 6c 65 03 63 6f 6d 00 00 01 00 01 ' +
    'c0 0c 00 05 00 01 00 00 0e 10 00 06 03 77 77 77 c0 0c ' +
    'c0 0c 00 01 00 01 00 00 0e 10 00 04 c0 00 02 01 ' +
    'c0 0c 00 01 00 01 00 00 0e 10 00 04 c6 33 64 07 ' +
    'c0 0c 00 1c 00 01 00 00 0e 10 00 10 20 01 0d b8 00 00 00 00 00 00 00 00 00 00 00 01'
    return [byte[]]@($h -split ' ' | ForEach-Object { [Convert]::ToByte($_, 16) })
}

It 'builds a standard A query byte for byte' {
    $q = New-NbDnsQuery -Id 0x1234 -Name 'example.com'
    Assert-Equal '12 34 01 00 00 01 00 00 00 00 00 00 07 65 78 61 6d 70 6c 65 03 63 6f 6d 00 00 01 00 01' (ConvertTo-NbHex $q)
}

It 'builds an AAAA query and ignores a trailing dot' {
    $q = New-NbDnsQuery -Id 1 -Name 'a.example.org.' -Type AAAA
    Assert-Equal '00 1c 00 01' (ConvertTo-NbHex $q[($q.Length - 4)..($q.Length - 1)])
    Assert-Equal (0x01) $q[12]
}

It 'refuses names a DNS packet cannot carry' {
    $threw = $false
    try { [void](New-NbDnsQuery -Id 1 -Name ('a' * 64 + '.com')) } catch { $threw = $true }
    Assert-True $threw 'A 64-letter label must be refused'
}

It 'reads answers with compressed names, skipping the CNAME' {
    $r = ConvertFrom-NbDnsResponse -Bytes (New-NbTestResponse)
    Assert-Equal (0x1234) $r.Id
    Assert-True $r.IsResponse
    Assert-Equal 0 $r.Rcode
    Assert-Equal 4 $r.AnswerCount
    Assert-Equal '192.0.2.1,198.51.100.7,2001:db8::1' ($r.Addresses -join ',')
}

It 'reads NXDOMAIN and the truncated flag' {
    $b = [byte[]](0xab, 0xcd, 0x83, 0x83, 0, 1, 0, 0, 0, 0, 0, 0, 1, 0x78, 0, 0, 1, 0, 1)
    $r = ConvertFrom-NbDnsResponse -Bytes $b
    Assert-Equal 3 $r.Rcode
    Assert-True $r.Truncated
    Assert-Equal 0 @($r.Addresses).Count
}

It 'refuses broken packets instead of hanging' {
    foreach ($bad in @(
            [byte[]](1, 2, 3),
            [byte[]](0, 1, 0x81, 0x80, 0, 1, 0, 0, 0, 0, 0, 0, 0xc0, 0x0c, 0, 1, 0, 1),
            [byte[]](0, 1, 0x81, 0x80, 0, 1, 0, 0, 0, 0, 0, 0, 9, 0x61))) {
        $threw = $false
        try { [void](ConvertFrom-NbDnsResponse -Bytes $bad) } catch { $threw = $true }
        Assert-True $threw ('Should refuse ' + (ConvertTo-NbHex $bad))
    }
}

It 'a query and its own answer round-trip' {
    $q = New-NbDnsQuery -Id 4242 -Name 'example.net'
    $q[2] = 0x81; $q[3] = 0x80
    $r = ConvertFrom-NbDnsResponse -Bytes $q
    Assert-Equal 4242 $r.Id
    Assert-True $r.IsResponse
}

It 'made-up names are fresh and valid' {
    $a = New-NbRandomName -Parent 'amazon.com'
    $b = New-NbRandomName -Parent 'amazon.com'
    Assert-True ($a -match '^nb[a-z0-9]{10}\.amazon\.com$') $a
    Assert-True ($a -ne $b)
    [void](New-NbDnsQuery -Id 1 -Name $a)
}

It 'median and ping statistics' {
    Assert-Equal 3 (Get-NbMedian @(5, 1, 3))
    Assert-Equal 2.5 (Get-NbMedian @(4, 1, 3, 2))
    $s = Get-NbPingStats ([pscustomobject]@{ Times = @(10, 20, 10, 30); Lost = 1; Sent = 5 })
    Assert-Equal 15 $s.Median
    Assert-Equal 20 $s.LossPercent
    Assert-Equal 13.3 $s.Jitter
}

function New-NbBenchRow { param($Label, $Score, $Fail = 0, [switch]$Current, $Provider = $null); return [pscustomobject]@{ Label = $Label; Address = $Label; Provider = $Provider; IsCurrent = [bool]$Current; Rank = $(if ($Current) { 0 } else { 99 }); Family = 'IPv4'; Score = $Score; FailPercent = $Fail; CachedMs = $Score; UncachedMs = $Score } }

It 'switches only when clearly faster (20% and 10 ms)' {
    $cases = @(
        @{ Cur = 25; Win = 12; Expect = $true }   # 13 ms, 52%
        @{ Cur = 15; Win = 8; Expect = $false }   # 7 ms only
        @{ Cur = 100; Win = 85; Expect = $false } # 15 ms but 15%
        @{ Cur = 60; Win = 48; Expect = $true }   # 12 ms, 20%
    )
    foreach ($c in $cases) {
        $a = Get-NbDnsAdvice -Bench @((New-NbBenchRow 'router' $c.Cur -Current), (New-NbBenchRow 'Cloudflare' $c.Win -Provider 'Cloudflare'))
        Assert-Equal $c.Expect $a.Switch ("{0} vs {1}" -f $c.Cur, $c.Win)
    }
}

It 'an unreliable current DNS is replaced even if its answers are quick' {
    $a = Get-NbDnsAdvice -Bench @((New-NbBenchRow 'router' 10 -Fail 25 -Current), (New-NbBenchRow 'Google' 18 -Provider 'Google'))
    Assert-True $a.Switch
    Assert-True ($a.Reason -match '25%')
}

It 'never picks an unreliable public server as the winner' {
    $a = Get-NbDnsAdvice -Bench @((New-NbBenchRow 'router' 80 -Current), (New-NbBenchRow 'Quad9' 10 -Fail 15 -Provider 'Quad9'), (New-NbBenchRow 'Google' 20 -Provider 'Google'))
    Assert-Equal 'Google' $a.Winner.Provider
}

It 'names resolvers in plain words' {
    Assert-Equal 'Cloudflare' (Get-NbResolverLabel '1.0.0.1' '192.168.1.1')
    Assert-Equal 'Your router' (Get-NbResolverLabel '192.168.1.1' '192.168.1.1')
    Assert-Equal 'A DNS server on your network' (Get-NbResolverLabel '192.168.1.5' '192.168.1.1')
    Assert-Equal 'Your internet provider' (Get-NbResolverLabel '203.0.113.53' '192.168.1.1')
    Assert-Equal 'Cloudflare for Families' (Get-NbResolverLabel '1.1.1.3' '192.168.1.1')
}

It 'home router suffixes are told apart from work networks' {
    foreach ($s in 'lan', 'home', 'home.arpa', 'fritz.box', 'hsd1.ca.comcast.net', 'attlocal.net', 'myfiosgateway.com', 'router.lan') { Assert-True ($s -match $script:NbHomeSuffix) $s }
    foreach ($s in 'corp.example.com', 'school.example.edu', 'ad.example.org') { Assert-True ($s -notmatch $script:NbHomeSuffix) $s }
}

It 'the benchmark asks every server the same questions' {
    Reset-NbFake (Get-NbProfile 'slow-router-dns')
    $servers = @(
        [pscustomobject]@{ Label = 'router'; Address = '192.168.1.1'; Provider = $null; IsCurrent = $true; Rank = 0; Family = 'IPv4' }
        [pscustomobject]@{ Label = 'Cloudflare'; Address = '1.1.1.1'; Provider = 'Cloudflare'; IsCurrent = $false; Rank = 99; Family = 'IPv4' }
    )
    $b = @(Measure-NbResolvers -Servers $servers -UncachedCount 4)
    $counts = @($script:Fake.Queries | Group-Object | ForEach-Object { $_.Count } | Select-Object -Unique)
    Assert-Equal 1 $counts.Count 'Each server must get the same number of queries'
    Assert-Equal 14 $counts[0]
    Assert-Equal 'Cloudflare' $b[0].Label
    Assert-True ($b[0].UncachedMs -gt $b[0].CachedMs) 'Made-up names should be slower than popular ones'
}
