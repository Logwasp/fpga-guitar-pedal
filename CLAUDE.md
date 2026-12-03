# FPGA Guitar Pedal

Honors project: an AI-built guitar pedal on a Basys 3 FPGA with a Digilent Pmod I2S2. Due Dec 9, 2026.

`docs/handoff.md` is the source of truth for goals, hardware, design decisions, build order, and schedule. Read it at the start of every session.

## Roles

- **Claude** runs on Logan's Mac. It writes Verilog, constraints, and test benches, and runs simulations with Icarus Verilog.
- **Logan** builds in Vivado on a lab PC, programs the board, tests it, and reports results.
- Claude cannot run Vivado, program the board, or hear the output. Never claim something works on hardware until Logan confirms it.

## Project rules

- Work on the current stage only (see "Build order" and "Current status" in the handoff). Do not start the next stage until Logan confirms the current one works on the board.
- Do not write Verilog unless the current task asks for it.
- Plain Verilog (Verilog-2001) that Vivado synthesizes. No SystemVerilog in `rtl/`.
- One module per file. The file name matches the module name: `rtl/i2s_rx.v` holds `module i2s_rx`.
- Every module in `rtl/` gets a self-checking test bench at `sim/tb_<module>.v`. It prints `PASS` or `FAIL` and ends with `$finish`.
- A module is ready for Logan only after its test bench passes.
- The board clock is 100 MHz. Respect the per-sample budget, BRAM, and DSP limits in the handoff.
- Synchronize every signal that crosses between the audio, VGA, and 100 MHz clock domains.
- Ramp setting changes over a few milliseconds to avoid clicks.
- Constraints go in `constraints/` as `.xdc` files.
- Generated Vivado files never go in the repo. Only `bitstreams/*.bit`, the text reports in `reports/`, and the short lab recordings in `reports/audio/` are committed build and test outputs.

## Recording results

- `docs/decisions.md`: add a dated entry whenever a design or workflow decision is made or changed, and update the handoff to match.
- `docs/report-notes.md`: log evidence for the final report as it happens: modules done with little help, multi-round debugging, hardware-only bugs, places Logan corrected the AI, and goals not met. Be honest about failures; they are useful evidence.

## Test commands (Mac)

Simulation outputs go in `sim/build/`, which git ignores.

```sh
# Simulate one module (replace <module> and list any submodules it needs)
mkdir -p sim/build
iverilog -g2012 -Wall -y sim/models -Y .v -o sim/build/tb_<module>.vvp sim/tb_<module>.v rtl/<module>.v
vvp sim/build/tb_<module>.vvp

# Compile-check all RTL together
iverilog -g2012 -Wall -y sim/models -Y .v -o sim/build/all.vvp rtl/*.v

# Full-chain test (Stage 2+): make the clip file first, then run tb_top (about 22 minutes)
python3 scripts/wav_to_hex.py sim/clips/reference_clean.wav sim/build/ref_clip.hex 17.32 0.6
iverilog -g2012 -Wall -y sim/models -Y .v -o sim/build/tb_top.vvp sim/tb_top.v rtl/*.v
vvp sim/build/tb_top.vvp

# Display test (Stage 4+): clip through the chain and the display, frames as PNG (about 7 minutes)
python3 scripts/wav_to_hex.py sim/clips/reference_clean.wav sim/build/display_clip.hex 15.4 2.2
iverilog -g2012 -Wall -y rtl -y sim/models -Y .v -o sim/build/tb_waveform_display.vvp sim/tb_waveform_display.v
vvp sim/build/tb_waveform_display.vvp
for f in bypass dist_x1 dist_x4 trem_t64; do python3 scripts/frame_to_png.py sim/build/frame_$f.txt sim/build/frame_$f.png; done
```

- Use `-g2012` so test benches can use newer features. The RTL itself stays Verilog-2001.
- `sim/models/` holds simulation-only stand-ins for the Xilinx primitives the RTL instantiates (`MMCME2_BASE`, `BUFG`, `ODDR`). `-y sim/models -Y .v` lets Icarus find them. Vivado uses its own primitives, so these files are never added to the Vivado project.
- With `-g2012`, SystemVerilog keywords such as `dist` and `before` can't be used as names in test benches.
- Test benches may write waveforms to `sim/build/*.vcd` for debugging.
- Icarus does not catch every Vivado synthesis problem. Mention any risk (inferred latches, BRAM/DSP inference, timing) when handing a module to Logan.

## Audio files

- Reference clip: `sim/clips/reference_clean.wav`. It is the same clip for every lab test. Do not change or replace it without logging a decision.
- The reference clip must be 44.1 kHz and either mono or have the guitar on both left and right. The Scarlett normally records Input 2 on the right channel, but the design processes the left channel only. Check the clip's sample rate and channels before using it.
- In lab recordings, the Pmod output comes in on Scarlett Input 2, so it is normally on the right channel. Analyze that channel.
- Lab recordings of the Pmod output: `reports/audio/stageN_<short-name>.wav`. Keep them short, a few seconds to about 30 seconds.
- When Logan commits a recording, analyze it and compare it to the reference clip for clipping, noise floor and hum, level, and effect behavior. Report numbers, not just impressions, and log results in `docs/report-notes.md` when relevant.
- A good lab recording is not a hardware pass. Each stage also needs Logan's real-guitar test at home.

## Git workflow

- Remote: `https://github.com/Logwasp/fpga-guitar-pedal.git`, branch `main`.
- `git pull` at the start of every session. Logan may have pushed bitstreams or reports from the lab.
- Show Logan the changes (`git status` and `git diff`) and get approval before every commit. Never push without being asked.
- Commit messages start with the stage, for example `Stage 2: add i2s_rx and test bench`.
- Build outputs from the lab use these names:
  - `bitstreams/stageN_<short-name>.bit`
  - `reports/stageN_<short-name>_utilization.txt` and `reports/stageN_<short-name>_timing.txt`
  - `reports/audio/stageN_<short-name>.wav` (lab recording, committed from the Mac after pulling the lab PC's outputs)
- On the lab PC, Vivado links to the repo's `rtl/` and `constraints/` files instead of copying them, if the lab allows it. Verilog is only edited on the Mac.

## Folders

| Folder | Contents |
|---|---|
| `rtl/` | Synthesizable Verilog modules |
| `sim/` | Test benches (`tb_<module>.v`); `sim/build/` is ignored |
| `sim/clips/` | Reference audio clip (`reference_clean.wav`) |
| `constraints/` | Basys 3 `.xdc` files |
| `scripts/` | Helper scripts (simulation, Vivado Tcl) |
| `docs/` | Handoff, decisions log, report notes |
| `reports/` | Utilization and timing reports copied from Vivado |
| `reports/audio/` | Lab recordings of the Pmod output (`stageN_<short-name>.wav`) |
| `bitstreams/` | Built `.bit` files, one per tested stage |
