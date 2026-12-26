# ethernet-link-speed: a gigabit port stuck at 100 Mbit/s, usually the cable.

Register-NbCheck @{
    Id = 'ethernet-link-speed'
    Name = 'Wired connection running at full speed'
    Impact = 'Big'
    Kind = 'Advice'
    Why = 'A gigabit port that connects at only 100 Mbit/s caps every download near 94 Mbit/s. The usual cause is a cable with only four working wires (old, cheap or damaged), or a bent plug.'
    Test = {
        param($f)
        $wired = @($f.Adapters | Where-Object { $_.Kind -eq 'Ethernet' -and -not $_.Virtual -and $_.LinkMbps -gt 0 })
        if ($wired.Count -eq 0) { return New-NbResult -Status NotApplicable -Summary 'No wired connection is in use.' }
        $last = @($f.Tests | Select-Object -Last 1)
        $slow = @()
        foreach ($w in $wired) {
            if ($w.LinkMbps -gt 100) { continue }
            $gigabitPort = $w.Description -match 'Gigabit|GbE|2\.5\s?G|2\.5 ?Gb|5 ?GbE|10 ?GbE|I2[12]\d-V|Killer E[2-3]\d{3}'
            $planFaster = $last.Count -and [double]$last[0].DownMbps -ge 80
            if ($gigabitPort -or $planFaster) { $slow += $w }
        }
        if ($slow.Count -eq 0) {
            $w = $wired[0]
            return New-NbResult -Status Ok -Summary ('{0} is connected at {1} Mbit/s.' -f $w.Alias, $w.LinkMbps)
        }
        $w = $slow[0]
        return New-NbResult -Status Advice -Summary ('{0} is connected at only {1} Mbit/s, but the port can do more. Downloads cannot go faster than that.' -f $w.Alias, $w.LinkMbps) -Details @(
            'To do: try another network cable, marked Cat 5e or Cat 6, and push both plugs in until they click.',
            'To do: if that does not help, try another port on the router.',
            'Then run "test" again: the download speed should rise above 100 Mbit/s if your plan is faster.'
        )
    }
}
