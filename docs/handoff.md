# FPGA Guitar Pedal: Project Handoff

Last updated: Dec 3, 2026. Due: Dec 9, 2026.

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

## Lab steps (Vivado scripts)

Run these in the Vivado Tcl console (Window > Tcl Console) from the repo folder. Use forward slashes in paths, even on Windows.

1. `git pull` (or download the ZIP) to get the latest repo. **Check that the stage's new `rtl/` files are there** before building (the stage's lab test section names them). If they're missing, the Mac's commit hasn't been pushed yet.
2. **Create the project** (first time, or to start fresh):
   ```tcl
   cd C:/path/to/fpga-guitar-pedal
   source scripts/create_project.tcl
   ```
   This makes `vivado/pedal.xpr` for the xc7a35tcpg236-1 part and links `rtl/*.v` and `constraints/*.xdc` without copying them. Re-running it deletes and recreates the project.
3. **Build a stage:**
   ```tcl
   set argv stage1_led_test
   source scripts/build_stage.tcl
   ```
   Or from a terminal: `vivado -mode batch -source scripts/build_stage.tcl -tclargs stage1_led_test`. The script links any new `rtl/` or `constraints/` files, runs synthesis, implementation, and bitstream, then writes:
   - `bitstreams/<stage>.bit`
   - `reports/<stage>_utilization.txt` and `reports/<stage>_timing.txt`
   - `vivado/<stage>.mcs` (flash image, not committed)

   It prints WNS and WHS at the end. If either is negative, report it before testing.
4. **Program the board (temporary):** Open Hardware Manager > Open Target > Auto Connect > Program Device, and pick `bitstreams/<stage>.bit`. The design is lost at power-off.
5. **Program the flash (loads at power-up):** In Hardware Manager, right-click the device > Add Configuration Memory Device. Pick the flash part printed on the board's flash chip (Basys 3 boards use a 32 Mbit Quad-SPI part, such as `s25fl032p` or `mx25l3233f`). Program it with `vivado/<stage>.mcs`. Set jumper JP1 to QSPI, then power-cycle.
6. Commit and push the `.bit` and the two reports, or upload them through GitHub.

### Stage 2 lab test (`stage2_passthrough`)

- The lab steps above are unchanged. Use `set argv stage2_passthrough`.
  - If the project already exists, `build_stage.tcl` links the new `rtl/` files on its own.
  - Re-running `create_project.tcl` also works.
  - `sim/models/` is for Icarus only and must not be added to the Vivado project.
- Set up the Pmod first: jumper on SLV, plugged into JA, board off while you do it (see "Plugging in the Pmod I2S2").
- Start with **all switches down**. Check that led[0] is on.
- Then follow "Audio setup (lab, reference clip)":
  - The meter (led[15:8]) should move with the clip.
  - The recording should sound like the clip, at a level set by the Scarlett knobs.
- Record about 20-30 s with all switches down. Save it as `reports/audio/stage2_passthrough.wav`.
- Then try the switches by ear:
  - sw[1:0] should make it louder in steps.
  - +12 and +18 dB should light led[2] on loud notes and sound distorted.
  - sw[2] should keep the loudest peaks from clipping and light led[1].

### Stage 3a revision lab test (`stage3a_dist_v2`)

The first 3a build (`stage3a_distortion`) is done. Its results and the reasons for this revision are in "Current status". This build changes only `rtl/distortion.v`.

- Same lab steps and audio setup as Stage 2. Use `set argv stage3a_dist_v2`.
- **Before recording:**
  - GarageBand Auto Normalize **off**.
  - Scarlett knobs **at the same positions as the first 3a session**, if you noted them (otherwise headphone about 3 o'clock, Input 2 gain about 2 o'clock). Write the positions down and **don't touch them between takes**.
  - Every distortion setting should now be about 3 dB louder than clean (it was +2.4 to +11.3 dB in the first build).
- **Check led[0] on and led[3] off** with all switches down, then record these takes of the whole reference clip (about 21 s each). Name the files in GarageBand before exporting.

| File | Switches | Listen for |
|---|---|---|
| `reports/audio/stage3a_v2_bypass.wav` | all down | Same as before. led[3] off. |
| `reports/audio/stage3a_v2_x8.wav` | sw[3] | Clearly audible crunch, not just louder. |
| `reports/audio/stage3a_v2_x16.wav` | sw[3], sw[6] | More distortion than ×8. |
| `reports/audio/stage3a_v2_x64.wav` | sw[3], sw[6], sw[7] | Heavy distortion, tighter and less muddy than before. |
| `reports/audio/stage3a_v2_toggle.wav` | start all down; flip sw[3] on and off about every 2 s; then leave sw[3] on and step sw[7:6] through 00, 01, 10, 11 | No clicks, no big level jumps. |

- Also note by ear: whether ×8 is now noticeable enough, whether the level stays close to the clean sound across all four settings, and whether it still sounds dark or muddy, or now too thin. The 400 Hz high-pass removes some low end on purpose.
- Commit and push the `.bit` and the two reports as usual (`stage3a_dist_v2`).

### Stage 3c lab test (`stage3c_gate_tremolo`)

This build adds the noise gate (3b) and the tremolo (3c) together. Each has its own switch and fades in and out on its own, so if one misbehaves, leave its switch down and test the other.

- Same lab steps and audio setup as before. Use `set argv stage3c_gate_tremolo`. `build_stage.tcl` links the four new `rtl/` files on its own.
- **Before recording:** GarageBand Auto Normalize **off**, Scarlett knobs at the **same positions as the 3a sessions** (headphone about 3 o'clock, Input 2 gain about 2 o'clock). Don't touch them between takes. Keep **sw[1:0] down** (0 dB input gain) for every take: the gate's levels are fixed, so extra input gain raises the noise above them.
- **Check led[0] on and led[3], led[4], led[5] off** with all switches down. Then record these takes of the whole reference clip (about 21 s each):

