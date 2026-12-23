# AMD Radeon TDR Hotfix

### (afterburner-clock-cap)

A small, no-install Windows hotfix for **AMD Radeon RX 7000-series** cards (especially the **RX 7900 XTX**) that crash, black-screen, or throw "driver timeout / TDR" errors when the GPU boosts past a stable clock.

It keeps an **MSI Afterburner clock cap** applied — at every logon, and automatically again after any GPU hang / driver reset.

---

## The problem

- Adrenalin's default **Max Frequency** on many RX 7000 cards is around **2.9–3.0 GHz** (e.g. 2970 MHz on an ASUS TUF RX 7900 XTX OC).
- Some cards' dies can't hold that. Games hang: the screen freezes, goes black, recovers after ~2 minutes with windows drawn black/white, and the game is dead. In the logs you'll typically see:
  - WER `LiveKernelEvent 141` ("video hardware error") / `117` reports
  - WHEA PCIe AER completion-timeout errors on the GPU root port
  - `0x133 DPC_WATCHDOG_VIOLATION` bugchecks or hard resets in bad cases
- **Lowering Max Frequency in Adrenalin (e.g. to 2700 MHz) usually fixes it.** But:
  - after any GPU reset, the AMD driver (safety behaviour) wipes all custom clock/voltage tuning back to defaults;
  - Adrenalin's custom tuning is also known to reset itself after crashes and driver updates.

  So the cap silently disappears, the card runs uncapped again, and the crashes come back.

## What this hotfix does

Installs two Windows **Scheduled Tasks** and a tiny re-apply script:

| Task | Trigger | Action |
|---|---|---|
| `MSIAfterburner` | **At logon** | Runs `MSIAfterburner.exe /s` — Afterburner starts silently and applies its `[Startup]` profile (your capped profile). |
| `MSIAfterburnerReapply` | **Event log**: GPU-hang events — `Microsoft-Windows-WerKernel/Operational` 1001/1002 (watchdog live dumps) and `System` → `Display` 4101 (TDR) | After 10 s: stops and restarts Afterburner, which re-applies the `[Startup]` cap. Has a 60-second debounce. |

The installer copies your chosen Afterburner profile (default slot **3**) into the `[Startup]` section of the Afterburner GPU config, so Afterburner always starts up with the capped profile — no clicking, no per-game profiles.

## Requirements

- Windows 10/11, PowerShell 5.1
- AMD Radeon GPU with Adrenalin driver
- **MSI Afterburner** installed (default `C:\Program Files (x86)\MSI Afterburner`)
- A saved Afterburner **profile with your stable clock cap** (default slot **3**)

## Setup

### 1. Find your stable cap

In Adrenalin: **Performance → Tuning → GPU → Custom → Max Frequency**. Lower it until games stop crashing
(common values for an unstable RX 7900 XTX: 2500–2700 MHz). Test it for a full session.

### 2. Mirror the cap in Afterburner

MSI Afterburner is the tool that actually holds the cap (Adrenalin's own setting is the one that gets wiped).

1. In Afterburner, set the same maximum clock / curve you settled on.
2. Save it to profile slot **3** (the numbered profile buttons).
3. Leave Afterburner running (the installer will start it).

### 3. Run the installer

- **Easiest:** double-click `install.cmd` (it asks for Administrator and runs everything), **or**
- In an Administrator PowerShell:
  ```
  .\Install-ClockCap.ps1 -ProfileSlot 3
  ```

The installer will:
- back up the Afterburner profile config to `%ProgramData%\AfterburnerCap\backup\`
- copy `[Profile3]` into `[Startup]` in each AMD GPU config file (`VEN_1002*.cfg`)
- copy `reapply.ps1` to `%ProgramData%\AfterburnerCap\`
- (re)create the two scheduled tasks
- start Afterburner now so the cap takes effect

### 4. Turn Adrenalin's own tuning off

In Adrenalin set **Tuning Control → Default** (nothing Custom). Afterburner is now the only clock-setter — you don't want Adrenalin's reset-to-Default (~2970 MHz) fighting it.

## Verify

```powershell
Get-ScheduledTask -TaskName 'MSIAfterburner','MSIAfterburnerReapply' | Select-Object TaskName, State
```

After a GPU hang, check `C:\ProgramData\AfterburnerCap\reapply.log`.

## Uninstall

Run `Uninstall-ClockCap.ps1` as Administrator (or double-click `uninstall.cmd`):

- removes both scheduled tasks
- restores the backed-up Afterburner profile configs
- deletes `%ProgramData%\AfterburnerCap`

## Parameters

```powershell
.\Install-ClockCap.ps1 [-ProfileSlot <1-5>] [-AfterburnerDir <path>] [-SkipApply]
```

- `-ProfileSlot` — which Afterburner profile holds your cap (default `3`)
- `-AfterburnerDir` — only if Afterburner is installed somewhere non-default
- `-SkipApply` — don't start Afterburner at the end of install

## How it works

- **Afterburner `[Startup]`**: Afterburner stores per-GPU settings in `…\MSI Afterburner\Profiles\VEN_*….cfg`, one block per profile (`[Startup]`, `[Profile1…5]`, `[Defaults]`). The `[Startup]` block is what Afterburner applies when it launches. The installer simply copies your cap profile block over it.
- **Logon task** applies the cap every time you log in.
- **Event task** (`MSIAfterburnerReapply`) subscribes to the Windows event log for the events a GPU hang produces. When one fires it waits 10 s (to let the driver recover), stops Afterburner and starts it again — Afterburner re-reads `[Startup]` and re-applies the cap. The script has a 60-second debounce so several events from one hang don't restart Afterburner repeatedly.
- Nothing is flashed. No VBIOS or driver files are touched. Everything is Task Scheduler + Afterburner's own user profiles. Uninstall is clean.

## Caveats

- This is a **hotfix / workaround**, not a hardware cure. If your card still crashes at the cap, lower the cap (or RMA the card if it can't even hold its rated clocks).
- The re-apply fires on the Windows event, i.e. a few seconds **after** a hang has already happened and recovered. It restores the cap for the next session; it doesn't stop the hang that already happened.
- A hard crash / BSOD is handled by the logon task on the next login.
- If you uninstall Afterburner, the cap is gone (remove the tasks with `Uninstall-ClockCap.ps1`).
- Other tuning tools (Adrenalin custom tuning, Afterburner "start with windows", GPU Tweak, etc.) can conflict — keep a single clock-setter.
- Use at your own risk; no warranty (MIT).
- Tested on: ASUS TUF RX 7900 XTX OC (`1002:744C` / `1043:0506`), Windows 11, Adrenalin 26.12.1, MSI Afterburner 4.6.6.

## License

MIT — see [LICENSE](LICENSE).
