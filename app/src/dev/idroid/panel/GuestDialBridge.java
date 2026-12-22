// SPDX-License-Identifier: GPL-3.0-or-later

package dev.idroid.panel;

import android.content.Context;
import android.graphics.Bitmap;
import android.graphics.Canvas;
import android.graphics.Color;
import android.graphics.Paint;
import android.graphics.RectF;
import android.graphics.drawable.Drawable;

/**
 * The guest Phone.app's dialer has no telephony backend in the CPU build: its green call key
 * is a broken, half-drawn glyph and pressing it does nothing. This bridge watches the guest's
 * own keypad, keeps the number the user typed, and draws a real iOS call key over the broken
 * glyph. Tapping that key places the call through Android's CallBridge instead of the sandboxed
 * guest. Keypad and backspace taps still go to the guest so its display follows the digits.
 */
final class GuestDialBridge {
    // Guest frame 780x1732. Centres measured from the frame, not guessed from the layout.
    private static final float[][] KEYS = {
            {0.242f, 0.281f}, {0.500f, 0.281f}, {0.760f, 0.281f},   // 1 2 3
            {0.237f, 0.393f}, {0.500f, 0.393f}, {0.760f, 0.393f},   // 4 5 6
            {0.237f, 0.504f}, {0.499f, 0.504f}, {0.762f, 0.504f},   // 7 8 9
            {0.240f, 0.624f}, {0.499f, 0.624f}, {0.760f, 0.624f},   // * 0 #
    };
    private static final char[] DIGITS = {'1', '2', '3', '4', '5', '6', '7', '8', '9', '*', '0', '#'};
    private static final float BACKSPACE_X = 0.766f, BACKSPACE_Y = 0.740f;
    private static final float CALL_X = 0.627f, CALL_Y = 0.928f;
    private static final float KEY_DX = 0.075f, KEY_DY = 0.055f;

    private final CallBridge bridge;
    private final Drawable handset;
    private final Paint paint = new Paint(Paint.ANTI_ALIAS_FLAG);
    private final RectF rect = new RectF();
    private final StringBuffer number = new StringBuffer(24);  // link thread clears, main thread types
    private volatile boolean dialer;

    GuestDialBridge(Context context, CallBridge bridge) {
        this.bridge = bridge;
        this.handset = context.getDrawable(R.drawable.ic_call_answer);
    }

    /** Called with each new guest frame; recognises the Phone dialer from its own pixels. */
    void onFrame(Bitmap frame) {
        boolean found = false;
        if (frame != null && frame.getWidth() > 0 && frame.getHeight() > 0) {
            int w = frame.getWidth(), h = frame.getHeight();
            int bg = frame.getPixel(Math.min(w - 1, w / 2), Math.min(h - 1, h / 20));
            found = light(bg)
                    && darkAt(frame, KEYS[0][0], KEYS[0][1], w, h)   // 1
                    && darkAt(frame, KEYS[4][0], KEYS[4][1], w, h)   // 5
                    && darkAt(frame, KEYS[8][0], KEYS[8][1], w, h)   // 9
                    && darkAt(frame, KEYS[10][0], KEYS[10][1], w, h); // 0
        }
        if (!found && dialer) number.setLength(0);  // left the dialer: no stale number
        dialer = found;
    }

    /**
     * A finger went down on the panel. Returns true when the tap was our call key and must not
     * be passed to the guest (its key is broken and would open a dead call screen).
     */
    boolean onDown(float u, float v) {
        if (!dialer) return false;
        if (near(u, v, CALL_X, CALL_Y, 0.11f, 0.055f)) {
            String typed = number.toString();
            number.setLength(0);
            if (typed.length() > 0) bridge.dial(typed);
            return true;
        }
        if (near(u, v, BACKSPACE_X, BACKSPACE_Y, 0.06f, 0.055f)) {
            if (number.length() > 0) number.setLength(number.length() - 1);
            return false;
        }
        for (int i = 0; i < KEYS.length; i++) {
            if (near(u, v, KEYS[i][0], KEYS[i][1], KEY_DX, KEY_DY)) {
                if (number.length() < 24) number.append(DIGITS[i]);
                return false;
            }
        }
        return false;
    }

    /** Draws the working call key in the guest frame's pixels, over the broken glyph. */
    void paint(Canvas c, int frameW, int frameH, int background, float shown) {
        if (!dialer || frameW <= 0 || frameH <= 0 || shown <= 0f) return;
        int alpha = Math.round(255 * shown);
        float cx = CALL_X * frameW, cy = CALL_Y * frameH;
        float r = Math.min(0.085f * frameW, 0.042f * frameH);

        // Wipe the half-drawn guest key with the dialer's own background first.
        paint.setStyle(Paint.Style.FILL);
        paint.setColor(background);
        paint.setAlpha(alpha);
        rect.set(cx - r * 1.85f, cy - r * 1.25f, cx + r * 1.85f, cy + r * 1.25f);
        c.drawRect(rect, paint);

        paint.setColor(0xFF34C759);
        paint.setAlpha(alpha);
        c.drawCircle(cx, cy, r, paint);

        if (handset != null) {
            int size = Math.round(r * 1.15f);
            handset.setBounds(Math.round(cx - size / 2f), Math.round(cy - size / 2f),
                    Math.round(cx + size / 2f), Math.round(cy + size / 2f));
            handset.setAlpha(alpha);
            handset.draw(c);
        }
    }

    private static boolean near(float u, float v, float x, float y, float dx, float dy) {
        return Math.abs(u - x) <= dx && Math.abs(v - y) <= dy;
    }

    private static boolean light(int color) {
        int r = (color >> 16) & 255, g = (color >> 8) & 255, b = color & 255;
        return (r * 299 + g * 587 + b * 114) / 1000 > 140;
    }

    private static boolean darkAt(Bitmap frame, float u, float v, int w, int h) {
        int x = Math.min(w - 1, Math.max(0, Math.round(u * w)));
        int y = Math.min(h - 1, Math.max(0, Math.round(v * h)));
        int reach = Math.max(2, Math.round(0.02f * w));
        return darkIn(frame, x - reach, x + reach, y - reach, y + reach, 4);
    }

    private static boolean darkIn(Bitmap frame, int x0, int x1, int y0, int y1, int need) {
        int w = frame.getWidth(), h = frame.getHeight(), found = 0;
        for (int y = Math.max(0, y0); y <= Math.min(h - 1, y1); y++) {
            for (int x = Math.max(0, x0); x <= Math.min(w - 1, x1); x++) {
                int c = frame.getPixel(x, y);
                int r = (c >> 16) & 255, g = (c >> 8) & 255, b = c & 255;
                if ((r * 299 + g * 587 + b * 114) / 1000 < 110 && ++found >= need) return true;
            }
        }
        return false;
    }
}
