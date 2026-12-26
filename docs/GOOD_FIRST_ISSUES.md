# Good first issues

Each one is small and has a clear test.

1. **Upload speed in `test`.** Cloudflare's speed test also accepts uploads (`/__up`). Add upload Mbit/s and delay while uploading (upload bufferbloat is common on cable lines). Fake it in `tests/FakePlatform.ps1`.
2. **More DNS services.** Add a provider to `$script:NbProviders` in `src/Measure.ps1` (for example a regional public DNS service), with its documented addresses. Keep the "clearly faster" rule unchanged.
3. **More filtering DNS services.** Add known family-filter or ad-blocking DNS addresses to `$script:NbFilteringDns`, with a link to the service's own page, and a test.
4. **More home router names.** If your router hands out a DNS suffix that net-boost mistakes for a work network, add it to `$script:NbHomeSuffix` with a test.
5. **Show `test` results as a chart in `history`.** A simple text bar per test is enough.
6. **Read auto-tuning from netsh in any language.** The fallback in `Get-NbTcpAutoTuning` only understands English text. Find a language-independent way, or document which Windows builds need it.
7. **Explain the DNS winner per name.** Show which names were slow on the current server (some providers are fast for popular names but slow for new ones).
8. **A `-Json` switch for `scan` and `test`**, so people can paste results into issues or graphs.
