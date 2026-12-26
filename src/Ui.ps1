# Ui.ps1
# Everything that prints or asks. Kept apart from Core so the engine can be tested.

function Write-NbLine { param([string]$Text = '', [string]$Color = 'Gray'); Write-Host $Text -ForegroundColor $Color }

function Write-NbWrapped {
    param([string]$Text, [string]$Indent = '      ', [string]$Color = 'Gray', [int]$Width = 92)
    $line = $Indent
    foreach ($w in ($Text -split '\s+')) {
        if ($line.Length + $w.Length + 1 -gt $Width -and $line.Trim()) { Write-NbLine $line $Color; $line = $Indent }
        if ($line.Trim()) { $line += ' ' }
        $line += $w
    }
    if ($line.Trim()) { Write-NbLine $line $Color }
}

function Get-NbStatusColor {
    param([string]$Status)
    switch ($Status) { 'Problem' { 'Red' } 'Recommended' { 'Yellow' } 'Optional' { 'Cyan' } 'Advice' { 'Magenta' } 'Ok' { 'Green' } 'Error' { 'Red' } default { 'DarkGray' } }
}

function Show-NbFacts {
    param([Parameter(Mandatory)]$Facts)
    Write-NbLine ''
    Write-NbLine ("net-boost {0}" -f $script:NbVersion) Cyan
    foreach ($a in $Facts.Active) {
        $speed = ''
        if ($a.LinkMbps -gt 0) { $speed = (', link {0} Mbit/s' -f $a.LinkMbps) }
        Write-NbLine ("  {0} ({1}){2}" -f $a.Alias, $a.Description, $speed)
        $dns = @($a.DnsV4 | ForEach-Object { (Get-NbResolverLabel -Address $_ -Gateway $Facts.Gateway) + ' ' + $_ })
        if ($dns.Count) { Write-NbLine ("    DNS: {0}" -f ($dns -join ', ')) DarkGray }
    }
    if ($Facts.Active.Count -eq 0) { Write-NbLine '  No network connection found.' Yellow }
    if (-not $Facts.IsAdmin) { Write-NbLine '  Not running as administrator: fixes need it.' Yellow }
}

function Show-NbTest {
    param([Parameter(Mandatory)]$Test, [object[]]$Earlier = @())
    $rows = @(
        @{ Name = 'Download'; Key = 'DownMbps'; Unit = 'Mbit/s'; Higher = $true }
        @{ Name = 'Delay to router'; Key = 'RouterMs'; Unit = 'ms'; Higher = $false }
        @{ Name = 'Delay to internet'; Key = 'IdleMs'; Unit = 'ms'; Higher = $false }
        @{ Name = 'Delay while downloading'; Key = 'LoadedMs'; Unit = 'ms'; Higher = $false }
        @{ Name = 'Jitter'; Key = 'JitterMs'; Unit = 'ms'; Higher = $false }
        @{ Name = 'Lost pings'; Key = 'LossPercent'; Unit = '%'; Higher = $false }
        @{ Name = 'New DNS lookup'; Key = 'DnsMs'; Unit = 'ms'; Higher = $false }
    )
    $first = $null
    if (@($Earlier).Count) { $first = @($Earlier)[0] }
    Write-NbLine ''
    $head = '  {0,-25}{1,12}' -f '', 'now'
    if ($first) { $head += ('{0,14}' -f 'first test') }
    Write-NbLine $head DarkGray
    foreach ($r in $rows) {
        $v = $Test.($r.Key)
        $text = 'n/a'
        if ($null -ne $v) { $text = ('{0} {1}' -f $v, $r.Unit) }
        $line = '  {0,-25}{1,12}' -f $r.Name, $text
        $color = 'Gray'
        if ($first -and $null -ne $first.($r.Key) -and $null -ne $v) {
            $old = [double]$first.($r.Key)
            $line += ('{0,14}' -f ('{0} {1}' -f $old, $r.Unit))
            $better = ([double]$v -gt $old)
            if (-not $r.Higher) { $better = ([double]$v -lt $old) }
            $big = [math]::Abs([double]$v - $old) -ge [math]::Max(1, 0.1 * [math]::Abs($old))
            if ($big) { if ($better) { $color = 'Green' } else { $color = 'Yellow' } }
        }
        Write-NbLine $line $color
    }
    if ($Test.Note) { Write-NbLine ''; Write-NbWrapped $Test.Note '  ' 'Yellow' }
    $b = Get-NbBufferbloat $Test
    if ($b -and $b.Grade -ne 'Good') { Write-NbLine ''; Write-NbLine ("  The delay rises {0} ms while downloading. Run ""scan"" for what to do." -f $b.ExtraMs) Yellow }
    if ($first) { Write-NbLine ''; Write-NbLine ("  First test: {0}" -f (ConvertFrom-NbJournalTime $first.Time).ToString('yyyy-MM-dd HH:mm')) DarkGray }
    Write-NbLine '  Speeds change during the day. Compare tests taken at a similar time.' DarkGray
}

