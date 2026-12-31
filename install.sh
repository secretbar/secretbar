#!/bin/bash
set -euo pipefail
root="$(cd "$(dirname "$0")" && pwd)"
claude_hook=0; app=0; legacy_only=0; warn=""
for a in "$@"; do
  case "$a" in
    --claude-hook) claude_hook=1 ;;
    --renew) legacy_only=1 ;;  # the LaunchAgent of the data protection store calls it (018)
    --app) app=1 ;;
    *) echo "install.sh: unknown option $a" >&2; exit 64 ;;
  esac
done

drop_legacy() {
  local plist="$HOME/Library/LaunchAgents/secretcli.renew.plist" f
  if [ -f "$plist" ]; then
    rm -f "$plist"  # first: bootout can stop this script when the agent itself runs it
    launchctl bootout "gui/$(id -u)/secretcli.renew" 2>/dev/null || true
    echo "legacy: LaunchAgent secretcli.renew removed" >&2
  fi
  rm -rf "$root/build/SecretStore.app" "$root/build/test/SecretStoreTest.app"
  rm -f "$root"/build/SecretStore.expires "$root"/build/SecretStore.src-sha256 \
    "$root"/build/test/SecretStoreTest.expires "$root"/build/test/SecretStoreTest.src-sha256 \
    "$HOME/.local/state/secret/agent.sock" "$HOME/.local/state/secret/agent.lock" "$HOME/.local/state/secret/renew.log"
  local profiles="$HOME/Library/Developer/Xcode/UserData/Provisioning Profiles"
  [ -d "$profiles" ] || return 0
  for f in "$profiles"/*.provisionprofile; do
    [ -f "$f" ] || continue
    if security cms -D -i "$f" 2>/dev/null | grep -cE '<string>[A-Z0-9]+\.secretcli\.[a-z0-9]+\.store(-test)?</string>' >/dev/null; then
      rm -f "$f"
      echo "legacy: profile of the data protection helper removed" >&2
    fi
  done
}

# Helper of the Secure Enclave store (017, 018): swiftc, no profile. A new build when the source changed.
vault_build() {
  local dir="$root/build" sum
  sum="$(shasum -a 256 "$root/helper/store/main.swift" | cut -d' ' -f1)"
  # A signature that fails verification (a revoked certificate, 020) means a new build too.
  if [ -x "$dir/secret-vault" ] && [ "$(cat "$dir/secret-vault.src-sha256" 2>/dev/null)" = "$sum" ] \
      && codesign --verify --strict "$dir/secret-vault" 2>/dev/null; then
    echo "vault helper: $dir/secret-vault (up to date)" >&2
    return 0
  fi
  local rc=0
  "$dir/secret-vault" lock 2>/dev/null || true
  "$root/helper/store/build.sh" Release "$dir" >/dev/null || rc=$?
  case $rc in
    0) echo "vault helper: $dir/secret-vault" >&2 ;;
    2) echo "vault helper: not built, swiftc not found" >&2 ;;
    *) echo "vault helper: build failed" >&2; return 1 ;;
  esac
}

# Helper of the Safari cookie import (027): swiftc, a new build when the source changed.
cookies_build() {
  local dir="$root/build" sum rc=0
  sum="$(shasum -a 256 "$root/helper/cookies/main.swift" | cut -d' ' -f1)"
  if [ -x "$dir/secret-cookies" ] && [ "$(cat "$dir/secret-cookies.src-sha256" 2>/dev/null)" = "$sum" ] \
      && codesign --verify --strict "$dir/secret-cookies" 2>/dev/null; then
    echo "cookies helper: $dir/secret-cookies (up to date)" >&2
    return 0
  fi
  "$root/helper/cookies/build.sh" Release "$dir" >/dev/null || rc=$?
  case $rc in
    0) echo "cookies helper: $dir/secret-cookies" >&2 ;;
    2) echo "cookies helper: not built, swiftc not found, secret cookie is not available" >&2 ;;
    *) echo "cookies helper: build failed, secret cookie is not available" >&2 ;;
  esac
}

# Loopback daemon of the Safari extension bridge (030): swiftc, a new build when the source changed.
bridge_build() {
  local dir="$root/build" sum rc=0
  sum="$(shasum -a 256 "$root/helper/bridge/main.swift" | cut -d' ' -f1)"
  if [ -x "$dir/secret-bridge" ] && [ "$(cat "$dir/secret-bridge.src-sha256" 2>/dev/null)" = "$sum" ] \
      && codesign --verify --strict "$dir/secret-bridge" 2>/dev/null; then
    echo "bridge daemon: $dir/secret-bridge (up to date)" >&2
    return 0
  fi
  "$root/helper/bridge/build.sh" Release "$dir" >/dev/null || rc=$?
  case $rc in
    0) echo "bridge daemon: $dir/secret-bridge" >&2 ;;
    2) echo "bridge daemon: not built, swiftc not found, secret cookie bridge is not available" >&2 ;;
    *) echo "bridge daemon: build failed, secret cookie bridge is not available" >&2 ;;
  esac
}

# Helper of secret passwords (046): swiftc, a new build when the source changed.
passwords_build() {
  local dir="$root/build" sum rc=0
  sum="$(shasum -a 256 "$root/helper/passwords/main.swift" | cut -d' ' -f1)"
  if [ -x "$dir/secret-passwords" ] && [ "$(cat "$dir/secret-passwords.src-sha256" 2>/dev/null)" = "$sum" ] \
      && codesign --verify --strict "$dir/secret-passwords" 2>/dev/null; then
    echo "passwords helper: $dir/secret-passwords (up to date)" >&2
    return 0
  fi
  "$root/helper/passwords/build.sh" Release "$dir" >/dev/null || rc=$?
  case $rc in
    0) echo "passwords helper: $dir/secret-passwords" >&2 ;;
    2) echo "passwords helper: not built, swiftc not found, secret passwords is not available" >&2 ;;
    *) echo "passwords helper: build failed, secret passwords is not available" >&2 ;;
  esac
}

drop_legacy
[ $legacy_only -eq 0 ] || exit 0
# Helper: ad-hoc signature with hardened runtime. Its items are bound to the cdhash, so a new build
# gets the items from the old one before it replaces it (secret __rehelper).
helper="$root/build/secret-auth"
sum="$(shasum -a 256 "$root/helper/secret-auth.swift" | cut -d' ' -f1)"
if ! command -v swiftc >/dev/null 2>&1; then
  echo "helper: swiftc not found (xcode-select --install), Touch ID is not available" >&2
elif [ -x "$helper" ] && [ "$(cat "$helper.src-sha256" 2>/dev/null)" = "$sum" ]; then
  echo "helper: $helper (up to date)" >&2
else
  mkdir -p "$root/build"
  if swiftc -swift-version 5 -O "$root/helper/secret-auth.swift" -o "$helper.new" 2>/dev/null \
      && codesign -f -s - -o runtime "$helper.new" 2>/dev/null; then
    # A failed move of the items (042): keep the old build, it still reads them, and go on.
    if [ -x "$helper" ] && ! "$root/bin/secret" __rehelper "$helper.new"; then
      rm -f "$helper.new"
      warn="the Touch ID helper of the file keychain kept the old build, run install.sh again to update it"
      echo "helper: kept the old build" >&2
    else
      mv "$helper.new" "$helper"
      echo "$sum" > "$helper.src-sha256"
      echo "helper: $helper" >&2
    fi
  else
    rm -f "$helper.new"
    echo "helper: build failed, Touch ID is not available" >&2
  fi
fi

comp_dir="${ZSH_CUSTOM:-$HOME/.oh-my-zsh/custom}/completions"
if [ -d "$(dirname "$comp_dir")" ]; then
  mkdir -p "$comp_dir"
  ln -sfn "$root/completions/_secret" "$comp_dir/_secret"
  echo "zsh completion: $comp_dir/_secret (open a new terminal)" >&2
else
  echo "zsh completion: add $root/completions to fpath before compinit in ~/.zshrc" >&2
fi

vault_build || true
cookies_build || true
bridge_build || true
passwords_build || true

# The link comes after the builds (055): with the Secure Enclave store on, a root without the store
# helper cannot read a secret, so the old install stays in use.
src="$root/bin/secret"
dst="$HOME/.local/bin/secret"
mkdir -p "$(dirname "$dst")"
if [ ! -x "$root/build/secret-vault" ] && [ "$(cat "$HOME/.local/state/secret/store" 2>/dev/null)" = vault ]; then
  warn="${warn:+$warn; }the helper of the Secure Enclave store is not built, $dst was not changed"
else
  if [ -e "$dst" ] && [ ! -L "$dst" ]; then
    mv "$dst" "$dst.bak"
    echo "old file moved to $dst.bak" >&2
  fi
  ln -sfn "$src" "$dst"
  echo "installed: $dst -> $src" >&2
fi

# Copies build/NAME.app to DEST. The old app goes only when the new copy is complete (055).
install_app() {
  local name="$1" dest="$2" other="$HOME/Applications/$1.app"
  mkdir -p "$(dirname "$dest")"
  rm -rf "$dest.new"
  if ! ditto "$root/build/$name.app" "$dest.new"; then
    rm -rf "$dest.new"
    warn="${warn:+$warn; }$name.app was not copied to $dest"
    return 1
  fi
  [ "$name" != SecretBar ] || pkill -x SecretBar 2>/dev/null || true
  rm -rf "$dest"
  mv "$dest.new" "$dest"
  [ "$dest" = "$other" ] || rm -rf "$other"
}

dest="/Applications/SecretBar.app"
[ -w /Applications ] || dest="$HOME/Applications/SecretBar.app"
if [ $app -eq 1 ] || [ -d "$dest" ] || [ -d "$HOME/Applications/SecretBar.app" ]; then
  sum="$("$root/app/build.sh" --hash)" || sum=""
  if [ -d "$root/build/SecretBar.app" ] && [ "$(cat "$root/build/SecretBar.src-sha256" 2>/dev/null)" = "$sum" ] \
      && codesign --verify --strict "$root/build/SecretBar.app" 2>/dev/null || "$root/app/build.sh" "$root/build" >/dev/null; then
    if install_app SecretBar "$dest"; then
      # Right after pkill, LaunchServices can answer -600; set -e must not stop the hook step below.
      open "$dest" 2>/dev/null || { sleep 2; open "$dest"; } || echo "app: open $dest by hand" >&2
      echo "app: $dest" >&2
    fi
  else
    echo "app: build failed (Xcode needed)" >&2
  fi
fi

# SecretBarCookies (030): the Safari extension app. Safari lists the extension only after its
# container app has run once, so this opens it. The user enables it and grants per-site access.
extdest="/Applications/SecretBarCookies.app"
[ -w /Applications ] || extdest="$HOME/Applications/SecretBarCookies.app"
if [ $app -eq 1 ] || [ -d "$extdest" ] || [ -d "$HOME/Applications/SecretBarCookies.app" ]; then
  sum="$("$root/app/extension/build.sh" --hash)" || sum=""
  if [ -d "$root/build/SecretBarCookies.app" ] && [ "$(cat "$root/build/SecretBarCookies.src-sha256" 2>/dev/null)" = "$sum" ] \
      && codesign --verify --strict "$root/build/SecretBarCookies.app" 2>/dev/null || "$root/app/extension/build.sh" "$root/build" >/dev/null; then
    if install_app SecretBarCookies "$extdest"; then
      open "$extdest" 2>/dev/null || true
      echo "safari extension: $extdest (enable it in Safari > Settings > Extensions, then pair the token)" >&2
    fi
  else
    echo "safari extension: build failed (Xcode needed)" >&2
  fi
fi

if [ $claude_hook -eq 1 ]; then
  "$root/hooks/install-claude.sh" "$root" "${CLAUDE_SETTINGS:-$HOME/.claude/settings.json}" "${CLAUDE_MD:-$HOME/.claude/CLAUDE.md}"
fi

if [ -n "$warn" ]; then
  echo "install.sh: $warn" >&2
  exit 1
fi
