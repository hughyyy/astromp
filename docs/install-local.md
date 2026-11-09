# Local, no-git installs

`install-astromp-local.sh` builds the checkout it lives in and installs both
`astromp` and `omp`. It never clones, fetches, or authenticates with git, so it
works on a machine where git access is unavailable.

```sh
cd /path/to/astromp
sh install-astromp-local.sh
```

The first run may install Bun. It requires `curl`, `tar`, and Bun >= 1.3.14;
native addons are fetched from npm when available, otherwise `--native build`
(or the `auto` fallback) needs `cargo` and `cmake`.

## Never build in a live checkout

On 2026-11-08, an earlier installer copied prebuilt
`packages/natives/native/*.node` files with `cp` directly into this live
checkout. `cp` truncates the destination before writing. Roughly 75–85 Bun
sessions had those addons mapped; replacing the files invalidated their mapped
pages and produced `SIGBUS` / `SIGSEGV` crashes, even though memory pressure was
not involved.

The current installer enforces the rule mechanically:

- Every build runs in a staging copy on local disk. The staging parent defaults
  to `$HOME/.cache/astromp-build` and may be overridden with `--stage-dir`.
- `bun install`, native addon downloads/builds, and `bun run build` all run with
  their working directory inside that staging copy.
- Nothing is written into `--source-dir`; native addons and `dist` are assembled
  from staging.
- Installed files go into a new versioned runtime directory. A new build never
  overwrites a runtime that a session may have mapped.

Do not run `bun install`, `bun run build`, `bun run build:native`, `cargo build`,
or write `node_modules` / `dist` / `packages/natives/native` in a checkout that
live sessions use.

## Live-session guard

Before staging, the installer counts processes whose command line contains
`<source-dir>/packages/coding-agent/scripts/omp.ts`. If any exist it prints the
count and PIDs and refuses:

```
live-session guard: 75 process(es) use /mnt/vmshare/01-harnesses/astromp
install-astromp: refusing to build/install while live sessions use the source checkout; ...
```

`--force` proceeds, but only through the staged/runtime path. The source
checkout is still never written. Live sessions keep their existing binary and
addon inodes.

## Versioned runtime and atomic switch

```
${ASTROMP_RUNTIME_DIR:-$HOME/.local/share/astromp}/
  <version>-<timestamp>/
    bin/omp
    bin/astromp
    native/*.node
    VERSION
  current -> <version>-<timestamp>

$HOME/.local/bin/astromp -> ../share/astromp/current/bin/astromp
$HOME/.local/bin/omp     -> ../share/astromp/current/bin/omp
```

The runtime directory is assembled under a hidden staging name and renamed into
place. `current` and the install-directory symlinks are replaced through a
temporary symlink and an atomic rename where the platform supports it
(`mv -Tf`, then `mv -hf`), with an unlink+rename fallback. Existing runtime
directories are left intact, so re-running the installer is safe.

## Options

```
--dir <path>          install directory for omp/astromp symlinks
--runtime-dir <path>  versioned runtime root
--stage-dir <path>    parent directory for the staging copy
--native <mode>       auto | prebuilt | build
--force               proceed despite live sessions (staged build only)
--dry-run             print the plan and write nothing
--no-path             do not register the install directory in shell startup files
```

`--dry-run` reports the source, staging parent, native mode, planned runtime id,
install directory, and symlink targets without creating a staging directory or
touching the runtime.

## Shell registration

Unless `--no-path` is given, the local wrapper appends an idempotent marker
block to the startup files for the shells it finds:

- fish: `fish_add_path -- ...` in `$XDG_CONFIG_HOME/fish/config.fish`
- bash: `$HOME/.bashrc`
- zsh: `$HOME/.zshrc`
- POSIX login shells: `$HOME/.profile`

It also prints the command to update the current shell. Open a new terminal, or
run:

```sh
# fish
fish_add_path "$HOME/.local/bin"

# bash/zsh
export PATH="${HOME}/.local/bin:${PATH}"
```

## Verification

```sh
~/.local/bin/astromp --version
~/.local/bin/omp --version
~/.local/bin/astromp --smoke-test
readlink ~/.local/share/astromp/current
```
