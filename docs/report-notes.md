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
- **2026-11-13, Stage 2 passthrough (lab):** The first build from the current repo worked on the board with no RTL changes. led[0] lit and audio passed through. Timing met (WNS +0.770 ns). Every Stage 2 module was written and simulated by Claude without Logan correcting the design. The real-guitar test at home is still pending.
- **2026-11-18, `fx_bypass` and `distortion` (Stage 3a, simulation only):** Both modules and their self-checking test benches passed on the first run. `tb_distortion` checks the DC transfer curve against the real-number formula (worst error 2.9 LSB), the low-pass response (10 kHz is 12.4 dB below 500 Hz), the drive ramp, full-scale inputs, and 20,000 random samples word for word against an integer model (0 mismatches). To check the benches can fail, Claude ran them against 10 broken copies of the RTL (no clamp, so wraparound; wrong level; one filter pole missing; drive not ramped; wrong cubic scale; miswired drive switch; fade 8x too fast; instant off; wrong shift; no sign extension). All 10 were caught, and an unchanged control copy passed.
  - Two small slips, both caught by Claude in the same session: the `distortion` instance in `top` was first named `dist`, a SystemVerilog keyword that Icarus rejects under `-g2012` (`CLAUDE.md` already warned about it). And the first `tb_top` run reported a distortion peak of 4.3 million, over the 2^21 ceiling. That number included the fade-in frames, when the full-scale dry signal is still in the mix, so it wasn't a bug in the RTL. But it meant the test's "reaches the ceiling" check wasn't testing the distortion. The check now uses only frames after the fade.

- **2026-12-02, `envelope_follower`, `noise_gate`, `sine_lfo`, `tremolo` (Stages 3b and 3c, simulation only):** All four modules, their benches, and the `top` changes were written in one session for a single lab build (`stage3c_gate_tremolo`). The gate thresholds were picked from a model of the envelope run on the reference clip at the lab input level, not guessed. Three slips, all caught by Claude's own benches before handoff: (1) the envelope's release stalled at 1 LSB instead of reaching 0, because the shift rounded the last step to zero; (2) Claude documented `sine_lfo`'s latency as 5 clocks when the pipeline it wrote takes 6; (3) `sine_lfo`'s output wasn't cleared on reset. To check the benches can fail, Claude ran them against 14 broken copies of the RTL (attack and release times, an off-by-one absolute value, no hysteresis, a hold that restarts at the wrong level, fade speeds, a wrong rate increment, a missing or wrong sine correction, the wrong tremolo depth, an inverted LED, an ignored rate switch). 13 were caught. The one missed applies the gate's gain one sample (22 µs) later, which the spec allows, so it is effectively the same design.
  - `tb_top` failed on its first run, from Claude's own test-bench mistake, not the RTL. Claude put the new gate and tremolo phases before the existing +6 dB limiter phase, which pushed that phase to a quieter part of the clip (peak −9.2 dBFS instead of −5.1). At +6 dB the signal no longer reached the clip point, so the limiter and clip LEDs never lit. Moving the limiter phase back to its old spot fixed it. One round; it cost one 17-minute run.
  - Lab result (Dec 2): built with no RTL changes and met timing. Claude's DSP estimate (18) was right this time. The recordings matched the design: the gate cut the quiet first second by 20 dB (30 dB with ×64) with no chopped notes, and the tremolo measured 1.500 and 8.000 Hz with gain 0.626 ± 0.375 and 0.627 ± 0.371 against a design of 0.625 ± 0.375. No clicks were found in the toggle take.
  - Logan chose to skip ahead of the 3a v2 home test to fit the schedule, so this build goes to the lab before the earlier stage has a real-guitar result.

