# Contributing

## Scope

This project currently has two main areas:

- `codex_supervisor.py`
  - terminal supervisor behavior
- `Sources/AgentSupervisorMac/`
  - SwiftUI macOS app

Mock/test infrastructure lives under:

- `scripts/`
- `tests/`

## Local checks

Run the full local quality gate before opening a pull request:

```bash
scripts/run_mock_codex_quality.sh
```

That gate runs:

- the Python test suite
- the hard `mock_codex` coverage check
- the environment-aware supervisor dev check

## macOS-specific work

The SwiftUI app can only be fully built and run on macOS.

On macOS:

```bash
scripts/build_codex_supervisor_mac.sh
```

## Pull request guidance

- Keep changes scoped
- Update docs when behavior changes
- Add or update tests for Python and shell tooling changes
- Avoid lowering the hard coverage bar on `scripts/mock_codex`

## Issue reports

When filing a bug, include:

- host OS
- Python version
- whether you are using the terminal supervisor or the macOS app
- the exact command you ran
- the observed output or error
