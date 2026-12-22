#!/bin/sh
# koi installer. Usage:
#   curl -fsSL https://raw.githubusercontent.com/binaryofbaaj/koi/main/install.sh | sh
# Options (environment): PREFIX=~/.local (install location), KOI_FROM_SOURCE=1 (build instead of download).
set -eu

REPO="${KOI_REPO:-binaryofbaaj/koi}"
PREFIX="${PREFIX:-$HOME/.local}"

say() { printf '\033[38;5;218mkoi\033[0m %s\n' "$1"; }
fail() { printf '\033[1;31mkoi\033[0m %s\n' "$1" >&2; exit 1; }

[ "$(uname -s)" = "Darwin" ] || fail "This installer is for macOS. On Windows, see install.ps1 in the README."
major=$(sw_vers -productVersion | cut -d. -f1)
[ "$major" -ge 13 ] || fail "koi needs macOS 13 Ventura or later (this Mac runs $(sw_vers -productVersion))."

tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT

if [ "${KOI_FROM_SOURCE:-0}" != "1" ] &&
   curl -fsSL "https://github.com/$REPO/releases/latest/download/koi-macos.tar.gz" -o "$tmp/koi.tar.gz" 2>/dev/null; then
    tar -xzf "$tmp/koi.tar.gz" -C "$tmp"
    say "Downloaded the latest release."
else
    if ! xcrun --find swiftc >/dev/null 2>&1; then
        xcode-select --install 2>/dev/null || true
        fail "Building needs Apple's Command Line Tools. Finish their install, then run this again."
    fi
    say "Building from source..."
    curl -fsSL "https://github.com/$REPO/archive/refs/heads/main.tar.gz" | tar -xz -C "$tmp"
    src=$(find "$tmp" -maxdepth 1 -type d -name 'koi*' | head -n 1)
    (cd "$src" && make -s .build/koi) || fail "Build failed."
    mkdir -p "$tmp/koi/bin" && cp "$src/.build/koi" "$tmp/koi/bin/"
fi

[ -x "$tmp/koi/bin/koi" ] || fail "The download didn't contain koi."
mkdir -p "$PREFIX/bin"
cp "$tmp/koi/bin/koi" "$PREFIX/bin/koi"
xattr -d com.apple.quarantine "$PREFIX/bin/koi" 2>/dev/null || true
"$PREFIX/bin/koi" --help >/dev/null || fail "Installed, but koi didn't start. Try KOI_FROM_SOURCE=1."

case ":$PATH:" in
    *":$PREFIX/bin:"*) ;;
    *)
        rc="$HOME/.zshrc"
        [ "${SHELL##*/}" = "bash" ] && rc="$HOME/.bash_profile"
        line="export PATH=\"$PREFIX/bin:\$PATH\""
        if ! grep -qsF "$line" "$rc"; then
            printf '\n# Added by the koi installer\n%s\n' "$line" >> "$rc"
            say "Added $PREFIX/bin to your PATH in $rc. Open a new terminal tab to use it."
        fi
        ;;
esac

say "Installed. Run:  koi"
say "Leave it open in a corner while you work. Press f to feed the fish."
say "Uninstall:  rm \"$PREFIX/bin/koi\" && rm -rf ~/.local/state/koi"
