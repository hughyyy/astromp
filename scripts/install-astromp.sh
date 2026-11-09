#!/bin/sh
# Build and install the Astro Harness fork as both `astromp` and `omp`.
#
# SAFETY: every build runs in a staging copy on local disk. Nothing is written
# into --source-dir, and installed files go into a new immutable runtime
# version. `current` and the install-directory symlinks are switched with an
# atomic rename, so processes that already mapped the live checkout (or an older
# runtime) keep their inodes.
#
# Usage:
#   sh scripts/install-astromp.sh
#   sh scripts/install-astromp.sh --source-dir . --force
#   sh scripts/install-astromp.sh --source-dir . --dry-run
#
# Options:
#   --ref <ref>           Git ref to clone (default: main)
#   --dir <path>          Install directory for the omp/astromp symlinks
#                         (default: $ASTROMP_INSTALL_DIR, $PI_INSTALL_DIR,
#                         or $HOME/.local/bin)
#   --source-dir <path>   Build an existing checkout instead of cloning
#   --runtime-dir <path>  Versioned runtime root (default: $ASTROMP_RUNTIME_DIR
#                         or $HOME/.local/share/astromp)
#   --stage-dir <path>    Parent directory for the staging copy (default:
#                         $ASTROMP_STAGE_DIR or $HOME/.cache/astromp-build)
#   --native <mode>       Native addon source: auto | prebuilt | build (default: auto)
#   --force               Proceed despite live sessions using --source-dir
#                         (the build is still staged; the checkout is untouched)
#   --dry-run             Print the plan and write nothing
#   --keep-stage          Keep the staging directory for debugging
#   -h, --help            Show this help
#
# Requirements: git (clone mode only), curl, tar, and Bun >= 1.3.14 (Bun is
# installed when missing). Native addons are downloaded from npm when the
# platform has a published package; otherwise the script builds them and
# requires cargo + cmake.
set -eu

REPO="${ASTROMP_REPO:-hughyyy/astromp}"
REF="${ASTROMP_REF:-main}"
DEST="${ASTROMP_INSTALL_DIR:-${PI_INSTALL_DIR:-$HOME/.local/bin}}"
SOURCE_DIR="${ASTROMP_SOURCE_DIR:-}"
RUNTIME_ROOT="${ASTROMP_RUNTIME_DIR:-$HOME/.local/share/astromp}"
STAGE_PARENT="${ASTROMP_STAGE_DIR:-$HOME/.cache/astromp-build}"
NATIVE_MODE="${ASTROMP_NATIVE:-auto}"
MIN_BUN_VERSION="1.3.14"
FORCE=0
DRY_RUN=0
KEEP_STAGE="${ASTROMP_KEEP_STAGE:-0}"

usage() {
	cat <<'EOF'
Build and install the Astro Harness fork as both `astromp` and `omp`.

All builds run in a staging copy on local disk; nothing is written into
--source-dir. Installed files go into a new versioned runtime and the
`current` / install-directory symlinks are switched atomically.

Usage:
  sh scripts/install-astromp.sh
  sh scripts/install-astromp.sh --source-dir . --force
  sh scripts/install-astromp.sh --source-dir . --dry-run

Options:
  --ref <ref>           Git ref to clone (default: main)
  --dir <path>          Install directory for the omp/astromp symlinks
                        (default: $ASTROMP_INSTALL_DIR, $PI_INSTALL_DIR,
                        or $HOME/.local/bin)
  --source-dir <path>   Build an existing checkout instead of cloning
  --runtime-dir <path>  Versioned runtime root (default: $ASTROMP_RUNTIME_DIR
                        or $HOME/.local/share/astromp)
  --stage-dir <path>    Parent directory for the staging copy (default:
                        $ASTROMP_STAGE_DIR or $HOME/.cache/astromp-build)
  --native <mode>       Native addon source: auto | prebuilt | build (default: auto)
  --force               Proceed despite live sessions using --source-dir
                        (the build is still staged; the checkout is untouched)
  --dry-run             Print the plan and write nothing
  --keep-stage          Keep the staging directory for debugging
  -h, --help            Show this help

Requirements: git (clone mode only), curl, tar, and Bun >= 1.3.14 (Bun is
installed when missing). Native addons are downloaded from npm when available;
--native build (or the auto fallback) additionally needs cargo and cmake.
EOF
}

