// SPDX-License-Identifier: GPL-3.0-or-later

package dev.idroid.panel;

import android.graphics.Canvas;
import android.graphics.Paint;
import android.graphics.RectF;

/**
 * iOS-style status bar indicators painted over the panel's picture: signal bars of the phone's
 * SIM and a Wi-Fi icon, placed left of the battery SpringBoard draws. The panel frame is 780 px
 * wide; its battery starts at x=660 and the status bar icons centre at y=40, so everything scales
 * with the frame's width. Drawn in the panel's own canvas (PanelView.Painter), so the indicators
 * sit on the picture at any size, rotation or picture-in-picture window.
 */
final class StatusBarOverlay {
    private static final float FRAME_WIDTH = 780f;
    private static final float BATTERY_LEFT = 660f;
    private static final float CENTER_Y = 40f;
    private static final float ICON_HEIGHT = 23f;
    private static final float WIFI_CENTER_X = 644f;
    private static final float WIFI_CENTER_Y = 49f;
    private static final float[] BAR_HEIGHTS = {8f, 13f, 18f, 23f};
    private static final float[] WIFI_RADII = {5.5f, 11f, 16.5f};

    private final TelephonyStatus status;
    private final Paint paint = new Paint(Paint.ANTI_ALIAS_FLAG);
    private final RectF rect = new RectF();

    StatusBarOverlay(TelephonyStatus status) {
        this.status = status;
    }

    /** Paints the indicators into the frame's pixel space (0..frameW, 0..frameH). */
    void paint(Canvas c, int frameW, int frameH, float shown) {
        if (frameW <= 0 || frameH <= 0) return;
        float s = frameW / FRAME_WIDTH;
        float cy = CENTER_Y * s;
        float bottom = cy + ICON_HEIGHT * s / 2f;
        int base = paint.getAlpha();
        paint.setStyle(Paint.Style.FILL);

        int level = status.inService() ? status.signalLevel() : 0;
        float barW = 6f * s, gap = 3f * s, radius = 1.6f * s;
        float right = (BATTERY_LEFT - 26f) * s;
        for (int i = 0; i < 4; i++) {
            float left = right - (4 - i) * barW - (3 - i) * gap;
            float top = bottom - BAR_HEIGHTS[i] * s;
            rect.set(left, top, left + barW, bottom);
            paint.setColor(0xFFFFFFFF);
            paint.setAlpha(Math.round((i < level ? 255 : 90) * shown));
            c.drawRoundRect(rect, radius, radius, paint);
        }

        if (status.wifiConnected()) {
            float cx = WIFI_CENTER_X * s, wy = WIFI_CENTER_Y * s;
            paint.setStyle(Paint.Style.STROKE);
            paint.setStrokeCap(Paint.Cap.ROUND);
            paint.setStrokeWidth(3.2f * s);
            paint.setColor(0xFFFFFFFF);
            paint.setAlpha(Math.round(255 * shown));
            for (float r : WIFI_RADII) {
                float rr = r * s;
                rect.set(cx - rr, wy - rr, cx + rr, wy + rr);
                c.drawArc(rect, 225f, 90f, false, paint);
            }
            paint.setStyle(Paint.Style.FILL);
            paint.setStrokeCap(Paint.Cap.BUTT);
            c.drawCircle(cx, wy - 1.2f * s, 2.2f * s, paint);
        }
        paint.setAlpha(base);
    }
}
