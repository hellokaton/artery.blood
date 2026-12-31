#!/bin/sh
# Install a prebuilt Artery.blood binary from GitHub Releases.
#
#   curl -fsSL https://raw.githubusercontent.com/hellokaton/artery.blood/main/install.sh | sh
#   ARTERY_VERSION=v0.3.0 sh install.sh
#   ARTERY_INSTALL_DIR="$HOME/bin" sh install.sh
set -eu

REPO="${ARTERY_REPO:-hellokaton/artery.blood}"
INSTALL_DIR="${ARTERY_INSTALL_DIR:-$HOME/.local/bin}"
VERSION="${ARTERY_VERSION:-latest}"

os="$(uname -s | tr '[:upper:]' '[:lower:]')"
case "$os" in
  darwin) os="macos" ;;
  linux) os="linux" ;;
  mingw*|msys*|cygwin*|windows*) os="windows" ;;
  *) echo "artery: unsupported OS: $os (prebuilt binaries: macOS, Linux, Windows)" >&2; exit 1 ;;
esac

arch="$(uname -m)"
case "$arch" in
  arm64|aarch64) arch="arm64" ;;
  x86_64|amd64) arch="x64" ;;
  *) echo "artery: unsupported architecture: $arch" >&2; exit 1 ;;
esac

if [ "$os" = "windows" ]; then
  if [ "$arch" != "x64" ]; then
    echo "artery: prebuilt Windows binaries are x86_64 only; use install.ps1 on x64 or build from source" >&2
    exit 1
  fi
  asset="artery-windows-x64.exe"
  bin_name="artery.exe"
else
  asset="artery-${os}-${arch}"
  bin_name="artery"
fi

if [ "$VERSION" = "latest" ]; then
  base="https://github.com/${REPO}/releases/latest/download"
else
  case "$VERSION" in v*) ;; *) VERSION="v$VERSION" ;; esac
  base="https://github.com/${REPO}/releases/download/${VERSION}"
fi

tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT INT TERM

echo "artery: downloading ${asset} (${VERSION})..."
curl -fsSL "${base}/${asset}" -o "${tmp}/${asset}"
curl -fsSL "${base}/SHA256SUMS" -o "${tmp}/SHA256SUMS" || true

if [ -s "${tmp}/SHA256SUMS" ]; then
  expected="$(awk -v f="$asset" '$2==f || $2=="*"f {print $1}' "${tmp}/SHA256SUMS" | head -n 1)"
  if command -v sha256sum >/dev/null 2>&1; then
    actual="$(sha256sum "${tmp}/${asset}" | awk '{print $1}')"
  elif command -v shasum >/dev/null 2>&1; then
    actual="$(shasum -a 256 "${tmp}/${asset}" | awk '{print $1}')"
  else
    actual=""
  fi
  if [ -n "$expected" ] && [ -n "$actual" ] && [ "$expected" != "$actual" ]; then
    echo "artery: checksum mismatch for ${asset}" >&2
    exit 1
  fi
fi

mkdir -p "$INSTALL_DIR"
chmod +x "${tmp}/${asset}"
mv "${tmp}/${asset}" "${INSTALL_DIR}/${bin_name}"
echo "artery: installed to ${INSTALL_DIR}/${bin_name}"
case ":$PATH:" in
  *":${INSTALL_DIR}:"*) ;;
  *) echo "artery: add ${INSTALL_DIR} to your PATH to run '${bin_name}'" ;;
esac
"${INSTALL_DIR}/${bin_name}" 2>&1 | head -n 4 || true
