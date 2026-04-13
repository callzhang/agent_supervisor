# agent_supervisor

Open-source supervisor tooling for `codex exec`.

`agent_supervisor` provides two interfaces over the same supervision model:

- `codex_supervisor.py`
  - terminal-first supervisor loop for resumable Codex work
- `Sources/AgentSupervisorMac/`
  - SwiftUI macOS app for session configuration, event timelines, and decision inspection

## Status

- Terminal supervisor is usable now
- Mock-based local quality gates are in place
- SwiftUI macOS app source is included and organized as a standalone Swift package
- Real app build validation still requires a macOS host with Xcode or the Swift toolchain

## Features

- Resume-aware supervisor loop for long-running Codex sessions
- Session inspection and iteration history in a native SwiftUI macOS UI
- Mock Codex binary for local UI wiring and deterministic tests
- Python test suite with a hard 100% coverage gate for `scripts/mock_codex`
- GitHub Actions workflow for the mock/quality path

## Project layout

- `Package.swift`
  - Swift package entry point for the macOS app
- `Sources/AgentSupervisorMac/`
  - SwiftUI app source
- `scripts/`
  - mock codex binary, build helpers, and quality gates
- `tests/`
  - Python unit tests for the mock/coverage/shell tooling
- `docs/CODEX_SUPERVISOR_MACOS_UI.md`
  - design and workflow notes for the macOS app

## Common commands

```bash
# terminal supervisor
python3 codex_supervisor.py

# full local quality gate
scripts/run_mock_codex_quality.sh

# mock contract + environment checks
scripts/dev_check_codex_supervisor_mac.sh

# hard 100% coverage gate for scripts/mock_codex
python3 scripts/check_mock_codex_coverage.py

# build macOS app on macOS
scripts/build_codex_supervisor_mac.sh

# release build on macOS
scripts/build_codex_supervisor_mac.sh release
```

## Mock codex

The mock binary used for local UI wiring lives at:

```bash
scripts/mock_codex
```

It supports:

- `exec --cd ... --json -o ... "prompt"`
- `exec --cd ... --json -o ... resume --last "prompt"`
- `exec --cd ... --json -o ... resume <session-id> "prompt"`

## Notes

- The SwiftUI app builds only on macOS with Xcode or the Swift toolchain.
- The Linux-host quality path is still validated through the shell and Python test suite.

## Contributing

See [CONTRIBUTING.md](CONTRIBUTING.md).

## Code of Conduct

See [CODE_OF_CONDUCT.md](CODE_OF_CONDUCT.md).

## License

MIT