function Show-NbHistory {
    $all = @(Read-NbTests)
    if ($all.Count -eq 0) { Write-NbLine 'No tests yet. Run: test' ; return }
    Write-NbLine ''
    Write-NbLine ('  {0,-17}{1,12}{2,12}{3,14}{4,10}  {5}' -f 'When', 'Download', 'Delay', 'Busy delay', 'DNS', 'Label') DarkGray
    foreach ($t in $all) {
        Write-NbLine ('  {0,-17}{1,12}{2,12}{3,14}{4,10}  {5}' -f (ConvertFrom-NbJournalTime $t.Time).ToString('yyyy-MM-dd HH:mm'), ('{0} Mb/s' -f $t.DownMbps), ('{0} ms' -f $t.IdleMs), ('{0} ms' -f $t.LoadedMs), ('{0} ms' -f $t.DnsMs), $t.Label)
    }
}

function Show-NbScan {
    param([Parameter(Mandatory)][object[]]$Results)
    $n = 0
    $numbered = @()
    foreach ($r in $Results) {
        $s = $r.Result.Status
        if ($s -eq 'NotApplicable') { continue }
        Write-NbLine ''
        $tag = $s.ToUpper()
        if ($s -eq 'Problem') { $tag = 'FOUND' }
        if ($s -eq 'Recommended' -or $s -eq 'Optional') {
            $n++
            $numbered += $r
            Write-NbLine ("{0,2}. [{1}] {2}" -f $n, $tag, $r.Check.Name) (Get-NbStatusColor $s)
        } else {
            Write-NbLine ("    [{0}] {1}" -f $tag, $r.Check.Name) (Get-NbStatusColor $s)
        }
        Write-NbWrapped $r.Result.Summary
        foreach ($d in $r.Result.Details) {
            $c = 'DarkGray'
            if ($d -like 'To do:*') { $c = 'Gray' }
            Write-NbWrapped ('- ' + $d) '      ' $c
        }
        if ($s -eq 'Recommended' -or $s -eq 'Optional') {
            Write-NbWrapped ('Why: ' + $r.Check.Why) '      ' 'DarkGray'
            if ($r.Check.Tradeoff) { Write-NbWrapped ('You give up: ' + $r.Check.Tradeoff) '      ' 'DarkGray' }
            if ($r.Check.PickOne -and $r.Result.Items.Count -gt 1) { Write-NbLine '      Choices (you pick one when fixing; * = suggested):' DarkGray }
            foreach ($i in $r.Result.Items) {
                $mark = ' '
                if ($i.Suggested) { $mark = '*' }
                $extra = ''
                if ($i.Detail) { $extra = '  (' + $i.Detail + ')' }
                Write-NbLine ("        {0} {1}{2}" -f $mark, $i.Label, $extra) DarkGray
            }
        }
    }
    $na = @($Results | Where-Object { $_.Result.Status -eq 'NotApplicable' }).Count
    if ($na) { Write-NbLine ''; Write-NbLine ("    {0} check(s) do not apply to this PC." -f $na) DarkGray }
    return $numbered
}

