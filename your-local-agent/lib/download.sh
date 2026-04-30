#!/usr/bin/env bash
# =============================================================================
# download.sh — Model Selector and Download Module
# your-local-agent | github.com/you/your-local-agent
#
# Reads models.json, matches system RAM to the right model,
# allows user override, and downloads the GGUF file safely.
# Reads variables exported by detect.sh.
# Safe to run multiple times — resumes interrupted downloads.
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
# Paths
# -----------------------------------------------------------------------------

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(dirname "$SCRIPT_DIR")"
MODELS_JSON="${REPO_ROOT}/models.json"
MODELS_DIR="${HOME}/models"

# -----------------------------------------------------------------------------
# Guard — ensure detect.sh has been sourced
# -----------------------------------------------------------------------------

guard_detect() {
  if [[ -z "${RECOMMENDED_MODEL_ID:-}" || -z "${USABLE_RAM_GB:-}" ]]; then
    fail "download.sh must be run after detect.sh. Required variables are missing."
  fi
}

# -----------------------------------------------------------------------------
# Guard — ensure models.json exists
# -----------------------------------------------------------------------------

guard_models_json() {
  if [[ ! -f "$MODELS_JSON" ]]; then
    fail "models.json not found at ${MODELS_JSON}. Your repo may be incomplete. Please re-clone from github.com/you/your-local-agent"
  fi
}

# -----------------------------------------------------------------------------
# Parse models.json using python3 (ships with macOS)
# -----------------------------------------------------------------------------

# Get a field value for a given model id
# Usage: get_model_field "qwen3-8b" "size_gb"
get_model_field() {
  local model_id="$1"
  local field="$2"

  python3 - <<EOF
import json, sys
with open("${MODELS_JSON}") as f:
    models = json.load(f)
for m in models:
    if m["id"] == "${model_id}":
        print(m.get("${field}", ""))
        sys.exit(0)
print("")
EOF
}

# Get all model ids from models.json
get_all_model_ids() {
  python3 - <<EOF
import json
with open("${MODELS_JSON}") as f:
    models = json.load(f)
for m in models:
    print(m["id"])
EOF
}

# Print all models as a formatted table
print_model_table() {
  python3 - <<EOF
import json
with open("${MODELS_JSON}") as f:
    models = json.load(f)

print(f"  {'ID':<15} {'Name':<15} {'Size':>6}  {'RAM Required':>13}  {'Speed':<15}")
print(f"  {'-'*15} {'-'*15} {'-'*6}  {'-'*13}  {'-'*15}")
for m in models:
    print(
        f"  {m['id']:<15} {m['name']:<15} {str(m['size_gb'])+'GB':>6}  "
        f"{str(m['ram_required_gb'])+'GB min':>13}  "
        f"{m['tokens_per_sec_estimate']+' tok/s':<15}"
    )
EOF
}

# -----------------------------------------------------------------------------
# 1. Show recommendation and offer override
# -----------------------------------------------------------------------------

select_model() {
  section "Model Selection"

  local recommended_id="${RECOMMENDED_MODEL_ID}"
  local recommended_name
  local recommended_size
  local recommended_ram

  recommended_name="$(get_model_field "$recommended_id" "name")"
  recommended_size="$(get_model_field "$recommended_id" "size_gb")"
  recommended_ram="$(get_model_field "$recommended_id" "ram_required_gb")"

  echo "  Based on your system (${USABLE_RAM_GB}GB usable RAM):"
  echo ""
  echo "  Recommended → ${recommended_name}"
  echo "               ${recommended_size}GB download / ${recommended_ram}GB RAM required"
  echo ""
  echo "  Available models:"
  echo ""
  print_model_table
  echo ""
  echo "  Press Enter to use the recommended model,"
  echo "  or type a model ID from the table above to override:"
  echo ""
  printf "  > "
  read -r user_input

  # Trim whitespace and strip any non-alphanumeric/dash characters
  # This prevents command injection via crafted model ID input
  user_input="$(echo "$user_input" | tr -d '[:space:]' | tr -cd 'a-zA-Z0-9-')"

  if [[ -z "$user_input" ]]; then
    # User accepted recommendation
    SELECTED_MODEL_ID="$recommended_id"
  else
    # Validate strictly against known model IDs before use
    validate_model_override "$user_input"
    SELECTED_MODEL_ID="$user_input"
  fi

  # Load selected model fields
  SELECTED_MODEL_NAME="$(get_model_field "$SELECTED_MODEL_ID" "name")"
  SELECTED_MODEL_REPO="$(get_model_field "$SELECTED_MODEL_ID" "repo")"
  SELECTED_MODEL_FILE="$(get_model_field "$SELECTED_MODEL_ID" "file")"
  SELECTED_MODEL_SIZE="$(get_model_field "$SELECTED_MODEL_ID" "size_gb")"
  SELECTED_MODEL_RAM="$(get_model_field "$SELECTED_MODEL_ID" "ram_required_gb")"

  echo ""
  ok "Selected: ${SELECTED_MODEL_NAME} (${SELECTED_MODEL_FILE})"

  export SELECTED_MODEL_ID
  export SELECTED_MODEL_NAME
  export SELECTED_MODEL_REPO
  export SELECTED_MODEL_FILE
  export SELECTED_MODEL_SIZE
  export SELECTED_MODEL_RAM
}

