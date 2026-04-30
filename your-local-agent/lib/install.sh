#!/usr/bin/env bash
# =============================================================================
# install.sh — Dependency Installation Module
# your-local-agent | github.com/you/your-local-agent
#
# Installs Homebrew, Llama.cpp (via GitHub releases), Hugging Face CLI,
# Python, and Aider coding agent.
# Reads variables exported by detect.sh.
# Safe to run multiple times — skips what is already installed.
# =============================================================================

set -euo pipefail

# -----------------------------------------------------------------------------
# Logging helpers
# -----------------------------------------------------------------------------

LOG_FILE="${HOME}/.local-ai/setup.log"
mkdir -p "$(dirname "$LOG_FILE")"

log()     { echo "[$(date '+%Y-%m-%d %H:%M:%S')] $*" >> "$LOG_FILE"; }
info()    { echo "  $*";      log "INFO  $*"; }
warn()    { echo "  ⚠️  $*";  log "WARN  $*"; }
fail()    { echo "  ❌  $*";  log "ERROR $*"; exit 1; }
ok()      { echo "  ✅  $*";  log "OK    $*"; }
section() { echo ""; echo "▶ $*"; echo ""; log "SECTION $*"; }

# -----------------------------------------------------------------------------
# Constants
# -----------------------------------------------------------------------------

LOCAL_AI_DIR="${HOME}/.local-ai"
LLAMA_BIN_DIR="${LOCAL_AI_DIR}/bin"
LLAMA_RELEASES_API="https://api.github.com/repos/ggerganov/llama.cpp/releases/latest"
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

# -----------------------------------------------------------------------------
# Guard — ensure detect.sh has been sourced
# -----------------------------------------------------------------------------

guard_detect() {
  if [[ -z "${CHIP_TYPE:-}" || -z "${USABLE_RAM_GB:-}" ]]; then
    fail "install.sh must be run after detect.sh. Required variables are missing."
  fi
}

# -----------------------------------------------------------------------------
# 1. Xcode Command Line Tools
# -----------------------------------------------------------------------------

install_xcode_clt() {
  section "Xcode Command Line Tools"

  if xcode-select -p &>/dev/null; then
    ok "Xcode Command Line Tools already installed"
    return
  fi

  info "Installing Xcode Command Line Tools..."
  info "A system dialog will appear — click Install and wait for it to finish."

  xcode-select --install 2>/dev/null || true

  local timeout=300
  local elapsed=0
  while ! xcode-select -p &>/dev/null; do
    sleep 5
    elapsed=$(( elapsed + 5 ))
    if [[ "$elapsed" -ge "$timeout" ]]; then
      fail "Xcode Command Line Tools installation timed out. Please install manually: xcode-select --install"
    fi
    info "Waiting for Xcode CLT... (${elapsed}s)"
  done

  ok "Xcode Command Line Tools installed"
}

# -----------------------------------------------------------------------------
# 2. Homebrew
# -----------------------------------------------------------------------------

install_homebrew() {
  section "Homebrew"

  if [[ "${HAS_HOMEBREW}" == "true" ]]; then
    info "Homebrew already installed — checking for updates..."
    brew update --quiet && ok "Homebrew is up to date" || warn "brew update failed — continuing anyway"
    return
  fi

  info "Installing Homebrew..."
  /bin/bash -c "$(curl -fsSL https://raw.githubusercontent.com/Homebrew/install/HEAD/install.sh)" || \
    fail "Homebrew installation failed. Check your internet connection and try again."

  configure_homebrew_path
  ok "Homebrew installed"
}

