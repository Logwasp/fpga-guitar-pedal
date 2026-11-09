# Report Notes

Evidence for the final report on what the AI could and could not do. Add entries as they happen, with the date, module, and what happened. Failures are as useful as successes.

## Entry template

```markdown
- **YYYY-MM-DD, `<module>` (Stage N):** What happened. How many rounds it took. Who fixed it and how.
```

## Modules the AI completed with little help

- **2026-11-08, `top` (Stage 1):** LED test written with a parameterized blink divider and a synchronized btnC reset. The self-checking test bench passed on the first run and caught three deliberately injected bugs (off-by-one period, dead reset, miswired switch). Worked on the board on the first lab build (switch mirroring, ~1 Hz blink, reset) with no changes from Logan.
- **2026-11-08, `constraints/basys3.xdc` (Stage 1):** Pin assignments written from memory of Digilent's master XDC, not copied from the file. The pins used in Stage 1 (`sw[14:0]`, all 16 LEDs, btnC, and the clock) were correct on the board on the first build. `sw[15]` is not used yet, so its pin is untested.
- **2026-11-08, `scripts/create_project.tcl` and `scripts/build_stage.tcl` (Stage 1):** Neither could be run before the lab (no Vivado on the Mac). Both ran as written on the first try in Vivado 2026.1, and the build met timing with large margin (WNS +5.627 ns). The `.mcs` flash image from `build_stage.tcl` also programmed the flash on the first try, and the board loaded the design at power-up.

## Problems that needed several rounds of debugging

_None yet._

## Issues found on hardware but not in simulation

_None yet._

## Places where Logan had to step in or correct the AI

_None yet._

## Goals the AI could not complete

_None yet._

## Other observations

_None yet._