validate_model_override() {
  local input_id="$1"
  local valid_ids
  valid_ids="$(get_all_model_ids)"

  if ! echo "$valid_ids" | grep -qx "$input_id"; then
    fail "Unknown model ID: '${input_id}'. Please choose from the table above."
  fi

  # Warn if selected model exceeds RAM
  local model_ram
  model_ram="$(get_model_field "$input_id" "ram_required_gb")"

  if [[ "$model_ram" -gt "$USABLE_RAM_GB" ]]; then
    warn "Selected model requires ${model_ram}GB RAM but you have ${USABLE_RAM_GB}GB usable."
    warn "The model may run slowly or cause your system to swap heavily."
    echo ""
    printf "  Continue anyway? (y/N): "
    read -r confirm
    confirm="$(echo "$confirm" | tr '[:upper:]' '[:lower:]' | tr -d '[:space:]')"
    if [[ "$confirm" != "y" && "$confirm" != "yes" ]]; then
      info "Returning to recommended model: ${RECOMMENDED_MODEL_ID}"
      # Reset to recommended
      # shellcheck disable=SC2034
      SELECTED_MODEL_ID="${RECOMMENDED_MODEL_ID}"
    fi
  fi
}

# -----------------------------------------------------------------------------
# 2. Pre-download checks
# -----------------------------------------------------------------------------

pre_download_checks() {
  section "Pre-Download Checks"

  # Disk space check
  info "Checking disk space for ${SELECTED_MODEL_NAME} (${SELECTED_MODEL_SIZE}GB)..."

  local required_gb
  # Add 1GB buffer on top of model size
  required_gb=$(python3 -c "import math; print(math.ceil(${SELECTED_MODEL_SIZE} + 1))")

  if [[ "${AVAILABLE_DISK_GB}" -lt "$required_gb" ]]; then
    fail "Not enough disk space. Need ${required_gb}GB, have ${AVAILABLE_DISK_GB}GB. Free up space and try again."
  fi

  ok "Disk space OK — need ${required_gb}GB, have ${AVAILABLE_DISK_GB}GB"

  # Check if Hugging Face is reachable
  info "Checking Hugging Face availability..."
  if ! curl -sfo /dev/null --max-time 10 "https://huggingface.co/${SELECTED_MODEL_REPO}" 2>/dev/null; then
    fail "Cannot reach Hugging Face (${SELECTED_MODEL_REPO}). Check your internet connection or try again later."
  fi

  ok "Hugging Face is reachable"
}

# -----------------------------------------------------------------------------
# 3. Check if model already downloaded
# -----------------------------------------------------------------------------

