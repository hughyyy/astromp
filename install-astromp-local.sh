#!/bin/sh
# Build and install THIS checkout as both `astromp` and `omp`, without git.
#
# This is the no-git entry point: it never clones, fetches, or invokes git. It
# delegates to scripts/install-astromp.sh with --source-dir pinned to this
# checkout. That installer builds in a staging copy on local disk, writes a new
# versioned runtime under $HOME/.local/share/astromp, and switches `current`
# plus the install-directory symlinks atomically. Nothing is written into this
# checkout, so sessions already running from it are not disturbed.
#
# If sessions are currently using this checkout, the installer refuses unless
# --force is given. --force still builds in staging only.
#
# Usage:
#   sh install-astromp-local.sh
#   ./install-astromp-local.sh --runtime-dir /tmp/astromp-runtime --dry-run
#   ./install-astromp-local.sh --force
#
# Options:
#   --dir <path>          Install directory for the omp/astromp symlinks
#                         (default: $ASTROMP_INSTALL_DIR, $PI_INSTALL_DIR,
#                         or $HOME/.local/bin)
#   --runtime-dir <path>  Versioned runtime root (default: $ASTROMP_RUNTIME_DIR
#                         or $HOME/.local/share/astromp)
#   --stage-dir <path>    Parent directory for the staging copy (default:
#                         $ASTROMP_STAGE_DIR or $HOME/.cache/astromp-build)
#   --native <mode>       Native addon source: auto | prebuilt | build (default: auto)
#   --force               Proceed despite live sessions using this checkout
#                         (the build is still staged; this checkout is untouched)
#   --dry-run             Print the plan and write nothing
#   --no-path             Do not register the install directory in shell startup files
#   -h, --help            Show this help
#
# Requirements: curl and tar; Bun >= 1.3.14 is installed when missing. Native
# addons are downloaded from npm when available; --native build (or the auto
# fallback) additionally needs cargo and cmake.
set -eu

SELF_DIR=$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd -P)
INSTALLER="$SELF_DIR/scripts/install-astromp.sh"
DEST="${ASTROMP_INSTALL_DIR:-${PI_INSTALL_DIR:-$HOME/.local/bin}}"
RUNTIME_ROOT="${ASTROMP_RUNTIME_DIR:-$HOME/.local/share/astromp}"
STAGE_PARENT="${ASTROMP_STAGE_DIR:-}"
NATIVE_MODE="${ASTROMP_NATIVE:-auto}"
REGISTER_PATH=1
FORCE=0
DRY_RUN=0
MARKER_BEGIN="# >>> astromp path >>>"
MARKER_END="# <<< astromp path <<<"

usage() {
	cat <<'EOF'
Build and install this checkout as both `astromp` and `omp` without using git.

The build runs in a staging copy; installed files live in a new versioned
runtime and `current` / install-directory symlinks are switched atomically.
Nothing is written into this checkout.

Usage:
  sh install-astromp-local.sh
  ./install-astromp-local.sh --runtime-dir /tmp/astromp-runtime --dry-run
  ./install-astromp-local.sh --force

Options:
  --dir <path>          Install directory for the omp/astromp symlinks
                        (default: $ASTROMP_INSTALL_DIR, $PI_INSTALL_DIR,
                        or $HOME/.local/bin)
  --runtime-dir <path>  Versioned runtime root (default: $ASTROMP_RUNTIME_DIR
                        or $HOME/.local/share/astromp)
  --stage-dir <path>    Parent directory for the staging copy (default:
                        $ASTROMP_STAGE_DIR or $HOME/.cache/astromp-build)
  --native <mode>       Native addon source: auto | prebuilt | build (default: auto)
  --force               Proceed despite live sessions using this checkout
                        (the build is still staged; this checkout is untouched)
  --dry-run             Print the plan and write nothing
  --no-path             Do not register the install directory in shell startup files
  -h, --help            Show this help

Requirements: curl and tar; Bun >= 1.3.14 is installed when missing. Native
addons are downloaded from npm when available; --native build (or the auto
fallback) additionally needs cargo and cmake.

No git clone, fetch, or authentication is used.
EOF
}

fail() {
	echo "install-astromp-local: $*" >&2
	exit 1
}

while [ $# -gt 0 ]; do
	case "$1" in
		--dir)
			[ -n "${2:-}" ] || fail "--dir requires a value"
			DEST=$2
			shift 2
			;;
		--dir=*)
			DEST=${1#*=}
			[ -n "$DEST" ] || fail "--dir requires a value"
			shift
			;;
		--runtime-dir)
			[ -n "${2:-}" ] || fail "--runtime-dir requires a value"
			RUNTIME_ROOT=$2
			shift 2
			;;
		--runtime-dir=*)
			RUNTIME_ROOT=${1#*=}
			[ -n "$RUNTIME_ROOT" ] || fail "--runtime-dir requires a value"
			shift
			;;
		--stage-dir)
			[ -n "${2:-}" ] || fail "--stage-dir requires a value"
			STAGE_PARENT=$2
			shift 2
			;;
		--stage-dir=*)
			STAGE_PARENT=${1#*=}
			[ -n "$STAGE_PARENT" ] || fail "--stage-dir requires a value"
			shift
			;;
		--native)
			[ -n "${2:-}" ] || fail "--native requires auto, prebuilt, or build"
			NATIVE_MODE=$2
			shift 2
			;;
		--native=*)
			NATIVE_MODE=${1#*=}
			[ -n "$NATIVE_MODE" ] || fail "--native requires auto, prebuilt, or build"
			shift
			;;
		--force)
			FORCE=1
			shift
			;;
		--dry-run)
			DRY_RUN=1
			shift
			;;
		--no-path)
			REGISTER_PATH=0
			shift
			;;
		-h|--help)
			usage
			exit 0
			;;
		*)
			fail "unknown option: $1 (try --help)"
			;;
	esac
