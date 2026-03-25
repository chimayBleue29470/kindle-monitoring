# Contributing

Thank you for your interest in contributing to Kindle Monitoring!

## Getting Started

1. Fork the repository
2. Create a feature branch (`git checkout -b feature/my-feature`)
3. Commit your changes (`git commit -m "Add my feature"`)
4. Push to your branch (`git push origin feature/my-feature`)
5. Open a Pull Request

## Shell Script Conventions

The Kindle extension runs on a constrained BusyBox environment. Please follow these conventions:

- Use POSIX-compatible shell (`#!/bin/sh`)
- Avoid bashisms -- the Kindle shell is not bash
- Quote all variables: `"$var"` not `$var`
- Use `printf` over `echo` for portability
- Keep functions small and focused
- Add comments for non-obvious logic
- Prefix local variables with `_` to avoid collisions (shell has no local scope)

## Running Tests

The project includes a test suite that mocks Kindle-specific commands (`lipc-*`, `eips`, `wget`) so tests can run on any machine.

```sh
sh tests/test-runner.sh
```

Tests cover utility functions, API interactions, and state machine transitions. When adding new functionality, add corresponding tests in the `tests/` directory.

## Code Quality

- Test your changes on a Kindle device when possible
- Ensure no secrets or credentials are committed (the `.gitignore` excludes `ha-monitor.conf`)
- Keep configuration values in `ha-monitor.conf`, not hardcoded
- Run the test suite before submitting a PR

## Reporting Issues

- Use GitHub Issues
- Include your Kindle model and firmware version
- Attach relevant logs from `ha-monitor/var/ha-monitor.log`
