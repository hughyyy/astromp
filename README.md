# Astro Harness

<img src="assets/astro-wordmark.svg" alt="Astro Harness" width="492" height="120">

`hughyyy/astromp v42.0.69 [hardened]`

A hardened, offline-first fork of [omp](https://github.com/can1357/oh-my-pi#readme).

## Requirements

- Linux or macOS (x64 / arm64)
- Windows: use WSL2 — the installer is a POSIX shell script; there is no native Windows installer
- Bun >= 1.3.14 (installed automatically if missing)
- `curl` and `tar`; `git` only to clone this repository

## Install

```sh
git clone https://github.com/hughyyy/astromp.git
cd astromp
sh install-astromp-local.sh
astromp
```

The installer builds in a staging copy and installs `astromp` (also available as `omp`) into `~/.local/bin`. On Windows, run the commands inside WSL2.

## Hardening / offline-first

- No startup update check. Updates run only when you invoke `astromp update`.
- Marketplace auto-update is off by default.
- OTLP/OpenTelemetry export is off by default.
- Auto QA issue reporting is off by default; reports stay local unless explicitly enabled with an endpoint.
- Outbound requests identify as Astro Harness, not upstream omp.

Network is used only for inference, tools you invoke, and updates you request.

## License

MIT. See [LICENSE](./LICENSE).
