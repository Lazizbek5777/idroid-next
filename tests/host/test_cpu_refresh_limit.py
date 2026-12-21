# SPDX-License-Identifier: GPL-3.0-or-later
from pathlib import Path
import shutil
import subprocess
import tempfile
import unittest

ROOT = Path(__file__).resolve().parents[2]


def block(source, signature):
    start = source.index(signature)
    end = source.index("{", start) + 1
    depth = 1
    while depth:
        depth += (source[end] == "{") - (source[end] == "}")
        end += 1
    return source[start:end]


JAVA = '''public class CpuRefresh {
 static class Context {}
 static class RefreshMode {
  static int selected; int hz;
  static RefreshMode current(Context c) { RefreshMode m=new RefreshMode();m.hz=selected;return m; }
 }
 static float screen;
 static float allowedRate(Context c, boolean saver) { return screen; }
 static class FrameRatePolicy {
  static final int CPU_BASELINE_HZ = 60;
  static int sustainedValue, thermalValue;
  static final int[] STEPS = {30, 60, 90, 120};
  static int sustained(Context c) { return sustainedValue; }
  static int thermalCap(Context c) { return thermalValue; }
  __POLICY__
 }
 __METHOD__
 static int boot(int chosen, float hardware, int sustained, int thermal) {
  RefreshMode.selected=chosen; screen=hardware;
  FrameRatePolicy.sustainedValue=sustained; FrameRatePolicy.thermalValue=thermal;
  return cpuBootRate(new Context());
 }
 static void check(int actual, int expected, String what) {
  if (actual != expected) throw new AssertionError(what + ": " + actual + " != " + expected);
 }
 public static void main(String[] args) {
  // CPU boots stay at the safe 60 Hz beat until a session has actually sustained more.
  check(boot(0, 120, 0, 0), 60, "Auto at 120 Hz, not yet proven");
  check(boot(0, 90, 0, 0), 60, "Auto at 90 Hz, not yet proven");
  check(boot(0, 60, 0, 0), 60, "Auto at 60 Hz");
  check(boot(0, 5, 0, 0), 0, "Auto with no known rate");
  check(boot(0, 120, 90, 0), 90, "Auto at earned 90 Hz");
  check(boot(0, 120, 60, 0), 60, "Auto at measured 60 Hz");
  check(boot(0, 120, 0, 60), 60, "Auto while hot");
  check(boot(0, 120, 0, 30), 30, "Auto while too hot");
  check(boot(60, 120, 0, 0), 60, "manual 60 Hz");
  check(boot(60, 30, 0, 0), 30, "manual 60 on a 30 Hz screen");
  check(boot(60, 120, 30, 0), 60, "manual choice ignores measured Auto rate");
  check(boot(30, 120, 0, 0), 30, "manual 30 Hz");
  check(FrameRatePolicy.stepDown(120, 60), 90, "step down from 120");
  check(FrameRatePolicy.stepDown(90, 60), 60, "step down from 90");
  check(FrameRatePolicy.stepDown(60, 60), 60, "floor");
  check(FrameRatePolicy.stepUp(60, 120), 90, "step up from 60");
  check(FrameRatePolicy.stepUp(90, 120), 120, "step up from 90");
  check(FrameRatePolicy.stepUp(120, 120), 120, "ceiling");
  check(FrameRatePolicy.cap(120, 0, 60, 90), 60, "all caps");
  check(FrameRatePolicy.cap(0, 60, 60, 60), 0, "no rate");
  System.out.println("CPU refresh: screen rate, saver/heat/measured caps and steps: OK");
 }
}
'''


class CpuRefreshLimitTest(unittest.TestCase):
    @unittest.skipUnless(shutil.which("javac") and shutil.which("java"), "requires JDK")
    def test_real_cpu_boot_rate_helper(self):
        gpu = (ROOT / "app/src/dev/idroid/panel/Gpu.java").read_text()
        policy = (ROOT / "app/src/dev/idroid/panel/FrameRatePolicy.java").read_text()
        source = JAVA.replace("__METHOD__", block(gpu, "static int cpuBootRate("))
        source = source.replace("__POLICY__", "\n".join(
            block(policy, "static int " + name + "(")
            for name in ("cap", "stepDown", "stepUp")))
        with tempfile.TemporaryDirectory() as d:
            p = Path(d)
            (p / "CpuRefresh.java").write_text(source)
            subprocess.run(["javac", "--release", "8", "-d", d,
                            str(p / "CpuRefresh.java")], check=True, timeout=30)
            subprocess.run(["java", "-cp", d, "CpuRefresh"], check=True, timeout=30)


if __name__ == "__main__":
    unittest.main()
