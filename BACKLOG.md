# MacAmp Fork backlog

## Performance

- [x] PERF-001 Speed up large playlists and incremental library edits
Progress: 2027-01-01 — DONE. In 96b6539, adding 18,980 prepared entries took 46.3 ms of median CPU time versus 4,551.1 ms in 0.23. Five single-title saves took 16.2 ms versus 309.1 ms. Playback footprint rose slightly in this first comparison.
Task Context: PlaylistModel and LibraryDatabase repeated work for each group of tracks or small library change.
Task DOD: Measure batch additions, metadata edits and incremental saves against 198b550. Verify the saved library round trip and report playback and artwork memory separately.
Priority: P2
Size: M
Depends on:
Agent: human
Docs: scripts/perf/README.md, CHANGELOG.md
Verify: Build Release as described in scripts/perf/README.md and run `scripts/perf/run.sh`.

- [x] PERF-002 Reduce steady playback CPU and memory
Progress: 2027-01-01 — DONE. Compared f8b941b with 96b6539 in three pairs of runs. Hidden CPU fell from 1.735% to 1.026% of one core at the median. Visible and hidden footprints fell by 3.91 and 5.94 MiB. Visible CPU improved in two of three pairs.
Task Context: Instruments showed recurring drawing work while playing, including in hidden windows. Keep the visualizer, time display and equalizer available.
Task DOD: Profile drawing with Time Profiler. Measure visible and hidden playback separately without Instruments. Report the range for each mode and test the zero-gain EQ path.
Priority: P2
Size: M
Depends on: PERF-001
Agent: human
Docs: scripts/perf/README.md, CHANGELOG.md
Verify: Follow scripts/perf/README.md, run `scripts/perf/run.sh --playback` and `./build.sh test`.

## Releases

- [x] RELEASE-001 Publish MacAmp Fork 0.23.1 for macOS
Progress: 2027-01-01 — DONE. Published [v0.23.1](https://github.com/zanybaka/macamp-fork/releases/tag/v0.23.1). Verified anonymous downloads, SHA-256, matching signed app contents and the update checker against the live release. Started the downloaded app on Apple Silicon and under Rosetta. The test suite passed with three optional plug-in checks skipped.
ADR not required. Uses the existing GitHub DMG update path.
Task Context: Distribute the playback optimizations on perf/resource-usage to Mac users without a local build. Direct update checks to this fork.
Task DOD: GitHub serves the DMG, ZIP and SHA-256 checksums for v0.23.1. Both packages contain the same arm64 and x86_64 app. Launch the downloaded app on Apple Silicon.
Priority: P2
Size: M
Depends on: PERF-002
Agent: human
Docs: README.md, CHANGELOG.md
Verify: Download all three assets into one directory and run `shasum -a 256 -c SHA256SUMS.txt` and `hdiutil verify MacAmp.dmg`.