fail() {
	echo "install-astromp: $*" >&2
	exit 1
}

while [ $# -gt 0 ]; do
	case "$1" in
		--ref)
			[ -n "${2:-}" ] || fail "--ref requires a value"
			REF=$2
			shift 2
			;;
		--ref=*)
			REF=${1#*=}
			[ -n "$REF" ] || fail "--ref requires a value"
			shift
			;;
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
		--source-dir)
			[ -n "${2:-}" ] || fail "--source-dir requires a value"
			SOURCE_DIR=$2
			shift 2
			;;
		--source-dir=*)
			SOURCE_DIR=${1#*=}
			[ -n "$SOURCE_DIR" ] || fail "--source-dir requires a value"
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
		--keep-stage)
			KEEP_STAGE=1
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

DEST=${DEST%/}
RUNTIME_ROOT=${RUNTIME_ROOT%/}
STAGE_PARENT=${STAGE_PARENT%/}
[ -n "$DEST" ] || fail "install directory is empty"
[ -n "$RUNTIME_ROOT" ] || fail "runtime directory is empty"
[ -n "$STAGE_PARENT" ] || fail "stage directory is empty"
case "$DEST" in
	/*) ;;
	*) fail "--dir must be an absolute path" ;;
esac
case "$RUNTIME_ROOT" in
	/*) ;;
	*) fail "--runtime-dir must be an absolute path" ;;
esac
case "$STAGE_PARENT" in
	/*) ;;
	*) fail "--stage-dir must be an absolute path" ;;
esac

SRC_PHYSICAL=""
if [ -n "$SOURCE_DIR" ]; then
	[ -d "$SOURCE_DIR/packages/coding-agent" ] || fail "not a checkout: $SOURCE_DIR"
	SRC_PHYSICAL=$(CDPATH='' cd -- "$SOURCE_DIR" && pwd -P)
	case "$DEST/" in
		"$SRC_PHYSICAL"/*) fail "--dir must not be inside the source checkout ($SRC_PHYSICAL)" ;;
	esac
	case "$RUNTIME_ROOT/" in
		"$SRC_PHYSICAL"/*) fail "--runtime-dir must not be inside the source checkout ($SRC_PHYSICAL)" ;;
	esac
	case "$STAGE_PARENT/" in
		"$SRC_PHYSICAL"/*) fail "--stage-dir must not be inside the source checkout ($SRC_PHYSICAL)" ;;
	esac
fi
case "$STAGE_PARENT" in
	/mnt/vmshare|/mnt/vmshare/*) fail "stage directory must be on local disk, not /mnt/vmshare" ;;
esac

# Never write into a source checkout used by live sessions. The build is
# staged regardless; without --force we stop before creating the stage.
list_live_pids() {
	if command -v pgrep >/dev/null 2>&1; then
		pgrep -f "$1" 2>/dev/null || true
	else
		ps -eo pid=,args= 2>/dev/null | grep -F "$1" | grep -v '[g]rep' | awk '{print $1}' || true
	fi
}

check_live_sessions() {
	pattern="$SRC_PHYSICAL/packages/coding-agent/scripts/omp.ts"
	pids=$(list_live_pids "$pattern")
	if [ -z "$pids" ]; then
		echo "live-session guard: no sessions use $SRC_PHYSICAL"
		return 0
	fi
	count=$(printf '%s\n' "$pids" | wc -l | tr -d ' ')
	echo "live-session guard: $count process(es) use $SRC_PHYSICAL" >&2
	pid_csv=$(printf '%s\n' "$pids" | tr '\n' ',' | sed 's/,$//')
	ps -o pid=,args= -p "$pid_csv" >&2 || true
	if [ "$DRY_RUN" -eq 1 ]; then
		[ "$FORCE" -eq 1 ] ||
			echo "live-session guard: dry-run; a real install would refuse without --force" >&2
		return 0
	fi
	if [ "$FORCE" -ne 1 ]; then
		fail "refusing to build/install while live sessions use the source checkout; re-run with --force (the build is still staged and the checkout is untouched) or stop those processes"
	fi
	echo "live-session guard: --force set; build runs in staging, source checkout will not be written" >&2
	return 0
}

if [ -n "$SRC_PHYSICAL" ]; then
	check_live_sessions
fi

has_bun() {
	command -v bun >/dev/null 2>&1
}

install_bun() {
	echo "Bun not found; installing it..."
	command -v curl >/dev/null 2>&1 || fail "curl is required to install Bun"
	if command -v bash >/dev/null 2>&1; then
		curl -fsSL https://bun.sh/install | bash
	else
		curl -fsSL https://bun.sh/install | sh
	fi
	BUN_INSTALL="${BUN_INSTALL:-$HOME/.bun}"
	export BUN_INSTALL
	PATH="$BUN_INSTALL/bin:$PATH"
	export PATH
}

version_ge() {
	current=$1
	minimum=$2
	current_major=${current%%.*}
	current_rest=${current#*.}
	current_minor=${current_rest%%.*}
	current_patch=${current_rest#*.}
	current_patch=${current_patch%%.*}
	minimum_major=${minimum%%.*}
	minimum_rest=${minimum#*.}
	minimum_minor=${minimum_rest%%.*}
	minimum_patch=${minimum_rest#*.}
	minimum_patch=${minimum_patch%%.*}

	if [ "$current_major" -ne "$minimum_major" ]; then
		[ "$current_major" -gt "$minimum_major" ]
		return $?
	fi
	if [ "$current_minor" -ne "$minimum_minor" ]; then
		[ "$current_minor" -gt "$minimum_minor" ]
		return $?
	fi
	[ "$current_patch" -ge "$minimum_patch" ]
}

if has_bun; then
	BUN_VERSION=$(bun --version 2>/dev/null | sed 's/-.*//')
	[ -n "$BUN_VERSION" ] || fail "failed to read the Bun version"
	if ! version_ge "$BUN_VERSION" "$MIN_BUN_VERSION"; then
		if [ "$DRY_RUN" -eq 1 ]; then
			echo "dry-run: Bun $MIN_BUN_VERSION or newer is required (found $BUN_VERSION)" >&2
		else
			fail "Bun ${MIN_BUN_VERSION} or newer is required (found $BUN_VERSION)"
		fi
	fi
