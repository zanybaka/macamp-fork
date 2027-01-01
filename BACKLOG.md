# MacAmp Fork backlog

## Releases

- [ ] RELEASE-001 Publish MacAmp Fork 0.23.1 for macOS
Progress: 2027-01-01 — Local tests and universal app launch passed. Public download verification pending.
Task Context: Distribute the playback optimizations on perf/resource-usage to Mac users without a local build. Direct update checks to this fork.
Task DOD: GitHub serves the DMG, ZIP and SHA-256 checksums for v0.23.1. Both packages contain the same arm64 and x86_64 app. Launch the downloaded app on Apple Silicon.
Priority: P2
Size: M
Depends on:
Agent: human
Docs: README.md, CHANGELOG.md
Verify: Download all three assets into one directory and run `shasum -a 256 -c SHA256SUMS.txt` and `hdiutil verify MacAmp.dmg`.
