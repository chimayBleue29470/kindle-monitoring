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
- Avoid bashisms — the Kindle shell is not bash
- Quote all variables: `"$var"` not `$var`
- Use `printf` over `echo` for portability
- Keep functions small and focused
- Add comments for non-obvious logic

## Code Quality

- Test your changes on a Kindle device when possible
- Ensure no secrets or credentials are committed
- Keep configuration values in `ha-monitor.conf`, not hardcoded

## Reporting Issues

- Use GitHub Issues
- Include your Kindle model and firmware version if relevant
- Attach relevant logs from `ha-monitor/var/ha-monitor.log`