else
	if [ "$DRY_RUN" -eq 1 ]; then
		echo "dry-run: Bun not found; a real install would install Bun >= $MIN_BUN_VERSION" >&2
	else
		install_bun
		BUN_VERSION=$(bun --version 2>/dev/null | sed 's/-.*//')
		[ -n "$BUN_VERSION" ] || fail "failed to read the Bun version"
		version_ge "$BUN_VERSION" "$MIN_BUN_VERSION" ||
			fail "Bun ${MIN_BUN_VERSION} or newer is required (found $BUN_VERSION)"
	fi
fi

if [ "$DRY_RUN" -eq 1 ]; then
	command -v curl >/dev/null 2>&1 || echo "dry-run: curl is missing" >&2
	command -v tar >/dev/null 2>&1 || echo "dry-run: tar is missing" >&2
else
	command -v curl >/dev/null 2>&1 || fail "curl is required"
	command -v tar >/dev/null 2>&1 || fail "tar is required"
fi

if [ -z "$SOURCE_DIR" ]; then
	if command -v git >/dev/null 2>&1; then
		:
	else
		if [ "$DRY_RUN" -eq 1 ]; then
			echo "dry-run: git is missing; a real clone would fail" >&2
		else
			fail "git is required to clone the repository"
		fi
	fi
fi

case "$(uname -s)" in
	Linux) NATIVE_OS=linux ;;
	Darwin) NATIVE_OS=darwin ;;
	*) fail "unsupported OS: $(uname -s) (use WSL on Windows)" ;;
esac
case "$(uname -m)" in
	x86_64|amd64) NATIVE_ARCH=x64 ;;
	arm64|aarch64) NATIVE_ARCH=arm64 ;;
	*) fail "unsupported architecture: $(uname -m)" ;;
esac

MUSL=0
if [ "$NATIVE_OS" = linux ]; then
	if [ -f /etc/alpine-release ] || ldd --version 2>&1 | grep -qi musl; then
		MUSL=1
	fi
fi

