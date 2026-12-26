# net-boost

**Make your internet faster on this PC, with changes that are measured, explained and undoable.**

Most "speed up your internet" tools flip a list of registry tweaks and hope. Some of those tweaks do nothing, and some make things slower. net-boost measures first, changes only what the numbers show is worth changing, tells you what each change costs, and keeps an undo journal.

- **Fastest DNS, measured from your PC.** It sends real DNS lookups to the servers you use now and to Cloudflare, Google, Quad9 and OpenDNS, with popular names and made-up names (so caching cannot hide a slow server), and switches only when another server is clearly faster.
- **Undoes old "speed-up" damage.** TCP auto-tuning turned off by an old guide caps every download.
- **Finds the problems no PC setting can fix, and says who can.** A gigabit port stuck at 100 Mbit/s (the cable), and bufferbloat (the router).
- **Before and after.** `test` saves speed, delay, delay under load and DNS time, and compares every new test with your first.

Windows 10 and 11. Windows PowerShell 5.1, which every Windows has. Nothing to install.

## Quick start

1. Download the folder and double-click `Start.bat` (Windows asks for administrator rights, needed to change network settings).
2. Pick **1. Test** to save a "before".
3. Pick **2. Scan** to see what could be faster. Nothing changes.
4. Pick **3. Fix** and choose. Then **1. Test** again.

Or from PowerShell:

```powershell
.\netboost.ps1 test -Label before
.\netboost.ps1 scan              # measures and explains, changes nothing
.\netboost.ps1 fix               # choose what to change
.\netboost.ps1 fix -Yes          # apply everything marked Recommended
.\netboost.ps1 fix -Yes -IncludeOptional
.\netboost.ps1 fix -Only fastest-dns
.\netboost.ps1 test -Label after
.\netboost.ps1 undo              # choose changes to put back
.\netboost.ps1 undo -All
.\netboost.ps1 history
```

## What a scan looks like

This is the program's own output for one of the test networks in `tests/Profiles.ps1` (a router that forwards DNS to a slow provider):

```
net-boost 0.1.0
  Wi-Fi (Example Wireless AX200), link 866 Mbit/s
    DNS: Your router 192.168.1.1

 1. [RECOMMENDED] Use the fastest DNS server for your connection
      Switch DNS to Cloudflare: Cloudflare answers in 14 ms, your current DNS in 62 ms (77%
      faster).
      - Cloudflare: 14 ms (popular sites 13 ms, new names 34 ms)
      - Google: 20 ms (popular sites 19 ms, new names 40 ms)
      - Quad9: 27 ms (popular sites 26 ms, new names 47 ms)
      - OpenDNS: 32 ms (popular sites 31 ms, new names 52 ms)
      - Your router 192.168.1.1: 62 ms (popular sites 61 ms, new names 82 ms) <- in use now
      Why: Every new website, and every new server a page or game talks to, starts with a
      DNS lookup. A slow or unreliable DNS server adds that delay before anything loads. The
      fastest server depends on where you are, so this measures instead of guessing.
      You give up: Lookups go to the chosen company instead of your internet provider. Names
      that only your router knows (rare at home) stop working until you undo.
      Choices (you pick one when fixing; * = suggested):
        * Cloudflare  (14 ms)
          Google  (20 ms)
          Quad9  (27 ms)
          OpenDNS  (32 ms)

    [OK] Let downloads use your full speed (TCP auto-tuning)
      Auto-tuning is on (normal), the Windows default.
```

And `test` after fixing a PC whose old tweaks had turned auto-tuning off (same test network; your numbers will differ):

```
                                    now    first test
  Download                 412.7 Mbit/s   93.4 Mbit/s
  Delay to router                  4 ms          4 ms
  Delay to internet               16 ms         16 ms
  Delay while downloading       25.5 ms      191.5 ms
  Jitter                         1.3 ms        1.3 ms
  Lost pings                        0 %           0 %
  New DNS lookup                  32 ms         32 ms

  Speeds change during the day. Compare tests taken at a similar time.
```

## The checks

