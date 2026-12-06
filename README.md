# Astro Harness

<img src="assets/astro-wordmark.svg" alt="Astro Harness" width="492" height="120">

`hughyyy/astromp v42.0.69 [hardened]`

A hardened, offline-first fork of [omp](https://github.com/can1357/oh-my-pi#readme).

## Requirements

- Linux, macOS (x64 / arm64), or Windows 10 1803+ / 11
- Bun >= 1.3.14 (the POSIX installer provisions it; the Windows build expects it on `PATH`)
- `git` to clone; `curl` and `tar` for the POSIX installer (Windows includes `tar.exe`)
- Windows native builds: PowerShell 5.1+; alternatively run the POSIX installer inside WSL2

## Install

### Windows (native)

Builds in the checkout; no install directory or copied runtime.

```powershell
# only if Bun is not installed:
irm bun.sh/install.ps1 | iex

git clone https://github.com/hughyyy/astromp.git
cd astromp
powershell -ExecutionPolicy Bypass -File .\scripts\build-windows.ps1
```

The script fetches the matching win32 native addon, builds `packages\coding-agent\dist\omp.exe`, adds that checkout-derived directory to the user PATH, and writes an `astromp.cmd` shim. Open a new terminal, then run `astromp` (or `omp`). Re-run after pulling. `-Native build` compiles the addon locally (Rust, Visual Studio C++ tools, CMake, Ninja); `-NoPath` skips the PATH change.

### Linux / macOS

```sh
git clone https://github.com/hughyyy/astromp.git
cd astromp
sh install-astromp-local.sh
astromp
```

The installer builds in a staging copy and installs `astromp` (also available as `omp`) into `~/.local/bin`. Inside WSL2, use these same commands.

## Hardening / offline-first

- No startup update check. Updates run only when you invoke `astromp update`.
- Marketplace auto-update is off by default.
- OTLP/OpenTelemetry export is off by default.
- Auto QA issue reporting is off by default; reports stay local unless explicitly enabled with an endpoint.
- Outbound requests identify as Astro Harness, not upstream omp.

Network is used only for inference, tools you invoke, and updates you request.

## License

MIT. See [LICENSE](./LICENSE).