- **2026-12-03, `vga_timing`, `waveform_capture`, `waveform_render` (Stage 4, simulation only):** All three modules passed their benches on the first run, and none needed an RTL fix. Logan wrote the design brief and asked Claude to push back before coding. Claude raised three points:
  - **BRAM budget:** the brief's 1–2 BRAM18 can't hold two buffers of 640 columns × 4 values × 8 bits (40,960 bits against 36,864), so the real cost is 2 RAMB36.
  - **Layout:** overlaying the traces would hide the ×64 output, about 12 rows tall, inside the input's band, so Claude proposed two panes.
  - **Zoom:** the choice between applying it at capture or at render trades RAM for responsiveness.
  
  Logan chose panes and zoom at capture. To check the benches can fail, Claude ran them against 27 broken copies of the RTL (sync position, polarity, and length; frame length; pixel-enable rate; an off-by-one in the hysteresis; no hysteresis; swapping at any `frame_end`; freeze ignored; min carried over between columns; reversed zoom; no clamp; an off-by-one in the auto-trigger; pairing the output with the wrong input; settings not held; writing the shown buffer; no gap fill; column 0; center line; RAM word latched early; no blanking; no divider; outputs a stage late). 26 were caught. The 27th turned out to be equivalent to the original, which Claude worked out from why it passed.
  - All the slips were in Claude's own test benches, all caught and fixed in the same session:
    - Twice the `vga_timing` bench read its counters in the same time step that updated them (a race), and reported one `frame_end` too few.
    - The capture bench's hysteresis test started with the trigger still armed from earlier random data, so the first swing above zero was a real trigger. The RTL was right.
    - The display bench's first version ran out of clip, because it kept feeding samples while waiting for a buffer swap. Its bypass frame also landed in the quiet gap before the strum and showed flat lines. Claude saw that only by turning the frame into an image and looking at it.
  - The display bench (the clip through the real chain and the display, saved as PNG) showed what a pixel-level bench can't: that the pictures look like an oscilloscope. Bypass panes identical, ×64 squared off, and the 3 Hz tremolo envelope visible at 0.93 s per screen.
  - Adding the display made `tb_top` take 22 minutes instead of 17. All switches down is still bit-exact. Nothing in Stage 4 has been on hardware yet.

## Problems that needed several rounds of debugging

_None yet._

- **2026-11-18, Stage 3a lab build (`scripts/build_stage.tcl`):** Claude named the Stage 3 builds `stage3a_distortion` and so on without checking the build script. The script's name check accepted only digits after `stage`, so the lab build stopped with "must look like stageN_short_name". Logan hit it in the lab. Claude changed the check to allow one letter after the number and tested it in `tclsh` against the old and new names. One round. Simulation couldn't catch this: the Tcl scripts only run in the lab.

## Issues found on hardware but not in simulation

- **2026-11-18, `distortion` tuning (Stage 3a lab, `stage3a_distortion`):** Built and ran with no RTL changes and met timing (WNS +0.818 ns). The lab recordings showed the board did exactly what the RTL says: a float model of the distortion predicted the RMS change within 0.3 dB (+2.6 vs. +2.4 measured at ×4, +11.6 vs. +11.3 at ×32).
  - The design was tuned for a full-scale input, but the Pmod's ADC gets the reference clip about 6 dB lower in the lab. At ×4 only 0.2% of samples reached the clipper's limit.
  - ×32 measured +1.5 dB at 250–500 Hz and −2.3 to −2.7 dB at 0.5–2 kHz relative to clean (the "muddy" sound), and was 11.3 dB louder than bypass. The corrected lab note had predicted about +7 dB at full-scale input.
  - Other results: no clicks at any of the 6 switch changes in the toggle take. Bypass noise and hum relative to the signal matched Stage 2 (41.8 dB). The quiet first second rose by 21.5 dB at ×32, as designed (the 3b gate is meant for this).
  - Revision lab result (Nov 20): the fixes worked as designed. Each setting's level landed within 0.1 dB of the +3 dB target (+3.0/+3.1/+3.1). The 0.5–2 kHz scoop was removed, hiss at the top setting fell about 10 dB, and timing still met. Claude's DSP estimate was off again in the other direction: it predicted 13, and Vivado used 11. Logan's verdict by ear: "much better" in general, ×8 is noticeable, and the faint 0.4 ms bend at a drive change in the toggle take is not audible. The tuning took two lab builds; the second fixed what Logan heard in the first.
  - Revision (`stage3a_dist_v2`, Nov 19): it took two test-bench fixes, both Claude's own errors, not RTL bugs. (1) The ceiling check used the current level, but while the level ramps down, the low-pass still carries samples made at the higher level. (2) `tb_top` started its ceiling check after the 256-frame fade, but the level ramp needs about 530 frames to land exactly. The 8 mutations were all caught.
  - Simulation couldn't catch this, because nothing in the test benches judged the sound. Claude also underestimated the DSP count: it said 7 new, and the build used 8 (10 total), because it forgot `fx_bypass`'s multiply.

- **2026-12-02, unexplained dips in `stage3c_bypass.wav` (Stage 3c lab):** The all-switches-down take has three level dips of 6 to 8 dB (at 3.3, 4.1, and 9.6 s) that drop within 5–10 ms and recover over about 200 ms. No other take from the same session or earlier sessions has them, and the gate take (same build, gate open) tracks the reference within 1 dB at the same points. The bypass path is bit-exact in simulation, and the shape suggests an intermittent analog contact. The cause is not found. Claude found the dips only because the first tremolo and toggle analysis, which used the bypass take as its baseline, gave odd results: the toggle take looked up to 7.8 dB *louder* than bypass, which neither effect can do. Comparing every take with the reference clip showed the bypass take was the odd one. Lesson: compare with the reference clip, not just with another take.