done

case "$NATIVE_MODE" in
	auto|prebuilt|build) ;;
	*) fail "--native must be auto, prebuilt, or build" ;;
esac

[ -d "$SELF_DIR/packages/coding-agent" ] || fail "not a checkout: $SELF_DIR"
[ -f "$INSTALLER" ] || fail "missing $INSTALLER (this script needs the checkout's scripts/ directory)"

DEST=${DEST%/}
RUNTIME_ROOT=${RUNTIME_ROOT%/}
[ -n "$DEST" ] || fail "install directory is empty"
[ -n "$RUNTIME_ROOT" ] || fail "runtime directory is empty"
if [ -n "$STAGE_PARENT" ]; then
	STAGE_PARENT=${STAGE_PARENT%/}
	[ -n "$STAGE_PARENT" ] || fail "stage directory is empty"
fi

set -- --source-dir "$SELF_DIR" --dir "$DEST" --runtime-dir "$RUNTIME_ROOT" --native "$NATIVE_MODE"
if [ -n "$STAGE_PARENT" ]; then
	set -- "$@" --stage-dir "$STAGE_PARENT"
fi
if [ "$FORCE" -eq 1 ]; then
	set -- "$@" --force
fi
if [ "$DRY_RUN" -eq 1 ]; then
	set -- "$@" --dry-run
fi

# When this wrapper registers DEST itself, make DEST visible to the helper only
# so its generic PATH guidance is not printed.
if [ "$REGISTER_PATH" -eq 1 ] && [ "$DRY_RUN" -eq 0 ]; then
	PATH="$DEST:$PATH" sh "$INSTALLER" "$@"
else
	sh "$INSTALLER" "$@"
fi

if [ "$DRY_RUN" -eq 1 ]; then
	echo "Dry run: no PATH registration was written."
	exit 0
fi

# Escape a value for a POSIX shell single-quoted string.
sh_quote() {
	printf "'%s'" "$(printf '%s' "$1" | sed "s/'/'\\\\''/g")"
}

register_posix_rc() {
	rc=$1
	if [ -f "$rc" ] && grep -Fq "$MARKER_BEGIN" "$rc" 2>/dev/null; then
		echo "PATH: already registered in $rc"
		return 0
	fi

	if [ "$DEST" = "$HOME/.local/bin" ]; then
		assign='_astromp_bin="$HOME/.local/bin"'
	else
		assign="_astromp_bin=$(sh_quote "$DEST")"
	fi

	if ! {
		printf '\n%s\n' "$MARKER_BEGIN"
		printf '%s\n' "$assign"
		printf '%s\n' 'case ":$PATH:" in'
		printf '%s\n' '	*":$_astromp_bin:"*) ;;'
		printf '%s\n' '	*) PATH="$_astromp_bin:$PATH"; export PATH ;;'
		printf '%s\n' 'esac'
		printf '%s\n' 'unset _astromp_bin'
		printf '%s\n' "$MARKER_END"
	} >>"$rc"; then
		echo "PATH: warning: could not write $rc" >&2
		return 0
	fi
	echo "PATH: registered $DEST in $rc"
	return 0
}

register_fish_rc() {
	cfg=$1
	if [ -f "$cfg" ] && grep -Fq "$MARKER_BEGIN" "$cfg" 2>/dev/null; then
		echo "PATH: already registered in $cfg"
		return 0
	fi

	if [ "$DEST" = "$HOME/.local/bin" ]; then
		arg='"$HOME/.local/bin"'
	else
		arg=$(fish -c 'string escape -- $argv[1]' "$DEST") || {
			echo "PATH: warning: fish could not quote $DEST" >&2
			return 0
		}
	fi

	if ! mkdir -p "$(dirname "$cfg")"; then
		echo "PATH: warning: could not create $(dirname "$cfg")" >&2
		return 0
	fi
	if ! {
		printf '\n%s\n' "$MARKER_BEGIN"
		printf 'fish_add_path -- %s\n' "$arg"
		printf '%s\n' "$MARKER_END"
	} >>"$cfg"; then
		echo "PATH: warning: could not write $cfg" >&2
		return 0
	fi
	echo "PATH: registered $DEST in $cfg"
	return 0
}

register_path() {
	# fish persists through fish_add_path in config.fish, which follows the
	# user's existing fish_user_paths setup (universal or global).
	if command -v fish >/dev/null 2>&1 || [ -f "${XDG_CONFIG_HOME:-$HOME/.config}/fish/config.fish" ]; then
		register_fish_rc "${XDG_CONFIG_HOME:-$HOME/.config}/fish/config.fish"
	fi
	if command -v bash >/dev/null 2>&1 || [ -f "$HOME/.bashrc" ]; then
		register_posix_rc "$HOME/.bashrc"
	fi
	if command -v zsh >/dev/null 2>&1 || [ -f "$HOME/.zshrc" ]; then
		register_posix_rc "$HOME/.zshrc"
	fi
	# POSIX login shells, and bash login shells without .bash_profile. Create
	# .profile when absent so a plain sh login also picks up the path.
	register_posix_rc "$HOME/.profile"
	return 0
}

if [ "$REGISTER_PATH" -eq 1 ]; then
	register_path
	echo "Open a new terminal, or run this in the current one:"
	echo "  fish:     fish_add_path \"$DEST\""
	echo "  bash/zsh: export PATH=\"$DEST:\$PATH\""
else
	echo "PATH registration skipped; add $DEST to PATH to run 'omp' or 'astromp'."
fi
