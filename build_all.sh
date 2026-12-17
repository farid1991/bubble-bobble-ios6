#!/usr/bin/env bash
set -euo pipefail

# ==============================================================================
# Bubble Bobble NES Static Recompilation -> iOS 6 (32-bit armv7 + armv7s) Theos Builder
# Upstream: https://github.com/Junior-Jones/Bubble-Bobble-NES-Static-Recomp
# ==============================================================================

UPSTREAM_URL="${UPSTREAM_URL:-https://github.com/Junior-Jones/Bubble-Bobble-NES-Static-Recomp.git}"
UPSTREAM_REF="${UPSTREAM_REF:-main}"
WORK_DIR="${WORK_DIR:-$(pwd)/build-ios6}"
PORT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

ARCHS="${ARCHS:-armv7 armv7s}"
SDK_VERSION="${SDK_VERSION:-6.1}"
DEPLOY_TARGET="${DEPLOY_TARGET:-6.0}"
BB_IOS_USE_GLES="${BB_IOS_USE_GLES:-1}"
MAKE_IPA="${MAKE_IPA:-0}"
ROM_PATH="${ROM_PATH:-}"

log()  { printf "\033[1;34m[ios6-build]\033[0m %s\n" "$*"; }
warn() { printf "\033[1;33m[ios6-warn]\033[0m  %s\n" "$*" >&2; }
fail() { printf "\033[1;31m[ios6-err]\033[0m   %s\n" "$*" >&2; exit 1; }

# 1. Verify Toolchain & THEOS
command -v git  >/dev/null 2>&1 || fail "git is required."
command -v make >/dev/null 2>&1 || fail "make is required."

if [[ -z "${THEOS:-}" ]]; then
  if [[ -d "${HOME}/theos" ]]; then
    export THEOS="${HOME}/theos"
  elif [[ -d "/opt/theos" ]]; then
    export THEOS="/opt/theos"
  else
    fail "THEOS environment variable is not set. Install Theos and export THEOS=~/theos."
  fi
fi
log "Using THEOS=${THEOS}"

# 2. Locate an iOS 6 SDK (6.1 or 6.0)
if [[ -z "${SDK_VERSION}" ]]; then
  for candidate in 6.1 6.0; do
    if [[ -d "${THEOS}/sdks/iPhoneOS${candidate}.sdk" ]]; then
      SDK_VERSION="${candidate}"
      break
    fi
  done
fi

if [[ -z "${SDK_VERSION}" ]]; then
  warn "No iPhoneOS6.1.sdk or iPhoneOS6.0.sdk found in ${THEOS}/sdks/."
  warn "Download an iOS 6 SDK into ${THEOS}/sdks/iPhoneOS6.1.sdk or pass SDK_VERSION=<ver>."
  fail "Missing iOS 6 SDK."
fi
log "Detected iPhoneOS${SDK_VERSION}.sdk (ARCHS=${ARCHS}, DEPLOY_TARGET=${DEPLOY_TARGET})"

# 3. Clone or update upstream static recompilation repository
mkdir -p "${WORK_DIR}"
SRC_DIR="${WORK_DIR}/Bubble-Bobble-NES-Static-Recomp"
if [[ -d "${SRC_DIR}/.git" ]]; then
  log "Updating existing upstream checkout in ${SRC_DIR}"
  git -C "${SRC_DIR}" fetch --depth 1 origin "${UPSTREAM_REF}"
  git -C "${SRC_DIR}" checkout -f FETCH_HEAD
else
  log "Cloning ${UPSTREAM_URL} (${UPSTREAM_REF})"
  git clone --depth 1 --branch "${UPSTREAM_REF}" "${UPSTREAM_URL}" "${SRC_DIR}"
fi

# 4. Overlay iOS 6 Objective-C port and Theos metadata
log "Staging iOS 6 Objective-C port files..."
mkdir -p "${SRC_DIR}/src/ios" "${SRC_DIR}/Resources"
cp -f "${PORT_DIR}/src/ios/"*.h "${SRC_DIR}/src/ios/"
cp -f "${PORT_DIR}/src/ios/"*.m "${SRC_DIR}/src/ios/"
cp -f "${PORT_DIR}/Resources/Info.plist" "${SRC_DIR}/Resources/Info.plist"
if ls "${PORT_DIR}/Resources/"*.png >/dev/null 2>&1; then
  cp -f "${PORT_DIR}/Resources/"*.png "${SRC_DIR}/Resources/"
fi
cp -f "${PORT_DIR}/Makefile" "${SRC_DIR}/Makefile"
cp -f "${PORT_DIR}/control" "${SRC_DIR}/control"
if [[ -f "${PORT_DIR}/patches/bb_renderer.c" ]]; then
  log "Applying fast scanline/tile PPU renderer optimization (src/player/bb_renderer.c)"
  cp -f "${PORT_DIR}/patches/bb_renderer.c" "${SRC_DIR}/src/player/bb_renderer.c"
fi

# Optional: embed user-supplied verified ROM into Resources/ if ROM_PATH is given
if [[ -n "${ROM_PATH}" ]]; then
  [[ -f "${ROM_PATH}" ]] || fail "ROM_PATH does not exist: ${ROM_PATH}"
  log "Bundling user ROM into Resources/bubble_bobble.nes"
  cp -f "${ROM_PATH}" "${SRC_DIR}/Resources/bubble_bobble.nes"
fi

# 5. Build & package with Theos
pushd "${SRC_DIR}" >/dev/null
log "Cleaning previous Theos build artifacts..."
make clean >/dev/null 2>&1 || true

log "Building 32-bit (${ARCHS}) iOS 6 binary & .deb package..."
make package \
  DEBUG=0 \
  FINALPACKAGE=1 \
  ARCHS="${ARCHS}" \
  SDK_VERSION="${SDK_VERSION}" \
  DEPLOY_TARGET="${DEPLOY_TARGET}" \
  BB_IOS_USE_GLES="${BB_IOS_USE_GLES}"

DEB_FILE="$(ls -t packages/*.deb 2>/dev/null | head -n 1 || true)"
APP_DIR=".theos/obj/debug/BubbleBobble.app"
[[ -d ".theos/obj/BubbleBobble.app" ]] && APP_DIR=".theos/obj/BubbleBobble.app"

if [[ "${MAKE_IPA}" == "1" && -d "${APP_DIR}" ]]; then
  log "Creating unsigned .ipa archive..."
  STAGE_IPA="${WORK_DIR}/ipa_stage"
  rm -rf "${STAGE_IPA}"
  mkdir -p "${STAGE_IPA}/Payload"
  cp -R "${APP_DIR}" "${STAGE_IPA}/Payload/BubbleBobble.app"
  (cd "${STAGE_IPA}" && zip -qry "${WORK_DIR}/BubbleBobble-iOS6.ipa" Payload)
  log "IPA created: ${WORK_DIR}/BubbleBobble-iOS6.ipa"
fi

popd >/dev/null

log "Build complete!"
if [[ -n "${DEB_FILE}" ]]; then
  log "Debian package: ${SRC_DIR}/${DEB_FILE}"
  log "Install on jailbroken iOS 6 device via:"
  log "  scp \"${SRC_DIR}/${DEB_FILE}\" root@<device-ip>:/tmp/"
  log "  ssh root@<device-ip> \"dpkg -i /tmp/$(basename "${DEB_FILE}") && uicache\""
fi
