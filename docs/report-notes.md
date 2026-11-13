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

- **2026-11-12, Stage 2 modules (simulation only):** `clock_gen`, `i2s_rx`, `i2s_tx`, `cdc_sample`, `input_gain`, `output_limiter`, and `level_meter` were written in one session, each with a self-checking test bench that passes.
  - To check that the test benches can actually fail, Claude ran each one against deliberately broken copies of the RTL (21 mutations total). Examples: sampling SDOUT on the wrong MCLK edge, swapped L/R, a one-bit slip, a wrong shift, missing saturation, a too-fast gain ramp, and an ungated limiter. 20 of the 21 were caught.
  - Most first-run failures were bugs in the test benches, not the RTL: float equality on `realtime`, using SystemVerilog keywords (`dist`, `before`) as names, wrong hand-counted expected totals, and an array one entry too short.
  - None of this is hardware evidence yet.

## Problems that needed several rounds of debugging

_None yet._

## Issues found on hardware but not in simulation

_None yet._

## Places where Logan had to step in or correct the AI

_None yet._

## Goals the AI could not complete

_None yet._

## Other observations

- **2026-11-12, I2S timing research (Stage 2):** Logan asked for the I2S timing to be written out from the CS5343 and CS4344 datasheets before any I2S code.
  - The web fetch tool couldn't read either Cirrus PDF; it returned raw PDF data. Digilent's Pmod I2S2 reference page returned 403.
  - Claude extracted the PDF text locally (pypdf in a scratch virtualenv) and rendered the timing figures to images to read the LRCK polarity and edges.
  - The Pmod pin order came from Digilent's Arty A7 Pmod I2S2 demo on GitHub instead of the manual. The jumper label (SLV) is still unconfirmed against Digilent's manual.
  - Reading the datasheet changed the design in two places:
    - The CS4344 only takes 24-bit data at 512× MCLK in External SCLK mode, so the FPGA must drive SCLK.
    - The CS5343 guarantees SDOUT only from 10 ns before to 40 ns after the SCLK rising edge. So `i2s_rx` samples on the MCLK falling edge, about 22 ns after the rise, instead of at the rise. The spec-based ADC model drives X outside that window, and it caught a version that sampled one MCLK late.
- **2026-11-12, `cdc_sample` reset bug found by the full-chain test (Stage 2):** After btnC, the DAC repeated the last pre-reset sample for two frames, because the clock-crossing register kept its word through reset. The unit test bench had actually checked for that (wrong) behavior. Only `tb_top`, which expects silence after reset, caught it. Fixed by clearing the word on reset.
- **2026-11-12, unreachable limiter logic found by mutation testing (Stage 2):** Removing the limiter's minimum-gain clamp didn't make its test bench fail. The clamp can never be reached: input is at most 1 dB over the −1 dBFS ceiling, so the gain never drops below about 0.78. The clamp was removed instead of keeping logic that can't be tested.
- **2026-11-12, Icarus vs. Vivado difference (Stage 2):** `input_gain` first used `always @(*)` for its gain table. Icarus never ran the block at time 0 because `gain_sel` never changed, so the gain was X in simulation. Hardware would have been fine. It was changed to a continuous assignment so simulation and hardware agree.
