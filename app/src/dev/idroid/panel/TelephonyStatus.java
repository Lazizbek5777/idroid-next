// SPDX-License-Identifier: GPL-3.0-or-later

package dev.idroid.panel;

import android.Manifest;
import android.content.Context;
import android.content.pm.PackageManager;
import android.net.ConnectivityManager;
import android.net.Network;
import android.net.NetworkCapabilities;
import android.net.wifi.WifiInfo;
import android.net.wifi.WifiManager;
import android.os.Build;
import android.telephony.PhoneStateListener;
import android.telephony.ServiceState;
import android.telephony.SignalStrength;
import android.telephony.SubscriptionManager;
import android.telephony.TelephonyCallback;
import android.telephony.TelephonyManager;

/**
 * Android's own cellular and Wi-Fi state for the iOS status bar overlay: signal bars (0-4)
 * of the default data subscription and whether Wi-Fi carries the default network.
 */
final class TelephonyStatus {
    interface Listener {
        void onTelephonyChanged();
    }

    private final Context context;
    private final TelephonyManager telephony;
    private final WifiManager wifi;
    private final ConnectivityManager connectivity;
    private TelephonyManager watched;
    private Object cellular;  // TelephonyCallback (31+) or PhoneStateListener
    private ConnectivityManager.NetworkCallback network;
    private Listener listener;
    private boolean started;
    private volatile int signalLevel;
    private volatile boolean inService;
    private volatile boolean wifiConnected;
    private volatile int wifiLevel;
    private final android.os.Handler handler = new android.os.Handler(android.os.Looper.getMainLooper());
    private static final long WIFI_POLL_MS = 5000;
    private final Runnable wifiPoll = new Runnable() {
        @Override public void run() {
            if (!started) return;
            updateWifi();
            handler.postDelayed(this, WIFI_POLL_MS);
        }
    };

    TelephonyStatus(Context c) {
        context = c.getApplicationContext();
        telephony = context.getSystemService(TelephonyManager.class);
        wifi = context.getSystemService(WifiManager.class);
        connectivity = context.getSystemService(ConnectivityManager.class);
    }

    void setListener(Listener l) {
        listener = l;
    }

    private void changed() {
        Listener l = listener;
        if (l != null) l.onTelephonyChanged();
    }

    private boolean canReadPhone() {
        return context.checkSelfPermission(Manifest.permission.READ_PHONE_STATE)
                == PackageManager.PERMISSION_GRANTED;
    }

    void start() {
        if (started) return;
        started = true;
        registerCellular();
        registerNetwork();
        updateWifi();
        handler.removeCallbacks(wifiPoll);
        handler.postDelayed(wifiPoll, WIFI_POLL_MS);
    }

    void stop() {
        if (!started) return;
        started = false;
        handler.removeCallbacks(wifiPoll);
        unregisterCellular();
        try {
            if (network != null) connectivity.unregisterNetworkCallback(network);
        } catch (IllegalArgumentException ignored) {
            // already gone with the process's connectivity state
        }
        network = null;
    }

    /** Called when the runtime permission answer arrives. */
    void refresh() {
        unregisterCellular();
        registerCellular();
        changed();
    }

    private void unregisterCellular() {
        try {
            if (cellular instanceof TelephonyCallback && watched != null) {
                watched.unregisterTelephonyCallback((TelephonyCallback) cellular);
            } else if (cellular instanceof PhoneStateListener && watched != null) {
                watched.listen((PhoneStateListener) cellular, PhoneStateListener.LISTEN_NONE);
            }
        } catch (RuntimeException ignored) {
            // the subscription or the process went away
        }
        cellular = null;
        watched = null;
    }

