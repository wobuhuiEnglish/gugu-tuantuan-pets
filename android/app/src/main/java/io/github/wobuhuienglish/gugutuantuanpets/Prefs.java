package io.github.wobuhuienglish.gugutuantuanpets;

import android.content.Context;
import android.content.SharedPreferences;

final class Prefs {
    static final String AUTO = "auto", FALL = "fall", AVOID = "avoid", SIZE = "size",
            HIDDEN = "hidden", RUNNING = "running", ASKED = "asked";
    static final int MIN = 60, MAX = 160;
    final SharedPreferences data;

    Prefs(Context context) {
        data = context.getSharedPreferences("pets", Context.MODE_PRIVATE);
    }

    boolean enabled(String key) { return data.getBoolean(key, true); }
    boolean hidden() { return data.getBoolean(HIDDEN, false); }
    boolean both() { return enabled("gugu") && enabled("tuantuan"); }
    int size() { return data.getInt(SIZE, 100); }
    void setSize(int n) {
        data.edit().putInt(SIZE, Math.max(MIN, Math.min(n, MAX))).apply();
    }
    void set(String key, boolean on) { data.edit().putBoolean(key, on).apply(); }
}
