# Checks, fixes and undo, run against the made-up networks in Profiles.ps1.

function Use-NbProfile {
    param([string]$Name, [hashtable]$Extra = @{})
    $p = Get-NbProfile $Name
    foreach ($k in $Extra.Keys) { $p[$k] = $Extra[$k] }
    Reset-NbFake $p
    return (Get-NbFacts)
}

function Get-NbTestResult { param($Facts, [string]$Id); return @(Invoke-NbChecks -Facts $Facts -Only @($Id))[0].Result }

function Get-NbFakeState {
    # Everything a fix could change, as text, to prove undo puts it all back.
    $parts = @()
    foreach ($a in $script:Fake.Adapters) { $parts += ('{0}|{1}|{2}|{3}|{4}|{5}' -f $a.Alias, ($a.DnsV4 -join ','), ($a.DnsV6 -join ','), $a.V4Static, $a.V6Static, $a.PowerSaving) }
    $parts += $script:Fake.Tcp.Level
    $parts += $script:Fake.Do.Mode
    return ($parts -join ';')
}

It 'every check is complete and has a unique id' {
    $checks = @(Get-NbChecks)
    Assert-True ($checks.Count -ge 6) "Only $($checks.Count) checks registered"
    foreach ($c in $checks) { Assert-True ($c.Why.Length -gt 60) "$($c.Id) needs a real Why" }
    $threw = $false
    try { Register-NbCheck @{ Id = 'fastest-dns'; Name = 'x'; Impact = 'Big'; Why = 'x'; Test = { } } } catch { $threw = $true }
    Assert-True $threw 'A duplicate id should be refused'
}

It 'a slow router DNS gets a switch to the fastest public one' {
    $f = Use-NbProfile 'slow-router-dns'
    $r = Get-NbTestResult $f 'fastest-dns'
    Assert-Equal 'Recommended' $r.Status
    Assert-True ($r.Summary -match 'Cloudflare') $r.Summary
    Assert-Equal 'Cloudflare' (@($r.Items | Where-Object { $_.Suggested })[0].Key)
    Assert-Equal 1 @($r.Items | Where-Object { $_.Suggested }).Count 'Only one service can be suggested'
    Assert-True (($r.Details -join ' ') -match 'in use now')
}

It 'DNS switch sets both addresses and undo goes back to automatic' {
    $f = Use-NbProfile 'slow-router-dns'
    $before = Get-NbFakeState
    $entry = Invoke-NbApply -Check (Get-NbCheck 'fastest-dns') -Facts $f -Selected @((Get-NbTestResult $f 'fastest-dns').Items | Where-Object { $_.Suggested })
    $a = $script:Fake.Adapters[0]
    Assert-Equal '1.1.1.1,1.0.0.1' ($a.DnsV4 -join ',')
    Assert-True $a.V4Static
    Assert-Equal 0 @($a.DnsV6).Count 'No IPv6 DNS on a network without IPv6'
    Assert-True ($script:Fake.Calls -contains 'clear dns cache')
    Invoke-NbUndoEntry -Entry $entry
    Assert-Equal $before (Get-NbFakeState)
    Assert-True (-not $script:Fake.Adapters[0].V4Static) 'Must be automatic (DHCP) again, not a typed-in copy'
}

It 'a hand-typed DNS list comes back exactly after undo' {
    $f = Use-NbProfile 'static-isp-dns'
    Assert-Equal 'Recommended' (Get-NbTestResult $f 'fastest-dns').Status
    $before = Get-NbFakeState
    $entry = Invoke-NbApply -Check (Get-NbCheck 'fastest-dns') -Facts $f
    Assert-Equal '1.1.1.1,1.0.0.1' ($script:Fake.Adapters[0].DnsV4 -join ',')
    Invoke-NbUndoEntry -Entry $entry
    Assert-Equal $before (Get-NbFakeState)
    Assert-Equal '203.0.113.53,203.0.113.54' ($script:Fake.Adapters[0].DnsV4 -join ',')
}

It 'on IPv6 networks both families are switched and both come back' {
    $f = Use-NbProfile 'ipv6-home'
    Assert-True $f.HasIPv6Dns
    Assert-True (@($f.Bench | Where-Object { $_.Family -eq 'IPv6' }).Count -eq 4) 'IPv6 servers should be measured too'
    $before = Get-NbFakeState
    $entry = Invoke-NbApply -Check (Get-NbCheck 'fastest-dns') -Facts $f
    Assert-Equal '2606:4700:4700::1111,2606:4700:4700::1001' ($script:Fake.Adapters[0].DnsV6 -join ',')
    Invoke-NbUndoEntry -Entry $entry
    Assert-Equal $before (Get-NbFakeState)
}

