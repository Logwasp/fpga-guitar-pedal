# FPGA Guitar Pedal: Project Handoff

Last updated: Nov 4, 2026. Due: Dec 9, 2026.

Use this as the source of truth for every build session. Update it when a decision changes, and log the change in `docs/decisions.md`.

## Project goal

This honors contract project tests the current limits of AI by having AI build a guitar pedal on a Basys 3 FPGA.

**The only required goal:** a simple working pedal that accepts a guitar signal, applies at least one audible effect in real time, sends the processed sound to the audio output, and turns the effect on and off with a board switch.

Everything else is optional. Problems and failures are useful evidence of the AI's limits, so record them in `docs/report-notes.md` for the final report.

**Roles**
- **Claude (Claude Code on Logan's Mac):** Writes the Verilog, Vivado constraints, and test benches, and runs simulations with Icarus Verilog.
- **Logan:** Buys the hardware, builds in Vivado on a lab PC, programs the board, tests it, and reports errors or sound problems.

Claude cannot run Vivado or hear the board.

Goals doc: https://claude.ai/artifact/S2LpzZheY3mymuwUE3gdA6

## Workflow

Two computers, with GitHub (`Logwasp/fpga-guitar-pedal`) moving files between them.

```text
Mac (Claude Code)                      GitHub                  Lab PC (Vivado)
write Verilog + test benches  --push-->  main  --pull/download-->  build, program, test
simulate with Icarus                                               copy .bit + reports into repo
                              <--pull--        <--push/upload--
```

**On the Mac**
1. `git pull` before starting.
2. Claude writes or changes the source in `rtl/`, `sim/`, and `constraints/`, and runs the simulations.
3. Logan reviews the changes, then commits and pushes.
4. After a lab test, `git pull` to get the lab PC's bitstream and reports. Then commit the recording from `reports/audio/` and push.

**On the lab PC**
1. Get the latest repo: `git pull` in a clone, or download the ZIP from GitHub if git is not available.
2. The Vivado project is a local build folder and is never committed. Create it in `vivado/` inside the repo (ignored by git) or outside the repo.
3. **Link, don't copy, sources if the lab setup allows it.** When adding files in Vivado, uncheck "Copy sources into project" so Vivado reads `rtl/*.v` and `constraints/*.xdc` straight from the repo. Then a `git pull` is all that's needed to pick up new code.
4. If linking is not possible (for example, the lab PC wipes local files or blocks git), copy the repo files into the project each session. Treat those copies as read-only.
5. **Do not edit Verilog in Vivado.** All source edits happen on the Mac so the repo stays the only copy that matters.
6. After a build, copy the bitstream to `bitstreams/` and the reports to `reports/` (see naming below), then commit and push, or upload them through the GitHub website.
7. Bring errors back as the specific message and module name, not the whole log.

**Build output names**
- Bitstream: `bitstreams/stageN_<short-name>.bit`, for example `bitstreams/stage2_passthrough.bit`.
- Reports: `reports/stageN_<short-name>_utilization.txt` and `reports/stageN_<short-name>_timing.txt`.
- Lab recording (committed from the Mac): `reports/audio/stageN_<short-name>.wav`.

## Testing locations

| Where | Input | Purpose |
|---|---|---|
| Lab | Reference clip played from the Mac through the Scarlett into the Pmod, with the Pmod output recorded back on the Mac (see Audio setup, lab) | Quick checks right after a build, plus recordings Claude can analyze |
| Home | Real guitar through the Scarlett (see Audio setup, home) | Real playing, feel, and final recordings |

- Play the same reference clip every time so results are comparable between builds: `sim/clips/reference_clean.wav`, a clean DI recording made at home through the Scarlett.
- The reference clip must be **44.1 kHz** and either **mono** or have the guitar on **both left and right**. The Scarlett normally records Input 2 on the right channel, but the design processes the left channel only. A right-only clip would reach the Pmod as silence on the channel the design uses.
- Save short lab recordings of the Pmod output as `reports/audio/stageN_<short-name>.wav`.
- A recorded clip does not replace the final real-guitar test at home. Every stage still gets one.
- **Programming the board at home (to confirm):** Vivado does not run on macOS. Options are (a) program the board's flash in the lab so it loads the design at power-up, or (b) program the tracked `.bit` from the Mac with a tool such as openFPGALoader. Test one of these in Stage 1.

## Hardware

**Already owned**
- Guitar
- Focusrite Scarlett Solo 3rd Gen
- 1/4" TS instrument cables
- 3.5mm cable
- Speaker

**To buy**
- Digilent Pmod I2S2 (410-379): https://www.digikey.com/en/products/detail/digilent-inc/410-379/9445907
- 1/4" TRS male to 3.5mm TRS male cable, such as: https://www.amazon.com/clp/B08GS3JB14
- 3.5mm stereo male to dual 1/4" TS male cable (lab: Pmod line out to Scarlett Input 2)

**Confirm**
- Basys 3 board and micro-USB programming cable are available
- Existing 3.5mm cable is male on both ends
- Speaker has a 3.5mm or aux input
- Vivado is installed on the lab PC
- Lab PC allows git, or at least downloading from and uploading to GitHub
- Vivado on the lab PC can link sources from the repo folder
- The Mac, Scarlett, and wired headphones can be brought to the lab
- The Mac can connect to the Basys 3 and Scarlett at the same time, using an adapter or hub if needed.

**Optional, only for stretch goals:** Wired USB mouse, VGA monitor and cable.

## Audio setup (home, real guitar)

```text
Guitar -> TS cable -> Scarlett Input 2 (INST on)
Scarlett headphone out -> 1/4" TRS to 3.5mm cable -> Pmod line in
Pmod line out -> 3.5mm cable -> Speaker
```

- Plug the Pmod into port JA.
- Turn Direct Monitor on.
- Keep the Scarlett connected to a laptop for USB power. Focusrite does not list this model as supporting standalone mode.
- Do not use a TS cable from the Scarlett's headphone output, because it shorts the right channel to ground.
- Use the headphone output, not the rear line outputs.
- Start the headphone knob at zero and raise it slowly. The headphone output can reach about 5 V peak-to-peak, and the Pmod's exact input limit is not yet confirmed.

## Audio setup (lab, reference clip)

```text
Mac -> USB -> Scarlett headphone out -> 1/4" TRS to 3.5mm cable -> Pmod line in
Pmod line out -> 3.5mm stereo to dual 1/4" TS cable -> Scarlett Input 2 (one TS plug only) -> USB -> Mac
```

- Turn Direct Monitor **off** and INST **off**.
- Turn **software input monitoring off** in the recording app. Otherwise the recorded input plays back out of the Scarlett into the Pmod and creates a feedback loop.
- Select the Scarlett as the Mac's **input and output** for the test (System Settings > Sound, or in the recording app).
- Start the headphone knob and the Input 2 gain low, then raise them slowly.
- Plug only one of the two TS plugs into Input 2. Leave the other unplugged.
- Play the reference clip from the Mac and record the Pmod output on the Mac at the same time.
- Afterward, listen to the recording on wired headphones.
- On the Mac, commit the recording as `reports/audio/stageN_<short-name>.wav`. Claude Code analyzes it for clipping, noise, level, and effect behavior.
- If there is hum or buzz, try powering and programming the Basys 3 from the Mac with openFPGALoader. That puts the Mac, Scarlett, and board on one ground.

## Design decisions

- **Language and tools:** Verilog in Vivado. Icarus Verilog for simulation on the Mac.
- **Audio format:** 44.1 kHz sample rate, 24-bit converters.
- **Processing budget:** About 2,267 clock cycles per sample at 100 MHz.
- **Channels:** Process the left input only, then copy the result to both outputs. Direct Monitor sums the Scarlett's input to mono.
- **Effect order:** Fixed order. Each effect can be bypassed.
- **Controls:** Slide switches turn effects on and off. An optional mouse adjusts values.
- **Display:** The VGA waveform uses small dual-port RAM buffers rather than a full framebuffer.
- **Mouse goal:** An XY pad is the realistic target. A basic control panel is a bonus.
- **Fallback:** Keep the switches working as a backup for the mouse.

Planned signal chain:

```text
I2S in -> Input gain -> Noise gate -> Distortion -> Wah -> Chorus -> Echo -> Reverb -> Limiter -> I2S out
```

## Hardware limits

- Block RAM: 1.8 Mbit total. Expect about 1-1.5 seconds of echo after other uses.
- DSP multipliers: 90 total.
- Pass data between the audio, VGA, and 100 MHz clock domains safely.
- Ramp settings over a few milliseconds to prevent clicks and zipper noise.

## Build order

Finish and test each stage before moving to the next.

1. **Setup:** Vivado project, constraints, `top`, and LED test.
2. **Audio passthrough:** `clock_gen`, `i2s_rx`, `i2s_tx`, `input_gain`, `output_limiter`.
3. **First effects:** `fx_bypass`, `envelope_follower`, `noise_gate`, `distortion`, `sine_lfo`, `tremolo`.
4. **Waveform display:** `vga_timing`, `waveform_capture`, `waveform_render`.
5. **Echo:** `delay_memory`, `echo`. This completes the core pedal.
6. **Mouse control:** `ps2_mouse`, `cursor`, `settings_registers`, `ui_controls`, `param_smoother`, then `ui_render` and `font_rom` if time allows.
7. **Stretch goals:** `chorus`, `wah`, `reverb`, `fft_spectrum`.

The required goal is met once the pedal passes audio and one effect works with a switch.

## Schedule

| Dates | Target |
|---|---|
| Nov 4-10 | Order parts, set up Vivado, LED test works, I2S modules simulated |
| Nov 11-17 | Guitar plays through distortion and tremolo |
| Nov 18-24 | Waveform display and echo complete |
| Nov 25-Dec 1 | Mouse controls the main settings |
| Dec 2-5 | Chorus if stable, then bug fixes |
| Dec 6-8 | Feature freeze, recordings, report, practice demo |
| Dec 9 | Project due |

**When to cut scope**
- **Nov 17:** If passthrough is not working, make it the only priority.
- **Nov 24:** If the core pedal is not done, skip chorus.
- **Dec 1:** If the mouse is unreliable, simplify it or use the switches only.
- **Dec 6:** Stop adding features.

If the Pmod arrives late, use an internal test tone to continue building the effects and display.

## How to work in each session

- Start a new Claude Code session for each module or stage. `CLAUDE.md` and this doc carry the context between sessions.
- Stay in the same session while debugging or testing the current module.
- Share the specific error and affected module, not the whole Vivado log.
- For each module, Claude writes the Verilog and a test bench and simulates it. Logan then builds it in the lab, tests it on the board, and reports the result.
- Update this doc after each finished stage or changed decision.

## Report notes

Record these in `docs/report-notes.md` throughout the project:

- Modules the AI completed with little help
- Problems that needed several rounds of debugging
- Issues found on hardware but not in simulation
- Places where Logan had to step in or correct the AI
- Goals the AI could not complete

## Current status

- Project planning is complete.
- Repo structure, `CLAUDE.md`, and docs are set up.
- No Verilog has been written yet.
- Next step: order the parts, confirm the checklist above, and start Stage 1 in a new session.