| File | Switches | Listen and look for |
|---|---|---|
| `reports/audio/stage3c_bypass.wav` | all down | Same as before. |
| `reports/audio/stage3c_gate.wav` | sw[4] | The quiet first second is silent and led[4] is on. The gate may open briefly on the small noises before the first note (about 1–2 s into the clip). Notes start cleanly and their tails fade out instead of being cut off. |
| `reports/audio/stage3c_x64_gate.wav` | sw[3], sw[7:6], sw[4] | Heavy distortion, but the hiss in the quiet first second and between phrases is gone. |
| `reports/audio/stage3c_x64_nogate.wav` | sw[3], sw[7:6] | Same as the 3a ×64 take: hiss in the quiet first second. For comparison. |
| `reports/audio/stage3c_trem_slow.wav` | sw[5] (sw[9:8] down) | Slow, smooth volume swell at 1.5 Hz. led[5] blinks at the same rate. |
| `reports/audio/stage3c_trem_fast.wav` | sw[5], sw[9:8] | Fast 8 Hz throb. led[5] blinks fast. |
| `reports/audio/stage3c_toggle.wav` | start all down; flip sw[4] on and off about every 2 s, then sw[5] on and off about every 2 s; then leave sw[5] on and step sw[9:8] through 00, 01, 10, 11 | No clicks or pops at any flip or rate change. |