It 'the user can pick another service than the fastest' {
    $f = Use-NbProfile 'slow-router-dns'
    $quad9 = @((Get-NbTestResult $f 'fastest-dns').Items | Where-Object { $_.Key -eq 'Quad9' })
    [void](Invoke-NbApply -Check (Get-NbCheck 'fastest-dns') -Facts $f -Selected $quad9)
    Assert-Equal '9.9.9.9,149.112.112.112' ($script:Fake.Adapters[0].DnsV4 -join ',')
}

It 'a fast DNS, and a small win, are left alone' {
    foreach ($p in 'fast-already', 'close-call') {
        $f = Use-NbProfile $p
        $r = Get-NbTestResult $f 'fastest-dns'
        Assert-Equal 'Ok' $r.Status ($p + ': ' + $r.Summary)
    }
}

It 'a DNS that drops lookups is replaced' {
    $f = Use-NbProfile 'flaky-dns'
    $r = Get-NbTestResult $f 'fastest-dns'
    Assert-Equal 'Recommended' $r.Status $r.Summary
    Assert-True ($r.Summary -match 'failed') $r.Summary
}

It 'DNS is never touched on VPN, work, filtered or ad-blocked setups' {
    $expect = @{ 'vpn-on' = 'VPN'; 'domain-pc' = 'domain'; 'pihole' = 'Pi-hole'; 'family-filter' = 'filters'; 'work-network' = 'work or school network' }
    foreach ($p in $expect.Keys) {
        $f = Use-NbProfile $p
        $r = Get-NbTestResult $f 'fastest-dns'
        Assert-Equal 'Advice' $r.Status $p
        Assert-True (($r.Details -join ' ') -match $expect[$p]) ($p + ': ' + ($r.Details -join ' '))
        Assert-Equal 0 $script:Fake.Queries.Count ($p + ': nothing should be measured')
        $threw = $false
        try { [void](Invoke-NbApply -Check (Get-NbCheck 'fastest-dns') -Facts $f) } catch { $threw = $true }
        Assert-True $threw ($p + ': apply must refuse')
        Assert-Equal 0 @($script:Fake.Calls | Where-Object { $_ -like 'set dns*' }).Count $p
    }
}

It 'a home router name like hsd1.ca.comcast.net does not block the DNS fix' {
    $f = Use-NbProfile 'comcast-home'
    Assert-Equal 0 $f.DnsBlockers.Count ($f.DnsBlockers -join ' ')
    Assert-Equal 'Recommended' (Get-NbTestResult $f 'fastest-dns').Status
}

It 'auto-tuning turned off is turned back on, and undo restores it' {
    $f = Use-NbProfile 'old-tweaks'
    Assert-Equal 'Recommended' (Get-NbTestResult $f 'tcp-autotuning').Status
    $entry = Invoke-NbApply -Check (Get-NbCheck 'tcp-autotuning') -Facts $f
    Assert-Equal 'Normal' $script:Fake.Tcp.Level
    Invoke-NbUndoEntry -Entry $entry
    Assert-Equal 'Disabled' $script:Fake.Tcp.Level
}

It 'auto-tuning set by policy, or already normal, is left alone' {
    $f = Use-NbProfile 'old-tweaks' @{ Tcp = @{ Level = 'Disabled'; FromPolicy = $true } }
    Assert-Equal 'Advice' (Get-NbTestResult $f 'tcp-autotuning').Status
    $f = Use-NbProfile 'fast-already'
    Assert-Equal 'Ok' (Get-NbTestResult $f 'tcp-autotuning').Status
    Assert-Equal $null (Invoke-NbApply -Check (Get-NbCheck 'tcp-autotuning') -Facts $f)
}

It 'update sharing with the internet is optional and undoable' {
    $f = Use-NbProfile 'old-tweaks'
    Assert-Equal 'Optional' (Get-NbTestResult $f 'delivery-optimization').Status
    $entry = Invoke-NbApply -Check (Get-NbCheck 'delivery-optimization') -Facts $f
    Assert-Equal 'Lan' $script:Fake.Do.Mode
    Invoke-NbUndoEntry -Entry $entry
    Assert-Equal 'Internet' $script:Fake.Do.Mode
    $f = Use-NbProfile 'old-tweaks' @{ Do = @{ Mode = 'Internet'; Provider = 'Group Policy' } }
    Assert-Equal 'Advice' (Get-NbTestResult $f 'delivery-optimization').Status
}

