// SPDX-License-Identifier: GPL-3.0-or-later

package dev.idroid.panel;

import android.content.Context;
import android.content.SharedPreferences;
import android.os.Build;
import android.os.PowerManager;

/**
 * Picks the rate the guest and the panel should run at. Auto follows the screen's own mode
 * (60/90/120 Hz on high-refresh phones); battery saver, device heat and the rate the guest
 * has actually been delivering each put a ceiling on it. The measured ceiling is kept for
 * the next boot, where the guest's beat is fixed, and cleared when the user chooses a rate.
 */
final class FrameRatePolicy {
    static final String PREFS = "panel";
    static final String SUSTAINED = "sustained_hz";
    /** The CPU renderer starts at ikernel's safe beat; higher rates are earned by measurement. */
    static final int CPU_BASELINE_HZ = 60;
    /** Standard steps an Auto rate moves between. 60 is the floor on a healthy device. */
    static final int[] STEPS = {30, 60, 90, 120};

    private FrameRatePolicy() {}

    static int sustained(Context c) {
        return c.getSharedPreferences(PREFS, Context.MODE_PRIVATE).getInt(SUSTAINED, 0);
    }

    static void record(Context c, int hz) {
        SharedPreferences.Editor e = c.getSharedPreferences(PREFS, Context.MODE_PRIVATE).edit();
        if (hz >= 10) e.putInt(SUSTAINED, hz);
        else e.remove(SUSTAINED);
        e.apply();
    }

    static void clear(Context c) {
        record(c, 0);
    }

    /** 0: no limit; 60: moderately hot; 30: too hot for full speed. */
    static int thermalCap(Context c) {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.R) return 0;
        PowerManager pm = c.getSystemService(PowerManager.class);
        if (pm == null) return 0;
        int status = pm.getCurrentThermalStatus();
        if (status >= PowerManager.THERMAL_STATUS_SEVERE) return 30;
        if (status >= PowerManager.THERMAL_STATUS_MODERATE) return 60;
        return 0;
    }

    /** Applies every ceiling. A value of 0 means "no limit" for that ceiling. */
    static int cap(int hz, int userLimit, int thermalLimit, int sustainedLimit) {
        if (hz <= 0) return 0;
        if (userLimit >= 10) hz = Math.min(hz, userLimit);
        if (thermalLimit >= 10) hz = Math.min(hz, thermalLimit);
        if (sustainedLimit >= 10) hz = Math.min(hz, sustainedLimit);
        return hz;
    }

    /** Nearest standard step below hz, never under floor. */
    static int stepDown(int hz, int floor) {
        int next = floor;
        for (int step : STEPS) if (step < hz && step >= floor) next = Math.max(next, step);
        return next;
    }

    /** Nearest standard step above hz, never above ceiling. */
    static int stepUp(int hz, int ceiling) {
        for (int step : STEPS) if (step > hz && step <= ceiling) return step;
        return hz;
    }
}
