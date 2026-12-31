#!/bin/sh
# Install a prebuilt bloodflow binary from GitHub Releases.
#
#   curl -fsSL https://raw.githubusercontent.com/hellokaton/bloodflow/main/install.sh | sh
#   BLOODFLOW_VERSION=v0.3.0 sh install.sh
#   BLOODFLOW_INSTALL_DIR="$HOME/bin" sh install.sh
set -eu

REPO="${BLOODFLOW_REPO:-hellokaton/bloodflow}"
INSTALL_DIR="${BLOODFLOW_INSTALL_DIR:-$HOME/.local/bin}"
VERSION="${BLOODFLOW_VERSION:-latest}"

os="$(uname -s | tr '[:upper:]' '[:lower:]')"
case "$os" in
  darwin) os="macos" ;;
  linux) os="linux" ;;
  *) echo "bloodflow: unsupported OS: $os (prebuilt binaries: macOS, Linux)" >&2; exit 1 ;;
esac

arch="$(uname -m)"
case "$arch" in
  arm64|aarch64) arch="arm64" ;;
  x86_64|amd64) arch="x64" ;;
  *) echo "bloodflow: unsupported architecture: $arch" >&2; exit 1 ;;
esac

asset="bloodflow-${os}-${arch}"
if [ "$VERSION" = "latest" ]; then
  base="https://github.com/${REPO}/releases/latest/download"
else
  case "$VERSION" in v*) ;; *) VERSION="v$VERSION" ;; esac
  base="https://github.com/${REPO}/releases/download/${VERSION}"
fi

tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT INT TERM

echo "bloodflow: downloading ${asset} (${VERSION})..."
curl -fsSL "${base}/${asset}" -o "${tmp}/${asset}"
curl -fsSL "${base}/SHA256SUMS" -o "${tmp}/SHA256SUMS" || true

if [ -s "${tmp}/SHA256SUMS" ] && command -v sha256sum >/dev/null 2>&1; then
  expected="$(awk -v f="$asset" '$2==f || $2=="*"f {print $1}' "${tmp}/SHA256SUMS" | head -n 1)"
  actual="$(sha256sum "${tmp}/${asset}" | awk '{print $1}')"
  if [ -n "$expected" ] && [ "$expected" != "$actual" ]; then
    echo "bloodflow: checksum mismatch for ${asset}" >&2
    exit 1
  fi
elif command -v shasum >/dev/null 2>&1; then
  expected="$(awk -v f="$asset" '$2==f || $2=="*"f {print $1}' "${tmp}/SHA256SUMS" 2>/dev/null | head -n 1 || true)"
  actual="$(shasum -a 256 "${tmp}/${asset}" | awk '{print $1}')"
  if [ -n "$expected" ] && [ "$expected" != "$actual" ]; then
    echo "bloodflow: checksum mismatch for ${asset}" >&2
    exit 1
  fi
fi

mkdir -p "$INSTALL_DIR"
chmod +x "${tmp}/${asset}"
mv "${tmp}/${asset}" "${INSTALL_DIR}/bloodflow"
echo "bloodflow: installed to ${INSTALL_DIR}/bloodflow"
case ":$PATH:" in
  *":${INSTALL_DIR}:"*) ;;
  *) echo "bloodflow: add ${INSTALL_DIR} to your PATH to run 'bloodflow'" ;;
esac
"${INSTALL_DIR}/bloodflow" 2>&1 | head -n 4 || true