function ConvertFrom-NbNumberList {
    # "1,3 5-7" -> 1,3,5,6,7
    param([string]$Text, [int]$Max)
    $out = @()
    foreach ($part in ($Text -split '[,\s]+')) {
        if ($part -match '^(\d+)-(\d+)$') { $a = [int]$Matches[1]; $b = [int]$Matches[2]; for ($i = $a; $i -le $b; $i++) { $out += $i } }
        elseif ($part -match '^\d+$') { $out += [int]$part }
    }
    return @($out | Where-Object { $_ -ge 1 -and $_ -le $Max } | Select-Object -Unique)
}

function Get-NbAutoSelection {
    # What "fix -Yes" applies: Recommended changes (plus Optional with
    # -IncludeOptional), each with its suggested items.
    param([Parameter(Mandatory)][object[]]$Results, [switch]$IncludeOptional, [string[]]$Only)
    $out = @()
    foreach ($r in $Results) {
        if ($r.Check.Kind -eq 'Advice') { continue }
        if ($r.Check.AskFirst -and -not ($Only -and $Only -contains $r.Check.Id)) { continue }
        $ok = $r.Result.Status -eq 'Recommended' -or ($IncludeOptional -and $r.Result.Status -eq 'Optional')
        if (-not $ok) { continue }
        $items = @($r.Result.Items | Where-Object { $_.Suggested })
        if ($r.Result.Items.Count -gt 0 -and $items.Count -eq 0) { continue }
        $out += [pscustomobject]@{ Entry = $r; Items = $items }
    }
    return $out
}

function Read-NbItemChoice {
    param([Parameter(Mandatory)]$Entry)
    $items = @($Entry.Result.Items)
    if ($items.Count -eq 0) { return @() }
    Write-NbLine ("  {0}:" -f $Entry.Check.Name) Cyan
    for ($i = 0; $i -lt $items.Count; $i++) {
        $mark = ' '
        if ($items[$i].Suggested) { $mark = '*' }
        $extra = ''
        if ($items[$i].Detail) { $extra = '  (' + $items[$i].Detail + ')' }
        Write-NbLine ("    {0,2}. {1} {2}{3}" -f ($i + 1), $mark, $items[$i].Label, $extra)
    }
    if ($Entry.Check.PickOne) {
        $a = Read-Host '  Which one? Enter for the one marked *, or its number, N for none'
        if (-not $a.Trim()) { return @($items | Where-Object { $_.Suggested } | Select-Object -First 1) }
        if ($a -match '^\s*[nN]') { return @() }
        $n = @(ConvertFrom-NbNumberList -Text $a -Max $items.Count)
        if ($n.Count -eq 0) { return @() }
        return @($items[$n[0] - 1])
    }
    $a = Read-Host '  Which ones? Enter for the ones marked *, numbers like 1,3, A for all, N for none'
    if (-not $a.Trim()) { return @($items | Where-Object { $_.Suggested }) }
    if ($a -match '^\s*[aA]') { return $items }
    if ($a -match '^\s*[nN]') { return @() }
    return @(ConvertFrom-NbNumberList -Text $a -Max $items.Count | ForEach-Object { $items[$_ - 1] })
}

function Invoke-NbApplyPlan {
    param([Parameter(Mandatory)]$Facts, [Parameter(Mandatory)][object[]]$Plan)
    $applied = 0
    $adapterTouched = $false
    foreach ($p in $Plan) {
        $c = $p.Entry.Check
        if ($p.Entry.Result.Items.Count -gt 0 -and @($p.Items).Count -eq 0) { continue }
        try {
            $entry = Invoke-NbApply -Check $c -Facts $Facts -Selected @($p.Items)
            if ($entry) { $applied++; Write-NbLine ("  done   {0}" -f $c.Name) Green; if ($c.ResetsAdapter) { $adapterTouched = $true } }
            else { Write-NbLine ("  skip   {0} (nothing to change)" -f $c.Name) DarkGray }
        } catch {
            Write-NbLine ("  failed {0}: {1}" -f $c.Name, $_.Exception.Message) Red
        }
    }
    Write-NbLine ''
    if ($applied -gt 0) {
        if ($adapterTouched) { Write-NbLine 'The network adapter restarts when its power setting changes, so the connection drops for a few seconds.' DarkGray }
        Write-NbLine 'Run "test" again to see the difference. Every change can be undone with: undo' DarkGray
    }
    return $applied
}

