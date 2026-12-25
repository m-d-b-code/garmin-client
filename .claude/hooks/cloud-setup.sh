#!/bin/bash
# Prepares a fresh Claude Code cloud container for this repository, nothing to configure in the
# claude.ai interface. SessionStart hook (.claude/settings.json); does nothing on a local machine.
# The same file in every repository: it acts on what it finds (package.json, npm or pnpm lock files,
# rust-toolchain.toml, .githooks) and reads versions there. Change it in mcp-project-template first,
# then copy it over.
# Always exits 0: a missing tool must not cost the session, it is reported on stdout instead, which
# Claude Code adds to the agent's context.
# shellcheck disable=SC1091,SC2317,SC2329  # nvm.sh lives in the image; step calls the functions by name.

[ "${CLAUDE_CODE_REMOTE:-}" = "true" ] || exit 0

CARGO_DENY=0.22.3
CARGO_DENY_SHA256=f035cdae94653ba549241b4ef9e442b35649e9f7f5c1ee462381571763a9ff8c

ROOT=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/../.." && pwd)
cd "$ROOT" || exit 0
LOGS=$(mktemp -d)
# For hooks, which do not get what CLAUDE_ENV_FILE holds: they can source this file.
HOOK_ENV="$HOME/.cloud-setup.env"
: >"$HOOK_ENV"
failed=""
ready=""

# Runs a step with its output in a log file, and notes how it went.
step() {
  local name=$1
  shift
  if "$@" >"$LOGS/${name//\//-}" 2>&1; then ready="$ready $name"; else failed="$failed $name"; fi
}

add_to_path() {
  export PATH="$1:$PATH"
  echo "export PATH=\"$1:\$PATH\"" >>"$HOOK_ENV"
  # Rerun on resume: the file may already hold the line.
  if [ -n "${CLAUDE_ENV_FILE:-}" ] && ! grep -qsF "\"$1:" "$CLAUDE_ENV_FILE"; then
    echo "export PATH=\"$1:\$PATH\"" >>"$CLAUDE_ENV_FILE"
  fi
}

setup_node() {
  local major node
  major=$(sed -nE 's/^ *"node": *"[^0-9]*([0-9]+).*/\1/p' package.json | head -1)
  [ -n "$major" ] || { echo "no engines.node in package.json"; return 1; }
  # nvm.sh returns non-zero when no default version is set: only the install's status matters.
  . "${NVM_DIR:-/opt/nvm}/nvm.sh" --no-use
  nvm ls "$major" >/dev/null 2>&1 || nvm install --no-progress "$major" || return 1
  node=$(nvm which "$major") || return 1
  add_to_path "$(dirname "$node")"
}

setup_pnpm() {
  local version
  version=$(sed -nE 's/^ *"packageManager": *"pnpm@([0-9.]+).*/\1/p' package.json)
  # Into this Node's own directory, ahead of the image's pnpm.
  [ "$(pnpm --version 2>/dev/null)" = "$version" ] || npm install -g --no-audit --no-fund "pnpm@${version:-latest}"
}

# install_locked <lock file> <command...>: skipped when this lock file is already installed.
install_locked() {
  local lock=$1 stamp=node_modules/.cloud-setup.sha256
  shift
  cd "$ROOT/$(dirname "$lock")" || return 1
  lock=$(basename "$lock")
  if sha256sum --check --status "$stamp" 2>/dev/null; then return 0; fi
  "$@" && sha256sum "$lock" >"$stamp"
}

setup_rust() {
  local channel
  if ! command -v rustup; then
    curl --proto '=https' --tlsv1.2 -fsSL https://sh.rustup.rs |
      sh -s -- -y --no-modify-path --profile minimal --default-toolchain none || return 1
    add_to_path "$HOME/.cargo/bin"
  fi
  channel=$(sed -nE 's/^channel *= *"([^"]+)".*/\1/p' "$1")
  rustup toolchain install "$channel" --profile minimal --component clippy --component rustfmt &&
    cargo "+$channel" fetch --locked --manifest-path "$(dirname "$1")/Cargo.toml"
}

setup_cargo_deny() {
  command -v cargo-deny && return 0
  local name="cargo-deny-$CARGO_DENY-x86_64-unknown-linux-musl"
  curl -fsSL --retry 3 -o "$LOGS/deny.tar.gz" \
    "https://github.com/EmbarkStudios/cargo-deny/releases/download/$CARGO_DENY/$name.tar.gz" &&
    echo "$CARGO_DENY_SHA256  $LOGS/deny.tar.gz" | sha256sum --check --strict &&
    tar -xzf "$LOGS/deny.tar.gz" -C "$(dirname "$(command -v cargo)")" --strip-components=1 "$name/cargo-deny"
}

setup_apt() {
  # The package lists are often stale or absent in the image, and refreshing them is the slow part.
  apt-get install -yq --no-install-recommends "$@" ||
    { apt-get update -q && apt-get install -yq --no-install-recommends "$@"; }
}

if [ -d .githooks ]; then git config core.hooksPath .githooks; fi

# System packages the CI installs, read from its workflow.
read -ra packages < <(sed -nE 's/.*apt-get install -y --no-install-recommends ([a-z0-9. +-]+)$/\1/p' .github/workflows/*.yml 2>/dev/null | tr '\n' ' ')
if [ "${#packages[@]}" -gt 0 ]; then step apt setup_apt "${packages[@]}"; fi

if [ -f package.json ]; then
  step node setup_node
  if [ -f pnpm-lock.yaml ]; then
    step pnpm setup_pnpm
    CI=true step dependencies install_locked pnpm-lock.yaml pnpm install --frozen-lockfile
    cd "$ROOT" || exit 0
  fi
  while read -r lock; do
    step "npm:$lock" install_locked "$lock" npm ci --no-audit --no-fund
    cd "$ROOT" || exit 0
  done < <(git ls-files 'package-lock.json' '*/package-lock.json')
fi

toolchain=$(git ls-files 'rust-toolchain.toml' '*/rust-toolchain.toml' | head -1)
if [ -n "$toolchain" ]; then
  step rust setup_rust "$toolchain"
  step cargo-deny setup_cargo_deny
fi

if [ -z "$failed" ]; then
  rm -rf "$LOGS"
  echo "Cloud container ready:$ready."
else
  echo "Cloud setup incomplete (.claude/hooks/cloud-setup.sh), failed:$failed. Logs: $LOGS/. Fix and rerun it before pushing."
fi
echo "This is a cloud session: pushes go to the session branch, and nothing is deployed until it is merged into the default branch. There is no SSH access to the user's machines and no local secrets: say what is left to do there."
exit 0
