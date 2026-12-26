package io.github.wobuhuienglish.gugutuantuanpets;

import android.app.KeyguardManager;
import android.content.Context;
import android.content.Intent;
import android.content.res.Configuration;
import android.graphics.Insets;
import android.graphics.PixelFormat;
import android.graphics.Point;
import android.graphics.Rect;
import android.hardware.display.DisplayManager;
import android.hardware.input.InputManager;
import android.os.Build;
import android.os.Handler;
import android.os.Looper;
import android.os.PowerManager;
import android.os.SystemClock;
import android.view.*;
import android.widget.Toast;
import java.util.*;
import static android.view.WindowManager.LayoutParams.*;

/** Coordinates the one or two visible sprites, without a full-screen parent window. */
final class Stage {
    final PetService service;
    final Prefs prefs;
    final Catalog catalog;
    final Frames frames;
    final float normalAlpha, sharedAlpha;
    final Context context;
    final WindowManager wm;
    final Handler ui = new Handler(Looper.getMainLooper());
    final Random random = new Random();
    final Map<String, Sprite> pets = new LinkedHashMap<>();
    final QuickMenu menu;
    private final Sprite duo;
    Motion.Area area;
    float density;
    private boolean closed, landscape, immersive, suspended;
    private long nextPair, nextSingle;

    Stage(PetService service, Prefs prefs, Catalog catalog) {
        this.service = service;
        this.prefs = prefs;
        this.catalog = catalog;
        float limit = Build.VERSION.SDK_INT >= 31
                ? service.getSystemService(InputManager.class).getMaximumObscuringOpacityForTouch() : 1;
        normalAlpha = Motion.allowedOpacity(limit, false);
        sharedAlpha = Motion.allowedOpacity(limit, true);
        if (Build.VERSION.SDK_INT >= 30) {
            Display display = service.getSystemService(DisplayManager.class).getDisplay(Display.DEFAULT_DISPLAY);
            context = service.createDisplayContext(display).createWindowContext(TYPE_APPLICATION_OVERLAY, null);
        } else context = service;
        wm = context.getSystemService(WindowManager.class);
        this.frames = new Frames(service.getAssets(), this::render);
        readArea(service.getResources().getConfiguration().orientation);
        menu = new QuickMenu(this);
        for (Catalog.Cat cat : catalog.cats.values()) pets.put(cat.id, new Sprite(this, cat));
        duo = new Sprite(this, null);
        schedule();
    }

    private void readArea(int orientation) {
        density = context.getResources().getDisplayMetrics().density;
        if (Build.VERSION.SDK_INT >= 30) {
            WindowMetrics metrics = wm.getCurrentWindowMetrics();
            Rect bounds = metrics.getBounds();
            Insets bars = metrics.getWindowInsets().getInsetsIgnoringVisibility(
                    WindowInsets.Type.systemBars() | WindowInsets.Type.displayCutout());
            // A window context may still report the previous rotation in Service.onConfigurationChanged.
            landscape = orientation == Configuration.ORIENTATION_LANDSCAPE;
            if (landscape != (bounds.width() > bounds.height())) {
                area = new Motion.Area(0, dp(28), bounds.height(), bounds.width() - dp(48));
            } else {
                area = new Motion.Area(bars.left, bars.top, bounds.width() - bars.right,
                        bounds.height() - bars.bottom);
            }
        } else {
            Point size = new Point();
            wm.getDefaultDisplay().getRealSize(size);
            landscape = size.x > size.y;
            area = new Motion.Area(0, dp(28), size.x - (landscape ? dp(48) : 0),
                    size.y - (landscape ? 0 : dp(48)));
        }
    }

    int dp(int value) { return Math.round(value * density); }

    // Physical left edge is the coordinate origin even on RTL devices.
    @android.annotation.SuppressLint("RtlHardcoded")
    WindowManager.LayoutParams window(String title) {
        WindowManager.LayoutParams p = new WindowManager.LayoutParams(1, 1, TYPE_APPLICATION_OVERLAY,
                FLAG_NOT_FOCUSABLE | FLAG_LAYOUT_IN_SCREEN | FLAG_NOT_TOUCH_MODAL | FLAG_HARDWARE_ACCELERATED,
                PixelFormat.TRANSLUCENT);
        p.gravity = Gravity.TOP | Gravity.LEFT;
        p.setTitle(title);
        if (Build.VERSION.SDK_INT >= 30) {
            p.setFitInsetsTypes(0);
            p.layoutInDisplayCutoutMode = LAYOUT_IN_DISPLAY_CUTOUT_MODE_ALWAYS;
        }
        return p;
    }

    void reconfigure(int orientation) {
        if (closed) return;
        menu.dismiss();
        for (Sprite sprite : pets.values()) sprite.detach();
        duo.detach();
        immersive = false;
        readArea(orientation);
        for (Sprite sprite : pets.values()) sprite.restorePosition();
        duo.restorePosition();
        refresh();
        ui.removeCallbacks(settleRotation);
        ui.postDelayed(settleRotation, 320);
    }

    private final Runnable settleRotation = this::readSettledMetrics;
    private void readSettledMetrics() {
        if (closed) return;
        Motion.Area previous = area;
        readArea(service.getResources().getConfiguration().orientation);
        if (!area.equals(previous)) {
            for (Sprite sprite : pets.values()) if (!sprite.busy()) sprite.restorePosition();
            if (!duo.busy()) duo.restorePosition();
            refresh();
            service.updateStatus();
        }
    }

    boolean avoiding() { return prefs.enabled(Prefs.AVOID) && (landscape || immersive); }

