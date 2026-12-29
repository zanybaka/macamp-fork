# Measuring MacAmp on Apple Silicon

Use the same Xcode version and the same runner for both revisions. The runner links the Release objects with a separate entry point. It starts the real player coordinator, windows and audio engine in a disposable home. The output unit is muted after the analyzer. It skips app registration, the updater and global shortcuts. Absolute memory numbers can differ from a normal launch.

In each checkout, build once from its root.

```sh
xcodebuild -quiet -scheme MacAmp -configuration Release \
  -destination 'platform=macOS,arch=arm64' -derivedDataPath DerivedData \
  -onlyUsePackageVersionsFromResolvedFile ONLY_ACTIVE_ARCH=YES CODE_SIGN_IDENTITY=- build
```

Run `scripts/perf/run.sh` from the checkout being measured. For a revision without the runner, invoke the fork's script by absolute path while staying in the other checkout. A logged-in desktop with an audio output is required. Leave the player windows visible until they hide automatically. Keep display scaling and power mode the same. Alternate the checkout order and compare medians of at least three runs per revision.

Each line gives elapsed seconds, process CPU milliseconds (user plus system), CPU as a percentage of one core and physical footprint in MiB at the end of the phase. The footprint includes earlier phases in the same process. It is not a peak or a per-operation allocation count.

- Idle runs for four seconds. Playback uses a deterministic stereo WAV at 44.1 kHz, the bundled classic skin, scrolling title, spectrum, EQ and playlist. After four seconds of warmup, the visible phase runs for twelve seconds and the hidden phase for eight.
- The artwork window displays a generated 3000 × 3000 JPEG, then closes. These samples measure retained memory after loading.
- A separate shuffled playlist takes 1,460 groups of 13 entries. Each UUID receives a duration in playlist order. Both phases use in-memory metadata.
- SQLite saves a 10,000-row library five times with one title changed per save. The initial import and the final round-trip check are outside the timed interval.

Keep the machine free of builds and other heavy workloads during measurement. Small differences in idle CPU and footprint can reflect scheduling or allocator noise.

## Sample comparison with v0.23

Apple M1 Pro, arm64 Release, Xcode 26.3. Each cell shows the median and range of three runs. The baseline uses commit `198b550`. After a change to artwork disposal, all three fork runs were repeated against the existing baseline. Small differences in playback can include changes in system load between runs.

| Phase | v0.23 CPU (% of one core) | Fork CPU (% of one core) | v0.23 MiB | Fork MiB |
| --- | ---: | ---: | ---: | ---: |
| idle | 0.03 (0.01–0.05) | 0.02 (0.01–0.03) | 19.4 (19.4–20.4) | 19.8 (19.2–19.9) |
| visible | 5.75 (4.15–6.43) | 5.24 (4.52–6.24) | 34.8 (34.3–35.5) | 35.2 (31.8–35.2) |
| hidden | 1.87 (1.85–1.89) | 1.77 (1.74–2.14) | 36.9 (36.5–37.7) | 37.4 (36.7–39.4) |

| Phase | v0.23 CPU (ms) | Fork CPU (ms) | v0.23 MiB | Fork MiB |
| --- | ---: | ---: | ---: | ---: |
| append-18980 | 4551.1 (4522.8–4616.7) | 46.3 (45.3–49.1) | 41.7 (40.3–42.7) | 42.0 (40.8–42.5) |
| tags-18980 | 584.6 (582.3–590.6) | 94.1 (94.0–95.7) | 41.6 (41.2–44.7) | 42.3 (41.1–42.8) |
| save-10k | 309.1 (302.1–312.1) | 16.2 (15.7–16.7) | 43.5 (41.6–45.9) | 41.4 (41.0–44.2) |

| 3000 × 3000 JPEG | v0.23 MiB | Fork MiB |
| --- | ---: | ---: |
| cover-open | 37.7 (37.2–38.1) | 38.7 (38.6–38.8) |
| cover-closed | 37.7 (37.2–38.0) | 38.7 (38.6–38.9) |

The large reductions apply to in-memory playlist operations and repeated small edits to an already saved library. These timings exclude file discovery, metadata extraction and the initial database import.

The playback CPU ranges overlap, so the three runs do not establish a consistent playback improvement. The fork used about 0.4–0.5 MiB more at the median during playback and about 1 MiB more in the cover phases. Closing the artwork window changed the fork's footprint by at most 0.03 MiB in these runs.
