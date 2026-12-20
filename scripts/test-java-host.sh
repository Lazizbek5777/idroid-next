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
# The hidden-api stubs are compile-only: they fill in the hidden Android classes the app
# calls, which the public platform jar does not declare. javac resolves every name in the
# jar first, including the hidden classes a newer jar declares itself (ContentProviderHolder,
# IContentProvider, ...), and a stub's @Override then fails against the jar's own class.
# Probe: compile the stubs together; the .java files named in javac's errors are set
# aside and the rest compiled again (a few rounds). The kept stubs stay on the classpath
# of the app compile below. When the jar declares a class and the stub was set aside,
# the app compile is retried with the jar first: javac then reads the jar's class, which
# is the one that loads on the device.
# The check is javac itself: no javap, no python, no jar reading.
# build-apk.sh still compiles every stub for the device build.
HIDDEN_OUT=build/host/hidden-classes
rm -rf "$HIDDEN_OUT" && mkdir -p "$HIDDEN_OUT"
HIDDEN_USE="$(find app/hidden-api -name '*.java' | sort)"
dropped=""
round=0
while [ -n "$HIDDEN_USE" ] && [ "$round" -lt 4 ]; do
  round=$((round + 1))
  if javac --release 8 -encoding UTF-8 -Xlint:-options -cp "$ANDROID_JAR" -d "$HIDDEN_OUT" $HIDDEN_USE > build/host/hidden-probe.log 2>&1; then
    echo "test-java-host: hidden-api stubs compiled (${round} round(s), $(echo $HIDDEN_USE | wc -w | tr -d ' ') stub(s) kept)"
    break
  fi
  bad="$(tr -d '\r' < build/host/hidden-probe.log | sed -n 's/^\(.*\.java\):[0-9]*: error:.*/\1/p' | sort -u)"
  [ -n "$bad" ] || break
  for b in $bad; do
    echo "test-java-host: hidden-api stub set aside (does not compile against the platform jar): $(basename "$b" .java)"
    dropped="$dropped $b"
  done
  next=""
  for f in $HIDDEN_USE; do
    case " $bad " in *" $f "*) ;; *) next="$next $f" ;; esac
  done
  HIDDEN_USE="$next"
done
if [ "$round" -ge 4 ] && [ -n "$HIDDEN_USE" ]; then
  echo "test-java-host: hidden-api stubs still failing after $round rounds; continuing with what compiled"
fi
# Classpath order of the app compile: stubs first (the original order) unless the jar
# declares a class whose stub was set aside.
PRIV_ORDER="stubs-first"
if [ -n "$dropped" ]; then
  declared=""
  for b in $dropped; do
    cls="$(sed -n 's/^package \(.*\);/\1/p' "$b" | head -1 | tr -d '\r').$(basename "$b" .java)"
    if python -c 'import sys, zipfile
with zipfile.ZipFile(sys.argv[1]) as z:
    n = sys.argv[2].replace(".", "/") + ".class"
    sys.exit(0 if any(i.endswith(n) for i in z.namelist()) else 1)' "$ANDROID_JAR" "$cls"; then
      declared="$declared $(basename "$b" .java)"
    fi
  done
  if [ -n "$declared" ]; then PRIV_ORDER="jar-first"; fi
  echo "test-java-host: set-aside stubs declared by the jar:$declared (app compile: $PRIV_ORDER)"
fi
# Classpath separator: ':' on POSIX, ';' on Windows (the JVM there splits on ';' only).
case "${IDROID_ON_WINDOWS:-0}" in
  1) CP_SEP=';'; ANDROID_JAR_W="$(idroid_winpath "$ANDROID_JAR")" ;;
  *) CP_SEP=':'; ANDROID_JAR_W="$ANDROID_JAR" ;;
esac
PRIV_SRC="app/src/dev/idroid/panel/PrivilegeBinderProvider.java app/src/dev/idroid/panel/PrivilegeRootServer.java app/src/dev/idroid/panel/HostPrivilege.java tests/android/HostPrivilegeTest.java"
priv_cp() {
  if [ "$1" = jar-first ]; then
    PRIV_CP="${ANDROID_JAR_W}${CP_SEP}build/host/hidden-classes${CP_SEP}build/host/java-classes"
  else
    PRIV_CP="build/host/hidden-classes${CP_SEP}${ANDROID_JAR_W}${CP_SEP}build/host/java-classes"
  fi
  for rj in app/libs/runtime/*.jar; do PRIV_CP="$PRIV_CP${CP_SEP}$rj"; done
}
echo "test-java-host: app classpath order: $PRIV_ORDER"
priv_cp "$PRIV_ORDER"
if ! javac --release 8 -encoding UTF-8 -Xlint:-options -cp "$PRIV_CP" -d build/host/java-classes $PRIV_SRC > build/host/java-priv.log 2>&1; then
  echo "test-java-host: app compile failed with order $PRIV_ORDER; trying the other order"
  tr -d '\r' < build/host/java-priv.log | grep -m 3 'error:' | sed 's/^/test-java-host:   /'
  if [ "$PRIV_ORDER" = jar-first ]; then PRIV_ORDER="stubs-first"; else PRIV_ORDER="jar-first"; fi
  priv_cp "$PRIV_ORDER"
  rm -rf build/host/java-classes && mkdir -p build/host/java-classes
  javac --release 8 -encoding UTF-8 -Xlint:-options -cp "$PRIV_CP" -d build/host/java-classes $PRIV_SRC
fi
echo "test-java-host: app classpath order used: $PRIV_ORDER"
# The JVM is not an MSYS program: on Windows it needs the C:/... form of every classpath
# entry (the javac shim there rewrites the POSIX form itself). A ';' list of C:/... paths is
# not an MSYS path list, so cygpath leaves it alone.
PRIV_CP_JVM="$PRIV_CP"
if [ "${IDROID_ON_WINDOWS:-0}" = 1 ]; then
  if [ "$PRIV_ORDER" = jar-first ]; then
    PRIV_CP_JVM="$ANDROID_JAR_W;$(idroid_winpath build/host/hidden-classes)"
  else
    PRIV_CP_JVM="$(idroid_winpath build/host/hidden-classes);$ANDROID_JAR_W"
  fi
  for c in build/host/java-classes app/libs/runtime/*.jar; do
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