_None yet._

## Places where Logan had to step in or correct the AI

- **2026-11-18, `distortion` sound (Stage 3a lab):** Logan's ear test found the first distortion design poorly tuned: sw[3] alone (×4) "barely did anything", ×8 was hard to notice, and ×32 was "very strong, dark and muddy". Claude's simulations all passed, because they checked that the RTL matched Claude's spec, not that the spec sounded good at the real input level. See the next section for the analysis. Logan approved the three fixes Claude proposed.

- **2026-11-18, Stage 3a lab note (docs):** Claude's lab instructions said the distortion takes would be quieter than the clean take, because the effect peaks at −12 dBFS. Logan pointed out that a level estimate puts them about the same at ×4 and about 7 dB louder in RMS at ×32. Claude checked with a float model on the reference clip (RMS vs. clean: +0.6, +3.5, +5.4, +6.5 dB for ×4 to ×32) and fixed the note. Claude had treated the lower peak level as a lower loudness and ignored how clipping raises the average level, even though its own decision entry said heavy clipping brings the RMS close to the peak.

## Goals the AI could not complete

_None yet._

## Other observations

- **2026-11-13, stale repo on the lab PC (Stage 2):** The first `stage2_passthrough` build came from a lab clone that hadn't been pulled since Stage 1, so Vivado built the Stage 1 LED-test `top`. A `git pull` and rebuild fixed it. This was a workflow slip, not a code bug, but nothing in the build scripts would have caught it. The handoff already says to pull first.
- **2026-11-13, Stage 2 passthrough recording analysis:** Claude compared `reports/audio/stage2_passthrough.wav` (all switches down) to `sim/clips/reference_clean.wav`, using the right channel (Scarlett Input 2). The Scarlett knobs were at about 3 o'clock (headphone) and 2 o'clock (Input 2 gain).
  - **Level:** peak −0.10 dBFS, RMS −21.92 dBFS (reference: −0.10 and −21.66). Gain vs. the reference is −0.26 dB, steady within ±0.02 dB across the clip.
  - **Clipping:** none. Only one sample reaches the peak and there are no flat tops.
  - **Noise and hum:** the silent lead-in is −63.4 dBFS RMS, but that is the reference clip's own noise played through the loop. Subtracting the gain-matched reference leaves −73.5 dBFS (above 20 Hz). The 60, 120, and 180 Hz levels match the reference within 0.5 dB, so the loop adds no hum.
  - **Frequency response:** flat within ±0.06 dB from 100 Hz to 5 kHz, −0.3 dB at 40 Hz, −0.2 dB at 18 kHz. Coherence is 1.000 from 40 Hz to 4 kHz.
  - **Phase:** a low-frequency phase lead (+23° at 40 Hz, +10° at 80 Hz) typical of AC-coupling high-pass filters in the analog path (Scarlett and Pmod). Because of this, a plain sample-by-sample difference is only 20 to 29 dB below the signal. After correcting for the measured linear response, the residual is 46 dB below the signal, and the part of the output not explained by the input is 40 dB down. So the loop is linear and clean. It is not bit-exact, which no analog loop could be.
  - **Timing:** the recording trails the reference by 130 samples (2.95 ms), which includes GarageBand's latency compensation and the converters' delays. The fractional delay wanders by less than one sample, and the clock drift is 0.6 ppm (the design's Fs is 44,100.011 Hz). There are no dropouts, repeated samples, or slips.
  - **Gain switches:** the small-signal gain rises by +6.02 dB from sw[0] to sw[1] and +5.95 dB from sw[1] to sw[1:0], which matches the 6 dB steps. At +6 dB and above, the loud notes saturate (flat tops) as expected. With sw[2] (limiter) at +18 dB, the takes are still flat-topped because `input_gain` saturates before the limiter. Since the exports are normalized, the limiter's −1 dBFS ceiling can't be checked from these files.
- **2026-11-13, GarageBand normalizes exports (lab recordings):** All six files (the reference clip and the five Stage 2 takes) have exactly the same peak sample, 8,292,139 (−0.10 dBFS). GarageBand's Auto Normalize rescales each export, so absolute level, the limiter ceiling, and gain changes between unclipped takes can't be measured from these files. Found by Claude during analysis, not caught when the reference clip was first checked on Nov 12.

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
