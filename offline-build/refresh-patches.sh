#!/usr/bin/env bash
# Regenerates offline-build/patches/*.patch from the working tree.
#
# The baseline is the root commit of this repository (a pristine copy of
# upstream main). Keep it that way: after a rebase the root commit changes, so
# run this script against the rebased tree and the patches follow.
set -uo pipefail

cd "$(dirname "$0")/.."
ROOT=$(pwd)
OUT="$ROOT/offline-build/patches"
BASE=$(git rev-list --max-parents=0 HEAD)
TMP="$OUT/.diff.tmp"

mkdir -p "$OUT"
rm -f "$OUT"/*.patch "$TMP"

# group-name|paths...
PATCH_GROUPS=(
  "01-backend-remove-telemetry|app/common/build.gradle app/common/src/main/java/stirling/software/common/configuration/PostHogConfig.java app/common/src/main/java/stirling/software/common/configuration/PostHogClientFactory.java app/common/src/main/java/stirling/software/common/configuration/PostHogLoggerImpl.java app/common/src/main/java/stirling/software/common/service/PostHogService.java app/common/src/main/java/stirling/software/common/configuration/AppConfig.java app/common/src/test/java/stirling/software/common/service/PostHogServiceTest.java app/common/src/test/java/stirling/software/common/configuration/AppConfigTest.java app/core/src/main/resources/application.properties"
  "02-backend-remove-telegram|app/core/build.gradle app/core/src/main/java/stirling/software/SPDF/config/TelegramBotConfig.java app/core/src/main/java/stirling/software/SPDF/service/telegram app/core/src/test/java/stirling/software/SPDF/service/telegram"
  "03-backend-disable-remote-operations|app/core/src/main/java/stirling/software/SPDF/controller/api/security/TimestampController.java app/core/src/main/java/stirling/software/SPDF/service/CertificateValidationService.java app/core/src/main/java/stirling/software/SPDF/controller/api/converters/ConvertWebsiteToPDF.java"
  "04-backend-offline-guard|app/common/src/main/java/stirling/software/common/offline app/common/src/main/resources/META-INF/services/java.net.spi.InetAddressResolverProvider app/core/src/main/java/stirling/software/SPDF/SPDFApplication.java"
  "05-frontend-remove-analytics-and-cloud|frontend/src/editor/core/hooks/usePosthogTracking.ts frontend/src/editor/core/services/oneDrivePickerService.ts frontend/src/editor/core/services/googleDrivePickerService.ts frontend/vite.config.ts"
  "06-frontend-text-editor-caret|frontend/src/editor/core/tools/pdfTextEditor/util/glyphVisibility.ts frontend/src/editor/core/tools/pdfTextEditor/util/glyphVisibility.test.ts frontend/src/editor/core/tools/pdfTextEditor/components/TextRunOverlay.tsx"
  "07-build-frontend-without-task-cli|app/core/build.gradle"
)

for group in "${PATCH_GROUPS[@]}"; do
  name="${group%%|*}"
  paths="${group#*|}"
  # shellcheck disable=SC2086
  # stage first: new files only show up in a diff once git knows about them
  git add -A -- $paths > /dev/null 2>&1
  git diff --cached --binary "$BASE" -- $paths > "$TMP"
  if [ -s "$TMP" ]; then
    mv "$TMP" "$OUT/$name.patch"
    printf '%-45s %s bytes\n' "$name.patch" "$(wc -c < "$OUT/$name.patch")"
  else
    printf '%-45s (no changes)\n' "$name.patch"
  fi
done
rm -f "$TMP"

echo
echo "Baseline: $BASE ($(git log -1 --format=%s "$BASE"))"
echo "Patches:  $OUT"
