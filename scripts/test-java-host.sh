#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# Runs the Android app's host-side Java unit tests (the same steps as the
# "Java unit tests" job in .github/workflows/test.yml). Needs javac, java,
# ANDROID_HOME with a platform android.jar, and (on Windows) the tools/ shims.
set -e
cd "$(dirname "$0")/.."
. scripts/next-win-env.sh
mkdir -p build/host/java-classes
javac --release 8 -encoding UTF-8 -Xlint:all -Xlint:-options -d build/host/java-classes \
  app/src/dev/idroid/panel/PhoneDisplay.java tests/android/PhoneDisplayTest.java \
  app/src/dev/idroid/panel/SileoBootstrap.java app/src/dev/idroid/panel/SileoDownload.java \
  tests/host/SileoBootstrapTest.java \
  app/src/dev/idroid/panel/PosterCache.java tests/android/PosterCacheTest.java \
  app/src/dev/idroid/panel/MacDesktop.java tests/android/MacDesktopTest.java \
  app/src/dev/idroid/panel/ScrollPacing.java tests/android/ScrollPacingTest.java \
  app/src/dev/idroid/panel/MacKeyMap.java tests/android/MacKeyMapTest.java \
  tests/host/MacKeyMapCharTest.java \
  app/src/dev/idroid/panel/ExternalTrackpad.java tests/android/ExternalTrackpadTest.java \
  app/src/dev/idroid/panel/AvcProtocol.java tests/android/AvcProtocolTest.java \
  app/src/dev/idroid/panel/BluetoothDiscovery.java tests/android/BluetoothDiscoveryTest.java \
  app/src/dev/idroid/panel/BluetoothAttributes.java tests/android/BluetoothAttributesTest.java \
  app/src/dev/idroid/panel/BluetoothSbc.java app/src/dev/idroid/panel/BluetoothSink.java \
  tests/android/BluetoothSinkTest.java \
  app/src/dev/idroid/panel/TorchLinkState.java tests/host/TorchLinkTest.java \
  app/src/dev/idroid/panel/FirmwareChunkLog.java tests/host/FirmwareChunkLogTest.java \
  app/src/dev/idroid/panel/FirmwareConnections.java tests/host/FirmwareConnectionsTest.java \
  app/src/dev/idroid/panel/IpaPayload.java app/src/dev/idroid/panel/IpaSpace.java \
  tests/host/IpaSpaceTest.java tests/host/IpaPayloadTest.java \
  app/src/dev/idroid/panel/InstallJobs.java tests/host/InstallJobsTest.java \
  app/src/dev/idroid/panel/MotionAxes.java tests/host/MotionAxesTest.java \
  app/src/dev/idroid/panel/BundleAssets.java tests/host/BundleAssetsTest.java \
  app/src/dev/idroid/panel/FirmwareRange.java tests/host/FirmwareRangeTest.java \
  app/src/dev/idroid/panel/PanelOutbox.java tests/host/PanelOutboxTest.java \
  app/src/dev/idroid/panel/PanelOutput.java tests/host/PanelOutputTest.java \
  app/src/dev/idroid/panel/VolumeKeys.java tests/android/VolumeKeysTest.java \
  app/src/dev/idroid/panel/OrientationLockSyncState.java tests/host/OrientationLockSyncTest.java \
  app/src/dev/idroid/panel/IosFileTree.java tests/host/IosFileTreeTest.java \
  app/src/dev/idroid/panel/SendToAndroidState.java tests/host/SendToAndroidStateTest.java \
  app/src/dev/idroid/panel/FirmwareStaging.java tests/host/FirmwareStagingTest.java \
  app/src/dev/idroid/panel/AppCrashes.java tests/android/AppCrashesTest.java \
  app/src/dev/idroid/panel/GpuCacheKey.java tests/android/GpuCacheKeyTest.java \
  app/src/dev/idroid/panel/LocalSocketInput.java tests/android/LocalSocketInputTest.java \
  app/src/dev/idroid/panel/BootWait.java tests/android/BootWaitTest.java \
  app/src/dev/idroid/panel/BootStats.java tests/android/BootStatsTest.java \
  app/src/dev/idroid/panel/CameraSelection.java tests/android/CameraSelectionTest.java \
  app/src/dev/idroid/panel/CameraYuv.java tests/android/CameraYuvTest.java \
  app/src/dev/idroid/panel/ExitSummary.java tests/android/ExitSummaryTest.java \
  app/src/dev/idroid/panel/HapticDetector.java tests/android/HapticDetectorTest.java \
  app/src/dev/idroid/panel/NetworkReport.java tests/android/NetworkReportTest.java \
  app/src/dev/idroid/panel/UpdateSite.java app/src/dev/idroid/panel/UpdateFeed.java \
  tests/android/UpdateSiteTest.java tests/android/UpdateFeedTest.java \
  app/src/dev/idroid/panel/NetworkSummary.java tests/host/NetworkSummaryTest.java
