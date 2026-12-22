// SPDX-License-Identifier: GPL-3.0-or-later

package dev.idroid.panel;

import android.Manifest;
import android.content.Intent;
import android.content.pm.PackageManager;
import android.net.Uri;
import android.os.Build;
import android.telecom.PhoneAccountHandle;
import android.telecom.TelecomManager;
import android.telephony.PhoneStateListener;
import android.telephony.SubscriptionManager;
import android.telephony.TelephonyCallback;
import android.telephony.TelephonyManager;

import java.util.List;

/**
 * Calls through the phone's own SIM: outgoing calls go to Android's telephony with
 * ACTION_CALL, an incoming call is answered or declined with TelecomManager. The iOS-style
 * dialer and call cards are drawn by CallOverlay over the panel.
 */
final class CallBridge {
    static final int STATE_IDLE = TelephonyManager.CALL_STATE_IDLE;
    static final int STATE_RINGING = TelephonyManager.CALL_STATE_RINGING;
    static final int STATE_OFFHOOK = TelephonyManager.CALL_STATE_OFFHOOK;

    interface Listener {
        void onCallState(int state);
    }

    private final MainActivity activity;
    private final TelephonyManager telephony;
    private final TelecomManager telecom;
    private Object callback;
    private boolean started;
    private volatile int state = STATE_IDLE;
    private Listener listener;

    CallBridge(MainActivity a) {
        activity = a;
        telephony = a.getSystemService(TelephonyManager.class);
        telecom = a.getSystemService(TelecomManager.class);
    }

    void setListener(Listener l) {
        listener = l;
    }

    private boolean granted(String permission) {
        return activity.checkSelfPermission(permission) == PackageManager.PERMISSION_GRANTED;
    }

    private void notifyState(int next) {
        state = next;
        Listener l = listener;
        if (l != null) l.onCallState(next);
    }

    void start() {
        if (started) return;
        started = true;
        register();
    }

    void stop() {
        if (!started) return;
        started = false;
        unregister();
    }

    /** After the runtime permission answer. */
    void refresh() {
        unregister();
        if (started) register();
        notifyState(state);
    }

    private void unregister() {
        try {
            if (callback instanceof TelephonyCallback) {
                telephony.unregisterTelephonyCallback((TelephonyCallback) callback);
            } else if (callback instanceof PhoneStateListener) {
                telephony.listen((PhoneStateListener) callback, PhoneStateListener.LISTEN_NONE);
            }
        } catch (RuntimeException ignored) {
            // the phone service is gone
        }
        callback = null;
    }

    private final class Callback extends TelephonyCallback implements TelephonyCallback.CallStateListener {
        @Override public void onCallStateChanged(int s) {
            notifyState(s);
        }
    }

    @SuppressWarnings("deprecation")
    private void register() {
        if (!started || telephony == null || !granted(Manifest.permission.READ_PHONE_STATE)) return;
        try {
            if (Build.VERSION.SDK_INT >= 31) {
                Callback cb = new Callback();
                telephony.registerTelephonyCallback(activity.getMainExecutor(), cb);
                callback = cb;
            } else {
                PhoneStateListener legacy = new PhoneStateListener() {
                    @Override public void onCallStateChanged(int s, String number) {
                        notifyState(s);
                    }
                };
                telephony.listen(legacy, PhoneStateListener.LISTEN_CALL_STATE);
                callback = legacy;
            }
            state = telephony.getCallState();
        } catch (RuntimeException ignored) {
            callback = null;
        }
    }

    int state() {
        return state;
    }

    boolean canReadPhone() {
        return granted(Manifest.permission.READ_PHONE_STATE);
    }

    boolean canCall() {
        return granted(Manifest.permission.CALL_PHONE);
    }

    /** The account of the default voice SIM, so a dual-SIM phone does not ask which one. */
    private PhoneAccountHandle account() {
        if (telecom == null) return null;
        try {
            List<PhoneAccountHandle> accounts = telecom.getCallCapablePhoneAccounts();
            if (accounts == null || accounts.isEmpty()) return null;
            int sub = SubscriptionManager.getDefaultVoiceSubscriptionId();
            if (sub == SubscriptionManager.INVALID_SUBSCRIPTION_ID)
                sub = SubscriptionManager.getDefaultSubscriptionId();
            for (PhoneAccountHandle h : accounts) {
                String id = h.getId();
                if (id != null && id.contains(String.valueOf(sub))) return h;
            }
            return accounts.get(0);
        } catch (RuntimeException ignored) {
            return null;
        }
    }

    /** Places a call through Android's telephony; the system's in-call UI takes over. */
    boolean dial(String number) {
        if (number == null) return false;
        String n = number.trim();
        if (n.isEmpty()) return false;
        if (!canCall()) {
            activity.requestPhonePermissions();
            return false;
        }
        Uri uri = Uri.fromParts("tel", n, null);
        PhoneAccountHandle handle = account();
        if (handle != null && telecom != null) {
            // Public API: the account goes in EXTRA_PHONE_ACCOUNT_HANDLE, so the dual-SIM
            // picker never appears. The hidden 3-arg placeCall overload is blocked on Android 15.
            try {
                android.os.Bundle extras = new android.os.Bundle();
                extras.putParcelable(TelecomManager.EXTRA_PHONE_ACCOUNT_HANDLE, handle);
                telecom.placeCall(uri, extras);
                return true;
            } catch (RuntimeException ignored) {
                // fall through to the intent; some ROMs refuse explicit accounts
            }
        }
        try {
            Intent call = new Intent(Intent.ACTION_CALL, uri);
            call.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK);
            activity.startActivity(call);
            return true;
        } catch (SecurityException | android.content.ActivityNotFoundException e) {
            return false;
        }
    }

    boolean answer() {
        if (telecom == null) return false;
        if (!granted(Manifest.permission.ANSWER_PHONE_CALLS)) {
            activity.requestPhonePermissions();
            return false;
        }
        try {
            telecom.acceptRingingCall();
            return true;
        } catch (RuntimeException e) {
            return false;
        }
    }

    boolean end() {
        if (telecom == null) return false;
        if (!granted(Manifest.permission.ANSWER_PHONE_CALLS)) {
            activity.requestPhonePermissions();
            return false;
        }
        try {
            if (Build.VERSION.SDK_INT >= 28) telecom.endCall();
            else return false;
            return true;
        } catch (RuntimeException e) {
            return false;
        }
    }
}
