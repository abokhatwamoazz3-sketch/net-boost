# Changelog

## 0.1.0 (2026-12-26)

- First version.
- Commands: `test`, `scan`, `fix`, `undo`, `history`, and a menu.
- Checks: `fastest-dns`, `tcp-autotuning`, `delivery-optimization`, `adapter-power-saving`, `ethernet-link-speed`, `bufferbloat`.
- Own DNS packet code for the benchmark (no extra tools), with IPv6 support.
- Safety: DNS is never changed on VPNs, domain PCs, work networks, filtering DNS or local DNS servers such as Pi-hole.
