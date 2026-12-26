# Contributing to net-boost

The goal: **only change what measurably makes the connection faster, explain the cost, and make every change undoable.** A tweak without proof does not go in, however popular it is (see "Tweaks net-boost does not do" in the README).

## How the code is laid out

```
netboost.ps1         entry point: menu and commands (test, scan, fix, undo, history)
src/Platform.ps1     everything that touches Windows or the network
src/Dns.ps1          DNS packets: build a query, read an answer (plain .NET)
src/Measure.ps1      the DNS benchmark, the "clearly faster" rule, when to leave DNS alone
src/History.ps1      speed tests and their saved history
src/Scan.ps1         gathers the facts the checks look at
src/Core.ps1         check registry, undo journal, engine
src/Ui.ps1           output and choosing
checks/*.ps1         one file per check
tests/               runner, fake Windows, made-up networks, tests
```

Checks never call Windows directly; they call functions from `src/Platform.ps1`, which the tests replace with `tests/FakePlatform.ps1`. A lint test enforces this.

## Adding a check

1. Add `checks/your-check.ps1` with `Register-NbCheck @{ Id; Name; Impact; Why; Tradeoff; Test; Apply; Undo }`.
2. `Test` returns `New-NbResult -Status Recommended|Optional|Advice|Ok|NotApplicable`. Use Recommended only when the gain is measured or certain.
3. `Apply` returns what `Undo` needs to put things back exactly (it is saved as JSON).
4. Add what it reads to `src/Platform.ps1`, a fake to `tests/FakePlatform.ps1`, and a test that applies, undoes and compares the state.

## Running the tests

```bash
pwsh -File tests/Run-Tests.ps1
pwsh -File tests/Run-Tests.ps1 -Filter dns
```

```powershell
powershell -ExecutionPolicy Bypass -File tests\Run-Tests.ps1    # Windows PowerShell 5.1
```

## Style

- Windows PowerShell 5.1 compatible and plain ASCII; the lint tests check this.
- Plain words for anything the user reads. Say what they give up.
- Made-up data only in tests: private addresses or the example ranges (192.0.2.x, 198.51.100.x, 203.0.113.x, 2001:db8::).

Ideas to start with are in [docs/GOOD_FIRST_ISSUES.md](docs/GOOD_FIRST_ISSUES.md).
