#!/usr/bin/env bash
set -euo pipefail
component=android/core/designsystem/src/main/kotlin/com/tienmai/matmonkey/design/Components.kt
test_name=com.tienmai.matmonkey.ParityRuntimeTests#testSheetDoesNotReopenWhenSavingChangesDismissalGuard
cd android
trap 'cp -r app/build/outputs/androidTest-results/connected /tmp/habit-sheet-fixed 2>/dev/null || true' EXIT
./gradlew --no-daemon :app:connectedStagingDebugAndroidTest "-Pandroid.testInstrumentationRunnerArguments.class=$test_name"
trap - EXIT
cp -r app/build/outputs/androidTest-results/connected /tmp/habit-sheet-fixed
cd ..
# The fixture and test stay identical; only the production sheet reverts.
git show 317f7d92c08d6736e2f6e76b8137b12cdd973cda:"$component" > "$component"
cd android
set +e
./gradlew --no-daemon :app:connectedStagingDebugAndroidTest "-Pandroid.testInstrumentationRunnerArguments.class=$test_name"
original_status=$?
set -e
cp -r app/build/outputs/androidTest-results/connected /tmp/habit-sheet-original
test "$original_status" -ne 0
rg 'Sheet moved or reopened when saving' /tmp/habit-sheet-original
