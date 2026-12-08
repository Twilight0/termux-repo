#!/usr/bin/env bash
set -euo pipefail

# 9router-go: 9Router-compatible LLM routing gateway, written in Go.
#
# Upstream publishes no Android binary. The Go build is cross-compiled in CI
# (see build.yml) and passed in via NINEROUTER_GO_BIN.
#
#   aarch64: pure Go, CGO_ENABLED=0 (arm64 gets the internal linker)
#   x86_64:  Go's android/amd64 port needs external linking, so it is built
#            with CGO_ENABLED=1 against the NDK's clang
#
# The binary is fully static: no libc, no proot, nothing to patch at runtime.
#
# Usage: build.sh [aarch64|x86_64]
# Env: NINEROUTER_GO_VERSION (default: packages/9router-go/VERSION),
#      NINEROUTER_GO_BIN (CI-built binary, required)

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/../.." && pwd)"
DEBS_DIR="$REPO_ROOT/debs"
mkdir -p "$DEBS_DIR"

VERSION="${NINEROUTER_GO_VERSION:-$(cat "$SCRIPT_DIR/VERSION")}"
PKGREL="${NINEROUTER_GO_PKGREL:-1}"
DEB_VERSION="${VERSION}-${PKGREL}"
PREFIX="data/data/com.termux/files/usr"
ARCH="${1:-aarch64}"

case "$ARCH" in
    aarch64|x86_64) ;;
    *) echo "Error: unsupported architecture: $ARCH" >&2; exit 1 ;;
esac

echo "=== Building 9router-go ${DEB_VERSION} (${ARCH}) ==="

BUILD_DIR="$(mktemp -d)"
PKG_DIR="${BUILD_DIR}/9router-go_${DEB_VERSION}_${ARCH}"
mkdir -p "${PKG_DIR}/DEBIAN" "${PKG_DIR}/${PREFIX}/bin" "${PKG_DIR}/${PREFIX}/lib/9router-go"

BIN_FILE="${BUILD_DIR}/9router-go"
if [ -z "${NINEROUTER_GO_BIN:-}" ]; then
    echo "Error: NINEROUTER_GO_BIN is not set (CI-built binary, see build.yml)." >&2
    exit 1
fi
echo "Using CI-built binary: $NINEROUTER_GO_BIN"
cp "$NINEROUTER_GO_BIN" "$BIN_FILE"
if [ ! -s "$BIN_FILE" ]; then
    echo "Error: CI-built binary is empty" >&2
    exit 1
fi
if ! head -c 4 "$BIN_FILE" | grep -q $'\x7fELF'; then
    echo "Error: CI-built binary is not an ELF executable" >&2
    exit 1
fi

install -Dm755 "$BIN_FILE" "${PKG_DIR}/${PREFIX}/lib/9router-go/9router-go"

# Wrapper: keep its state in the default ~/.9router, on loopback only.
cat > "${PKG_DIR}/${PREFIX}/bin/9router-go" <<'WRAPPER'
#!/data/data/com.termux/files/usr/bin/sh
# 9router-go launcher.
#
# State, config and the SQLite database live in ~/.9router (upstream default;
# override with 9ROUTER_HOME if that ever changes). The gateway listens on
# loopback by default; pass --port to move it.
PREFIX="${PREFIX:-/data/data/com.termux/files/usr}"
exec "$PREFIX/lib/9router-go/9router-go" "$@"
WRAPPER
chmod 755 "${PKG_DIR}/${PREFIX}/bin/9router-go"

INSTALLED_SIZE="$(du -sk "${PKG_DIR}/${PREFIX}" | cut -f1)"

cat > "${PKG_DIR}/DEBIAN/control" << EOF
Package: 9router-go
Version: ${DEB_VERSION}
Architecture: ${ARCH}
Maintainer: Twilight <twilight@aliveos.org>
Installed-Size: ${INSTALLED_SIZE}
Depends: termux-tools
Section: devel
Priority: optional
Homepage: https://github.com/luqman-v1/9router-go
Description: High-performance Go proxy gateway for 9Router LLM routing
 Drop-in replacement for the Node.js 9Router: an OpenAI-compatible
 routing gateway for Claude, GPT, Gemini, DeepSeek and other providers,
 with smart fallback, provider health checks and a web dashboard.
 Single static Go binary, no Node.js and no proot required.
EOF

DEB_FILE="${DEBS_DIR}/9router-go_${DEB_VERSION}_termux_${ARCH}.deb"
export REPRO_MTIME
REPRO_MTIME="$(git -C "$REPO_ROOT" log -1 --format=%ct -- packages/9router-go 2>/dev/null || git -C "$REPO_ROOT" log -1 --format=%ct)"
bash "$REPO_ROOT/scripts/build-deb.sh" "$PKG_DIR" "$DEB_FILE"
echo "Built: $DEB_FILE"
rm -rf "$BUILD_DIR"