- Also note by ear: whether the gate cuts off the start or the end of any note, whether the tremolo is deep enough (it dips by 12 dB), and whether either effect clicks.
- Commit and push the `.bit` and the two reports as usual (`stage3c_gate_tremolo`). Also write the flash image (`vivado/stage3c_gate_tremolo.mcs`) so the home tests can use this build. It still has the 3a v2 distortion.
- **Vivado risks** (Icarus can't check these):
  - DSPs: expect about 18 (11 now, plus about 7: one each for the gate gain, the tremolo gain, and the two new `fx_bypass` blocks, and three small multiplies in `sine_lfo`). Vivado may put some of the small ones in LUTs instead. Well under the 90 available.
  - No BRAM. No latches by design: every new register is clocked, and the combinational logic uses only continuous assignments.
  - Timing: the new paths are short. The longest is probably the tremolo's gain sum (two 18-bit adds) feeding its multiply in the same clock. The worst path should stay `level_meter`'s (WNS +0.539 ns in 3a v2). Report WNS and WHS as usual.
  - No new clock-domain crossings: everything new runs on the 100 MHz clock, and sw[4], sw[5], and sw[9:8] already go through the switch synchronizer.

### Stage 4 lab test (`stage4_waveform`)

This build adds the VGA waveform display. The audio path is unchanged (all switches down is still bit-exact in simulation).

- Same lab steps and audio setup as before. Use `set argv stage4_waveform`. `build_stage.tcl` links the three new `rtl/` files (`vga_timing.v`, `waveform_capture.v`, `waveform_render.v`) on its own. Also write the flash image (`vivado/stage4_waveform.mcs`). It has every effect so far, so it can replace the 3c image for the owed home tests.
- **Before programming:** connect a VGA monitor to the Basys 3's VGA port and set the monitor's input to VGA. The Pmod setup is unchanged.
- **First check, all switches down:** led[0] on, and the monitor shows a picture. If the monitor reads out the mode, it should say 640x480 at about 60 Hz (59.5). If it says "out of range" or "no signal", report that. The fallback is a true 25.175 MHz pixel clock from the MMCM.
- **What the screen should show** (sw[1:0] down so the input gain stays at 0 dB; sw[15] unused). Images of what the screen should look like, made in simulation from the reference clip at the lab level, are in `sim/build/frame_*.png` on the Mac (see "Display images" under Current status):

| Switches | Screen |
|---|---|
| all down, clip not playing | Two flat lines on the center lines, maybe with a row or two of noise. The picture still refreshes about every 100 ms (auto-trigger). |
| all down, clip playing | Green on top, yellow below, **the same shape** (bypass). At ×1 the strummed part fills about a quarter of each pane's height. The picture holds steady on the zero crossing. |
| sw[11:10] = `01`, `10`, `11` | Traces 2, 4, 8 times taller. Loud peaks flatten at the top and bottom of each pane (clamp), never wrap around. The change shows within about a second. |
| sw[13:12] = `01`, `10`, `11` | More time across the screen: 58 ms, 232 ms, 0.93 s. At `11` you see the strumming envelope as a filled band, and the picture updates about once a second. |
| sw[14] | The picture freezes. Switching zoom or time scale while frozen changes nothing until sw[14] goes back down. |
| sw[3], sw[7:6] = `11` (×64) | The output (yellow) is small at ×1 (about a tenth of the pane height) with squared-off tops. With sw[11:10] = `10` (×4) it shows clear square-ish waves while the input clamps flat. |
| sw[5] with sw[13:12] = `11` | The output envelope pumps at the tremolo rate: about 1.4 swells across the screen at 1.5 Hz (sw[9:8] = `00`), 7.4 at 8 Hz (`11`). The input envelope doesn't pump. |
| sw[4] with sw[11:10] = `11` | Between phrases the input shows noise and the output is flat (the gate is closed). |

- **Recordings** (Scarlett knobs at the **same positions as the 3a and 3c sessions**, headphone about 3 o'clock, Input 2 gain about 2 o'clock, and don't touch them between takes; GarageBand Auto Normalize **off**; the monitor connected and showing the display the whole time). Record the whole reference clip, about 21 s each:

| File | Switches | Listen and look for |
|---|---|---|
| `reports/audio/stage4_bypass.wav` | all down | Same as before. **Checks the three dips in `stage3c_bypass.wav`** (at about 3.3, 4.1, and 9.6 s). If you hear a level drop, note when. Before recording, wiggle the 3.5 mm plugs and the TS plug gently while the clip plays and note whether that makes the level jump. |
| `reports/audio/stage4_x64.wav` | sw[3], sw[7:6] | Same as `stage3c_x64_nogate.wav`. Shows the display didn't change the audio. |

- Also note by ear: any new whine or buzz with the monitor connected. The VGA logic switches at 25 MHz, and its frame rate is 59.5 Hz, close to mains hum. The analysis will check 59.5 Hz and its harmonics against the 3c takes.
- Commit and push the `.bit` and the two reports as usual (`stage4_waveform`). Photos of the screen (a phone picture is fine) are useful for the report. Send them, or note what the screen showed.
- **Vivado risks** (Icarus can't check these):
  - **Right code:** expect **Bonded IOB = 55** (36 in 3c, plus sw[14:10], which 3c didn't use so Vivado trimmed them, plus the 14 VGA pins). This line said 50 before the first real build, which was wrong. If the report matches 3c exactly (1,474 LUTs, 1,297 registers, 36 IOBs), the build used old code; the first `stage4_waveform` build on Dec 3 did (see `docs/report-notes.md`).
  - **BRAM inference:** expect **2 Block RAM tiles** (RAMB36). The utilization report showed 0 until now. If it shows 0 BRAM and the LUT count jumps by more than about 1,000, or a "LUT as Memory" line appears, the RAM fell back to LUTRAM. It's marked `ram_style = "block"` with a synchronous read, so that shouldn't happen. Report it if it does.
  - **DSPs:** unchanged at 18. The display uses only shifts and compares.
  - **Expected utilization:** about +300 to 500 LUTs and +300 registers over 3c (1,474 LUTs, 1,297 registers), so roughly 1,800–2,000 LUTs and 1,600 registers. 0 latches.
  - **Timing:** everything new runs on the 100 MHz clock with a register on each side of each step. The longest new paths are probably the render's color decision (a subtract, four 8-bit compares, and a priority mux, from registers to the output registers) and the capture's scaling (a 24-bit variable shift and clamp). Both are short, so the worst path should still be `level_meter` (WNS +0.585 ns in 3c). Report WNS and WHS as usual.
  - **New output pins:** 14 VGA pins (G19, H19, J19, N19; J17, H17, G17, D17; N18, L18, K18, J18; P19, R19), all LVCMOS33, cross-checked against Digilent's `Basys-3-Master.xdc`. They have no output delay constraints (they change at most every 40 ns and drive the board's resistor DAC), so `check_timing` may list them as unconstrained outputs, like the I2S pins. That's expected.
  - No new clock-domain crossings: sw[14:10] already go through the switch synchronizer, and everything new runs on the 100 MHz clock.

## Testing locations

| Where | Input | Purpose |
|---|---|---|
| Lab | Reference clip played from the Mac through the Scarlett into the Pmod, with the Pmod output recorded back on the Mac (see Audio setup, lab) | Quick checks right after a build, plus recordings Claude can analyze |
| Home | Real guitar through the Scarlett (see Audio setup, home) | Real playing, feel, and final recordings |

- Play the same reference clip every time so results are comparable between builds: `sim/clips/reference_clean.wav`, a clean DI recording made at home through the Scarlett.
- The reference clip must be **44.1 kHz** and either **mono** or have the guitar on **both left and right**. The Scarlett normally records Input 2 on the right channel, but the design processes the left channel only. A right-only clip would reach the Pmod as silence on the channel the design uses.
- Save short lab recordings of the Pmod output as `reports/audio/stageN_<short-name>.wav`.
- A recorded clip does not replace the final real-guitar test at home. Every stage still gets one.
- **Programming the board at home:** Vivado does not run on macOS, so program the board's flash in the lab (Lab steps, step 5) with JP1 set to QSPI. The board then loads the design at power-up. Confirmed working in Stage 1. openFPGALoader from the Mac is untested and only a fallback.

## Hardware

**Already owned**
- Guitar
- Focusrite Scarlett Solo 3rd Gen
- 1/4" TS instrument cables
- 3.5mm cable
- Speaker
- Digilent Pmod I2S2 (410-379): https://www.digikey.com/en/products/detail/digilent-inc/410-379/9445907
- 1/4" TRS male to 3.5mm TRS male cable, such as: https://www.amazon.com/clp/B08GS3JB14
- 3.5mm stereo male to dual 1/4" TS male cable (lab: Pmod line out to Scarlett Input 2)

**To buy**
- Nothing at this time.

**Confirm**
- Basys 3 board and micro-USB programming cable are available
- Existing 3.5mm cable is male on both ends
- Speaker has a 3.5mm or aux input
- Vivado is installed on the lab PC
- Lab PC allows git, or at least downloading from and uploading to GitHub
- Vivado on the lab PC can link sources from the repo folder
- The Mac, Scarlett, and wired headphones can be brought to the lab
- The Mac can connect to the Basys 3 and Scarlett at the same time, using an adapter or hub if needed.

**Needed for Stage 4 (lab):** a VGA monitor and VGA cable. A monitor that also shows its input mode (resolution and refresh rate) helps.

**Optional, only for stretch goals:** Wired USB mouse.

## Audio setup (home, real guitar)

```text
Guitar -> TS cable -> Scarlett Input 2 (INST on)
Scarlett headphone out -> 1/4" TRS to 3.5mm cable -> Pmod line in
Pmod line out -> 3.5mm cable -> Speaker
```

- Plug the Pmod into port JA (see "Plugging in the Pmod I2S2" below).
- Turn Direct Monitor on.
- Keep the Scarlett connected to a laptop for USB power. Focusrite does not list this model as supporting standalone mode.
- Do not use a TS cable from the Scarlett's headphone output, because it shorts the right channel to ground.
- Use the headphone output, not the rear line outputs.
- Start the headphone knob at zero and raise it slowly. The headphone output can reach about 5 V peak-to-peak, and the Pmod's exact input limit is not yet confirmed.

## Plugging in the Pmod I2S2

1. Power the Basys 3 **off**.
2. Set the Pmod's MST/SLV jumper to **SLV** (slave). The FPGA drives the ADC's LRCK and SCLK. In MST mode the ADC would drive the same pins.
3. Plug the Pmod into **JA** so that the Pmod's pin 1 lands on JA pin 1. Both are marked on the silkscreen. Check that the Pmod's VCC and GND pins (5-6 and 11-12) land on the header's VCC and GND. The Pmod's top row (pins 1-4) is the D/A (line out jack) and its bottom row (pins 7-10) is the A/D (line in jack). Check the jack labels on the Pmod.
4. Then power on and program.

## Audio setup (lab, reference clip)

```text
Mac -> USB -> Scarlett headphone out -> 1/4" TRS to 3.5mm cable -> Pmod line in
Pmod line out -> 3.5mm stereo to dual 1/4" TS cable -> Scarlett Input 2 (one TS plug only) -> USB -> Mac
```

- Turn Direct Monitor **off** and INST **off**.
- Turn **software input monitoring off** in the recording app. Otherwise the recorded input plays back out of the Scarlett into the Pmod and creates a feedback loop.
- Select the Scarlett as the Mac's **input and output** for the test (System Settings > Sound, or in the recording app).
- Start the headphone knob and the Input 2 gain low, then raise them slowly. Stage 2 used the headphone knob at about 3 o'clock and the Input 2 gain at about 2 o'clock.
- Plug only one of the two TS plugs into Input 2. Leave the other unplugged.
- In GarageBand, turn **Auto Normalize off** (Settings > Advanced) before recording or exporting. Otherwise every export is rescaled to the same peak and levels can't be compared.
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
- **Display (Stage 4, Dec 3):** VGA 640x480, all on the 100 MHz clock with a 25 MHz pixel enable (59.52 Hz refresh instead of 60; fallback is a 25.175 MHz MMCM output). Two panes: the input before `input_gain` (green, top) and the final output (yellow, bottom). 640 columns of min/max per trace, double buffered in 2 RAMB36 and swapped only in vertical blanking. Rising zero-crossing trigger on the input with hysteresis (arms below −54 dBFS), auto-trigger after 100 ms. Zoom (×1–×8, shifts, clamped at the pane edge) is applied at capture. No framebuffer, no DSPs. See `docs/decisions.md`, Dec 3.
- **Mouse goal:** An XY pad is the realistic target. A basic control panel is a bonus.
- **Fallback:** Keep the switches working as a backup for the mouse.
- **Effect bypass (Stage 3):** Each effect runs all the time and goes through its own `fx_bypass`, which crossfades dry to wet over 256 samples (5.8 ms). Fully dry is bit-exact. See `docs/decisions.md`, Nov 18.
- **Distortion (Stage 3a, revised Nov 18):** 400 Hz one-pole high-pass, drive ×8 to ×64, cubic soft clip, an output level per drive (about +3 dB over clean at the lab input level; peaks −13.4 to −20.7 dBFS), then two one-pole low-pass filters at 5 kHz each.
- **Noise gate (Stage 3b, Dec 2):** peak envelope follower (0.36 ms attack, 11.6 ms release). Opens at −50 dBFS; closes after the envelope stays below −56 dBFS for 46 ms. The gain fades up in 1.5 ms and down to silence in 93 ms. Fixed levels, measured after the input gain. Open is bit-exact.
- **Tremolo (Stage 3c, Dec 2):** gain = 0.625 + 0.375 sin, so the volume swings from unity down to a quarter (−12 dB). Sine LFO at 1.5, 3, 5, or 8 Hz from a phase accumulator, so rate changes don't click. No depth control.
- **Clocks (Stage 2):**
  - An MMCM makes MCLK = 22.579206 MHz from the 100 MHz board clock. SCLK = MCLK/8 and LRCK = MCLK/512, so Fs = 44,100.011 Hz.
  - MCLK leaves the chip through ODDRs.
  - The I2S logic runs on MCLK and the processing runs on 100 MHz. Samples cross between them through `cdc_sample`.
  - The fixed delay through the chain is one frame (22.7 µs).
  - The I2S timing comes from the CS5343 and CS4344 datasheets. See `docs/decisions.md`, "I2S timing spec".

## Controls and LEDs

Current as of Stage 4 (`stage4_waveform`). Start every test with **all switches down** (bit-exact passthrough). Every effect fades in and out over 5.8 ms when its switch flips, so switching doesn't click.

| Control | Function |
|---|---|
| sw[1:0] | Input gain: `00` 0 dB (bypass), `01` +6 dB, `10` +12 dB, `11` +18 dB. Ramps over about 7 ms. |
| sw[2] | Output limiter on (−1 dBFS ceiling). Off = bit-exact. |
| sw[3] | Distortion on. |
| sw[4] | Noise gate on. |
| sw[5] | Tremolo on. |
| sw[7:6] | Distortion drive: `00` ×8 (+18 dB), `01` ×16, `10` ×32, `11` ×64 (+36 dB). The output level drops as the drive rises, so all four sit near the clean level. Ramps over a few ms. |
| sw[9:8] | Tremolo rate: `00` 1.5 Hz, `01` 3 Hz, `10` 5 Hz, `11` 8 Hz. Changes take effect smoothly. |
| sw[11:10] | Display zoom: `00` ×1, `01` ×2, `10` ×4, `11` ×8. Takes effect from the next capture. |
| sw[13:12] | Display time scale: `00` 1, `01` 4, `10` 16, `11` 64 samples per column (14.5 ms, 58 ms, 232 ms, 0.93 s across the screen). Takes effect from the next capture. |
| sw[14] | Freeze the display. |
| sw[15] | Unused. |
| btnC | Reset the audio path. Output is silent for a moment, then passthrough resumes. |
| btnU, btnL, btnR, btnD | Unused (not in the XDC yet). |

| LED | Meaning |
|---|---|
| led[0] | MMCM locked (should be on steadily). |
| led[1] | Limiter is reducing gain (held on at least 100 ms). |
| led[2] | Input gain saturated, i.e. clipping at full scale (held on at least 100 ms). |
| led[3] | Distortion on. |
| led[4] | Noise gate on and closed (muting or fading out). Off while sw[4] is down. |
| led[5] | Tremolo on: lit during the louder half of each cycle, so it blinks at the tremolo rate. Off while sw[5] is down. |
| led[7:6] | Off. |
| led[15:8] | Input level meter (before gain): led[8] −42 dBFS, led[9] −36, led[10] −30, led[11] −24, led[12] −18, led[13] −12, led[14] −6, led[15] −1 (near clipping). Updates every 46 ms. |

VGA screen (640x480, 59.5 Hz): the top half shows the input (before the input gain) in green, and the bottom half shows the output in yellow. Each half has a dim center line at zero, with a gray border around both. The display never changes the audio.

Planned signal chain:

```text
I2S in -> Input gain -> Noise gate -> Distortion -> Tremolo -> Wah -> Chorus -> Echo -> Reverb -> Limiter -> I2S out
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
3. **First effects,** in three lab builds:
   - **3a:** `fx_bypass`, `distortion` (`stage3a_distortion`).
   - **3b:** `envelope_follower`, `noise_gate` (`stage3b_gate`).
   - **3c:** `sine_lfo`, `tremolo` (`stage3c_tremolo`).
   - 3b and 3c are built and lab-tested together as one build, `stage3c_gate_tremolo` (decision Dec 2).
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
- **Stage 1 (Setup), board test passed (Nov 8, 2026):** `rtl/top.v` (LED test), `constraints/basys3.xdc`, `sim/tb_top.v`, and the Vivado scripts. Built in the lab as `stage1_led_test` with both scripts as written. Timing met (WNS +5.627 ns, WHS +0.159 ns). On the board, `led[14:0]` follow `sw[14:0]`, `led[15]` blinks at about 1 Hz, and holding btnC stops the blink.
- **Stage 1 home programming:** flash programming works. `vivado/stage1_led_test.mcs` was written to the flash in the lab, and the board loaded the design at power-up with JP1 on QSPI.
- **Stage 1 is complete.**
- **Reference clip recorded (Nov 12, 2026):** `sim/clips/reference_clean.wav`, dry guitar into Scarlett Input 2 (INST on), mono GarageBand track exported as WAVE. Format: 44.1 kHz, 24-bit, 2 channels (left and right identical), 20.80 s. Peak -0.10 dBFS with no clipped samples. Overall RMS -21.7 dBFS. Silent first second: noise floor -60.6 dBFS RMS, 60 Hz hum -78.1 dBFS, 120 Hz -95.7 dBFS (at the background level). Playing starts at about 2.1 s.
- **Stage 2 (Audio passthrough), simulated, ready for the lab (Nov 12, 2026):**
  - Modules: `clock_gen`, `i2s_rx`, `i2s_tx`, `cdc_sample` (new), `input_gain`, `output_limiter`, `level_meter` (new), and the passthrough `top`, plus the JA pins and asynchronous clock groups in `constraints/basys3.xdc`.
  - Every module has a self-checking test bench that passes. `sim/tb_top.v` plays the reference clip from 17.32 s through the full chain, using CS5343 and CS4344 models written from the datasheets:
    - Bypass: 11,023 frames, bit-exact on both channels with a one-frame delay. The segment includes the clip's −0.10 dBFS peak.
    - After a btnC reset: 1,998 more frames, bit-exact.
    - +6 dB with the limiter on: no output over −1 dBFS, and led[1] and led[2] both light.
    - The pin clock ratios (512 MCLK and 64 SCLK per LRCK) and the DAC setup and hold timing are checked throughout.
- **Stage 2 lab test passed (Nov 13, 2026):** `stage2_passthrough` built with no RTL changes. Timing met (WNS +0.770 ns, WHS +0.118 ns). The worst setup path is `level_meter`'s bar calculation (12 logic levels), not the audio path. Utilization: 452 LUTs, 492 registers, 2 DSPs, 0 BRAM.
  - The first lab build used a stale clone (no `git pull`) and built the Stage 1 LED test. Pulling and rebuilding fixed it.
  - On the board: led[0] on, audio passes through.
  - Recordings (same lab setup): `reports/audio/stage2_passthrough.wav` (all switches down), `stage2_gain6.wav` (sw[0]), `stage2_gain12.wav` (sw[1]), `stage2_gain18.wav` (sw[1:0]), `stage2_gain18_limiter.wav` (sw[2:0]).
  - Passthrough vs. the reference clip: no clipping, no added hum, flat frequency response (±0.06 dB from 100 Hz to 5 kHz), noise and distortion 40 dB below the signal, and no dropouts or timing slips (clock drift 0.6 ppm). The only change is a small low-frequency phase lead (about +10° at 80 Hz) from AC coupling in the analog path. Details are in `docs/report-notes.md`.
  - The gain switches step by 6.0 dB as designed (+6.02 and +5.95 dB measured between takes).
  - **GarageBand normalizes on export.** Every recording, and the reference clip, peaks at exactly the same sample value (−0.10 dBFS). Absolute levels between takes can't be compared, so Auto Normalize is off from now on (decision Nov 13).
- **Stage 2 home test passed (reported Nov 18, 2026):** real guitar through the passthrough at home. **Stage 2 is complete.**
- Behind schedule: the plan had the I2S modules simulated by Nov 10 (finished Nov 12), and guitar through distortion and tremolo by Nov 17. Stage 3 started Nov 18.
- **Stage 3 split into 3a, 3b, 3c (Nov 18).** See Build order and `docs/decisions.md`.
- **Stage 3a (fx_bypass + distortion), simulated, ready for the lab (Nov 18, 2026):**
  - New modules: `fx_bypass` (5.8 ms dry/wet crossfade) and `distortion` (drive, cubic soft clip, −12 dBFS peak, 2-pole 5 kHz low-pass). `top` wires them between `input_gain` and `output_limiter`. sw[3] and sw[7:6] control the distortion, and led[3] shows when it's on. All 16 switches now go through the synchronizer.
  - `tb_fx_bypass` and `tb_distortion` pass. Each caught all of its deliberately broken RTL copies (10 in total).
  - `tb_top` (now 0.5 s of the clip, about 10 minutes) passes:
    - All switches down: 11,023 frames bit-exact. After btnC: 1,998 frames bit-exact.
    - Distortion on at ×32: 3,000 frames. After the fade, the output peaks at exactly 2^21 (−12.04 dBFS) and never exceeds it. No jumps that would mean wraparound. led[3] on. sw[7:6] reaches the ×32 drive.
    - Distortion off: bit-exact again after the 256-frame fade (700 frames checked), and led[3] goes off.
    - +6 dB with the limiter: unchanged from Stage 2.
  - All Stage 2 unit benches still pass.
- **Stage 3a first lab build (`stage3a_distortion`, Nov 18, 2026):** built with no RTL changes. Timing met (WNS +0.818 ns, WHS +0.109 ns). The worst path is still `level_meter`. Utilization: 735 LUTs, 728 registers, **10 DSPs** (Claude had estimated 7 new; the real count is 8 new, because `fx_bypass` needs one too), 0 BRAM, 0 latches.
  - Recordings: `reports/audio/stage3a_bypass.wav`, `stage3a_dist_x4.wav`, `stage3a_dist_x32.wav`, `stage3a_dist_toggle.wav`. There is no separate ×8 take; the toggle take covers it from 7.7 to 9.5 s.
  - The board matched the RTL: a float model predicted the RMS changes within 0.3 dB. There were no clicks at any of the 6 switch changes, and bypass noise and hum match Stage 2.
  - **By ear (Logan), the distortion was poorly tuned:** ×4 barely did anything, ×8 was hard to notice, and ×32 was strong but dark and muddy. Measured causes: the FPGA input is about 6 dB below the reference clip, so ×4 clipped only 0.2% of samples. ×32 had low-mid buildup with scooped mids, and was 11.3 dB louder than bypass. Details are in `docs/report-notes.md`.
- **Stage 3a revision (`stage3a_dist_v2`), simulated, ready for the lab (Nov 19, 2026):**
  - `distortion` adds a 400 Hz high-pass before the clipper, moves the drive to ×8 to ×64, and sets an output level per drive. See `docs/decisions.md`, "Stage 3a distortion revised after the first lab test".
  - `tb_distortion` passes:
    - It matches a double-precision model of the documented chain within its error bound (worst 8.0 LSB at ×64), and an integer model word for word.
    - Its frequency response at ×8 matches the formulas within 0.1%.
    - No output ever exceeds the ceiling.
    - The drive and level ramps land within 1% by 7.4 ms and exactly by 12 ms.
    - It caught all 8 deliberately broken RTL copies.
  - `tb_top` passes: bit-exact bypass (11,023 + 1,998 frames), ×64 peaking at exactly its 771,200 ceiling (−20.7 dBFS) with no jumps, bit-exact again after turning it off, and the gain and limiter phase.
  - Vivado risks: expect **13 DSPs**, 3 more than the first build (the 33×18 high-pass multiply takes 2, and the level multiply 1; the drive multiply still fits one at 25×18). No BRAM, and no latches by design. The longest new logic is the high-pass's 33-bit subtract, which has a register on each side.
- **Stage 3a revision lab build (`stage3a_dist_v2`, Nov 20, 2026):** built with no RTL changes. Timing met (WNS +0.539 ns). The worst path is still `level_meter`'s bar calculation, now with 0.28 ns less margin. Utilization: 1,046 LUTs, 862 registers, **11 DSPs** (Claude had predicted 13), 0 BRAM, 0 latches.
  - Recordings: `reports/audio/stage3a_v2_bypass.wav`, `stage3a_v2_x8.wav`, `stage3a_v2_x16.wav`, `stage3a_v2_x64.wav`, `stage3a_v2_toggle.wav`. The Scarlett knobs matched the first session (bypass gain vs. the reference: −4.43 dB, against −4.57 dB before).
  - **Level:** ×8, ×16, and ×64 measure +3.0, +3.1, and +3.1 dB RMS over bypass. The design target was +3.0 dB for each. The first build ranged from +2.4 to +11.3 dB.
  - **Drive:** at the lab input level (fitted at −6.0 to −6.5 dB below the clip), ×8 clips 1.1% of samples, ×16 5.9%, and ×64 32.5%. The first build's lowest setting clipped 0.2%.
  - **Tone at ×64** (band share vs. clean): 0.5–1 kHz −7.2 dB (clean −6.8, first build ×32 −9.1), and 1–2 kHz −11.1 (clean −10.6, first build −13.3). The scooped mids are gone. Below 250 Hz is 2.6–5 dB lower than clean, from the high-pass, so it's tighter and thinner.
  - **Hiss:** in the quiet first second, ×64 is at −56.3 dBFS, against −46.0 at the first build's ×32, so about 10 dB less hiss. ×8 is at the bypass floor, and its 60 Hz hum is 8.5 dB below bypass because the high-pass cuts it.
  - **No clipping:** the peaks run from −10.6 dBFS (×8) to −16.8 dBFS (×64).
  - **Toggle take:** no click at any sw[3] flip. There is one smooth 0.4 ms bend at 7.26 s, at the ×8 to ×16 step, at −47 dBFS against a −34 dBFS signal, and nothing like it in the steady takes. It may be the corner where the drive ramp starts. Logan can't hear it, so the ramp stays as is.
  - **By ear (Logan, Nov 20):** sounds much better in general, and ×8 is noticeable. The distortion is audible when it switches on, which is expected: the effect fades in over 5.8 ms. No tick heard.
- **Stage 3a home test not done yet.** The real-guitar test of `stage3a_dist_v2` at home is still owed. On Dec 2 Logan chose to go ahead with 3b and 3c before it (see `docs/decisions.md`, Dec 2).
- **Stages 3b and 3c (noise gate + tremolo), simulated, ready for the lab as one build, `stage3c_gate_tremolo` (Dec 2, 2026):**
  - New modules: `envelope_follower`, `noise_gate`, `sine_lfo`, `tremolo`. `top` wires them as gain → gate → distortion → tremolo → limiter, each effect through its own `fx_bypass`. sw[4] gate, sw[5] tremolo, sw[9:8] rate, led[4] gate closed, led[5] tremolo blink.
  - `tb_envelope_follower`, `tb_noise_gate`, `tb_sine_lfo`, and `tb_tremolo` pass. Measured: envelope attack 16 samples and release 512 samples (time constants, as designed); gate opens in 1 sample, reaches unity in 65 samples, holds exactly 2,048 samples, and fades to 0 in 4,096 samples with no step over 3 LSB; LFO rates within 0.001% and within 0.12% of a true sine; tremolo gain 0.250 to 1.000. The benches caught 13 of 14 broken RTL copies (the one missed only delays the gate's gain by one sample).
  - `tb_top` (now 0.6 s of the clip, about 17 minutes) passes: all switches down bit-exact (11,023 + 1,998 frames); the 3a distortion and limiter phases unchanged; gate on through a reset with 50 silent frames: output 0 and led[4] on, then the gate opens, bit-exact (750 frames) and led[4] off; tremolo at 8 Hz: out/in 0.250 to 0.997, never outside 0.25 to 1, led[5] both lit and dark; tremolo off: bit-exact again after the fade (700 frames).
  - All earlier unit benches still pass.
- **Stage 3c lab build (`stage3c_gate_tremolo`, Dec 2, 2026):** built with no RTL changes. Timing met (WNS +0.585 ns, WHS +0.034 ns). The worst path is still `level_meter`'s bar calculation. Utilization: 1,474 LUTs, 1,297 registers, **18 DSPs** (as predicted), 0 BRAM, 0 latches.
  - Recordings: `reports/audio/stage3c_bypass.wav`, `stage3c_gate.wav`, `stage3c_x64_gate.wav`, `stage3c_x64_nogate.wav`, `stage3c_trem_slow.wav`, `stage3c_trem_fast.wav`, `stage3c_toggle.wav`. All 21.0 s, 44.1 kHz, no clipping, and all line up with each other at zero offset.
  - **Input level:** about 1.8 dB lower than the 3a v2 session (bypass −6.0 dB vs. the reference, against −4.4 dB), while the ×64 take peaks at the same −16.7 dBFS. So the record side matched, and less signal reached the Pmod, most likely from the headphone knob. That is why ×64 measures +4.5 dB over clean here instead of +3.1.
  - **Gate:** the quiet first 0.65 s falls from −75.1 to −95.0 dBFS RMS (the recording's own floor), and 60 Hz hum from −83 dBFS to unmeasurable. As expected, it opens from 1.08 to 1.50 s on the handling noise before the first note, then mutes again until the first note at 2.14 s. From 2.14 s to the last note it never turns down any 20 ms window by more than 1 dB, so no note was chopped. It closes after the last note (19.6 s).
  - **Gate with ×64:** hiss in the first 0.65 s falls from −65.4 to −95.4 dBFS, and in the quiet stretch at 1.5–2.0 s from −57.1 to −76.5 dBFS. Between notes while playing, the gate stays open on the distorted note tails (by design: it closes only below −56 dBFS at its input), so those quiet stretches are only 1.9 dB lower on average.
  - **Tremolo** (measured against the gate take): the 1.5 Hz setting fits 1.500 Hz with gain 0.626 ± 0.375, and the 8 Hz setting 8.000 Hz with 0.627 ± 0.371 (design 0.625 ± 0.375, a 12.0 dB swing). The fit residual is about 1%.
  - **Toggle take:** the tremolo comes and goes as switched (on from 5.95 s, off at about 7.2–8.3 and 9.4–11.0 s), and the gate mutes the noise before the first note from about 1.5 s. A click detector (second difference against the clean takes) flagged nothing. While the gate is open its on/off flips are bit-exact and can't be seen in the audio.
  - **Unexplained dips in the bypass take:** `stage3c_bypass.wav` has three dips of 6 to 8 dB (3.30–3.50 s, 4.10–4.40 s, 9.60–9.95 s). Each drops within 5–10 ms with a small step, then recovers over about 150–250 ms. No other take tonight has them, and neither do the Stage 2, 3a, and 3a v2 bypass takes. The gate take, the same build with the gate open, tracks the reference within 1 dB there. With all switches down the design is bit-exact in simulation, and the shape looks more like an intermittent analog contact (cable or jack) than anything in the FPGA. But this is not proven. Re-record a bypass take next session.
  - **By ear (Logan, Dec 2):** "it sounded good." No specific problems reported.
- **Stage 4 started before the 3a v2 and 3c home tests (Dec 3).** Logan chose to go ahead. The 3c lab build passed by ear and in the recording analysis (see `docs/decisions.md`, Dec 3).
- **Stage 4 (waveform display), simulated, ready for the lab as `stage4_waveform` (Dec 3, 2026):**
  - New modules: `vga_timing`, `waveform_capture`, `waveform_render`. `top` taps `in_data` and `lim_data` and drives the 14 VGA pins. sw[11:10] zoom, sw[13:12] time scale, sw[14] freeze. Design in `docs/decisions.md`, Dec 3.
  - `tb_vga_timing` passes: for three frames, measured in clocks, pix_en every 4 clocks, hsync low for 384 of every 3,200 clocks starting at x = 656, vsync low for 6,400 of every 1,680,000 starting at line 490, both idle high, 307,200 active pixels per frame, and one `frame_end` per frame at (0, 480).
  - `tb_waveform_capture` passes: trigger on the first sample ≥ 0 after arming; 3,000 samples swinging from exactly −16,384 to +16,384 don't retrigger; auto-trigger on exactly the 4,410th sample, in silence and in small noise; all 640 columns' min/max match a reference at 1, 4, 16, and 64 samples per column with ×1 to ×8 zoom, including ± full scale and the clamp edges; zoom and time-scale changes mid-capture are ignored; no swap during a capture or before `frame_end`; freeze drops captures and keeps the picture.
  - `tb_waveform_render` passes: every pixel of a full frame matches a reference model (gap fill, clamp rows, column 0, borders, center lines, black in blanking), and the syncs and colors stay aligned.
  - The benches caught all 26 deliberately broken RTL copies. One more mutation (taking the sync from the input register at stage 3 instead of stage 2) turned out to be equivalent, because `vga_timing` holds it for the whole pixel, so it isn't counted.
  - `tb_waveform_display` passes. It runs 1.1 s of the strummed part of the reference clip (from 15.4 s, at −6 dB like the lab input) through the real chain and the display, and writes four frames:
    - Bypass: the output pane matches the input pane pixel for pixel.
    - ×64 at ×1 and ×4: the output stays within its ceiling, and the input clamps at ×4.
    - Tremolo at 3 Hz and 64 samples per column: the output's span swings from 0.23 to 1.00 of the input's.
  - **Display images:** run `tb_waveform_display` (see `CLAUDE.md`), then `python3 scripts/frame_to_png.py sim/build/frame_<name>.txt sim/build/frame_<name>.png` for `bypass`, `dist_x1`, `dist_x4`, and `trem_t64`. They're in `sim/build/` (not committed).
  - All earlier unit benches still pass, and `tb_top` (all switches down bit-exact, plus every 3a and 3c phase) passes with the display in `top`. It also checks that the VGA syncs keep their periods.
- **Stage 4 lab build (`stage4_waveform`, Dec 3, 2026):** built with no RTL changes. The first build used the 3c code because the Stage 4 commit hadn't been pushed (see `docs/report-notes.md`); the rebuild is the real one. Timing met (WNS +0.770 ns, WHS +0.041 ns). Utilization: 1,795 LUTs, 1,547 registers, **2 Block RAM tiles** (2 RAMB36, as predicted; LUT as Memory unchanged at 12, so no LUTRAM fallback), 18 DSPs, 55 bonded IOBs, 0 latches.
  - **New worst path:** `capture/mem_reg_0` → `render/vga_b_reg[0]`, 8.76 ns with 9 logic levels, from the block RAM output through the render's color decision. Vivado appears to have moved the render's `cur` register into the block RAM's output register. Claude had predicted `level_meter` would stay the worst path. It meets timing with more margin than 3c's worst path; if a later stage adds logic here, add a pipeline register first.
  - `check_timing` lists 34 outputs and 17 inputs without I/O delays (LEDs, I2S, VGA, switches, button), as expected.
  - **On the board (Logan):** the monitor's menu reads 640x480 at 60 Hz. In bypass the two traces look the same. With the effects on, they show on the output (bottom) pane. Zoom, time scale, and freeze seem to work. Logan isn't sure the gate shows on the screen, but it sounds the same as in 3c. No new whine or buzz.
  - Recordings: `reports/audio/stage4_bypass.wav` (all switches down) and `stage4_x64.wav` (sw[3], sw[7:6]).
  - **Bypass vs. the reference clip:** the three 3c dips are gone. Only 5 of the 50 ms windows differ from the reference by more than 1 dB, at 5.60, 6.90, 17.0, and 19.05 s (the last spans two windows), and `stage3a_v2_bypass` and `stage3c_gate` have the same 5. Residual after gain matching is 20.5 dB below the signal (3c gate 20.5, 3a v2 20.6). Peak −7.65 dBFS, no clipping. Noise relative to the signal matches 3c and 3a v2 (−69 dB).
  - **No hum from the display:** the residual at 59.52, 119.05, and 178.57 Hz (the frame rate and its harmonics) is −94, −103, and −102 dBFS, at or below the 3c takes.
  - **Level:** loop gain is −7.8 dB vs. the reference, 1.7 dB lower than 3c (−6.0) and 3.4 dB lower than 3a v2 (−4.4). The bypass path is bit-exact in simulation, so this is most likely the Scarlett knobs, which aren't exactly repeatable between sessions.
  - **×64 vs. `stage3c_x64_nogate.wav`:** sample correlation 0.9993, and the residual after gain matching is 28.4 dB below the signal. It's 1.0 dB quieter in every 50 ms window (range −0.8 to −1.7 dB), which fits the lower loop gain. Peak −17.5 dBFS, no clipping. The hum tones are 1.7 dB lower than 3c, the same shift as the level.
- Next step: the real-guitar home tests of 3a v2, 3c, and Stage 4, all with the `stage4_waveform` flash image. The gate's look on the screen (sw[4] with sw[11:10] = `11`: noise on the input between phrases, a flat output) can be checked at home too.