    @SuppressWarnings("deprecation")
    private void registerCellular() {
        if (!started || !canReadPhone() || telephony == null) {
            signalLevel = 0;
            inService = false;
            return;
        }
        TelephonyManager tm = telephony;
        try {
            int sub = SubscriptionManager.getDefaultDataSubscriptionId();
            if (sub != SubscriptionManager.INVALID_SUBSCRIPTION_ID) tm = telephony.createForSubscriptionId(sub);
        } catch (RuntimeException ignored) {
            // keep the default subscription
        }
        watched = tm;
        try {
            if (Build.VERSION.SDK_INT >= 31) {
                Cellular callbacks = new Cellular();
                tm.registerTelephonyCallback(context.getMainExecutor(), callbacks);
                cellular = callbacks;
            } else {
                PhoneStateListener legacy = new PhoneStateListener() {
                    @Override public void onSignalStrengthsChanged(SignalStrength s) {
                        setLevel(s == null ? 0 : s.getLevel());
                    }

                    @Override public void onServiceStateChanged(ServiceState s) {
                        setService(s != null && s.getState() == ServiceState.STATE_IN_SERVICE);
                    }
                };
                tm.listen(legacy, PhoneStateListener.LISTEN_SIGNAL_STRENGTHS
                        | PhoneStateListener.LISTEN_SERVICE_STATE);
                cellular = legacy;
            }
            // The callbacks report changes; seed the current state so the bars show at once.
            try {
                ServiceState ss = tm.getServiceState();
                inService = ss != null && ss.getState() == ServiceState.STATE_IN_SERVICE;
                if (Build.VERSION.SDK_INT >= 28) {
                    SignalStrength sig = tm.getSignalStrength();
                    if (sig != null) signalLevel = Math.max(0, Math.min(4, sig.getLevel()));
                }
            } catch (RuntimeException ignored) {
                // the callbacks still report once the service answers
            }
        } catch (SecurityException denied) {
            signalLevel = 0;
            inService = false;
        }
    }

    private final class Cellular extends TelephonyCallback
            implements TelephonyCallback.SignalStrengthsListener,
            TelephonyCallback.ServiceStateListener {
        @Override public void onSignalStrengthsChanged(SignalStrength s) {
            setLevel(s == null ? 0 : s.getLevel());
        }

        @Override public void onServiceStateChanged(ServiceState s) {
            setService(s != null && s.getState() == ServiceState.STATE_IN_SERVICE);
        }
    }

    private void setLevel(int level) {
        int next = Math.max(0, Math.min(4, level));
        if (next == signalLevel) return;
        signalLevel = next;
        changed();
    }

    private void setService(boolean service) {
        if (service == inService) return;
        inService = service;
        changed();
    }

    private void registerNetwork() {
        try {
            network = new ConnectivityManager.NetworkCallback() {
                @Override public void onAvailable(Network n) { updateWifi(); }
                @Override public void onLost(Network n) { updateWifi(); }
                @Override public void onCapabilitiesChanged(Network n, NetworkCapabilities c) { updateWifi(); }
            };
            connectivity.registerDefaultNetworkCallback(network);
        } catch (RuntimeException ignored) {
            network = null;
        }
    }

    @SuppressWarnings("deprecation")
    private void updateWifi() {
        boolean connected = false;
        int level = 0;
        try {
            Network active = connectivity.getActiveNetwork();
            NetworkCapabilities caps = active == null ? null : connectivity.getNetworkCapabilities(active);
            boolean onWifi = caps != null && caps.hasTransport(NetworkCapabilities.TRANSPORT_WIFI);
            WifiInfo info = onWifi ? wifi.getConnectionInfo() : null;
            if (info != null && info.getNetworkId() != -1) {
                connected = true;
                level = Math.max(0, Math.min(4, WifiManager.calculateSignalLevel(info.getRssi(), 5)));
            }
        } catch (RuntimeException ignored) {
            // no Wi-Fi service on this device
        }
        if (connected != wifiConnected || level != wifiLevel) {
            wifiConnected = connected;
            wifiLevel = level;
            changed();
        }
    }

    /** Poll for the Wi-Fi signal level (RSSI has no callback); called from the overlay's ticker. */
    void pollWifi() {
        if (started) updateWifi();
    }

    int signalLevel() { return signalLevel; }
    boolean inService() { return inService; }
    boolean wifiConnected() { return wifiConnected; }
    int wifiLevel() { return wifiLevel; }
}