check_existing_model() {
  section "Checking Existing Downloads"

  local model_path="${MODELS_DIR}/${SELECTED_MODEL_FILE}"

  if [[ ! -f "$model_path" ]]; then
    info "No existing download found — starting fresh"
    SKIP_DOWNLOAD=false
    return
  fi

  # File exists — verify size matches expected
  info "Found existing file: ${model_path}"
  info "Verifying file integrity..."

  local actual_size_bytes expected_size_bytes
  actual_size_bytes="$(stat -f%z "$model_path" 2>/dev/null || stat -c%s "$model_path" 2>/dev/null)"

  # Convert expected GB to bytes (approximate — within 5% tolerance)
  expected_size_bytes=$(python3 -c "print(int(${SELECTED_MODEL_SIZE} * 1024 * 1024 * 1024))")
  local tolerance=$(python3 -c "print(int(${expected_size_bytes} * 0.05))")
  local lower=$(python3 -c "print(${expected_size_bytes} - ${tolerance})")
  local upper=$(python3 -c "print(${expected_size_bytes} + ${tolerance})")

  if [[ "$actual_size_bytes" -ge "$lower" && "$actual_size_bytes" -le "$upper" ]]; then
    ok "Existing model file looks complete — skipping download"
    SKIP_DOWNLOAD=true
  else
    local actual_gb
    actual_gb=$(python3 -c "print(round(${actual_size_bytes} / 1024 / 1024 / 1024, 2))")
    warn "Existing file size (${actual_gb}GB) does not match expected (${SELECTED_MODEL_SIZE}GB) — file may be corrupt or incomplete"
    info "Removing incomplete file and re-downloading..."
    # Guard: only delete files inside ~/models directory
    if [[ "$model_path" == "${MODELS_DIR}/"* ]]; then
      rm -f "$model_path"
    else
      fail "Refusing to delete file outside models directory: ${model_path}"
    fi
    SKIP_DOWNLOAD=false
  fi

  export SKIP_DOWNLOAD
}

# -----------------------------------------------------------------------------
# 4. Download model
# -----------------------------------------------------------------------------

download_model() {
  section "Downloading ${SELECTED_MODEL_NAME}"

  if [[ "${SKIP_DOWNLOAD}" == "true" ]]; then
    ok "Model already downloaded — skipping"
    return
  fi

  mkdir -p "$MODELS_DIR"

  info "Downloading ${SELECTED_MODEL_FILE} (${SELECTED_MODEL_SIZE}GB)..."
  info "This may take 5–20 minutes depending on your internet speed."
  info "Download will resume automatically if interrupted."
  echo ""

  # huggingface-cli supports resume by default
  huggingface-cli download "${SELECTED_MODEL_REPO}" \
    "${SELECTED_MODEL_FILE}" \
    --local-dir "${MODELS_DIR}" \
    --resume-download \
    || fail "Download failed. Run setup again to resume — it will pick up where it left off."

  ok "Download complete"

  # Post-download integrity check
  post_download_verify
}

# -----------------------------------------------------------------------------
# 5. Post-download integrity check
# -----------------------------------------------------------------------------

post_download_verify() {
  info "Verifying downloaded file..."

  local model_path="${MODELS_DIR}/${SELECTED_MODEL_FILE}"

  if [[ ! -f "$model_path" ]]; then
    fail "Model file not found after download: ${model_path}. Something went wrong — run setup again."
  fi

  local actual_size_bytes actual_gb
  actual_size_bytes="$(stat -f%z "$model_path" 2>/dev/null || stat -c%s "$model_path" 2>/dev/null)"
  actual_gb=$(python3 -c "print(round(${actual_size_bytes} / 1024 / 1024 / 1024, 2))")

  local expected_size_bytes tolerance lower upper
  expected_size_bytes=$(python3 -c "print(int(${SELECTED_MODEL_SIZE} * 1024 * 1024 * 1024))")
  tolerance=$(python3 -c "print(int(${expected_size_bytes} * 0.05))")
  lower=$(python3 -c "print(${expected_size_bytes} - ${tolerance})")
  upper=$(python3 -c "print(${expected_size_bytes} + ${tolerance})")

  if [[ "$actual_size_bytes" -ge "$lower" && "$actual_size_bytes" -le "$upper" ]]; then
    ok "File verified — ${actual_gb}GB"
  else
    fail "Downloaded file size (${actual_gb}GB) does not match expected (${SELECTED_MODEL_SIZE}GB). File may be corrupt. Delete ${model_path} and run setup again."
  fi

  export MODEL_PATH="${model_path}"
}

# -----------------------------------------------------------------------------
# 6. Summary
# -----------------------------------------------------------------------------

print_download_summary() {
  echo ""
  echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"
  echo "  Download Summary"
  echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"
  echo "  Model      : ${SELECTED_MODEL_NAME}"
  echo "  File       : ${SELECTED_MODEL_FILE}"
  echo "  Location   : ${MODEL_PATH}"
  echo "  Size       : ${SELECTED_MODEL_SIZE}GB"
  echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"
  echo ""
  log "Model ready: ${MODEL_PATH}"
}

# -----------------------------------------------------------------------------
# Main
# -----------------------------------------------------------------------------

main() {
  echo ""
  echo "🤖 Selecting and downloading model..."
  echo ""

  guard_detect
  guard_models_json
  select_model
  pre_download_checks
  check_existing_model
  download_model
  print_download_summary
}

main
