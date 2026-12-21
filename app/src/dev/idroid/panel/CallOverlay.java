// SPDX-License-Identifier: GPL-3.0-or-later

package dev.idroid.panel;

import android.app.Dialog;
import android.content.res.ColorStateList;
import android.graphics.Color;
import android.graphics.Typeface;
import android.graphics.drawable.GradientDrawable;
import android.graphics.drawable.RippleDrawable;
import android.os.Handler;
import android.os.Looper;
import android.util.TypedValue;
import android.view.Gravity;
import android.view.View;
import android.view.ViewGroup;
import android.view.Window;
import android.view.WindowManager;
import android.widget.GridLayout;
import android.widget.ImageButton;
import android.widget.LinearLayout;
import android.widget.TextView;
import android.widget.Toast;

/**
 * iOS-style call UI over the panel: a dialer sheet, an incoming-call card with Answer and
 * Decline, and an in-call pill with a timer and End call. Each card is its own small window
 * (not focusable, so the panel keeps working and touches outside the card reach iOS); all
 * calls go through CallBridge.
 */
final class CallOverlay {
    private static final int CARD = 0xFF1C1C1E;
    private static final int GREEN = 0xFF34C759;
    private static final int RED = 0xFFFF3B30;
    private static final int TEXT = 0xFFFFFFFF;
    private static final int DIM = 0xB3FFFFFF;

    private final MainActivity activity;
    private final CallBridge bridge;
    private final Handler handler = new Handler(Looper.getMainLooper());
    private final StringBuilder number = new StringBuilder();

    private Dialog dialerDialog, incomingDialog, inCallDialog;
    private LinearLayout dialer, incoming, inCall;
    private TextView numberView, incomingLabel, inCallLabel;
    private boolean dialerOpen;
    private boolean suppressed;
    private long callStartedAt;

    private final Runnable ticker = new Runnable() {
        @Override public void run() {
            if (inCallDialog == null || !inCallDialog.isShowing()) return;
            long s = Math.max(0, (System.currentTimeMillis() - callStartedAt) / 1000);
            inCallLabel.setText(activity.getString(R.string.call_in_progress)
                    + String.format(java.util.Locale.US, "  %02d:%02d", s / 60, s % 60));
            handler.postDelayed(this, 1000);
        }
    };

    CallOverlay(MainActivity a, CallBridge bridge) {
        activity = a;
        this.bridge = bridge;
    }

    private int dialerWidth() {
        return Math.min(dp(330), activity.getResources().getDisplayMetrics().widthPixels - dp(24));
    }

    private int dp(float v) {
        return Math.round(v * activity.getResources().getDisplayMetrics().density);
    }

    private GradientDrawable round(int color, float radiusDp) {
        GradientDrawable g = new GradientDrawable();
        g.setColor(color);
        g.setCornerRadius(dp(radiusDp));
        g.setStroke(1, 0x33FFFFFF);
        return g;
    }

    private GradientDrawable circle(int color) {
        GradientDrawable g = new GradientDrawable();
        g.setShape(GradientDrawable.OVAL);
        g.setColor(color);
        return g;
    }

    private TextView text(String s, float sp, int color, boolean bold) {
        TextView t = new TextView(activity);
        t.setText(s);
        t.setTextSize(sp);
        t.setTextColor(color);
        t.setGravity(Gravity.CENTER);
        if (bold) t.setTypeface(Typeface.create("sans-serif-medium", Typeface.NORMAL));
        return t;
    }

    private ImageButton roundButton(int icon, int color, int label, Runnable action) {
        ImageButton b = new ImageButton(activity);
        b.setImageResource(icon);
        b.setScaleType(android.widget.ImageView.ScaleType.CENTER);
        b.setColorFilter(Color.WHITE);
        b.setContentDescription(activity.getString(label));
        b.setMinimumWidth(dp(64));
        b.setMinimumHeight(dp(64));
        b.setBackground(new RippleDrawable(ColorStateList.valueOf(0x33FFFFFF), circle(color), null));
        b.setOnClickListener(v -> action.run());
        return b;
    }

