<#
.SYNOPSIS
Builds Astro Harness from this checkout for native Windows and exposes it on PATH.

.DESCRIPTION
Runs entirely from the checkout that contains this script: no install directory,
versioned runtime, or hardcoded project path. It

  * fetches the matching win32 native addon (or builds it with -Native build),
  * runs `bun install --frozen-lockfile`,
  * builds `packages\coding-agent\dist\omp.exe` in place,
  * verifies `--version` and `--smoke-test`,
  * creates `dist\astromp.cmd`, and
  * adds `dist` to the current user's PATH unless -NoPath is given.

The PATH entry is derived from the script location, so moving the checkout only
requires re-running the script.

.PARAMETER Native
`prebuilt` downloads `@oh-my-pi/pi-natives-<arch>` from npm; `build` runs the
local native build (requires Rust, Visual Studio C++ tools, CMake, and Ninja).

.PARAMETER RefreshNative
Re-downloads the prebuilt addon even when one is already present.

.PARAMETER Force
Builds even when a session from this checkout is still running. Windows locks a
running .exe, so the build will normally fail in that case.

.PARAMETER NoPath
Builds and verifies only; leaves the user PATH untouched.

.EXAMPLE
powershell -ExecutionPolicy Bypass -File .\scripts\build-windows.ps1

.EXAMPLE
.\scripts\build-windows.ps1 -Native build -RefreshNative
#>
#Requires -Version 5.1

[CmdletBinding()]
param(
	[ValidateSet("prebuilt", "build")]
	[string]$Native = "prebuilt",
	[switch]$RefreshNative,
	[switch]$Force,
	[switch]$NoPath
)

Set-StrictMode -Version Latest
$ErrorActionPreference = "Stop"
$ProgressPreference = "SilentlyContinue"

function Fail([string]$Message) {
	throw $Message
}

if ([Environment]::OSVersion.Platform -ne [PlatformID]::Win32NT) {
	Fail "This script builds native Windows binaries. On Linux/macOS use install-astromp-local.sh; on Windows without native build support use WSL2."
}

if ($PSVersionTable.PSVersion -lt [version]"5.1") {
	Fail "Windows PowerShell 5.1 or newer is required (found $($PSVersionTable.PSVersion))."
}

# Prefer PROCESSOR_ARCHITEW6432: PowerShell may itself be running under WOW64.
$rawArch = if ($env:PROCESSOR_ARCHITEW6432) { $env:PROCESSOR_ARCHITEW6432 } else { $env:PROCESSOR_ARCHITECTURE }
if (-not $rawArch) {
	Fail "Unable to determine the Windows architecture."
}
switch ($rawArch.ToUpperInvariant()) {
	"AMD64" { $nativeTag = "win32-x64" }
	"ARM64" { $nativeTag = "win32-arm64" }
	default { Fail "Unsupported Windows architecture: $rawArch (x64 and arm64 are supported)." }
}

$repoRoot = Split-Path -Parent $PSScriptRoot
$packages = Join-Path $repoRoot "packages"
$codingAgent = Join-Path $packages "coding-agent"
$natives = Join-Path $packages "natives"
$nativeDir = Join-Path $natives "native"
$dist = Join-Path $codingAgent "dist"
$exe = Join-Path $dist "omp.exe"
$shim = Join-Path $dist "astromp.cmd"

if (-not (Test-Path (Join-Path $codingAgent "package.json"))) {
	Fail "Could not find packages\coding-agent under '$repoRoot'. Run this script from a checkout: .\scripts\build-windows.ps1"
}

$nativeVersion = (Get-Content (Join-Path $natives "package.json") -Raw | ConvertFrom-Json).version
if (-not $nativeVersion) {
	Fail "Could not read the pi-natives version from packages\natives\package.json."
}

