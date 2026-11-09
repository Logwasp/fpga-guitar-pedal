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