configure_homebrew_path() {
  info "Configuring Homebrew PATH..."

  local brew_path=""
  if [[ "${CHIP_TYPE}" == "apple_silicon" ]]; then
    brew_path="/opt/homebrew/bin/brew"
  else
    brew_path="/usr/local/bin/brew"
  fi

  # Validate before eval — trusted paths only
  if [[ ! -x "$brew_path" ]]; then
    fail "Homebrew binary not found or not executable at: ${brew_path}"
  fi

  if [[ "$brew_path" != "/opt/homebrew/bin/brew" && "$brew_path" != "/usr/local/bin/brew" ]]; then
    fail "Unexpected Homebrew path: ${brew_path}. Refusing to eval untrusted binary."
  fi

  local shellenv_line
  shellenv_line="eval \"\$(${brew_path} shellenv)\""

  if ! grep -qF "$shellenv_line" "${SHELL_PROFILE}" 2>/dev/null; then
    echo "" >> "${SHELL_PROFILE}"
    echo "# Homebrew" >> "${SHELL_PROFILE}"
    echo "$shellenv_line" >> "${SHELL_PROFILE}"
    info "Added Homebrew to PATH in ${SHELL_PROFILE}"
  else
    info "Homebrew PATH already configured in ${SHELL_PROFILE}"
  fi

  eval "$("$brew_path" shellenv)"
  ok "Homebrew PATH configured"
}

# -----------------------------------------------------------------------------
# 3. Llama.cpp — via GitHub releases (Option B)
#    Always fetches the latest pre-built Apple Silicon binary.
#    Installs to ~/.local-ai/bin/ — no Homebrew dependency.
# -----------------------------------------------------------------------------

install_llama() {
  section "Llama.cpp"

  mkdir -p "$LLAMA_BIN_DIR"

  # Check if already installed and get current version
  if [[ -x "${LLAMA_BIN_DIR}/llama-server" ]]; then
    local current_version
    current_version="$("${LLAMA_BIN_DIR}/llama-server" --version 2>&1 | grep -oE 'b[0-9]+' | head -1 || echo "unknown")"
    info "Llama.cpp already installed (${current_version}) — checking for updates..."
    check_llama_update "$current_version"
    return
  fi

  info "Fetching latest Llama.cpp release from GitHub..."
  download_llama_binary
}

get_latest_llama_release() {
  # Fetch latest release metadata from GitHub API
  local release_json tmp_json
  release_json="$(curl -fsSL --max-time 15 "$LLAMA_RELEASES_API" 2>/dev/null)" || \
    fail "Could not reach GitHub API. Check your internet connection."

  # Write JSON to temp file — avoids shell heredoc escaping issues
  # and control characters that break Python 3.14 strict JSON parser
  tmp_json="$(mktemp)"
  chmod 600 "$tmp_json"
  printf "%s" "$release_json" > "$tmp_json"

  # Determine correct asset name based on chip
  local asset_pattern
  if [[ "${CHIP_TYPE}" == "apple_silicon" ]]; then
    asset_pattern="macos-arm64"
  else
    asset_pattern="macos-x86_64"
  fi

  # Use python3.11 if available, fall back to python3
  # parse_release.py strips control chars before parsing — works on Python 3.14+
  local py_bin="${PYTHON_BIN:-}"
  if [[ -z "$py_bin" ]] || ! command -v "$py_bin" &>/dev/null; then
    py_bin="$(command -v python3.11 || command -v python3 || echo "")"
  fi

  if [[ -z "$py_bin" ]]; then
    rm -f "$tmp_json"
    fail "Python not found. Install Python 3.11 via: brew install python@3.11"
  fi

  local parser_script="${SCRIPT_DIR}/parse_release.py"
  if [[ ! -f "$parser_script" ]]; then
    rm -f "$tmp_json"
    fail "parse_release.py not found at ${parser_script}. Re-clone the repo."
  fi

  "$py_bin" "$parser_script" "$tmp_json" "$asset_pattern"
  local exit_code=$?
  rm -f "$tmp_json"
  return $exit_code
}