    private LinearLayout buildIncoming() {
        LinearLayout card = new LinearLayout(activity);
        card.setOrientation(LinearLayout.VERTICAL);
        card.setGravity(Gravity.CENTER_HORIZONTAL);
        card.setBackground(round(CARD, 28));
        card.setPadding(dp(26), dp(18), dp(26), dp(22));
        card.setMinimumWidth(dp(300));
        card.setClickable(true);

        card.addView(text(activity.getString(R.string.call_incoming), 15, DIM, false));
        TextView caller = text(activity.getString(R.string.call_unknown), 22, TEXT, true);
        caller.setTag("caller");
        LinearLayout.LayoutParams clp = new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.WRAP_CONTENT, ViewGroup.LayoutParams.WRAP_CONTENT);
        clp.topMargin = dp(6);
        card.addView(caller, clp);

        LinearLayout row = new LinearLayout(activity);
        row.setOrientation(LinearLayout.HORIZONTAL);
        row.setGravity(Gravity.CENTER);
        LinearLayout.LayoutParams rlp = new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.WRAP_CONTENT, ViewGroup.LayoutParams.WRAP_CONTENT);
        rlp.topMargin = dp(18);
        card.addView(row, rlp);

        ImageButton decline = roundButton(R.drawable.ic_call_end, RED, R.string.call_decline, () -> {
            if (!bridge.end()) failed();
        });
        ImageButton answer = roundButton(R.drawable.ic_call_answer, GREEN, R.string.call_answer, () -> {
            if (!bridge.answer()) failed();
        });
        LinearLayout.LayoutParams blp = new LinearLayout.LayoutParams(dp(68), dp(68));
        row.addView(decline, blp);
        LinearLayout.LayoutParams alp = new LinearLayout.LayoutParams(dp(68), dp(68));
        alp.leftMargin = dp(56);
        row.addView(answer, alp);
        return card;
    }

    private LinearLayout buildInCall() {
        LinearLayout bar = new LinearLayout(activity);
        bar.setOrientation(LinearLayout.HORIZONTAL);
        bar.setGravity(Gravity.CENTER_VERTICAL);
        bar.setBackground(round(CARD, 26));
        bar.setPadding(dp(18), dp(8), dp(10), dp(8));
        bar.setClickable(true);

        TextView label = text(activity.getString(R.string.call_in_progress), 16, TEXT, true);
        label.setTag("label");
        bar.addView(label);

        ImageButton end = roundButton(R.drawable.ic_call_end, RED, R.string.call_end, () -> {
            if (!bridge.end()) failed();
        });
        LinearLayout.LayoutParams elp = new LinearLayout.LayoutParams(dp(44), dp(44));
        elp.leftMargin = dp(14);
        bar.addView(end, elp);
        return bar;
    }

    private LinearLayout buildDialer() {
        LinearLayout card = new LinearLayout(activity);
        card.setOrientation(LinearLayout.VERTICAL);
        card.setBackground(round(CARD, 30));
        card.setPadding(dp(16), dp(12), dp(16), dp(16));
        card.setClickable(true);
        int width = dialerWidth();

        LinearLayout header = new LinearLayout(activity);
        header.setOrientation(LinearLayout.HORIZONTAL);
        header.setGravity(Gravity.CENTER_VERTICAL);
        TextView title = text(activity.getString(R.string.call_title), 17, TEXT, true);
        title.setGravity(Gravity.START);
        LinearLayout.LayoutParams tlp = new LinearLayout.LayoutParams(0, ViewGroup.LayoutParams.WRAP_CONTENT, 1f);
        header.addView(title, tlp);
        TextView close = text("\u2715", 18, DIM, false);
        close.setPadding(dp(12), dp(6), dp(12), dp(6));
        close.setContentDescription(activity.getString(R.string.call_close));
        close.setOnClickListener(v -> hideDialer());
        header.addView(close);
        card.addView(header);

        TextView numberText = text("", 30, TEXT, false);
        numberText.setTag("number");
        numberText.setSingleLine(true);
        numberText.setHint(activity.getString(R.string.call_number_hint));
        numberText.setHintTextColor(0x66FFFFFF);
        numberText.setMinimumHeight(dp(54));
        card.addView(numberText);

        GridLayout pad = new GridLayout(activity);
        pad.setColumnCount(3);
        String[] keys = {"1", "2", "3", "4", "5", "6", "7", "8", "9", "*", "0", "#"};
        int cellW = (width - dp(32)) / 3;
        for (String key : keys) {
            TextView k = text(key, 26, TEXT, false);
            k.setGravity(Gravity.CENTER);
            TypedValue ripple = new TypedValue();
            activity.getTheme().resolveAttribute(android.R.attr.selectableItemBackgroundBorderless, ripple, true);
            k.setBackgroundResource(ripple.resourceId);
            k.setOnClickListener(v -> {
                if (number.length() < 20) {
                    number.append(key);
                    numberView.setText(number);
                }
            });
            GridLayout.LayoutParams klp = new GridLayout.LayoutParams();
            klp.width = cellW;
            klp.height = dp(56);
            pad.addView(k, klp);
        }
        card.addView(pad);

        LinearLayout bottom = new LinearLayout(activity);
        bottom.setOrientation(LinearLayout.HORIZONTAL);
        bottom.setGravity(Gravity.CENTER);
        LinearLayout.LayoutParams blp = new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT);
        blp.topMargin = dp(6);
        card.addView(bottom, blp);

        TextView back = text("\u232B", 24, DIM, false);
        back.setGravity(Gravity.CENTER);
        back.setContentDescription(activity.getString(R.string.call_backspace));
        TypedValue ripple2 = new TypedValue();
        activity.getTheme().resolveAttribute(android.R.attr.selectableItemBackgroundBorderless, ripple2, true);
        back.setBackgroundResource(ripple2.resourceId);
        back.setOnClickListener(v -> {
            if (number.length() > 0) {
                number.deleteCharAt(number.length() - 1);
                numberView.setText(number);
            }
        });
        bottom.addView(back, new LinearLayout.LayoutParams(cellW, dp(56)));

        ImageButton call = roundButton(R.drawable.ic_call_answer, GREEN, R.string.call_answer, this::placeCall);
        bottom.addView(call, new LinearLayout.LayoutParams(dp(68), dp(68)));

        View spacer = new View(activity);
        bottom.addView(spacer, new LinearLayout.LayoutParams(cellW, dp(56)));
        return card;
    }

    private void placeCall() {
        if (number.length() == 0) return;
        String n = number.toString();
        if (bridge.dial(n)) {
            number.setLength(0);
            if (numberView != null) numberView.setText("");
            hideDialer();
        } else {
            failed();
        }
    }

    private void failed() {
        Toast.makeText(activity, bridge.canCall()
                ? R.string.call_failed : R.string.call_no_permission, Toast.LENGTH_SHORT).show();
    }

    /** Shows a card in its own small, non-focusable window over the panel. */
    private Dialog open(View content, int width, int gravity, int yOffset) {
        Dialog d = new Dialog(activity);
        d.requestWindowFeature(Window.FEATURE_NO_TITLE);
        content.setElevation(dp(24));
        d.setContentView(content);
        d.setCancelable(false);
        Window w = d.getWindow();
        if (w != null) {
            w.setBackgroundDrawableResource(android.R.color.transparent);
            w.clearFlags(WindowManager.LayoutParams.FLAG_DIM_BEHIND);
            w.setDimAmount(0f);
            w.addFlags(WindowManager.LayoutParams.FLAG_NOT_FOCUSABLE
                    | WindowManager.LayoutParams.FLAG_NOT_TOUCH_MODAL
                    | WindowManager.LayoutParams.FLAG_LAYOUT_IN_SCREEN);
            w.setGravity(gravity);
            WindowManager.LayoutParams lp = w.getAttributes();
            lp.width = width;
            lp.height = ViewGroup.LayoutParams.WRAP_CONTENT;
            lp.y = yOffset;
            w.setAttributes(lp);
        }
        d.show();
        return d;
    }

    private static void close(Dialog d) {
        if (d == null) return;
        try { d.dismiss(); } catch (RuntimeException ignored) { }
    }

    private void showDialerDialog() {
        if (suppressed) return;
        if (dialer == null) {
            dialer = buildDialer();
            numberView = (TextView) dialer.findViewWithTag("number");
        }
        if (dialerDialog != null && dialerDialog.isShowing()) return;
        dialerDialog = open(dialer, dialerWidth(), Gravity.BOTTOM | Gravity.CENTER_HORIZONTAL, dp(26));
    }

    private void hideDialerDialog() {
        close(dialerDialog);
        dialerDialog = null;
    }

    private void showIncomingDialog() {
        if (suppressed) return;
        if (incoming == null) {
            incoming = buildIncoming();
            incomingLabel = (TextView) incoming.findViewWithTag("caller");
        }
        if (incomingDialog != null && incomingDialog.isShowing()) return;
        incomingLabel.setText(R.string.call_unknown);
        incomingDialog = open(incoming, ViewGroup.LayoutParams.WRAP_CONTENT,
                Gravity.TOP | Gravity.CENTER_HORIZONTAL, dp(56));
    }

    private void hideIncomingDialog() {
        close(incomingDialog);
        incomingDialog = null;
    }

    private void showInCallDialog() {
        if (suppressed) return;
        if (inCall == null) {
            inCall = buildInCall();
            inCallLabel = (TextView) inCall.findViewWithTag("label");
        }
        if (inCallDialog != null && inCallDialog.isShowing()) return;
        inCallDialog = open(inCall, ViewGroup.LayoutParams.WRAP_CONTENT,
                Gravity.TOP | Gravity.CENTER_HORIZONTAL, dp(56));
        callStartedAt = System.currentTimeMillis();
        handler.removeCallbacks(ticker);
        ticker.run();
    }

    private void hideInCallDialog() {
        close(inCallDialog);
        inCallDialog = null;
        handler.removeCallbacks(ticker);
    }

    void showDialer() {
        showDialer(null);
    }

    /** Opens the dialer; a non-null number is typed in (launcher shortcut's deep link). */
    void showDialer(String prefill) {
        if (bridge.state() != CallBridge.STATE_IDLE) return;
        if (prefill != null) {
            number.setLength(0);
            number.append(prefill);
        }
        dialerOpen = true;
        showDialerDialog();
        if (numberView != null) numberView.setText(number);
    }

    void hideDialer() {
        dialerOpen = false;
        hideDialerDialog();
    }

    /** Called by CallBridge on every call state change. */
    void onCallState(int state) {
        if (state == CallBridge.STATE_RINGING) {
            dialerOpen = false;
            hideDialerDialog();
            hideInCallDialog();
            showIncomingDialog();
        } else if (state == CallBridge.STATE_OFFHOOK) {
            dialerOpen = false;
            hideDialerDialog();
            hideIncomingDialog();
            showInCallDialog();
        } else {
            hideIncomingDialog();
            hideInCallDialog();
            if (dialerOpen) showDialerDialog();
        }
    }

    /** Hidden while the panel is not the screen (picture in picture, app behind). */
    void setSuppressed(boolean hide) {
        if (hide == suppressed) return;
        suppressed = hide;
        if (hide) {
            hideDialerDialog();
            hideIncomingDialog();
            hideInCallDialog();
        } else {
            onCallState(bridge.state());
        }
    }

    /** The activity is going away: close every card. */
    void closeAll() {
        dialerOpen = false;
        hideDialerDialog();
        hideIncomingDialog();
        hideInCallDialog();
    }
}