It 'adapter power saving is optional, per adapter, and undoable' {
    $f = Use-NbProfile 'old-tweaks'
    $r = Get-NbTestResult $f 'adapter-power-saving'
    Assert-Equal 'Optional' $r.Status
    Assert-Equal 'Ethernet' $r.Items[0].Key
    $entry = Invoke-NbApply -Check (Get-NbCheck 'adapter-power-saving') -Facts $f -Selected $r.Items
    Assert-Equal 'Disabled' $script:Fake.Adapters[0].PowerSaving
    Invoke-NbUndoEntry -Entry $entry
    Assert-Equal 'Enabled' $script:Fake.Adapters[0].PowerSaving
}

It 'a gigabit port stuck at 100 Mbit/s is pointed out' {
    $f = Use-NbProfile 'old-tweaks'
    $r = Get-NbTestResult $f 'ethernet-link-speed'
    Assert-Equal 'Advice' $r.Status
    Assert-True (($r.Details -join ' ') -match 'cable')
    $f = Use-NbProfile 'static-isp-dns'
    Assert-Equal 'Ok' (Get-NbTestResult $f 'ethernet-link-speed').Status
    $f = Use-NbProfile 'slow-router-dns'
    Assert-Equal 'NotApplicable' (Get-NbTestResult $f 'ethernet-link-speed').Status
}

It 'a 100 Mbit/s port on an unknown adapter is flagged only after a fast test' {
    $p = @{ Adapters = @(New-NbFakeAdapter @{ Alias = 'Ethernet'; Kind = 'Ethernet'; Description = 'Example USB LAN'; LinkMbps = 100 }) }
    $f = Use-NbProfile 'fast-already' $p
    Assert-Equal 'Ok' (Get-NbTestResult $f 'ethernet-link-speed').Status
    Add-NbTest ([pscustomobject]@{ Time = (Get-Date).ToString('s'); DownMbps = 93.5; IdleMs = 12; LoadedMs = 20 })
    $f = Use-NbProfile 'fast-already' $p
    Assert-Equal 'Advice' (Get-NbTestResult $f 'ethernet-link-speed').Status
}

It 'bufferbloat is graded from the last test' {
    $f = Use-NbProfile 'fast-already'
    Assert-Equal 'NotApplicable' (Get-NbTestResult $f 'bufferbloat').Status
    Add-NbTest ([pscustomobject]@{ Time = (Get-Date).AddDays(-40).ToString('s'); DownMbps = 300; IdleMs = 15; LoadedMs = 300 })
    $f = Use-NbProfile 'fast-already'
    Assert-Equal 'NotApplicable' (Get-NbTestResult $f 'bufferbloat').Status 'A test over a month old is too old'
    Add-NbTest ([pscustomobject]@{ Time = (Get-Date).ToString('s'); DownMbps = 300; IdleMs = 15; LoadedMs = 180 })
    $f = Use-NbProfile 'fast-already'
    $r = Get-NbTestResult $f 'bufferbloat'
    Assert-Equal 'Advice' $r.Status
    Assert-True ($r.Summary -match '\+165 ms') $r.Summary
    Add-NbTest ([pscustomobject]@{ Time = (Get-Date).ToString('s'); DownMbps = 300; IdleMs = 15; LoadedMs = 25 })
    $f = Use-NbProfile 'fast-already'
    Assert-Equal 'Ok' (Get-NbTestResult $f 'bufferbloat').Status
}

It 'a healthy PC gets nothing Recommended' {
    $f = Use-NbProfile 'fast-already'
    $rec = @(Invoke-NbChecks -Facts $f | Where-Object { $_.Result.Status -eq 'Recommended' -or $_.Result.Status -eq 'Error' })
    Assert-Equal 0 $rec.Count (($rec | ForEach-Object { $_.Check.Id + ': ' + $_.Result.Summary }) -join '; ')
}