download_llama_binary() {
  info "Fetching latest Llama.cpp release info..."

  local release_info download_url release_tag
  release_info="$(get_latest_llama_release)" || \
    fail "Could not find a Llama.cpp release for your architecture. Check github.com/ggerganov/llama.cpp/releases"

  download_url="$(echo "$release_info" | head -1)"
  release_tag="$(echo "$release_info" | tail -1)"

  if [[ -z "$download_url" ]]; then
    fail "Could not determine Llama.cpp download URL. Please check github.com/ggerganov/llama.cpp/releases"
  fi

  info "Downloading Llama.cpp ${release_tag}..."
  info "Source: ${download_url}"

  # Detect archive format from URL
  local tmp_archive
  tmp_archive="$(mktemp)"
  chmod 600 "$tmp_archive"
  # Rename with correct extension after creation
  if [[ "$download_url" == *.tar.gz ]]; then
    mv "$tmp_archive" "${tmp_archive}.tar.gz"
    tmp_archive="${tmp_archive}.tar.gz"
  else
    mv "$tmp_archive" "${tmp_archive}.zip"
    tmp_archive="${tmp_archive}.zip"
  fi

  curl -fsSL --max-time 120 "$download_url" -o "$tmp_archive" || \
    fail "Llama.cpp download failed. Check your internet connection and try again."

  info "Extracting binaries to ${LLAMA_BIN_DIR}..."
  if [[ "$tmp_archive" == *.tar.gz ]]; then
    tar -xzf "$tmp_archive" -C "$LLAMA_BIN_DIR" || fail "Failed to extract Llama.cpp tar.gz archive."
  else
    unzip -q "$tmp_archive" -d "$LLAMA_BIN_DIR" || fail "Failed to extract Llama.cpp zip archive."
  fi
  rm -f "$tmp_archive"

  # Find and promote binaries from nested directory if needed
  local llama_server_path
  llama_server_path="$(find "$LLAMA_BIN_DIR" -name "llama-server" -type f | head -1)"

  if [[ -z "$llama_server_path" ]]; then
    fail "llama-server binary not found in downloaded archive. Archive may have changed structure."
  fi

  # Move binaries to LLAMA_BIN_DIR root if in a subdirectory
  if [[ "$(dirname "$llama_server_path")" != "$LLAMA_BIN_DIR" ]]; then
    mv "$(dirname "$llama_server_path")"/* "$LLAMA_BIN_DIR/" 2>/dev/null || true
    rmdir "$(dirname "$llama_server_path")" 2>/dev/null || true
  fi

  # Make binaries executable
  chmod +x "${LLAMA_BIN_DIR}"/llama-* 2>/dev/null || true

  # Add to PATH in shell profile
  add_llama_to_path

  # Verify
  if [[ ! -x "${LLAMA_BIN_DIR}/llama-server" ]]; then
    fail "llama-server not executable after installation."
  fi

  ok "Llama.cpp ${release_tag} installed to ${LLAMA_BIN_DIR}"
  verify_metal_support

  # Store installed version for update checks
  echo "$release_tag" > "${LOCAL_AI_DIR}/.llama_version"
  export LLAMA_BIN_DIR
}

add_llama_to_path() {
  local path_line="export PATH=\"${LLAMA_BIN_DIR}:\$PATH\""

  if ! grep -qF "$LLAMA_BIN_DIR" "${SHELL_PROFILE}" 2>/dev/null; then
    echo "" >> "${SHELL_PROFILE}"
    echo "# Llama.cpp binaries" >> "${SHELL_PROFILE}"
    echo "$path_line" >> "${SHELL_PROFILE}"
    info "Added Llama.cpp to PATH in ${SHELL_PROFILE}"
  fi

  # Activate in current session
  export PATH="${LLAMA_BIN_DIR}:${PATH}"
}

check_llama_update() {
  local current_version="$1"

  local release_info latest_tag
  release_info="$(get_latest_llama_release 2>/dev/null)" || {
    warn "Could not check for Llama.cpp updates — continuing with existing version"
    add_llama_to_path
    return
  }

  latest_tag="$(echo "$release_info" | tail -1)"

  if [[ "$current_version" == "$latest_tag" ]]; then
    ok "Llama.cpp is up to date (${current_version})"
  else
    info "New Llama.cpp version available: ${latest_tag} (current: ${current_version})"
    info "Updating Llama.cpp..."
    download_llama_binary
    return
  fi

  add_llama_to_path
  verify_metal_support
}

verify_metal_support() {
  info "Verifying Metal GPU support..."

  if [[ "${CHIP_TYPE}" == "intel" ]]; then
    warn "Intel Mac detected — Metal acceleration not available. CPU inference only."
    return
  fi

  local metal_check
  metal_check="$(system_profiler SPDisplaysDataType 2>/dev/null | grep -i "metal" || true)"

  if [[ -n "$metal_check" ]]; then
    ok "Metal GPU support confirmed"
  else
    warn "Metal GPU support could not be verified. Performance may be reduced."
  fi
}

# -----------------------------------------------------------------------------
# 4. Hugging Face CLI
# -----------------------------------------------------------------------------

install_huggingface_cli() {
  section "Hugging Face CLI"

  if command -v huggingface-cli &>/dev/null; then
    ok "Hugging Face CLI already installed"
    return
  fi

  info "Installing Hugging Face CLI via Homebrew..."
  brew install huggingface-cli || fail "Hugging Face CLI installation failed."

  if ! command -v huggingface-cli &>/dev/null; then
    fail "huggingface-cli not found after installation."
  fi

  ok "Hugging Face CLI installed"
}

# -----------------------------------------------------------------------------
# 5. Python 3.11
#    Pinned to 3.11 — newer versions (3.12+, 3.14) break numpy/aider deps.
#    Installs via Homebrew regardless of what system Python is present.
# -----------------------------------------------------------------------------

PYTHON_BIN=""   # will be set by install_python, used by install_aider

install_python() {
  section "Python 3.11"

  # Check if brew's python@3.11 is already installed
  if brew list python@3.11 &>/dev/null; then
    PYTHON_BIN="$(brew --prefix python@3.11)/bin/python3.11"
    ok "Python 3.11 already installed via Homebrew (${PYTHON_BIN})"
    export PYTHON_BIN
    return
  fi

  # Check if python3.11 is already available in PATH from any source
  if command -v python3.11 &>/dev/null; then
    PYTHON_BIN="$(command -v python3.11)"
    ok "Python 3.11 found at ${PYTHON_BIN}"
    export PYTHON_BIN
    return
  fi

  info "Installing Python 3.11 via Homebrew..."
  info "Pinning to 3.11 — newer versions (3.12+) break Aider's dependencies."

  brew install python@3.11 || fail "Python 3.11 installation failed."

  PYTHON_BIN="$(brew --prefix python@3.11)/bin/python3.11"

  if [[ ! -x "$PYTHON_BIN" ]]; then
    # Fallback — search for it
    PYTHON_BIN="$(find /opt/homebrew /usr/local -name "python3.11" -type f 2>/dev/null | head -1)"
    if [[ -z "$PYTHON_BIN" ]]; then
      fail "python3.11 not found after installation. Try: brew install python@3.11"
    fi
  fi

  ok "Python 3.11 installed at ${PYTHON_BIN}"
  export PYTHON_BIN
}

# -----------------------------------------------------------------------------
# 6. pipx — isolated Python app installer
#    Uses python3.11 specifically to avoid system Python conflicts.
#    Handles externally-managed-environment error on macOS automatically.
# -----------------------------------------------------------------------------

install_pipx() {
  section "pipx"

  if command -v pipx &>/dev/null; then
    ok "pipx already installed at $(command -v pipx)"
    return
  fi

  if [[ -z "${PYTHON_BIN:-}" ]]; then
    fail "PYTHON_BIN not set — install_python must run before install_pipx"
  fi

  info "Installing pipx using Python 3.11..."
  "$PYTHON_BIN" -m pip install pipx --quiet 2>/dev/null || \
  "$PYTHON_BIN" -m pip install pipx --quiet --break-system-packages 2>/dev/null || \
    fail "pipx installation failed. Try manually: python3.11 -m pip install pipx"

  # Add pipx bin to PATH
  "$PYTHON_BIN" -m pipx ensurepath --force 2>/dev/null || true

  # Activate pipx PATH in current session
  local pipx_bin_dir="${HOME}/.local/bin"
  if [[ -d "$pipx_bin_dir" ]]; then
    export PATH="${pipx_bin_dir}:${PATH}"

    if ! grep -qF ".local/bin" "${SHELL_PROFILE}" 2>/dev/null; then
      echo "" >> "${SHELL_PROFILE}"
      echo "# pipx" >> "${SHELL_PROFILE}"
      echo "export PATH=\"\${HOME}/.local/bin:\$PATH\"" >> "${SHELL_PROFILE}"
      info "Added pipx to PATH in ${SHELL_PROFILE}"
    fi
  fi

  if ! command -v pipx &>/dev/null; then
    fail "pipx command not found after installation. Restart your terminal and try again."
  fi

  ok "pipx installed at $(command -v pipx)"
}

# -----------------------------------------------------------------------------
# 7. Aider coding agent
#    Installed via pipx using python3.11 — isolated from system Python.
#    Handles all known macOS pip conflicts automatically.
# -----------------------------------------------------------------------------

install_aider() {
  section "Aider Coding Agent"

  if command -v aider &>/dev/null; then
    info "Aider already installed — checking for updates..."
    pipx upgrade aider-chat --quiet 2>/dev/null && \
      ok "Aider updated to $(aider --version 2>/dev/null | head -1)" || \
      ok "Aider is already up to date ($(aider --version 2>/dev/null | head -1))"
    return
  fi

  if [[ -z "${PYTHON_BIN:-}" ]]; then
    fail "PYTHON_BIN not set — install_python must run before install_aider"
  fi

  info "Installing Aider via pipx (Python 3.11)..."
  info "Aider reads and edits your project files directly — your local coding agent."

  # Install using python3.11 explicitly to avoid version conflicts
  "$PYTHON_BIN" -m pipx install aider-chat || \
    fail "Aider installation failed. Try manually: python3.11 -m pipx install aider-chat"

  # Verify aider is in PATH
  if ! command -v aider &>/dev/null; then
    # Force PATH refresh
    local pipx_bin="${HOME}/.local/bin"
    export PATH="${pipx_bin}:${PATH}"

    if ! command -v aider &>/dev/null; then
      fail "aider not found after installation. Run: source ${SHELL_PROFILE} then try again."
    fi
  fi

  ok "Aider $(aider --version 2>/dev/null | head -1) installed"
}

# -----------------------------------------------------------------------------
# 7. Models directory
# -----------------------------------------------------------------------------

create_models_dir() {
  section "Models Directory"

  local models_dir="${HOME}/models"

  if [[ -d "$models_dir" ]]; then
    ok "Models directory already exists at ${models_dir}"
  else
    mkdir -p "$models_dir"
    ok "Created models directory at ${models_dir}"
  fi

  export MODELS_DIR="$models_dir"
}

# -----------------------------------------------------------------------------
# 8. Summary
# -----------------------------------------------------------------------------

print_install_summary() {
  local llama_version aider_version
  llama_version="$("${LLAMA_BIN_DIR}/llama-server" --version 2>&1 | head -1 || echo "installed")"
  aider_version="$(aider --version 2>/dev/null | head -1 || echo "installed")"

  echo ""
  echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"
  echo "  Installation Summary"
  echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"
  echo "  Homebrew          : $(brew --version | head -1)"
  echo "  Llama.cpp         : ${llama_version}"
  echo "  Llama bin dir     : ${LLAMA_BIN_DIR}"
  echo "  Hugging Face CLI  : $(huggingface-cli --version 2>/dev/null | head -1)"
  echo "  Python            : $("${PYTHON_BIN}" --version 2>/dev/null)"
  echo "  pipx              : $(pipx --version 2>/dev/null | head -1)"
  echo "  Aider             : ${aider_version}"
  echo "  Models Directory  : ${MODELS_DIR}"
  echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"
  echo ""
  log "Installation complete"
}

# -----------------------------------------------------------------------------
# Main
# -----------------------------------------------------------------------------

main() {
  echo ""
  echo "📦 Installing dependencies..."
  echo ""

  guard_detect
  install_xcode_clt
  install_homebrew
  install_llama
  install_huggingface_cli
  install_python
  install_pipx
  install_aider
  create_models_dir
  print_install_summary
}

main