if [ "$DRY_RUN" -eq 1 ]; then
	if [ -n "$SRC_PHYSICAL" ]; then
		SRC_DISPLAY="$SRC_PHYSICAL"
		PKG_VERSION=$(sed -n 's/^[[:space:]]*"version"[[:space:]]*:[[:space:]]*"\([^"]*\)".*/\1/p' \
			"$SRC_PHYSICAL/packages/coding-agent/package.json" | head -n 1)
		[ -n "$PKG_VERSION" ] || PKG_VERSION=unknown
	else
		SRC_DISPLAY="https://github.com/${REPO}@${REF} (clone)"
		PKG_VERSION=unknown
	fi
	RUNTIME_ID="${PKG_VERSION}-$(date +%Y%m%d%H%M%S)"
	echo "Dry run: no files will be written."
	echo "  source:       $SRC_DISPLAY"
	echo "  stage parent: $STAGE_PARENT/stage.XXXXXX"
	echo "  build dir:    $STAGE_PARENT/stage.XXXXXX/src"
	echo "  native:       $NATIVE_MODE (${NATIVE_OS}-${NATIVE_ARCH}$([ "$MUSL" = 1 ] && echo ', musl'))"
	echo "  runtime root: $RUNTIME_ROOT"
	echo "  runtime id:   $RUNTIME_ID (planned)"
	echo "  install dir:  $DEST"
	if [ "$DEST" = "$HOME/.local/bin" ] && [ "$RUNTIME_ROOT" = "$HOME/.local/share/astromp" ]; then
		echo "  symlinks:     $DEST/{omp,astromp} -> ../share/astromp/current/bin/*"
	else
		echo "  symlinks:     $DEST/{omp,astromp} -> $RUNTIME_ROOT/current/bin/*"
	fi
	exit 0
fi

