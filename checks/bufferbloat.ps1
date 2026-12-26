# bufferbloat: does the delay jump when the line is busy? Only the router can fix it.

Register-NbCheck @{
    Id = 'bufferbloat'
    Name = 'Delay when the connection is busy (bufferbloat)'
    Impact = 'Big'
    Kind = 'Advice'
    Why = 'When one download or upload fills the line, the modem or router queues everything else behind it. Calls stutter and games lag even though the speed test looks fine. No Windows setting can fix this; the router''s Smart Queue (SQM) setting does.'
    Test = {
        param($f)
        $last = @($f.Tests | Where-Object { $null -ne $_.LoadedMs } | Select-Object -Last 1)
        if ($last.Count -eq 0) { return New-NbResult -Status NotApplicable -Summary 'Not measured yet. Run "test" to measure it.' }
        $t = $last[0]
        $age = ((Get-NbNow) - (ConvertFrom-NbJournalTime $t.Time)).TotalDays
        if ($age -gt 30) { return New-NbResult -Status NotApplicable -Summary 'The last test is over a month old. Run "test" again.' }
        $b = Get-NbBufferbloat $t
        $line = ('Delay to the internet: {0} ms when idle, {1} ms while downloading (+{2} ms).' -f $t.IdleMs, $t.LoadedMs, $b.ExtraMs)
        if ($b.Grade -eq 'Good') { return New-NbResult -Status Ok -Summary $line }
        $todo = @(
            'To do: in the router''s settings, turn on its queue management. Names vary: "SQM" or "Smart Queue" (OpenWrt, Ubiquiti), "Adaptive QoS" (ASUS), "Dynamic QoS" (Netgear), "Optimize for conferencing and gaming" (eero). If it asks for speeds, use about 90% of what "test" measured.',
            'To do: if the router has no such setting, a router with SQM in front of the provider''s modem fixes it.',
            'Then run "test" again and compare the delay while downloading.'
        )
        $head = 'The delay rises a lot when the line is busy. Calls and games suffer while anything downloads.'
        if ($b.Grade -eq 'Some') { $head = 'The delay rises somewhat when the line is busy.' }
        return New-NbResult -Status Advice -Summary ($head + ' ' + $line) -Details $todo
    }
}
