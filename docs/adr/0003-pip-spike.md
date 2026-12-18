# ADR 0003: Picture in Picture spike (UC-29)

Status: accepted (S01). The spike passed on the owner's iPad 6; UC-29 stays in 1.0.

Question: can the app show self-rendered live values in system Picture in Picture on an iPad 6th generation (iPadOS 17.7) while a full-screen YouTube video plays? The spike (`app/Rower/Spikes/PiPSpike/`) renders a SwiftUI view once per second with `ImageRenderer` into `CMSampleBuffer`s and shows them through `AVPictureInPictureController` with a sample-buffer content source (public API only). An optional "Keep alive with silent audio" toggle mimics the background audio the real app will have.

Pass criteria (UC-29 AC7), over 30 minutes: PiP stays stable and updates every second; the YouTube video keeps playing with sound; the battery drops by at most 10 percentage points; the thermal state never exceeds fair. If any criterion fails, UC-29 is dropped and the spike folder is deleted (see [`docs/development.md`](../development.md)).

Note: the spike is compiled only in Debug builds (`#if os(iOS) && DEBUG`), so the energy measurement runs on an unoptimised (-Onone) build. The numbers may be slightly worse than in Release; a marginal failure should be judged with that in mind.

## Result

- Date / device / iPadOS version: 2026-11-20, iPad 6th generation, iPadOS 17.7.10; Debug build, launched from the Home Screen (no debugger attached)
- Mode: "Keep alive with silent audio" off
- Run time: 1:13:38 (content elapsed 1:10:15)
- Battery start / end / drop (5 % steps): 50 % / 45 % (lowest 45 %) / 5 percentage points
- Worst thermal state: nominal
- Frames enqueued / failed: 4262 / 0
- PiP stable, YouTube kept playing: yes; PiP stayed visible and kept updating (owner: "PiP funktioniert gut")
- Energy verdict: PASS
- Decision: PASS. UC-29 stays in 1.0. The silent-audio keep-alive is not needed for PiP to keep updating.
- Production code: `Features/PiP/` (S11); the spike was removed.