if [ -d "$STAGE_PARENT" ]; then
	STAGE_PARENT_PHYSICAL=$(CDPATH='' cd -- "$STAGE_PARENT" && pwd -P)
	case "$STAGE_PARENT_PHYSICAL" in
		/mnt/vmshare|/mnt/vmshare/*) fail "stage directory must be on local disk, not /mnt/vmshare" ;;
	esac
fi
mkdir -p "$STAGE_PARENT" || fail "cannot create stage parent: $STAGE_PARENT"
STAGE=$(mktemp -d "$STAGE_PARENT/stage.XXXXXX") || fail "cannot create staging directory"

STAGING_RUNTIME=""
cleanup() {
	if [ -n "${STAGE:-}" ] && [ "$KEEP_STAGE" != "1" ]; then
		rm -rf "$STAGE"
	fi
	if [ -n "${STAGING_RUNTIME:-}" ]; then
		rm -rf "$STAGING_RUNTIME"
	fi
}
trap cleanup EXIT HUP INT TERM
echo "Staging build in $STAGE"

STAGE_PHYSICAL=$(CDPATH='' cd -- "$STAGE" && pwd -P)
case "$STAGE_PHYSICAL" in
	/mnt/vmshare|/mnt/vmshare/*) fail "stage directory must be on local disk, not /mnt/vmshare" ;;
esac
if [ -n "$SRC_PHYSICAL" ]; then
	case "$STAGE_PHYSICAL/" in
		"$SRC_PHYSICAL"/*) fail "stage directory must not be inside the source checkout" ;;
	esac
fi

BUILD_DIR="$STAGE/src"
if [ -n "$SRC_PHYSICAL" ]; then
	mkdir -p "$BUILD_DIR"
	echo "Copying source to staging (excluding .git, node_modules, dist, target, native addons)..."
	tar -C "$SRC_PHYSICAL" \
		--exclude='.git' \
		--exclude='node_modules' \
		--exclude='dist' \
		--exclude='target' \
		--exclude='packages/natives/native/*.node' \
		--exclude='packages/natives/native/*.node.zst' \
		--exclude='bazel-*' \
		-cf "$STAGE/source.tar" .
	tar -C "$BUILD_DIR" -xf "$STAGE/source.tar"
	rm -f "$STAGE/source.tar"
else
	command -v git >/dev/null 2>&1 || fail "git is required to clone the repository"
	case "$REPO" in
		*://*|git@*) REPO_URL=$REPO ;;
		*) REPO_URL="https://github.com/${REPO}.git" ;;
	esac
	echo "Cloning ${REPO_URL} (${REF}) into staging..."
	if ! git clone --depth 1 --branch "$REF" "$REPO_URL" "$BUILD_DIR" 2>/dev/null; then
		rm -rf "$BUILD_DIR"
		git clone "$REPO_URL" "$BUILD_DIR"
		(cd "$BUILD_DIR" && git checkout "$REF")
	fi
fi
[ -f "$BUILD_DIR/packages/coding-agent/package.json" ] ||
	fail "staged checkout is incomplete: $BUILD_DIR"

NATIVE_VERSION=$(cd "$BUILD_DIR" && bun -e 'const p = await Bun.file("packages/natives/package.json").json(); console.log(p.version)')
[ -n "$NATIVE_VERSION" ] || fail "failed to read the pi-natives version"

download_prebuilt_native() {
	if [ "$MUSL" = 1 ]; then
		return 1
	fi
	NATIVE_PKG="pi-natives-${NATIVE_OS}-${NATIVE_ARCH}"
	NATIVE_URL="https://registry.npmjs.org/@oh-my-pi/${NATIVE_PKG}/-/${NATIVE_PKG}-${NATIVE_VERSION}.tgz"
	mkdir -p "$STAGE/native-dl"
	echo "Fetching prebuilt ${NATIVE_PKG}@${NATIVE_VERSION}..."
	if ! curl -fsSL "$NATIVE_URL" -o "$STAGE/native-dl/package.tgz"; then
		return 1
	fi
	if ! tar -xzf "$STAGE/native-dl/package.tgz" -C "$STAGE/native-dl"; then
		return 1
	fi
	mkdir -p "$BUILD_DIR/packages/natives/native"
	if ! cp "$STAGE/native-dl/package/"*.node "$BUILD_DIR/packages/natives/native/" 2>/dev/null; then
		return 1
	fi
}

build_native() {
	command -v cargo >/dev/null 2>&1 ||
		fail "cargo is required to build the native addon; install Rust or use --native prebuilt"
	command -v cmake >/dev/null 2>&1 ||
		fail "cmake is required to build the native addon; install cmake or use --native prebuilt"
	echo "Building the native addon from source in staging..."
	(cd "$BUILD_DIR" && bun run build:native)
}

case "$NATIVE_MODE" in
	prebuilt)
		download_prebuilt_native || fail "no prebuilt native addon for ${NATIVE_OS}-${NATIVE_ARCH}"
		;;
	build)
		build_native
		;;
	auto)
		if [ "$MUSL" = 1 ]; then
			build_native
		elif ! download_prebuilt_native; then
			echo "Prebuilt native addon unavailable; falling back to a source build."
			build_native
		fi
		;;
esac

NATIVE_COUNT=0
for addon in "$BUILD_DIR/packages/natives/native/"*.node; do
	[ -f "$addon" ] || continue
	NATIVE_COUNT=$((NATIVE_COUNT + 1))
done
[ "$NATIVE_COUNT" -gt 0 ] ||
	fail "no native addon was staged in $BUILD_DIR/packages/natives/native"

echo "Installing dependencies in staging..."
(cd "$BUILD_DIR" && bun install --frozen-lockfile)

echo "Building astromp in staging..."
(cd "$BUILD_DIR/packages/coding-agent" && bun run build)

BIN="$BUILD_DIR/packages/coding-agent/dist/omp"
[ -x "$BIN" ] || fail "build did not produce $BIN"

PKG_VERSION=$(cd "$BUILD_DIR" && bun -e 'const p = await Bun.file("packages/coding-agent/package.json").json(); console.log(p.version)')
[ -n "$PKG_VERSION" ] || fail "failed to read the coding-agent version"
PKG_VERSION=$(printf '%s' "$PKG_VERSION" | tr '/' '-')
RUNTIME_ID="${PKG_VERSION}-$(date +%Y%m%d%H%M%S)"
[ -e "$RUNTIME_ROOT/$RUNTIME_ID" ] && RUNTIME_ID="${RUNTIME_ID}-$$"
RUNTIME_DIR="$RUNTIME_ROOT/$RUNTIME_ID"

mkdir -p "$RUNTIME_ROOT"
STAGING_RUNTIME="$RUNTIME_ROOT/.runtime-${RUNTIME_ID}.$$"
rm -rf "$STAGING_RUNTIME"
mkdir -p "$STAGING_RUNTIME/bin" "$STAGING_RUNTIME/native"

cp "$BIN" "$STAGING_RUNTIME/bin/omp"
chmod 755 "$STAGING_RUNTIME/bin/omp"
if ! ln "$STAGING_RUNTIME/bin/omp" "$STAGING_RUNTIME/bin/astromp" 2>/dev/null; then
	cp "$STAGING_RUNTIME/bin/omp" "$STAGING_RUNTIME/bin/astromp"
	chmod 755 "$STAGING_RUNTIME/bin/astromp"
fi

for addon in "$BUILD_DIR/packages/natives/native/"*.node; do
	[ -f "$addon" ] || continue
	cp "$addon" "$STAGING_RUNTIME/native/"
done

VERSION_OUT=$("$STAGING_RUNTIME/bin/astromp" --version 2>&1) ||
	fail "built astromp cannot start: $VERSION_OUT"
case "$VERSION_OUT" in
	astromp/*) ;;
	*) fail "unexpected astromp version output: $VERSION_OUT" ;;
esac
{
	printf '%s\n' "$VERSION_OUT"
	printf 'runtime=%s\n' "$RUNTIME_ID"
	printf 'built=%s\n' "$(date -Is 2>/dev/null || date)"
} >"$STAGING_RUNTIME/VERSION"

mv "$STAGING_RUNTIME" "$RUNTIME_DIR" || fail "cannot publish runtime: $RUNTIME_DIR"
STAGING_RUNTIME=""

atomic_symlink() {
	target=$1
	link=$2
	tmp="$link.tmp.$$"
	rm -f "$tmp"
	ln -s "$target" "$tmp" || return 1
	if mv -Tf "$tmp" "$link" 2>/dev/null; then
		return 0
	fi
	if mv -hf "$tmp" "$link" 2>/dev/null; then
		return 0
	fi
	rm -f "$link"
	mv -f "$tmp" "$link"
}

atomic_symlink "$RUNTIME_ID" "$RUNTIME_ROOT/current" ||
	fail "cannot switch $RUNTIME_ROOT/current"

mkdir -p "$DEST"
for name in astromp omp; do
	if [ "$DEST" = "$HOME/.local/bin" ] && [ "$RUNTIME_ROOT" = "$HOME/.local/share/astromp" ]; then
		link_target="../share/astromp/current/bin/$name"
	else
		link_target="$RUNTIME_ROOT/current/bin/$name"
	fi
	atomic_symlink "$link_target" "$DEST/$name" ||
		fail "cannot install $DEST/$name"
done

VERSION_OUT=$("$DEST/astromp" --version 2>&1) ||
	fail "installed astromp cannot start: $VERSION_OUT"
case "$VERSION_OUT" in
	astromp/*) ;;
	*) fail "unexpected astromp version output: $VERSION_OUT" ;;
esac
OMP_VERSION_OUT=$("$DEST/omp" --version 2>&1) ||
	fail "installed omp cannot start: $OMP_VERSION_OUT"
case "$OMP_VERSION_OUT" in
	astromp/*) ;;
	*) fail "unexpected omp version output: $OMP_VERSION_OUT" ;;
esac

echo "Installed $VERSION_OUT"
echo "  runtime: ${RUNTIME_DIR}"
echo "  current: ${RUNTIME_ROOT}/current -> ${RUNTIME_ID}"
echo "  links:   ${DEST}/astromp, ${DEST}/omp"
if [ "$KEEP_STAGE" = "1" ]; then
	echo "  stage:   ${STAGE}"
fi
if "$DEST/astromp" --smoke-test >/dev/null 2>&1; then
	echo "smoke-test: ok"
else
	echo "warning: astromp --smoke-test failed" >&2
fi

case ":$PATH:" in
	*":$DEST:"*) echo "Run 'omp' or 'astromp' to get started." ;;
	*)
		echo "Add $DEST to PATH:"
		echo "  bash/zsh: export PATH=\"$DEST:\$PATH\""
		echo "  fish:     fish_add_path \"$DEST\""
		;;
esac
