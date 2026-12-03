# Decisions Log

Newest entries at the top. Each entry records what was decided, why, and what it replaces, if anything. Update `docs/handoff.md` to match.

## Template

```markdown
### YYYY-MM-DD: <short title>
- **Decision:**
- **Why:**
- **Replaces:**
```

---

### 2026-12-03: Start Stage 4 before the 3a v2 and 3c home tests
- **Decision:** Stage 4 (waveform display) starts now. The real-guitar home tests of `stage3a_dist_v2` and `stage3c_gate_tremolo` are still owed.
- **Why:** The 3c lab build passed by ear ("it sounded good") and by the recording analysis (gate and tremolo matched the design; no clicks). With the project due Dec 9, Logan chose to keep building. Stage 4 doesn't change the audio path (all switches down stays bit-exact), so the home tests still cover the same audio. The `stage4_waveform` flash image can serve for them.
- **Replaces:** The rule in `CLAUDE.md` and the handoff to finish each stage, including its home test, before starting the next. This is an exception, like Dec 2's.

### 2026-12-03: Stage 4 waveform display design
- **Decision:**
  - **Clocking:** no new clock domain. All VGA logic runs on the 100 MHz clock with a 25 MHz pixel enable (one clock in four), and the VGA outputs are registered. 640x480 timing on 800 x 525 totals: H 640/16/96/48, V 480/10/2/33, both syncs active low. At 25.000 MHz instead of 25.175 MHz, the line rate is 31.25 kHz and the frame rate 59.52 Hz, which monitors normally accept. **Fallback** if a monitor refuses it: a 25.175 MHz MMCM output (a second MMCM, or a second output of the audio one, if its VCO allows), with the VGA logic moved to that clock and the capture RAM read on it.
  - **Modules:** `vga_timing` (counters, syncs, active, x, y, a `frame_end` pulse at the start of vertical blanking), `waveform_capture` (trigger, min/max per column, the double-buffered RAM), `waveform_render` (draws the traces).
  - **What's captured:** the input before `input_gain` (`in_data`) and the final output (`lim_data`), paired by their valid strobes. The input is latched on `in_valid`, and each `lim_valid` pairs the output with it (the chain takes at most 39 clocks; samples are 2,267 apart).
  - **Layout: two panes, not one overlaid center line** (Logan's choice after Claude's pushback). The input is green in the top 240 rows (center row 120) and the output is yellow in the bottom 240 rows (center row 360). Gray border around the screen and between the panes, dim gray center lines. Overlaid, the ×64 output (about 12 rows tall at ×1) would sit inside the input's band and be hidden.
  - **Scale:** each sample is shifted right by 16 − zoom and clamped to ±118 rows, so the trace stops at the pane edge instead of wrapping. At ×1, full scale would be 128 rows, so samples above 0.92 of full scale clamp.
  - **Zoom at capture** (Logan's choice): sw[11:10] picks ×1, ×2, ×4, ×8 (shifts only). A zoom change shows from the next capture on (up to about 1 s at the slowest time scale), and it doesn't rescale a frozen picture.
  - **Time scale:** sw[13:12] picks 1, 4, 16, or 64 samples per column (14.5 ms, 58 ms, 232 ms, 0.93 s across the screen). Each column stores the min and max of both traces, so the long settings show the envelope. Time scale and zoom are held for the whole capture.
  - **Trigger:** rising zero crossing of the input with hysteresis. It arms below −16,384 (−54.2 dBFS) and fires on the next sample at or above 0. If there's no trigger for 4,410 samples (100 ms), a capture starts anyway.
  - **Buffers:** 2 x 640 columns of {in max, in min, out max, out min}, 8 bits each, in one block RAM addressed {buffer, column} (2,048 x 32). A capture writes the back buffer. Once finished, it waits for `frame_end` and then swaps, so a frame never mixes two captures.
  - **Freeze (sw[14]):** finished captures are dropped instead of swapped, so the picture stays as it is. sw[15] stays unused.
  - **Drawing:** each column fills from its min to its max, and on to the previous column's span (lo = min(min, prev max), hi = max(max, prev min)), so the trace has no gaps.
  - **Budget:** 0 new DSPs. **2 RAMB36** (2 of 50 BRAM tiles), not the 1–2 BRAM18 first aimed for. The data is 2 x 640 x 4 x 8 = 40,960 bits, more than 2 BRAM18 (36,864), and a 2,048-deep x 32 RAM maps to two RAMB36. The RAM has a synchronous read and `ram_style = "block"`, so it shouldn't fall back to LUTRAM. Echo (Stage 5) keeps 48 tiles, enough for about 1.5 s at 24 bits.
- **Why:** One clock domain means no new crossings and nothing new for the timing constraints. Min/max columns let one 640-column buffer show anything from a single cycle to almost a second. Double buffering with the swap in blanking avoids tearing. The panes and zoom-at-capture choices are explained above.
- **Replaces:** "The VGA waveform uses small dual-port RAM buffers" in the initial design decisions now has these details. sw[15:10] were unused.

### 2026-12-02: Stages 3b and 3c in one lab build, before the 3a home test
- **Decision:**
  - 3b (`envelope_follower`, `noise_gate`) and 3c (`sine_lfo`, `tremolo`) are built and lab-tested together as one build, `stage3c_gate_tremolo`. Each effect has its own `fx_bypass`, so if one misbehaves on the board its switch stays off and the other can still be tested.
  - Work goes ahead before the real-guitar home test of `stage3a_dist_v2`. That test is still owed.
  - Chain: input gain → noise gate → distortion → tremolo → limiter (unchanged from Nov 18).
  - **Noise gate (sw[4], led[4] = gate on and closed):** peak envelope follower (attack 0.36 ms, release 11.6 ms time constants, shifts only). Opens at −50 dBFS, starts closing only after the envelope stays below −56 dBFS for 46 ms (2,048 samples). The gain fades up in 1.5 ms and down in 93 ms, linearly, from unity to fully muted. Open = bit-exact. The levels are fixed and measured at the gate input, after the input gain.
  - **Tremolo (sw[5], sw[9:8] rate, led[5] lit during the LFO's louder half):** gain = 0.625 + 0.375 sin, so the volume swings between unity and a quarter (−12 dB). Rates 1.5, 3, 5, 8 Hz. The sine is a parabola with one correction step (within 0.12% of a true sine), from a 32-bit phase accumulator advanced once per sample, so rate changes don't click.
  - No depth control, no gate threshold control, no other extra features.
  - `tb_top` now uses 0.6 s of the reference clip (was 0.5 s) to fit the gate and tremolo phases. The `wav_to_hex.py` command in `CLAUDE.md` changed to match.
- **Why:** Logan wants to build and lab-test both effects tonight, Dec 2, a week before the Dec 9 due date. The thresholds come from the reference clip at the lab input level (about 6 dB below the clip): its quiet first 0.7 s peaks at about −60 dBFS (envelope), the handling noise before the first note at about −42 to −52 dBFS, and the long note tail around 12–15 s stays above about −46 dBFS. The 93 ms fade-out and the hold keep note tails from being chopped.
- **Replaces:** The separate 3b (`stage3b_gate`) and 3c (`stage3c_tremolo`) lab builds in "Stage 3 split into three lab builds" below. The schedule and the rest of the build order are unchanged.

### 2026-11-18: Stage 3a distortion revised after the first lab test
- **Decision:**
  - **Drive range** moves up one step: sw[7:6] = 00 ×8, 01 ×16, 10 ×32, 11 ×64 (was ×4 to ×32). The drive is now Q8.10 so ×64 still fits an 18-bit multiplier input.
  - **High-pass before the clipper:** one pole at 400 Hz, so the low strings don't swamp the clipper.
  - **Output level per drive setting,** ramped with the drive: 0.214, 0.143, 0.109, 0.092 of the clipper's full output. Each sets the RMS about 3 dB above clean at the Stage 3a lab input level, and the effect peaks at −13.4 dBFS (×8) down to −20.7 dBFS (×64). Replaces the fixed 1/4 level (−12 dBFS peak).
  - The 5 kHz two-pole low-pass is unchanged. Raise it only if the revised build still sounds dark.
  - Rebuild as `stage3a_dist_v2`.
- **Why:** In the first lab build (`stage3a_distortion`), Logan heard sw[3] (×4) barely do anything, ×8 hard to notice, and ×32 very strong, dark, and muddy. The recordings matched the RTL's float model within 0.3 dB, so the hardware was fine and the design choices were wrong:
  - The signal reaches the FPGA about 6 dB below the reference clip, so at ×4 only 0.2% of samples reached the clipping point (+2.4 dB RMS, mostly just louder).
  - At ×32 the 250–500 Hz band rose 1.5 dB and 0.5–2 kHz fell 2.3–2.7 dB, which explains the mud.
  - ×32 was 11.3 dB louder than bypass.
  - In the model, the high-pass brings ×32's 0.5–2 kHz back to clean levels. Logan approved all three changes.
- **Replaces:** The drive range and fixed −12 dBFS level in "Stage 3a distortion design" below. The crossfade bypass and the low-pass are kept.

### 2026-11-18: Stage 3a distortion design
- **Decision:**
  - Every effect is bypassed through its own `fx_bypass`, which crossfades dry to wet linearly over 256 samples (5.8 ms). At the dry end the output is the dry sample exactly, at the wet end it is the wet sample exactly, and in between it always lies between the two, so it can't overflow. The effect itself keeps running while bypassed, so its filters are settled when it is turned on.
  - `distortion`: drive (x4, x8, x16, x32 from sw[7:6], ramped with a 1.5 ms time constant like `input_gain`), clamp to full scale, cubic soft clip y = 1.5u − 0.5u³, scale by 1/4 so the effect peaks at 2^21 (−12 dBFS), then two cascaded one-pole low-pass filters at 5 kHz each (−2.5 dB at 3 kHz, −12.4 dB at 10 kHz).
  - The −12 dBFS ceiling is a starting guess for a level close to the clean signal: the clean reference clip has an RMS of −21.7 dBFS, and heavy clipping pushes the RMS of the effect to within a few dB of its peak. Estimated on the whole reference clip (float model), the effect's RMS level compared with the clean signal is +0.6 dB at ×4, +3.5 dB at ×8, +5.4 dB at ×16, and +6.5 dB at ×32. Change it if Logan reports a big level jump.
  - `tb_top` now uses 0.5 s of the reference clip (was 0.4 s) to fit the distortion phases. The `wav_to_hex.py` command in `CLAUDE.md` changed to match.
- **Why:** The crossfade gives click-free on/off switching for every Stage 3 effect with one shared module, and keeps all-switches-down bit-exact. A cubic clipper is smooth (no hard corners, so less harsh) and needs only two multiplies. The low-pass removes the fizzy upper harmonics that clipping adds.
- **Replaces:** None.

### 2026-11-18: Stage 3 split into three lab builds, with controls
- **Decision:**
  - Stage 3 is built and tested in three steps, each its own lab build:
    - **3a** `fx_bypass` and `distortion` (`stage3a_distortion`).
    - **3b** `envelope_follower` and `noise_gate` (`stage3b_gate`).
    - **3c** `sine_lfo` and `tremolo` (`stage3c_tremolo`).
  - Signal chain: input gain → noise gate → distortion → tremolo → limiter.
  - Controls: **sw[3]** distortion on, **sw[7:6]** distortion drive, **sw[4]** noise gate on, **sw[5]** tremolo on, **sw[9:8]** tremolo rate.
  - LEDs: **led[3]** distortion on, **led[4]** gate closed, **led[5]** blinks at the tremolo rate.
  - All switches down stays bit-exact passthrough. Every on/off change is ramped so it doesn't click.
- **Why:** Logan chose the split so each lab build adds one effect, and a problem on the board points to one or two new modules. The gate goes before the distortion because the distortion's drive raises the noise floor by up to 21.5 dB.
- **Replaces:** The single Stage 3 in the build order. The planned chain gains the tremolo after the distortion.

### 2026-11-13: Turn off GarageBand Auto Normalize for lab recordings
- **Decision:** Before recording or exporting lab takes, turn off Auto Normalize in GarageBand (Settings > Advanced). Keep the Scarlett knobs the same for every take in a session, and note their positions.
- **Why:** Every Stage 2 export and the reference clip peaked at exactly the same sample value (−0.10 dBFS), so GarageBand had rescaled each file. That hides absolute level, the limiter's −1 dBFS ceiling, and level changes between takes.
- **Replaces:** None. Exports were normalized by default before.

### 2026-11-12: Stage 2 clocking and clock domains
- **Decision:**
  - `clock_gen` instantiates an MMCME2_BASE directly (no Clocking Wizard IP): 100 MHz / 9 × 63.25 = 702.78 MHz VCO, / 31.125 = **22.579206 MHz MCLK**.
  - A counter on MCLK makes SCLK = MCLK/8 and LRCK = MCLK/512, so **Fs = 44,100.011 Hz** (+0.25 ppm).
  - MCLK goes to each JA MCLK pin through its own ODDR (D1 = 1, D2 = 0). SCLK and LRCK are counter bits, used as enables inside the FPGA and never as clocks.
  - The I2S logic runs on MCLK. Processing runs on the 100 MHz board clock.
  - Samples cross in both directions through a new module, `cdc_sample`: the source holds the word and flips a toggle bit, the toggle goes through a 2-flip-flop `ASYNC_REG` synchronizer, and the destination copies the held word.
  - The reset, the MMCM lock, btnC, and the switches have their own synchronizers.
  - The XDC declares `sys_clk_pin` and the MMCM clock asynchronous.
  - Delay through the chain is exactly one frame: `i2s_tx` latches the processed sample at the next frame start, and both output channels carry it.
- **Why:** MCLK must be 512 Fs for 24-bit data (see the I2S timing spec entry). A primitive in the RTL keeps the design in plain Verilog files with no generated IP to manage in the lab. Processing on 100 MHz keeps the handoff's 2,267-cycle budget.
- **Replaces:** None. `cdc_sample` was not in the handoff's Stage 2 list. It was added so the crossing logic is written and tested once.

### 2026-11-12: Stage 2 controls, LEDs, and processing behavior
- **Decision:**
  - **sw[1:0]** set the input gain: 0, +6, +12, or +18 dB. The gain ramps, settling within 1% of the change in about 7 ms.
  - **sw[2]** turns on the output limiter: −1 dBFS ceiling, fast attack (gain × 7/8 per over-ceiling sample, with a hard clip on that sample), and release with a 46 ms time constant. When it's turned off, it fades back to unity.
  - **btnC** resets the audio path.
  - **led[0]** = MMCM locked. **led[1]** = limiter reducing gain. **led[2]** = input gain saturated (both held on 100 ms). **led[15:8]** = input peak meter: led[8] lights at −42 dBFS, then one LED per 6 dB, and led[15] at −1 dBFS.
  - All switches down is bit-exact passthrough. sw[15:3], led[7:3], and btnU/L/R/D are free for Stage 3.
- **Why:** The bypass case must be bit-exact so a passthrough recording can be compared to the reference clip. The meter shows the ADC is working even when the output is silent, which Claude can't hear.
- **Replaces:** None.

### 2026-11-12: Simulation models for Xilinx primitives
- **Decision:** `sim/models/` holds behavioral stand-ins for `MMCME2_BASE`, `BUFG`, and `ODDR`, so Icarus can simulate the same RTL that Vivado builds. The Icarus commands in `CLAUDE.md` add `-y sim/models -Y .v`. The Vivado scripts only add `rtl/*.v`, so the models never reach the build.
- **Why:** Icarus doesn't have the Xilinx unisim library. Using `ifdef` around the primitives would make the simulated RTL differ from the built RTL.
- **Replaces:** The old compile-check command without `-y sim/models`.

### 2026-11-12: Pmod I2S2 jumper on SLV (slave)
- **Decision:** Set the Pmod I2S2 MST/SLV jumper to **SLV** before powering the board.
- **Why:** The FPGA drives the A/D LRCK and SCLK pins. In master mode the CS5343 would drive those same pins, and the two outputs would fight. The CS5343 selects its mode with a pull-up or pull-down on SDOUT (Table 1), which is what the jumper sets. The datasheet doesn't say when the chip reads that resistor. It likely happens at power-up, as with the master-mode speed pins, so set the jumper with the board off.
- **Replaces:** None.

### 2026-11-12: I2S timing spec for the Pmod I2S2 (CS5343 ADC, CS4344 DAC)
- **Decision:** `i2s_rx`, `i2s_tx`, and the test bench ADC/DAC models follow this spec, taken from the datasheets (CS5343/4 DS687F5: Figures 1 and 4, Tables 1, 2, 5, "System Clocking and Serial Audio Interface"; CS4344/5/8: Figures 3 and 7, Table 1, "Switching Characteristics - Serial Audio Interface", section 4.2.1). The test bench models are written from this entry, not from the RTL.
  - **Format:** Both chips use I2S, 24-bit two's complement, MSB first.
  - **LRCK polarity:** LRCK **low = left**, LRCK high = right (CS5343 Figure 4, CS4344 Figure 7).
  - **One-SCLK delay:** LRCK changes on an SCLK falling edge. The SCLK rising edge right after that LRCK edge carries no data. The **MSB is latched on the 2nd SCLK rising edge** after the LRCK edge, and the LSB on the 25th. The remaining slots of each 32-SCLK half frame are don't-care.
  - **CS5343 (ADC, slave):**
    - It changes SDOUT after an SCLK rising edge. The receiver latches SDOUT on the **SCLK rising edge**.
    - SDOUT is only guaranteed valid from 10 ns before each rising edge (t_stp ≥ 10 ns) to 40 ns after it (t_hld ≥ 40 ns). Outside that window it may be changing.
    - LRCK must change within ±20 ns of an SCLK falling edge (t_slrd).
    - Slave mode at 44.1 kHz: MCLK/LRCK = 512× with SCLK/LRCK = 64× is allowed (Table 2). SCLK period must be at least 1/(64 Fs), SCLK duty cycle 45–55%, and LRCK duty cycle 40–60%. MCLK at 512× must have a period of 36–488 ns, with a duty cycle of 40–60%.
    - Master or slave mode is set by a 10 kΩ pull-up (master) or pull-down (slave) on SDOUT (Table 1). On the Pmod this is the MST/SLV jumper.
  - **CS4344 (DAC, always slave):**
    - It samples SDIN on the **SCLK rising edge**, with SDIN setup ≥ 20 ns and hold ≥ 20 ns.
    - LRCK must change at least 20 ns away from any SCLK rising edge on both sides (t_slrd and t_slrs), so the transmitter changes LRCK and SDIN on SCLK falling edges.
    - SCLK high and low must each be ≥ 20 ns, with a duty cycle of 45–55%. LRCK duty cycle 45–55%.
    - 22.5792 MHz MCLK at 44.1 kHz is the 512× entry in Table 1.
    - **24-bit data at 512× needs External SCLK mode.** Internal SCLK mode at 512× gives 16-bit data only. The chip enters External SCLK mode after 16 rising edges on DEM/SCLK in one LRCK period, so the FPGA must drive SCLK (64 Fs gives 64 edges per frame).
  - **FPGA timing used:**
    - MCLK = 22.5792 MHz (512 Fs). SCLK = MCLK/8. LRCK = MCLK/512. LRCK and SCLK both change on the same MCLK edge, so LRCK edges line up with SCLK falling edges.
    - The transmitter changes SDIN one MCLK after an SCLK falling edge, giving about 133 ns of setup and 222 ns of hold at the DAC.
    - The receiver captures SDOUT on the MCLK falling edge about 22 ns after the internal SCLK rising edge. That point falls inside the CS5343's guaranteed valid window (−10 ns to +40 ns around the edge), for any round-trip pin and board delay from 0 to about 30 ns (the test bench covers 0, 10, 27, and 5 ns).
  - **Pmod I2S2 pins** (Digilent's Arty A7 Pmod I2S2 demo, `Arty-A7-35-Master.xdc` and `axis_i2s2.v`): 1 D/A MCLK, 2 D/A LRCK, 3 D/A SCLK, 4 D/A SDIN, 7 A/D MCLK, 8 A/D LRCK, 9 A/D SCLK, 10 A/D SDOUT. Digilent's demo also uses 512× MCLK, SCLK = MCLK/8, and both chips in slave mode.
- **Why:** The RX and TX must match the chips, and a test bench model copied from the RTL would share its mistakes. Sampling at the SCLK rising edge itself would leave little setup margin against the CS5343's 10 ns minimum.
- **Replaces:** None.
- **Not verified:** Digilent's Pmod I2S2 reference manual (digilent.com returned 403), so the jumper's silkscreen label (SLV) has not been checked against the manual.

### 2026-11-08: Program the board's flash for home testing
- **Decision:** For tests at home, write the stage's `.mcs` to the Basys 3 Quad-SPI flash in the lab and set JP1 to QSPI. openFPGALoader from the Mac stays an untested fallback.
- **Why:** Flash programming worked in Stage 1, and the board then needs no computer to load the design.
- **Replaces:** The open choice between flash and openFPGALoader in "Testing locations".

### 2026-11-08: Vivado project and builds come from Tcl scripts
- **Decision:** `scripts/create_project.tcl` creates the project in `vivado/` and links the repo's sources. `scripts/build_stage.tcl <stage>` runs the full build and writes the bitstream and reports with the handoff's names. The constraints set SPI x4 flash configuration, and the build also writes a `.mcs` flash image to `vivado/` (not committed). Steps are in the handoff under "Lab steps".
- **Why:** The same steps every time, no manual file copying, and output names that always match the handoff. The flash image lets the board load the design at power-up for home testing.
- **Replaces:** Creating the project and copying outputs by hand in the Vivado GUI.

### 2026-11-08: Synchronize button inputs before use
- **Decision:** Buttons pass through a two-flip-flop synchronizer before they drive logic. In Stage 1, btnC is synchronized and then used as a synchronous reset for the blink counter.
- **Why:** Buttons are asynchronous to the 100 MHz clock. CLAUDE.md requires synchronizing signals that cross clock domains.
- **Replaces:** None.

### 2026-11-04: Reference clip format
- **Decision:** `sim/clips/reference_clean.wav` must be 44.1 kHz and either mono or have the guitar on both left and right.
- **Why:** The Scarlett normally records Input 2 on the right channel, but the design processes the left channel only. A right-only clip would reach the design as silence. 44.1 kHz matches the design's sample rate.
- **Replaces:** No format was set before.

### 2026-11-04: Commit lab recordings from the Mac
- **Decision:** The lab PC commits only the bitstream and reports. The Mac records the Pmod output, then pulls the lab PC's outputs, commits the recording to `reports/audio/stageN_<short-name>.wav`, and pushes. Short lab recordings are allowed in the repo alongside bitstreams and text reports.
- **Why:** The recording is made on the Mac, so committing it there avoids moving it to the lab PC. Pulling first avoids conflicts with the lab PC's push.
- **Replaces:** The earlier step where the lab PC committed the recording along with the bitstream and reports.

### 2026-11-04: Lab test setup records the Pmod output on the Mac
- **Decision:** In the lab, the Mac plays the reference clip (`sim/clips/reference_clean.wav`) through the Scarlett headphone out into the Pmod line in. The Pmod line out returns through a 3.5mm stereo to dual 1/4" TS cable (one TS plug only) into Scarlett Input 2 and is recorded on the Mac. Direct Monitor and INST are off. Logan listens on wired headphones and commits short recordings as `reports/audio/stageN_<short-name>.wav` for Claude Code to analyze for clipping, noise, level, and effect behavior. If there is hum or buzz, power and program the Basys 3 from the Mac with openFPGALoader. A real-guitar test at home is still required for each stage.
- **Why:** Recording the output gives Claude evidence it can measure, since it cannot hear the board. The same input every time makes builds comparable.
- **Replaces:** The earlier lab setup in "Test locations" below, where a laptop or phone played the clip into the Pmod and the output went to a speaker or headphones with nothing recorded.

### 2026-11-04: Two-computer workflow through GitHub
- **Decision:** Claude Code runs on the Mac and writes and simulates the code. Logan builds in Vivado on a lab PC. GitHub moves files between them. Vivado links to the repo's source files instead of copying them, if the lab allows it. Verilog is only edited on the Mac.
- **Why:** Vivado is not available on macOS, and keeping one copy of the source avoids mismatched versions.
- **Replaces:** Separate chats in a Claude Project.

### 2026-11-04: Track bitstreams, ignore other Vivado output
- **Decision:** Commit `bitstreams/*.bit` and text reports. Ignore the Vivado project and all other generated files.
- **Why:** Bitstreams let the board be reprogrammed away from the lab and show the history of each tested stage. The rest can be rebuilt from source.
- **Replaces:** None.

### 2026-11-04: Test locations
- **Decision:** Test with a recorded guitar clip in the lab and with a real guitar through the Scarlett at home.
- **Why:** The full guitar setup is at home. A recorded clip allows quick checks right after a build.
- **Replaces:** None.

### 2026-11-04: Simulate with Icarus Verilog
- **Decision:** Use Icarus Verilog (`iverilog`, `vvp`) on the Mac for all test benches.
- **Why:** It is already installed and works without Vivado.
- **Replaces:** None.

### 2026-11-04: Initial design decisions
- **Decision:** Verilog in Vivado. 44.1 kHz, 24-bit audio. Process the left channel only and copy it to both outputs. Fixed effect order with a bypass for each effect. Switches turn effects on and off, and an optional mouse adjusts values. VGA waveform uses small dual-port RAM buffers.
- **Why:** See `docs/handoff.md`, "Design decisions".
- **Replaces:** None.
