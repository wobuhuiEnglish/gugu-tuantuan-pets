package io.github.wobuhuienglish.gugutuantuanpets;

import android.app.*;
import android.content.*;
import android.content.pm.ServiceInfo;
import android.content.res.Configuration;
import android.os.*;
import android.provider.Settings;
import android.util.Log;
import android.widget.Toast;
import java.io.IOException;
import org.json.JSONException;

public final class PetService extends Service {
    static final String START = "start", TOGGLE = "toggle", STOP = "stop",
            PLAY = "play", PAIR = "pair", REFRESH = "refresh";
    static final String CHANNEL = "desk_pets";
    private static final int ID = 7;
    private Prefs prefs;
    private Stage stage;
    private NotificationManager notices;
    private boolean listening, notifiedHidden;
    static boolean running, avoiding;
    // The persisted restart preference can still be true after an upgrade. It is not a
    // live service signal. Observers register only while resumed, on the main looper.
    private static final java.util.Set<Runnable> observers = new java.util.HashSet<>();
    static void observe(Runnable listener) { observers.add(listener); }
    static void unobserve(Runnable listener) { observers.remove(listener); }

    private static void publishState(boolean active, boolean away) {
        if (running == active && avoiding == away) return;
        running = active;
        avoiding = away;
        for (Runnable listener : new java.util.ArrayList<>(observers)) listener.run();
    }
    private final Handler ui = new Handler(Looper.getMainLooper());

    static Intent command(Context c, String action) {
        return new Intent(c, PetService.class).setAction(action);
    }

    @Override public IBinder onBind(Intent intent) { return null; }

    @Override public void onCreate() {
        super.onCreate();
        prefs = new Prefs(this);
        notices = getSystemService(NotificationManager.class);
        NotificationChannel channel = new NotificationChannel(CHANNEL, "桌宠快捷控制",
                NotificationManager.IMPORTANCE_LOW);
        channel.setShowBadge(false);
        channel.setSound(null, null);
        channel.enableVibration(false);
        notices.createNotificationChannel(channel);
    }

    @Override public int onStartCommand(Intent intent, int flags, int startId) {
        String action = intent == null ? START : intent.getAction();
        if (STOP.equals(action) || !Settings.canDrawOverlays(this)
                || (intent == null && !prefs.data.getBoolean(Prefs.RUNNING, false))) {
            stopPets();
            return START_NOT_STICKY;
        }
        try {
            if (stage == null) {
                if (Build.VERSION.SDK_INT >= 34)
                    startForeground(ID, notification(), ServiceInfo.FOREGROUND_SERVICE_TYPE_SPECIAL_USE);
                else startForeground(ID, notification());
                Catalog catalog = new Catalog(name -> getAssets().open("cats/" + name));
                stage = new Stage(this, prefs, catalog);
                IntentFilter filter = new IntentFilter(Intent.ACTION_SCREEN_OFF);
                filter.addAction(Intent.ACTION_SCREEN_ON);
                filter.addAction(Intent.ACTION_USER_PRESENT);
                if (Build.VERSION.SDK_INT >= 33) registerReceiver(screen, filter, RECEIVER_NOT_EXPORTED);
                else registerReceiver(screen, filter);
                listening = true;
                publishState(true, false);
                prefs.set(Prefs.RUNNING, true);
                ui.postDelayed(permissionCheck, 15000);
            }
            if (TOGGLE.equals(action)) prefs.set(Prefs.HIDDEN, !prefs.hidden());
            if (PAIR.equals(action) || PLAY.equals(action)) prefs.set(Prefs.HIDDEN, false);
            stage.refresh();
            if (PAIR.equals(action)) stage.pair(intent.getStringExtra("id"));
            if (PLAY.equals(action)) stage.single(intent.getStringExtra("cat"), intent.getStringExtra("id"));
            updateStatus();
        } catch (RuntimeException | IOException | JSONException e) {
            failed(e);
            return START_NOT_STICKY;
        }
        return START_STICKY;
    }

    private final Runnable permissionCheck = new Runnable() {
        @Override public void run() {
            if (!Settings.canDrawOverlays(PetService.this)) stopPets();
            else ui.postDelayed(this, 15000);
        }
    };

    private final BroadcastReceiver screen = new BroadcastReceiver() {
        @Override public void onReceive(Context c, Intent intent) {
            if (stage != null) {
                stage.refresh();
                updateStatus();
            }
        }
    };

    void updateStatus() {
        if (!running || (notifiedHidden == prefs.hidden() && avoiding == stage.avoiding())) return;
        notifiedHidden = prefs.hidden();
        publishState(true, stage.avoiding());
        notices.notify(ID, notification());
    }

    void hidePets() {
        prefs.set(Prefs.HIDDEN, true);
        stage.refresh();
        updateStatus();
    }

    void failed(Exception e) {
        Log.e("CatPets", "无法显示悬浮窗", e);
        Toast.makeText(this, "桌宠未能显示，请检查悬浮窗和后台权限", Toast.LENGTH_LONG).show();
        stopPets();
    }

    private void stopPets() {
        publishState(false, false);
        prefs.data.edit().putBoolean(Prefs.RUNNING, false).putBoolean(Prefs.HIDDEN, false).apply();
        stopForeground(STOP_FOREGROUND_REMOVE);
        stopSelf();
    }

    private Notification.Action control(String title, String action, int request) {
        PendingIntent pi = PendingIntent.getService(this, request, command(this, action),
                PendingIntent.FLAG_IMMUTABLE | PendingIntent.FLAG_UPDATE_CURRENT);
        return new Notification.Action.Builder(android.graphics.drawable.Icon.createWithResource(this,
                R.drawable.paw), title, pi).build();
    }

    private Notification notification() {
        PendingIntent home = PendingIntent.getActivity(this, 0, new Intent(this, MainActivity.class),
                PendingIntent.FLAG_IMMUTABLE | PendingIntent.FLAG_UPDATE_CURRENT);
        return new Notification.Builder(this, CHANNEL)
                .setContentTitle("赛博儿的")
                .setContentText(prefs.hidden() ? "桌宠已隐藏" : avoiding ? "横屏或全屏时暂时躲开" : "轻点逗猫，长按打开菜单")
                .setContentIntent(home).setSmallIcon(R.drawable.paw)
                .setOngoing(true).setShowWhen(false).setOnlyAlertOnce(true)
                .setCategory(Notification.CATEGORY_SERVICE)
                .addAction(control(prefs.hidden() ? "显示" : "隐藏", TOGGLE, 1))
                .addAction(control("一起贴贴", PAIR, 2))
                .addAction(control("关闭桌宠", STOP, 3)).build();
    }

    @Override public void onConfigurationChanged(Configuration config) {
        super.onConfigurationChanged(config);
        if (stage != null) {
            stage.reconfigure(config.orientation);
            updateStatus();
        }
    }

    @Override public void onTrimMemory(int level) {
        super.onTrimMemory(level);
        if (stage != null) stage.frames.trim();
    }

    @Override public void onDestroy() {
        ui.removeCallbacksAndMessages(null);
        if (listening) unregisterReceiver(screen);
        if (stage != null) stage.close();
        publishState(false, false);
        super.onDestroy();
    }
}
