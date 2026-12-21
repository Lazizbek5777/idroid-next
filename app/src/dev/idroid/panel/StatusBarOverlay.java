// SPDX-License-Identifier: GPL-3.0-or-later

package dev.idroid.panel;

import android.content.Context;
import android.graphics.Canvas;
import android.graphics.Color;
import android.graphics.Paint;
import android.graphics.RectF;
import android.graphics.Typeface;
import android.text.format.DateFormat;

import java.util.Date;

/**
 * The iOS status bar, with the phone's real data: time on the left, one antenna group per
 * active SIM, one Wi-Fi icon, and a self-drawn battery with the real percentage. Painted into
 * the panel's own canvas (PanelView.Painter) because the GPU layer covers Java views. The guest
 * frame is 780 px wide; its battery and left-hand Wi-Fi are overwritten so the bar has one
 * Wi-Fi icon on the right and a readable percentage, as on an iPhone.
 */
final class StatusBarOverlay {
    private static final float FRAME_WIDTH = 780f;
    private static final float CENTER_Y = 40f;
    private static final float ICON_HEIGHT = 23f;
    private static final float WIFI_CENTER_X = 650f;
    private static final float WIFI_CENTER_Y = 49f;
    private static final float[] BAR_HEIGHTS = {8f, 13f, 18f, 23f};
    private static final float[] WIFI_RADII = {5.5f, 11f, 16.5f};
    private static final float BARS_RIGHT = 634f;
    private static final float GROUP_STEP = 34f;
    private static final float BAR_WIDTH = 5.5f;
    private static final float BAR_GAP = 2.5f;
    private static final float BATTERY_LEFT = 668f;
    private static final float BATTERY_RIGHT = 704f;
    private static final float BATTERY_TOP = 30f;
    private static final float BATTERY_BOTTOM = 54f;

    private final Context context;
    private final TelephonyStatus status;
    private final Paint paint = new Paint(Paint.ANTI_ALIAS_FLAG);
    private final RectF rect = new RectF();
    private final Date now = new Date();

    StatusBarOverlay(Context context, TelephonyStatus status) {
        this.context = context;
        this.status = status;
    }

