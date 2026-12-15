#!/usr/bin/env bash
set -euo pipefail

# xibe (formerly agentty): AI pair programming agent, native Bionic build for
# Termux (no proot, no glibc, no patches at runtime).
#
# Upstream publishes no Android binary. The Bionic binary is cross-compiled
# with the NDK in CI (see build.yml) and passed in via XIBE_BIN.
# There is no download fallback: we publish no release assets.
#
# Usage: build.sh [aarch64] (upstream targets aarch64-linux-android only)
# Env: XIBE_VERSION (default: packages/xibe/VERSION),
#      XIBE_BIN (CI-built binary, required)

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/../.." && pwd)"
DEBS_DIR="$REPO_ROOT/debs"
mkdir -p "$DEBS_DIR"

VERSION="${XIBE_VERSION:-$(cat "$SCRIPT_DIR/VERSION")}"
PKGREL="${XIBE_PKGREL:-1}"
DEB_VERSION="${VERSION}-${PKGREL}"
PREFIX="data/data/com.termux/files/usr"
ARCH="${1:-aarch64}"

case "$ARCH" in
    aarch64) ;;
    *) echo "Error: xibe has no Android build for $ARCH (aarch64 only)" >&2; exit 1 ;;
esac

echo "=== Building xibe ${DEB_VERSION} (${ARCH}) ==="

BUILD_DIR="$(mktemp -d)"
PKG_DIR="${BUILD_DIR}/xibe_${DEB_VERSION}_${ARCH}"
mkdir -p "${PKG_DIR}/DEBIAN" "${PKG_DIR}/${PREFIX}/bin" "${PKG_DIR}/${PREFIX}/lib/xibe"

BIN_FILE="${BUILD_DIR}/xibe"
if [ -z "${XIBE_BIN:-}" ]; then
    echo "Error: XIBE_BIN is not set (NDK cross-compiled binary from CI, see build.yml)." >&2
    exit 1
fi
echo "Using CI-built binary: $XIBE_BIN"
cp "$XIBE_BIN" "$BIN_FILE"
# Sanity check: must be a non-empty ELF executable
if [ ! -s "$BIN_FILE" ]; then
    echo "Error: CI-built binary is empty" >&2
    exit 1
fi
if ! head -c 4 "$BIN_FILE" | grep -q $'\x7fELF'; then
    echo "Error: CI-built binary is not an ELF executable" >&2
    exit 1
fi

install -Dm755 "$BIN_FILE" "${PKG_DIR}/${PREFIX}/lib/xibe/xibe.bin"
install -Dm755 "$SCRIPT_DIR/helper/xibe.sh" "${PKG_DIR}/${PREFIX}/bin/xibe"
ln -s xibe "${PKG_DIR}/${PREFIX}/bin/agentty"

INSTALLED_SIZE="$(du -sk "${PKG_DIR}/${PREFIX}" | cut -f1)"

cat > "${PKG_DIR}/DEBIAN/control" << EOF
Package: xibe
Version: ${DEB_VERSION}
Architecture: ${ARCH}
Maintainer: Twilight <twilight@aliveos.org>
Installed-Size: ${INSTALLED_SIZE}
Depends: openssl, libnghttp2, libc++
Provides: agentty
Replaces: agentty
Conflicts: agentty
Section: devel
Priority: optional
Homepage: https://github.com/xibe-ai/xibe
Description: Blazing-fast AI pair programming in your terminal (formerly agentty)
 Native Bionic C++ agent (no proot): one static-ish binary with local
 RAG, any-model providers (including OpenAI-compatible endpoints),
 MCP support and agent skills. Run 'xibe' (or 'agentty') then /connect.
EOF

DEB_FILE="${DEBS_DIR}/xibe_${DEB_VERSION}_termux_${ARCH}.deb"
export REPRO_MTIME
REPRO_MTIME="$(git -C "$REPO_ROOT" log -1 --format=%ct -- packages/xibe 2>/dev/null || git -C "$REPO_ROOT" log -1 --format=%ct)"
bash "$REPO_ROOT/scripts/build-deb.sh" "$PKG_DIR" "$DEB_FILE"
echo "Built: $DEB_FILE"
rm -rf "$BUILD_DIR"
