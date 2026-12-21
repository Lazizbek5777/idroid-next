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
import android.telephony.SubscriptionInfo;
import android.telephony.SubscriptionManager;
import android.telephony.TelephonyCallback;
import android.telephony.TelephonyManager;

import java.util.ArrayList;
import java.util.List;

/**
 * The phone's real cellular and Wi-Fi state for the iOS status bar. Every active SIM gets its
 * own signal/service listener (an iPhone with two SIMs shows two antenna groups); Wi-Fi comes
 * from the default network. Nothing here is estimated: a SIM with no service has zero bars.
 */
final class TelephonyStatus {
    interface Listener {
        void onTelephonyChanged();
    }

    private static final int MAX_SIMS = 2;

    /** One active subscription, with its last reported signal and service. */
    private static final class Sim {
        final TelephonyManager tm;
        final String carrier;
        Object callback;
        int level;
        boolean inService;
        String network = "";

        Sim(TelephonyManager tm, String carrier) {
            this.tm = tm;
            this.carrier = carrier;
        }
    }

    private final Context context;
    private final TelephonyManager telephony;
    private final WifiManager wifi;
    private final ConnectivityManager connectivity;
    private final List<Sim> sims = new ArrayList<>();
    private ConnectivityManager.NetworkCallback network;
    private Listener listener;
    private boolean started;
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
        for (Sim sim : sims) {
            try {
                if (sim.callback instanceof TelephonyCallback) {
                    sim.tm.unregisterTelephonyCallback((TelephonyCallback) sim.callback);
                } else if (sim.callback instanceof PhoneStateListener) {
                    sim.tm.listen((PhoneStateListener) sim.callback, PhoneStateListener.LISTEN_NONE);
                }
            } catch (RuntimeException ignored) {
                // the subscription or the process went away
            }
            sim.callback = null;
        }
        sims.clear();
    }

    @SuppressWarnings("deprecation")
    private void registerCellular() {
        if (!started || !canReadPhone() || telephony == null) return;
        List<SubscriptionInfo> active;
        try {
            SubscriptionManager sm = context.getSystemService(SubscriptionManager.class);
            active = sm == null ? null : sm.getActiveSubscriptionInfoList();
        } catch (RuntimeException denied) {
            active = null;
        }
        if (active == null || active.isEmpty()) {
            TelephonyManager tm = telephony;
            try {
                int sub = SubscriptionManager.getDefaultDataSubscriptionId();
                if (sub != SubscriptionManager.INVALID_SUBSCRIPTION_ID) tm = telephony.createForSubscriptionId(sub);
            } catch (RuntimeException ignored) {
                // keep the default subscription
            }
            addSim(tm, null);
            return;
        }
        for (SubscriptionInfo info : active) {
            if (sims.size() >= MAX_SIMS) break;
            try {
                TelephonyManager tm = telephony.createForSubscriptionId(info.getSubscriptionId());
                CharSequence name = info.getCarrierName();
                addSim(tm, name == null ? null : name.toString());
            } catch (RuntimeException ignored) {
                // a subscription that disappeared between the list and this call
            }
        }
    }

    @SuppressWarnings("deprecation")
    private void addSim(TelephonyManager tm, String carrier) {
        String name = carrier == null || carrier.isEmpty() ? tm.getNetworkOperatorName() : carrier;
        Sim sim = new Sim(tm, name);
        sims.add(sim);
        try {
            if (Build.VERSION.SDK_INT >= 31) {
                Cellular cb = new Cellular(sim);
                tm.registerTelephonyCallback(context.getMainExecutor(), cb);
                sim.callback = cb;
            } else {
                PhoneStateListener legacy = new PhoneStateListener() {
                    @Override public void onSignalStrengthsChanged(SignalStrength s) {
                        setLevel(sim, s == null ? 0 : s.getLevel());
                    }

                    @Override public void onServiceStateChanged(ServiceState s) {
                        setService(sim, s != null && s.getState() == ServiceState.STATE_IN_SERVICE);
                    }
                };
                tm.listen(legacy, PhoneStateListener.LISTEN_SIGNAL_STRENGTHS
                        | PhoneStateListener.LISTEN_SERVICE_STATE);
                sim.callback = legacy;
            }
            // Callbacks report changes; seed now so the bars show without waiting for one.
            ServiceState ss = tm.getServiceState();
            sim.inService = ss != null && ss.getState() == ServiceState.STATE_IN_SERVICE;
            if (Build.VERSION.SDK_INT >= 28) {
                SignalStrength sig = tm.getSignalStrength();
                if (sig != null) sim.level = Math.max(0, Math.min(4, sig.getLevel()));
            }
            sim.network = networkName(tm.getDataNetworkType());
        } catch (RuntimeException ignored) {
            // the callbacks still report once the service answers
        }
    }

    private static String networkName(int type) {
        switch (type) {
            case TelephonyManager.NETWORK_TYPE_NR: return "5G";
            case TelephonyManager.NETWORK_TYPE_LTE: return "LTE";
            case TelephonyManager.NETWORK_TYPE_UMTS:
            case TelephonyManager.NETWORK_TYPE_HSDPA:
            case TelephonyManager.NETWORK_TYPE_HSUPA:
            case TelephonyManager.NETWORK_TYPE_HSPA: return "3G";
            case TelephonyManager.NETWORK_TYPE_EDGE: return "EDGE";
            case TelephonyManager.NETWORK_TYPE_GPRS: return "2G";
            default: return "";
        }
    }

    private final class Cellular extends TelephonyCallback
            implements TelephonyCallback.SignalStrengthsListener,
            TelephonyCallback.ServiceStateListener {
        private final Sim sim;

        Cellular(Sim sim) {
            this.sim = sim;
        }

        @Override public void onSignalStrengthsChanged(SignalStrength s) {
            setLevel(sim, s == null ? 0 : s.getLevel());
        }

        @Override public void onServiceStateChanged(ServiceState s) {
            setService(sim, s != null && s.getState() == ServiceState.STATE_IN_SERVICE);
        }
    }

    private void setLevel(Sim sim, int level) {
        int next = Math.max(0, Math.min(4, level));
        if (sim.level == next) return;
        sim.level = next;
        changed();
    }

    private void setService(Sim sim, boolean service) {
        if (sim.inService == service) return;
        sim.inService = service;
        sim.network = networkName(sim.tm.getDataNetworkType());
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

    int simCount() { return sims.size(); }
    int signalLevel(int index) {
        return index < sims.size() && sims.get(index).inService ? sims.get(index).level : 0;
    }
    boolean inService(int index) { return index < sims.size() && sims.get(index).inService; }
    String carrier(int index) { return index < sims.size() ? sims.get(index).carrier : null; }
    String network(int index) { return index < sims.size() ? sims.get(index).network : null; }

    int signalLevel() { return signalLevel(0); }
    boolean inService() { return inService(0); }
    boolean wifiConnected() { return wifiConnected; }
    int wifiLevel() { return wifiLevel; }
}
