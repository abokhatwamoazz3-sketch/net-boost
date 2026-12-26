# tcp-autotuning: turns Windows' receive window auto-tuning back on when an
# old "speed tweak" or another tool turned it off.

$script:NbTcpLimited = @('disabled', 'highlyrestricted', 'restricted')

Register-NbCheck @{
    Id = 'tcp-autotuning'
    Name = 'Let downloads use your full speed (TCP auto-tuning)'
    Impact = 'Big'
    Why = 'Windows grows each connection''s receive window so fast or far-away downloads stay full. With auto-tuning disabled, a connection is capped at a 64 KB window: at 100 ms round trip that is about 5 Mbit/s per connection, whatever your plan. Old "speed-up" guides told people to turn it off.'
    Tradeoff = 'None for normal use. A very old router or firewall that mishandles window scaling is the rare reason it was turned off; undo puts it back.'
    Test = {
        param($f)
        $t = $f.Tcp
        if (-not $t -or -not $t.Level) { return New-NbResult -Status NotApplicable -Summary 'The auto-tuning setting could not be read.' }
        $level = ([string]$t.Level).ToLower()
        if ($t.FromPolicy) { return New-NbResult -Status Advice -Summary ('Auto-tuning is set to "{0}" by your organization''s policy, so it is left alone.' -f $t.Level) }
        if ($level -eq 'normal') { return New-NbResult -Status Ok -Summary 'Auto-tuning is on (normal), the Windows default.' }
        if ($script:NbTcpLimited -contains $level) { return New-NbResult -Status Recommended -Summary ('Auto-tuning is "{0}", which caps how fast one connection can download. Set it back to normal.' -f $t.Level) }
        return New-NbResult -Status Optional -Summary ('Auto-tuning is "{0}", which is not the default. Normal is the tested setting.' -f $t.Level)
    }
    Apply = {
        param($f, $selected)
        $prev = ([string]$f.Tcp.Level).ToLower()
        if ($prev -eq 'normal') { return $null }
        Set-NbTcpAutoTuning -Level 'normal'
        return [pscustomobject]@{ Previous = $prev }
    }
    Undo = {
        param($d)
        Set-NbTcpAutoTuning -Level ([string]$d.Previous)
    }
}