$bunCommand = Get-Command bun -ErrorAction SilentlyContinue
if (-not $bunCommand) {
	Fail "Bun >= 1.3.14 is required. Install it from https://bun.sh and re-run."
}
$bunVersion = (& bun --version 2>$null | Select-Object -First 1).Trim()
if ($bunVersion -notmatch '^\d+\.\d+\.\d+') {
	Fail "Could not read the Bun version (got '$bunVersion')."
}
if ([version]$bunVersion -lt [version]"1.3.14") {
	Fail "Bun >= 1.3.14 is required (found $bunVersion)."
}

# The loader rejects addons from another release, so treat a version-mismatched
# file as absent and fetch the matching one. Latin-1 preserves the embedded
# stamp bytes one-to-one.
function Test-AddonVersion([string]$Path, [string]$Version) {
	try {
		$text = [Text.Encoding]::GetEncoding(28591).GetString([IO.File]::ReadAllBytes($Path))
		return $text.Contains("PI_NATIVES_VERSION_STAMP:$Version" + [char]0)
	} catch {
		return $false
	}
}

$distPrefix = [IO.Path]::GetFullPath($dist).TrimEnd('\') + '\'
$running = @(Get-Process -Name omp, astromp -ErrorAction SilentlyContinue | Where-Object {
	$processPath = $null
	try {
		$processPath = $_.Path
	} catch {
		# Some processes deny Path access; they cannot be this checkout's binary.
	}
	$processPath -and $processPath.StartsWith($distPrefix, [StringComparison]::OrdinalIgnoreCase)
})
if ($running.Count -gt 0 -and -not $Force) {
	$pids = ($running | ForEach-Object { $_.Id }) -join ", "
	Fail "A session from this checkout is still running (PID $pids). Windows locks the running .exe; close it first or pass -Force."
}

# Drop target addons from another release: embedding validates every candidate,
# so a stale modern/baseline file next to a current one would fail the build.
$existingAddons = @(Get-ChildItem -Path $nativeDir -Filter "pi_natives.$nativeTag*.node" -ErrorAction SilentlyContinue)
foreach ($addon in $existingAddons) {
	if (-not (Test-AddonVersion $addon.FullName $nativeVersion)) {
		try {
			Remove-Item -Path $addon.FullName -Force
		} catch {
			Fail "Could not replace stale native addon '$($addon.Name)'. Close any session using this checkout and re-run. $($_.Exception.Message)"
		}
	}
}

if ($Native -eq "build") {
	Push-Location $natives
	try {
		& bun run build
		if ($LASTEXITCODE -ne 0) {
			Fail "Native addon build failed (requires Rust, Visual Studio C++ tools, CMake, and Ninja)."
		}
	} finally {
		Pop-Location
	}
} else {
	$matchingAddons = @(Get-ChildItem -Path $nativeDir -Filter "pi_natives.$nativeTag*.node" -ErrorAction SilentlyContinue | Where-Object { Test-AddonVersion $_.FullName $nativeVersion })
	if ($RefreshNative -or $matchingAddons.Count -eq 0) {
		if (-not (Get-Command tar.exe -ErrorAction SilentlyContinue)) {
			Fail "tar.exe is required to extract the prebuilt native addon. Use -Native build or install Windows 10 1803+."
		}

		$nativeUrl = "https://registry.npmjs.org/@oh-my-pi/pi-natives-$nativeTag/-/pi-natives-$nativeTag-$nativeVersion.tgz"

		# Windows PowerShell 5.1 may still default to TLS 1.0; npm needs 1.2.
		try {
			[Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12
		} catch {}

		# Keep the download/staging inside the checkout (under gitignored dist/).
		New-Item -ItemType Directory -Force -Path $dist | Out-Null
		$tmp = Join-Path $dist (".native-download-" + [guid]::NewGuid().ToString("N"))
		New-Item -ItemType Directory -Path $tmp | Out-Null
		try {
			$tgz = Join-Path $tmp "natives.tgz"
			Write-Host "Fetching $nativeUrl"
			try {
				Invoke-WebRequest -Uri $nativeUrl -OutFile $tgz -UseBasicParsing
			} catch {
				Fail "Could not download $nativeUrl. Use -Native build to compile it locally. $($_.Exception.Message)"
			}
			& tar.exe -xzf $tgz -C $tmp
			if ($LASTEXITCODE -ne 0) {
				Fail "tar.exe could not extract $nativeUrl"
			}
			New-Item -ItemType Directory -Force -Path $nativeDir | Out-Null
			$copied = 0
			Get-ChildItem -Path (Join-Path $tmp "package") -Filter "*.node" | ForEach-Object {
				Copy-Item -Path $_.FullName -Destination (Join-Path $nativeDir $_.Name) -Force
				$copied += 1
			}
			if ($copied -eq 0) {
				Fail "No .node files were found in $nativeUrl"
			}
		} finally {
			Remove-Item -Recurse -Force $tmp -ErrorAction SilentlyContinue
		}
	}
}

$hostAddons = @(Get-ChildItem -Path $nativeDir -Filter "pi_natives.$nativeTag*.node" -ErrorAction SilentlyContinue | Where-Object { Test-AddonVersion $_.FullName $nativeVersion })
if ($hostAddons.Count -eq 0) {
	Fail "No $nativeTag native addon stamped for pi-natives $nativeVersion is present in $nativeDir. Use -Native build or -RefreshNative."
}

Push-Location $repoRoot
try {
	& bun install --frozen-lockfile
	if ($LASTEXITCODE -ne 0) {
		Fail "bun install --frozen-lockfile failed."
	}
} finally {
	Pop-Location
}

Push-Location $codingAgent
try {
	& bun run build
	if ($LASTEXITCODE -ne 0) {
		Fail "bun run build failed."
	}
} finally {
	Pop-Location
}

if (-not (Test-Path $exe)) {
	Fail "Build did not produce $exe."
}
$versionOutput = ((& $exe --version) -join "`n").Trim()
if ($LASTEXITCODE -ne 0 -or $versionOutput -notmatch '^astromp/') {
	Fail "Built executable failed --version (output: '$versionOutput')."
}
& $exe --smoke-test
if ($LASTEXITCODE -ne 0) {
	Fail "Built executable failed --smoke-test."
}

# `astromp` resolves to the same binary without copying 100+ MB or requiring a symlink.
Set-Content -Path $shim -Value "@echo off`r`n`"%~dp0omp.exe`" %*" -Encoding ASCII
$shimOutput = ((& $shim --version) -join "`n").Trim()
if ($LASTEXITCODE -ne 0 -or $shimOutput -notmatch '^astromp/') {
	Fail "astromp.cmd failed --version (output: '$shimOutput')."
}

if (-not $NoPath) {
	$distFull = [IO.Path]::GetFullPath($dist).TrimEnd('\')
	$userPath = [Environment]::GetEnvironmentVariable("Path", "User")
	if ([string]::IsNullOrWhiteSpace($userPath)) {
		$userPath = ""
	}
	$entries = @($userPath -split ';' | Where-Object { -not [string]::IsNullOrWhiteSpace($_) })
	$alreadyOnPath = @($entries | Where-Object { $_.TrimEnd('\') -ieq $distFull }).Count -gt 0
	if (-not $alreadyOnPath) {
		$newPath = if ($entries.Count -eq 0) { $distFull } else { ($entries -join ';') + ';' + $distFull }
		[Environment]::SetEnvironmentVariable("Path", $newPath, "User")
		Write-Host "[OK] Added $distFull to the user PATH."
	} else {
		Write-Host "[OK] $distFull is already on the user PATH."
	}

	$livePath = if ($null -eq $env:Path) { "" } else { $env:Path }
	$processEntries = @($livePath -split ';' | Where-Object { -not [string]::IsNullOrWhiteSpace($_) })
	if (-not (@($processEntries | Where-Object { $_.TrimEnd('\') -ieq $distFull }).Count -gt 0)) {
		$env:Path = "$distFull;$livePath"
	}
}

Write-Host "[OK] Built $exe"
Write-Host "     Run 'astromp' or 'omp' from a new terminal."