| Check | Kind | What it does |
| --- | --- | --- |
| `fastest-dns` | Change, undoable | Benchmarks your DNS against Cloudflare, Google, Quad9 and OpenDNS (IPv6 too when you have it). Recommends a switch only when the winner is at least **20% and 10 ms** faster, or when your current DNS fails 20% or more of lookups. Undo restores the exact previous list, or "automatic (DHCP)". |
| `tcp-autotuning` | Change, undoable | Sets TCP receive window auto-tuning back to `normal` when it is disabled or restricted. |
| `delivery-optimization` | Change, undoable, optional | Stops uploading Windows updates to PCs on the internet (keeps sharing on your own network), using Microsoft's `Set-DODownloadMode`. |
| `adapter-power-saving` | Change, undoable, optional | Stops Windows turning off the Wi-Fi or Ethernet adapter to save power. |
| `ethernet-link-speed` | Advice | A gigabit port connected at 100 Mbit/s. Almost always the cable. |
| `bufferbloat` | Advice | Compares delay when idle and while downloading (from your last `test`). If it jumps, the router's queue management (SQM / QoS) fixes it; no PC setting can. |

### When net-boost leaves DNS alone

It never changes DNS, and says why, when:

- a VPN is connected (VPNs set their own DNS on purpose);
- the PC is joined to a work or school domain, or the network names itself with a work-style name (home router names such as `lan`, `home`, `fritz.box` or `hsd1.ca.comcast.net` are fine);
- you use a filtering DNS (Cloudflare for Families, OpenDNS FamilyShield, CleanBrowsing, AdGuard DNS, NextDNS, Control D): switching would turn the filtering off;
- your DNS is another device on your network, such as Pi-hole or AdGuard Home, or a program on this PC.

Browsers with "secure DNS" turned on use their own DNS for web pages; the Windows setting still covers every other app.

## Tweaks net-boost does not do, on purpose

Many speed-up guides and tools apply these. They do not make a home internet connection faster, and some make it slower.

- **"Free the 20% of bandwidth Windows reserves for QoS."** Windows does not hold back bandwidth. The QoS Packet Scheduler limit only applies when a program asks for priority bandwidth; otherwise every program shares 100% (Microsoft said so when this myth started with Windows XP).
- **Turning TCP auto-tuning off.** This caps each connection's window at 64 KB, which limits a download to about 5 Mbit/s per connection at 100 ms delay. net-boost turns it back on.
- **TcpAckFrequency and TCPNoDelay.** They change how small packets and their acknowledgements are sent. Some old games that send tiny packets feel snappier; downloads and web browsing do not get faster.
- **TCP Chimney Offload.** Microsoft deprecated it, and current network drivers do not use it, so turning it on or off changes nothing.
- **Turning off Receive Side Scaling (RSS).** RSS spreads network work across CPU cores. Turning it off puts it all on one core, which gains nothing and can slow fast connections.
- **"Flush DNS to speed up the internet."** Clearing the DNS cache helps when one name points to an old address. Otherwise it makes the next visits slower, because every name must be looked up again. (net-boost clears it once after switching DNS, so the new server is used straight away.)
- **IRPStackSize.** It is a setting for Windows file sharing, not for internet speed.

If you know a tweak with real, measured gains, open an issue with the numbers.

## Is it safe?

- Every change goes into an undo journal in `%LOCALAPPDATA%\NetBoost`. `undo` lists them and puts back exactly what was there.
- Settings set by your organization's policy are left alone.
- Nothing is uploaded anywhere. The speed test downloads from Cloudflare's public speed test (`speed.cloudflare.com`) and pings `1.1.1.1` and your router. The DNS test asks the four public DNS services and your current DNS for popular names and for made-up names under google.com, amazon.com, microsoft.com and wikipedia.org.
- Each run writes a log to `%LOCALAPPDATA%\NetBoost\logs`.

## Running the tests

```bash
pwsh -File tests/Run-Tests.ps1          # any OS with PowerShell 7
pwsh -File tests/Try-LiveDns.ps1        # sends real DNS queries (needs the internet)
```

The tests run every check against made-up networks (fast and slow DNS, VPNs, Pi-hole, filtering DNS, work networks, IPv6, an old-tweaks PC). They apply each fix, undo it, and compare the whole state with the start. The DNS packet code is tested byte for byte.

## License

MIT. See [LICENSE](LICENSE).
