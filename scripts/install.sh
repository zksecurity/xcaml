#!/bin/sh
# XCaml One-Line Installer (rustup-style bootstrap script)
# Usage: curl -fsSL https://raw.githubusercontent.com/zksecurity/xcaml/main/scripts/install.sh | sh
set -eu

REPO="${XCAML_REPO:-zksecurity/xcaml}"
XCAML_HOME="${XCAML_HOME:-$HOME/.xcaml}"
VERSION="${XCAML_VERSION:-latest}"

say() { printf 'xcamlup: %s\n' "$1"; }
err() { printf 'xcamlup: error: %s\n' "$1" >&2; exit 1; }

detect_target() {
  os="$(uname -s | tr '[:upper:]' '[:lower:]')"
  arch="$(uname -m | tr '[:upper:]' '[:lower:]')"
  case "$arch" in
    x86_64|amd64) arch="x86_64" ;;
    aarch64|arm64) arch="aarch64" ;;
  esac
  case "$os" in
    linux) echo "${arch}-unknown-linux-gnu" ;;
    darwin) echo "${arch}-apple-darwin" ;;
    *) err "unsupported operating system: $os" ;;
  esac
}

TARGET="$(detect_target)"
say "Detected host target: $TARGET"
say "Installing into: $XCAML_HOME"

mkdir -p "$XCAML_HOME/toolchains" "$XCAML_HOME/bin"

if [ "$VERSION" = "latest" ]; then
  TAG="$(curl -fsSL "https://api.github.com/repos/$REPO/releases/latest" 2>/dev/null \
    | sed -n 's/.*"tag_name"[[:space:]]*:[[:space:]]*"\([^"]*\)".*/\1/p' | head -n 1 || true)"
else
  TAG="$VERSION"
fi

if [ -n "$TAG" ]; then
  ARCHIVE_URL="https://github.com/$REPO/releases/download/$TAG/xcaml-${TAG}-${TARGET}.tar.gz"
  TMP_TAR="$(mktemp)"
  say "Downloading release $TAG from $ARCHIVE_URL..."
  if curl -fsSL "$ARCHIVE_URL" -o "$TMP_TAR" 2>/dev/null; then
    TC_NAME="${TAG#v}"
    TC_DIR="$XCAML_HOME/toolchains/$TC_NAME"
    rm -rf "$TC_DIR"
    mkdir -p "$TC_DIR"
    tar -xzf "$TMP_TAR" -C "$TC_DIR" --strip-components=1
    rm -f "$TMP_TAR"
    cp "$TC_DIR/bin/xcamlup" "$XCAML_HOME/bin/xcamlup"
    chmod +x "$XCAML_HOME/bin/xcamlup"
    "$XCAML_HOME/bin/xcamlup" default "$TC_NAME"
    say "Successfully installed XCaml $TC_NAME!"
    printf '\nAdd XCaml to your PATH:\n  export PATH="%s/bin:$PATH"\n\nThen create your first project:\n  xcaml new hello && cd hello && xcaml run\n' "$XCAML_HOME"
    exit 0
  fi
  rm -f "$TMP_TAR"
  say "Prebuilt archive not available for $TARGET; falling back to source build..."
else
  say "No prebuilt GitHub release found yet; building XCaml from source..."
fi

# Source fallback (clean reproducible bootstrap from OCaml 5.5.2 fork)
for tool in git gcc make; do
  command -v "$tool" >/dev/null 2>&1 || err "required build tool '$tool' not found in PATH"
done

SRC_DIR="$XCAML_HOME/src"
TC_DIR="$XCAML_HOME/toolchains/main"
rm -rf "$SRC_DIR"
say "Cloning https://github.com/$REPO.git..."
git clone --depth 1 "https://github.com/$REPO.git" "$SRC_DIR"

say "Building OCaml 5.5.2 compiler foundation (this takes ~2 minutes)..."
(
  cd "$SRC_DIR/ocaml"
  ./configure --prefix="$TC_DIR"
  NPROC="$(nproc 2>/dev/null || sysctl -n hw.ncpu 2>/dev/null || echo 4)"
  make -j"$NPROC"
  make install
  cd "$SRC_DIR"
  make INSTALL="$TC_DIR"
)

cp "$TC_DIR/bin/xcamlup" "$XCAML_HOME/bin/xcamlup"
chmod +x "$XCAML_HOME/bin/xcamlup"
"$XCAML_HOME/bin/xcamlup" default main

say "XCaml is installed!"
printf '\nAdd XCaml to your PATH:\n  export PATH="%s/bin:$PATH"\n\nThen run:\n  xcamlup show\n  xcaml new hello && cd hello && xcaml run\n' "$XCAML_HOME"