for cls in SileoBootstrapTest PhoneDisplayTest PosterCacheTest MacDesktopTest ScrollPacingTest MacKeyMapTest \
           ExternalTrackpadTest AvcProtocolTest BluetoothDiscoveryTest BluetoothAttributesTest \
           BluetoothSinkTest TorchLinkTest FirmwareChunkLogTest \
           FirmwareConnectionsTest IpaSpaceTest IpaPayloadTest \
           InstallJobsTest MotionAxesTest BundleAssetsTest FirmwareRangeTest PanelOutboxTest PanelOutputTest \
           VolumeKeysTest OrientationLockSyncTest IosFileTreeTest SendToAndroidStateTest FirmwareStagingTest \
           AppCrashesTest \
           CameraSelectionTest \
           BootStatsTest GpuCacheKeyTest LocalSocketInputTest BootWaitTest CameraYuvTest ExitSummaryTest HapticDetectorTest NetworkReportTest \
           UpdateSiteTest UpdateFeedTest NetworkSummaryTest MacKeyMapCharTest; do
  if java -cp build/host/java-classes "dev.idroid.panel.$cls" > "build/host/java-$cls.log" 2>&1; then
    echo "PASS $cls"
  else
    echo "FAIL $cls"
    FAILED="$FAILED $cls"
  fi
done
# Platform jar: android-37.0 first (what build-apk.sh and ci-sdk.sh use), android-37 as the
# fallback, any installed platform last. On Windows the jar path is converted to C:/...:
# the classpath holds it next to build/host/... entries and the JVM splits on ';' there.
ANDROID_JAR=""
for p in android-37.0 android-37; do
  if [ -f "$ANDROID_HOME/platforms/$p/android.jar" ]; then ANDROID_JAR="$ANDROID_HOME/platforms/$p/android.jar"; break; fi
done
[ -n "$ANDROID_JAR" ] || ANDROID_JAR="$(ls "$ANDROID_HOME"/platforms/android-*/android.jar | sort -V | tail -1)"
[ -n "$ANDROID_JAR" ] || { echo "test-java-host: no android.jar under $ANDROID_HOME/platforms" >&2; exit 1; }
echo "test-java-host: platform jar $ANDROID_JAR"
mkdir -p build/host/hidden-classes
HIDDEN_SRC="$(find app/hidden-api -name '*.java')"
# The stubs only fill what the platform jar lacks: a class the jar already declares is
# skipped (the jar's version wins in javac anyway, and a stub's @Override can clash with it).
# The jar is read as a zip by python, not with javap: on Windows javap sits beside the
# javac shim (a shell script), not beside javac.exe, and python needs the C:/... form of
# the path there. The same python runs the check on both hosts.
ZIP_JAR="$ANDROID_JAR"
[ "${IDROID_ON_WINDOWS:-0}" = 1 ] && ZIP_JAR="$(idroid_winpath "$ANDROID_JAR")"
HIDDEN_USE=""
for f in $HIDDEN_SRC; do
  cls="$(sed -n 's/^package \(.*\);/\1/p' "$f" | head -1 | tr -d '\r').$(basename "$f" .java)"
  # Any path ending in the class file: the name is unique inside a jar.
  if python -c 'import sys, zipfile
with zipfile.ZipFile(sys.argv[1]) as z:
    n = sys.argv[2].replace(".", "/") + ".class"
    sys.exit(0 if any(i.endswith(n) for i in z.namelist()) else 1)' "$ZIP_JAR" "$cls"; then
    echo "test-java-host: hidden-api stub $cls skipped (declared by the platform jar)"
  else
    HIDDEN_USE="$HIDDEN_USE $f"
  fi
done
if [ -n "$HIDDEN_USE" ]; then
  javac --release 8 -encoding UTF-8 -Xlint:-options -cp "$ANDROID_JAR" -d build/host/hidden-classes \
    $HIDDEN_USE
fi
# Classpath separator: ':' on POSIX, ';' on Windows (the JVM there splits on ';' only).
case "${IDROID_ON_WINDOWS:-0}" in
  1) CP_SEP=';'; ANDROID_JAR_W="$(idroid_winpath "$ANDROID_JAR")" ;;
  *) CP_SEP=':'; ANDROID_JAR_W="$ANDROID_JAR" ;;
esac
PRIV_CP="${ANDROID_JAR_W}${CP_SEP}build/host/hidden-classes${CP_SEP}build/host/java-classes"
for rj in app/libs/runtime/*.jar; do PRIV_CP="$PRIV_CP${CP_SEP}$rj"; done
javac --release 8 -encoding UTF-8 -Xlint:-options -cp "$PRIV_CP" -d build/host/java-classes \
  app/src/dev/idroid/panel/PrivilegeBinderProvider.java \
  app/src/dev/idroid/panel/PrivilegeRootServer.java \
  app/src/dev/idroid/panel/HostPrivilege.java \
  tests/android/HostPrivilegeTest.java
# The JVM is not an MSYS program: on Windows it needs the C:/... form of every classpath
# entry (the javac shim there rewrites the POSIX form itself). A ';' list of C:/... paths is
# not an MSYS path list, so cygpath leaves it alone.
PRIV_CP_JVM="$PRIV_CP"
if [ "${IDROID_ON_WINDOWS:-0}" = 1 ]; then
  PRIV_CP_JVM="$ANDROID_JAR_W"
  for c in build/host/hidden-classes build/host/java-classes app/libs/runtime/*.jar; do
    PRIV_CP_JVM="$PRIV_CP_JVM;$(idroid_winpath "$c")"
  done
fi
if java -cp "$PRIV_CP_JVM" dev.idroid.panel.HostPrivilegeTest > build/host/java-HostPrivilegeTest.log 2>&1; then
  echo "PASS HostPrivilegeTest"
else
  echo "FAIL HostPrivilegeTest"
  FAILED="$FAILED HostPrivilegeTest"
fi
if [ -n "$FAILED" ]; then
  echo "test-java-host: failed:$FAILED"
  exit 1
fi
echo "test-java-host: all passed"