    /** Paints the indicators into the frame's pixel space (0..frameW, 0..frameH). */
    void paint(Canvas c, int frameW, int frameH, float shown) {
        if (frameW <= 0 || frameH <= 0 || shown <= 0f) return;
        float s = frameW / FRAME_WIDTH;
        float cy = CENTER_Y * s;
        float bottom = cy + ICON_HEIGHT * s / 2f;
        int base = paint.getAlpha();
        int alpha = Math.round(255 * shown);
        paint.setStyle(Paint.Style.FILL);
        paint.setStrokeCap(Paint.Cap.BUTT);
        now.setTime(System.currentTimeMillis());

        // The guest's own left-hand Wi-Fi would be a second one; replace it with the time.
        paint.setColor(Color.BLACK);
        paint.setAlpha(alpha);
        rect.set(58f * s, 24f * s, 112f * s, 58f * s);
        c.drawRect(rect, paint);
        paint.setColor(Color.WHITE);
        paint.setAlpha(alpha);
        paint.setTextSize(25f * s);
        paint.setTextAlign(Paint.Align.LEFT);
        paint.setTypeface(Typeface.create("sans-serif-medium", Typeface.NORMAL));
        c.drawText(DateFormat.getTimeFormat(context).format(now), 50f * s, 51f * s, paint);

        // The network type is what the SIM in service actually registered on.
        String network = status.network(0);
        if (network != null && !network.isEmpty()) {
            paint.setTextSize(12f * s);
            paint.setTextAlign(Paint.Align.RIGHT);
            paint.setAlpha(Math.round(205 * shown));
            c.drawText(network, 566f * s, 51f * s, paint);
        }

        int count = Math.max(1, status.simCount());
        for (int sim = 0; sim < count; sim++) {
            int level = status.signalLevel(sim);
            float right = (BARS_RIGHT - sim * GROUP_STEP) * s;
            float barW = BAR_WIDTH * s, gap = BAR_GAP * s, radius = 1.5f * s;
            for (int i = 0; i < 4; i++) {
                float left = right - (4 - i) * barW - (3 - i) * gap;
                float top = bottom - BAR_HEIGHTS[i] * s;
                rect.set(left, top, left + barW, bottom);
                paint.setColor(Color.WHITE);
                paint.setAlpha(Math.round((i < level ? 255 : 90) * shown));
                c.drawRoundRect(rect, radius, radius, paint);
            }
        }

        // One Wi-Fi group only; the guest's copy on the left is already covered.
        if (status.wifiConnected()) {
            float cx = WIFI_CENTER_X * s, wy = WIFI_CENTER_Y * s;
            int level = Math.max(1, Math.min(4, status.wifiLevel()));
            paint.setStyle(Paint.Style.STROKE);
            paint.setStrokeCap(Paint.Cap.ROUND);
            paint.setStrokeWidth(3.2f * s);
            paint.setColor(Color.WHITE);
            for (int i = 0; i < WIFI_RADII.length; i++) {
                float rr = WIFI_RADII[i] * s;
                paint.setAlpha(Math.round((i < level ? 255 : 95) * shown));
                rect.set(cx - rr, wy - rr, cx + rr, wy + rr);
                c.drawArc(rect, 225f, 90f, false, paint);
            }
            paint.setStyle(Paint.Style.FILL);
            paint.setStrokeCap(Paint.Cap.BUTT);
            paint.setAlpha(alpha);
            c.drawCircle(cx, wy - 1.2f * s, 2.2f * s, paint);
        }

        // Cover SpringBoard's green battery glyph and draw an iOS battery with real data.
        int percent = BatteryLink.percent();
        if (percent >= 0) {
            int p = Math.max(0, Math.min(100, percent));
            paint.setColor(Color.BLACK);
            paint.setAlpha(alpha);
            rect.set(666f * s, 24f * s, 714f * s, 58f * s);
            c.drawRect(rect, paint);

            paint.setStyle(Paint.Style.STROKE);
            paint.setStrokeWidth(2f * s);
            paint.setColor(Color.WHITE);
            paint.setAlpha(Math.round(230 * shown));
            rect.set(BATTERY_LEFT * s, BATTERY_TOP * s, BATTERY_RIGHT * s, BATTERY_BOTTOM * s);
            c.drawRoundRect(rect, 5f * s, 5f * s, paint);

            paint.setStyle(Paint.Style.FILL);
            rect.set((BATTERY_RIGHT + 2f) * s, 37f * s, (BATTERY_RIGHT + 6f) * s, 47f * s);
            c.drawRoundRect(rect, 2f * s, 2f * s, paint);

            float innerL = (BATTERY_LEFT + 3f) * s;
            float innerR = (BATTERY_RIGHT - 3f) * s;
            float fillRight = innerL + (innerR - innerL) * p / 100f;
            if (fillRight > innerL) {
                rect.set(innerL, (BATTERY_TOP + 3f) * s, fillRight, (BATTERY_BOTTOM - 3f) * s);
                paint.setColor(BatteryLink.charging() ? 0xFF34C759 : Color.WHITE);
                paint.setAlpha(alpha);
                c.drawRoundRect(rect, 3f * s, 3f * s, paint);
            }

            paint.setColor(p < 30 ? Color.WHITE : Color.BLACK);
            paint.setAlpha(alpha);
            paint.setTextAlign(Paint.Align.CENTER);
            paint.setTextSize(12.5f * s);
            paint.setTypeface(Typeface.create("sans-serif-semibold", Typeface.BOLD));
            c.drawText(p + "%", (BATTERY_LEFT + BATTERY_RIGHT) * 0.5f * s, 48f * s, paint);
        }
        paint.setAlpha(base);
    }
}