function Invoke-NbFixCommand {
    param([Parameter(Mandatory)]$Facts, [switch]$Yes, [switch]$IncludeOptional, [string[]]$Only)
    $results = @(Invoke-NbChecks -Facts $Facts -Only $Only)
    if ($Yes) {
        $plan = @(Get-NbAutoSelection -Results $results -IncludeOptional:$IncludeOptional -Only $Only)
        if ($plan.Count -eq 0) { Write-NbLine 'Nothing recommended to change.' Green; return 0 }
        return Invoke-NbApplyPlan -Facts $Facts -Plan $plan
    }
    Show-NbFacts $Facts
    $numbered = @(Show-NbScan -Results $results)
    $changeable = @($numbered | Where-Object { $_.Check.Kind -ne 'Advice' })
    if ($changeable.Count -eq 0) { Write-NbLine ''; Write-NbLine 'Nothing to change in the settings. Any advice above is for you or your router.' Green; return 0 }
    Write-NbLine ''
    $a = Read-Host 'Which fixes? R = all Recommended, A = all, numbers like 1,3, Enter = none'
    $chosen = @()
    if ($a -match '^\s*[rR]') { $chosen = @($numbered | Where-Object { $_.Result.Status -eq 'Recommended' }) }
    elseif ($a -match '^\s*[aA]') { $chosen = $numbered }
    elseif ($a.Trim()) { $chosen = @(ConvertFrom-NbNumberList -Text $a -Max $numbered.Count | ForEach-Object { $numbered[$_ - 1] }) }
    $chosen = @($chosen | Where-Object { $_.Check.Kind -ne 'Advice' })
    if ($chosen.Count -eq 0) { Write-NbLine 'Nothing changed.'; return 0 }
    $plan = @()
    foreach ($c in $chosen) {
        $items = @()
        if ($c.Result.Items.Count -gt 0) { $items = @(Read-NbItemChoice -Entry $c) }
        $plan += [pscustomobject]@{ Entry = $c; Items = $items }
    }
    return Invoke-NbApplyPlan -Facts $Facts -Plan $plan
}

function Invoke-NbUndoCommand {
    param([switch]$All, [switch]$Yes)
    $open = @(Get-NbOpenJournalEntries)
    if ($open.Count -eq 0) { Write-NbLine 'There is nothing to undo.' Green; return 0 }
    $pick = $open
    if (-not $All) {
        for ($i = 0; $i -lt $open.Count; $i++) {
            Write-NbLine ("  {0,2}. {1}  ({2})" -f ($i + 1), $open[$i].Label, ((ConvertFrom-NbJournalTime $open[$i].Time).ToString('yyyy-MM-dd HH:mm')))
        }
        $a = Read-Host 'Undo which? A = all, numbers like 1,2, Enter = none'
        if ($a -match '^\s*[aA]') { $pick = $open }
        elseif ($a.Trim()) { $pick = @(ConvertFrom-NbNumberList -Text $a -Max $open.Count | ForEach-Object { $open[$_ - 1] }) }
        else { return 0 }
    }
    $n = 0
    foreach ($e in $pick) {
        try { Invoke-NbUndoEntry -Entry $e; $n++; Write-NbLine ("  undone {0}" -f $e.Label) Green }
        catch { Write-NbLine ("  failed {0}: {1}" -f $e.Label, $_.Exception.Message) Red }
    }
    return $n
}