It 'fix -Yes applies Recommended only; -IncludeOptional adds the optional ones' {
    $f = Use-NbProfile 'old-tweaks'
    $plan = @(Get-NbAutoSelection -Results @(Invoke-NbChecks -Facts $f))
    Assert-Equal 'tcp-autotuning' (($plan | ForEach-Object { $_.Entry.Check.Id }) -join ',')
    $plan = @(Get-NbAutoSelection -Results @(Invoke-NbChecks -Facts $f) -IncludeOptional)
    Assert-Equal 'adapter-power-saving,delivery-optimization,tcp-autotuning' ((@($plan | ForEach-Object { $_.Entry.Check.Id }) | Sort-Object) -join ',')
}

It 'applying everything and undoing everything leaves the PC as it was' {
    $f = Use-NbProfile 'old-tweaks' @{ Latency = (Get-NbProfile 'slow-router-dns').Latency }
    $before = Get-NbFakeState
    $plan = @(Get-NbAutoSelection -Results @(Invoke-NbChecks -Facts $f) -IncludeOptional)
    Assert-Equal 4 $plan.Count
    [void](Invoke-NbApplyPlan -Facts $f -Plan $plan 6>$null)
    Assert-True ($before -ne (Get-NbFakeState)) 'Something should have changed'
    Assert-Equal 4 @(Get-NbOpenJournalEntries).Count
    [void](Invoke-NbUndoCommand -All 6>$null)
    Assert-Equal $before (Get-NbFakeState)
    Assert-Equal 0 @(Get-NbOpenJournalEntries).Count
}

It 'a check that crashes is reported, not fatal' {
    Register-NbCheck @{ Id = 'zz-broken'; Name = 'Broken'; Impact = 'Small'; Kind = 'Advice'; Why = 'test'; Test = { throw 'boom' } }
    try {
        $f = Use-NbProfile 'fast-already'
        $r = @(Invoke-NbChecks -Facts $f | Where-Object { $_.Check.Id -eq 'zz-broken' })[0]
        Assert-Equal 'Error' $r.Result.Status
    } finally { $script:NbChecks.Remove('zz-broken') }
}

It 'the speed test saves results and compares with the first one' {
    $f = Use-NbProfile 'fast-already'
    $t1 = Invoke-NbSpeedTest -Label 'before' -Facts $f
    Add-NbTest $t1
    $script:Fake.Ping.Mbps = 450; $script:Fake.Ping.Loaded = 140
    $t2 = Invoke-NbSpeedTest -Label 'after' -Facts $f
    Assert-Equal 300 $t1.DownMbps
    Assert-Equal 450 $t2.DownMbps
    Assert-True ($null -ne $t1.DnsMs) 'DNS lookup time should be measured'
    Assert-Equal '192.168.1.1' $t1.DnsServer
    $earlier = @(Read-NbTests)
    Add-NbTest $t2
    Assert-Equal 2 @(Read-NbTests).Count
    Show-NbTest -Test $t2 -Earlier $earlier 6>$null
    Show-NbHistory 6>$null
    Assert-Equal 'Bad' (Get-NbBufferbloat $t2).Grade
}

It 'a blocked download test still saves the other measurements' {
    $f = Use-NbProfile 'fast-already'
    $script:Fake.Ping.Mbps = 'throw'
    function Invoke-NbLoadTest { param([string]$PingTarget, [int]$Seconds); throw 'no route to speed test' }
    try {
        $t = Invoke-NbSpeedTest -Facts $f
        Assert-Equal $null $t.DownMbps
        Assert-True ($null -ne $t.IdleMs) 'Pings should still be measured'
        Assert-True ($t.Note -match 'no route') $t.Note
        Show-NbTest -Test $t 6>$null
    } finally { Remove-Item Function:\Invoke-NbLoadTest; . (Join-Path $PSScriptRoot 'FakePlatform.ps1') }
}

It 'choosing a DNS service takes exactly one' {
    $f = Use-NbProfile 'slow-router-dns'
    $entry = @(Invoke-NbChecks -Facts $f -Only @('fastest-dns'))[0]
    function Read-Host { param([string]$Prompt); return '3,1' }
    $pick = @(Read-NbItemChoice -Entry $entry 6>$null)
    Assert-Equal 1 $pick.Count
    Assert-Equal 'Quad9' $pick[0].Key
    function Read-Host { param([string]$Prompt); return '' }
    $pick = @(Read-NbItemChoice -Entry $entry 6>$null)
    Assert-Equal 'Cloudflare' (($pick | ForEach-Object { $_.Key }) -join ',')
}