    void onInsets(View view, WindowInsets insets) {
        if (Build.VERSION.SDK_INT < 30 || !view.isAttachedToWindow()) return;
        boolean full = !insets.isVisible(WindowInsets.Type.statusBars())
                && !insets.isVisible(WindowInsets.Type.navigationBars());
        if (full == immersive) return;
        immersive = full;
        ui.removeCallbacks(insetsChanged);
        ui.post(insetsChanged);
    }

    private final Runnable insetsChanged = this::applyInsets;
    private void applyInsets() {
        refresh();
        service.updateStatus();
    }

    void refresh() {
        if (closed) return;
        suspended = prefs.hidden() || (landscape && prefs.enabled(Prefs.AVOID))
                || !service.getSystemService(PowerManager.class).isInteractive()
                || service.getSystemService(KeyguardManager.class).isKeyguardLocked();
        if (suspended) immersive = false;
        if (suspended || avoiding()) menu.dismiss();
        if (!prefs.both() && duo.active()) separate();
        if (!prefs.enabled(Prefs.AUTO)) schedule();
        render();
    }

    private void schedule() {
        long now = SystemClock.uptimeMillis();
        nextSingle = now + 60000 + random.nextInt(60001);
        nextPair = now + 180000 + random.nextInt(120001);
    }

    <T> T pick(List<T> values) { return values.get(random.nextInt(values.size())); }

    void single(String catId, String id) {
        Sprite pet = pets.get(catId);
        if (pet == null || !prefs.enabled(catId)) return;
        separate();
        pet.reveal();
        pet.play(id == null ? pick(pet.cat.click) : id, true);
        render();
    }

    void pair(String id) {
        if (!prefs.both()) {
            Toast.makeText(service, "请先在设置中同时开启谷谷和团团", Toast.LENGTH_SHORT).show();
            return;
        }
        beginPair(id, false);
        render();
    }

    private void beginPair(String id, boolean automatic) {
        Catalog.Pair pair = catalog.pairs.get(id);
        if (pair == null) {
            List<Catalog.Pair> candidates = catalog.groups.get(id);
            if (candidates == null) candidates = pick(new ArrayList<>(catalog.groups.values()));
            pair = pick(candidates);
        }
        if (!duo.active()) {
            Sprite gugu = pets.get("gugu"), tuantuan = pets.get("tuantuan");
            duo.x = (gugu.x + tuantuan.x) / 2;
            duo.y = Math.max(gugu.y, tuantuan.y);
        }
        duo.reveal();
        duo.playPair(pair, automatic);
    }

    void separate() {
        if (!duo.active()) return;
        duo.detach();
        duo.clear();
        for (Sprite pet : pets.values()) pet.play("idle", false);
        schedule();
    }

    private void rotate(long now) {
        if (duo.active() || menu.visible() || !prefs.enabled(Prefs.AUTO)) return;
        List<Sprite> ready = new ArrayList<>();
        for (Sprite pet : pets.values()) {
            if (!prefs.enabled(pet.cat.id)) continue;
            if (pet.busy()) return;
            if (!pet.docked()) ready.add(pet);
        }
        if (now >= nextPair && ready.size() == 2) {
            schedule();
            beginPair(null, true);
        } else if (now >= nextSingle) {
            nextSingle = now + 60000 + random.nextInt(60001);
            if (!ready.isEmpty()) {
                Sprite pet = pick(ready);
                pet.play(pick(pet.cat.order), true);
            }
        }
    }

    private final Runnable tick = this::render;

    void render() {
        if (closed) return;
        ui.removeCallbacks(tick);
        long now = SystemClock.uptimeMillis();
        if (!suspended && !avoiding()) {
            if (duo.expired(now) && !duo.busy()) separate();
            rotate(now);
        }
        long delay = 15000;
        if (!suspended && !avoiding() && prefs.enabled(Prefs.AUTO)) {
            if (nextSingle > now) delay = Math.min(delay, nextSingle - now);
            if (nextPair > now) delay = Math.min(delay, nextPair - now);
        }
        try {
            for (Sprite pet : pets.values()) {
                if (suspended || duo.active() || !prefs.enabled(pet.cat.id)) pet.detach();
                else delay = Math.min(delay, pet.draw(now, avoiding()));
            }
            if (suspended || !duo.active()) duo.detach();
            else delay = Math.min(delay, duo.draw(now, avoiding()));
            if (!suspended && !avoiding() && !duo.active()) {
                Sprite left = pets.get("gugu"), right = pets.get("tuantuan");
                float alpha = left.overlaps(right) ? sharedAlpha : normalAlpha;
                left.opacity(alpha);
                right.opacity(alpha);
            }
        } catch (RuntimeException e) {
            closed = true;
            service.failed(e);
            return;
        }
        if (!suspended && !avoiding()) {
            ui.removeCallbacks(tick);
            ui.postAtTime(tick, now + Math.max(1, delay));
        }
    }

    void openSettings() {
        try {
            Intent intent = new Intent(service, MainActivity.class)
                    .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK | Intent.FLAG_ACTIVITY_CLEAR_TOP);
            service.startActivity(intent);
        } catch (RuntimeException e) {
            Toast.makeText(service, "请从通知栏进入设置", Toast.LENGTH_SHORT).show();
        }
    }

    void remove(View view) {
        try { wm.removeViewImmediate(view); }
        catch (IllegalArgumentException ignored) { /* Window already gone on permission revocation. */ }
    }

    void close() {
        closed = true;
        menu.dismiss();
        for (Sprite pet : pets.values()) pet.detach();
        duo.detach();
        ui.removeCallbacksAndMessages(null);
        frames.close();
    }
}
