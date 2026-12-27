#!/bin/sh
# Xcode Run Script phase: stamps CFBundleVersion in the BUILT Info.plist with the git commit
# count, so every sideload and TestFlight upload gets a higher build number without a manual
# bump. The source plists and CURRENT_PROJECT_VERSION are not touched; that setting remains
# the fallback when this script cannot count commits.
set -eu

PLIST="${TARGET_BUILD_DIR}/${INFOPLIST_PATH}"
if [ ! -f "$PLIST" ]; then
  echo "error: built Info.plist not found at $PLIST" >&2
  exit 1
fi

cd "${SRCROOT}"

if ! command -v git >/dev/null 2>&1; then
  echo "note: git not found; keeping CURRENT_PROJECT_VERSION as the build number."
  exit 0
fi

# A shallow clone (default actions/checkout) would report a tiny, wrong count. Keep the
# fallback instead of shipping a number that goes backwards. TestFlight checks out full history.
if [ "$(git rev-parse --is-shallow-repository 2>/dev/null || true)" != "false" ]; then
  echo "note: not a full git clone; keeping CURRENT_PROJECT_VERSION as the build number."
  exit 0
fi

BUILD_NUMBER="$(git rev-list --count HEAD)"
/usr/libexec/PlistBuddy -c "Set :CFBundleVersion ${BUILD_NUMBER}" "$PLIST"
echo "note: CFBundleVersion set to ${BUILD_NUMBER} (git commit count)."
