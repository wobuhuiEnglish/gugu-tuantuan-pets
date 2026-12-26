package io.github.wobuhuienglish.gugutuantuanpets;

import android.graphics.Bitmap;
import android.os.SystemClock;
import android.view.*;
import static android.view.WindowManager.LayoutParams.FLAG_NOT_TOUCHABLE;

/** One independent timeline, gesture and physical window. cat == null represents the joint pose. */
final class Sprite {
    final Stage stage;
    final Catalog.Cat cat;
    final PetView view;
    final WindowManager.LayoutParams layout;
    private final String key;
    private final int slop;
    float x, y;
    private Catalog.Action action;
    private long start, deadline;
    private boolean attached, flip, pressed, dragging, longPressed, sliding;
    private float downX, downY, originX, originY, dock, slideFrom, slideTo;
    private int pointer;
    private long slideStart, fallStart;
    private Motion.Fall fall;
    private boolean landed;
    private int fullWidth, fullHeight;

    Sprite(Stage stage, Catalog.Cat cat) {
        this.stage = stage;
        this.cat = cat;
        key = cat == null ? "pair" : cat.id;
        view = new PetView(stage.context);
        view.setContentDescription(cat == null ? "谷谷和团团" : cat.name);
        view.setOnTouchListener(this::touch);
        view.setOnClickListener(v -> click());
        view.setOnApplyWindowInsetsListener((v, insets) -> {
            stage.onInsets(v, insets);
            return insets;
        });
        layout = stage.window("CatPets/" + key);
        slop = ViewConfiguration.get(stage.context).getScaledTouchSlop();
        restorePosition();
        if (cat != null) play("idle", false);
    }

    void restorePosition() {
        Motion.Area a = stage.area;
        float defaultX = cat == null ? .5f : cat.id.equals("gugu") ? .24f : .76f;
        x = a.left() + a.width() * stage.prefs.data.getFloat(key + ".x", defaultX);
        y = a.top() + a.height() * stage.prefs.data.getFloat(key + ".y", 1);
        dock = stage.prefs.data.getInt(key + ".dock", 0);
    }

    private void savePosition() {
        Motion.Area a = stage.area;
        stage.prefs.data.edit()
                .putFloat(key + ".x", (x-a.left())/a.width())
                .putFloat(key + ".y", (y-a.top())/a.height())
                .putInt(key + ".dock", Math.round(dock)).apply();
    }

    void play(String id, boolean preview) {
        if (cat == null || !cat.actions.containsKey(id)) return;
        Catalog.Action next = cat.actions.get(id);
        if (!preview && next == action) return;
        action = next;
        start = SystemClock.uptimeMillis();
        deadline = preview && action.loop && !id.equals("idle")
                ? start + Math.max(action.duration, id.equals("sleep") ? 30000 : 12000) : 0;
        if (!id.equals("walk")) flip = false;
    }

    void playPair(Catalog.Pair pair, boolean automatic) {
        action = pair.action();
        start = SystemClock.uptimeMillis();
        deadline = pair.deadline(start, automatic);
    }

    boolean active() { return action != null; }
    void clear() { action = null; deadline = 0; }
    boolean expired(long now) { return deadline > 0 && now >= deadline && !docked(); }
    boolean busy() { return pressed || fall != null || sliding; }
    boolean docked() { return dock != 0; }

    void reveal() {
        dock = 0;
        sliding = false;
        fall = null;
        savePosition();
    }

    private Catalog.Size size(int frame) {
        // At 100%, Mac's 150-point standing pose is 84 dp on a phone.
        return action.size(frame, stage.density * .56f * stage.prefs.size()/100f,
                stage.area.width(), stage.area.height());
    }

    long draw(long now, boolean hide) {
        if (hide && attached) {
            // Keep this surface subscribed to bar visibility without intercepting any touches.
            if (layout.alpha != 0) {
                layout.alpha = 0;
                layout.flags |= FLAG_NOT_TOUCHABLE;
                stage.wm.updateViewLayout(view, layout);
            }
            return 15000;
        }
        animate(now);
        Catalog.Moment moment = action.at(now - start);
        if (cat != null && (moment == null || (expired(now) && !busy()))) {
            play("idle", false);
            moment = action.at(0);
        }
        if (moment == null) return 1;
        int index = moment.index();
        Bitmap bitmap = stage.frames.get(action.frames[index].path());
        if (index + 1 < action.frames.length || action.loop)
            stage.frames.get(action.frames[(index + 1) % action.frames.length].path());
        Catalog.Size size = size(index);
        fullWidth = size.width();
        fullHeight = size.height();
        Motion.Box box = stage.area.place(x, y, fullWidth, fullHeight, dock);
        if (bitmap != null) view.picture(bitmap, box, fullWidth, flip || (dock < 0 && cat != null));
        if (bitmap != null) {
            boolean changed = layout.x != box.left() || layout.y != box.top()
                    || layout.width != box.width() || layout.height != box.height()
                    || (layout.alpha == 0) != hide;
            layout.x = box.left();
            layout.y = box.top();
            layout.width = box.width();
            layout.height = box.height();
            if (hide) layout.alpha = 0;
            else if (!attached || layout.alpha == 0) layout.alpha = stage.normalAlpha;
            if (hide) layout.flags |= FLAG_NOT_TOUCHABLE;
            else layout.flags &= ~FLAG_NOT_TOUCHABLE;
            if (!attached) {
                stage.wm.addView(view, layout);
                attached = true;
            } else if (changed) stage.wm.updateViewLayout(view, layout);
        }
        long wait = moment.remaining();
        if (deadline > now) wait = Math.min(wait, deadline-now);
        if (fall != null || sliding) wait = Math.min(wait, 16);
        return wait;
    }

    boolean overlaps(Sprite other) {
        WindowManager.LayoutParams a = layout, b = other.layout;
        return attached && other.attached && a.x < b.x + b.width && b.x < a.x + a.width
                && a.y < b.y + b.height && b.y < a.y + a.height;
    }

    void opacity(float alpha) {
        if (attached && layout.alpha != alpha) {
            layout.alpha = alpha;
            stage.wm.updateViewLayout(view, layout);
        }
    }

    private void animate(long now) {
        if (sliding) {
            float t = Math.min(1f, (now-slideStart)/190f);
            dock = slideTo + (slideFrom-slideTo)*(1-t)*(1-t);
            if (t >= 1) {
                sliding = false;
                dock = slideTo;
                savePosition();
            }
        }
        if (fall == null) return;
        float seconds = (now - fallStart) / 1000f;
        y = fall.y(seconds);
        if (!landed && fall.touched(seconds)) {
            landed = true;
            play("land", true);
        }
        if (fall.done(seconds)) {
            fall = null;
            savePosition();
        }
    }

    private void slide(int edge) {
        slideFrom = dock;
        slideStart = SystemClock.uptimeMillis();
        slideTo = edge;
        sliding = true;
        stage.render();
    }

    private void click() {
        if (docked()) {
            slide(0);
        } else if (cat != null) {
            play(stage.pick(cat.click), true);
        } else stage.separate();
        stage.render();
    }

    private final Runnable hold = this::longPress;
    private void longPress() {
        if (pressed && !dragging) {
            longPressed = true;
            view.performHapticFeedback(HapticFeedbackConstants.LONG_PRESS);
            stage.menu.show(this);
        }
    }

    private boolean touch(View v, MotionEvent event) {
        switch (event.getActionMasked()) {
            case MotionEvent.ACTION_DOWN -> {
                stage.menu.dismiss();
                stage.ui.removeCallbacks(hold);
                pressed = true;
                if (sliding) dock = slideTo;
                dragging = longPressed = sliding = false;
                if (fall != null) { fall = null; play("idle", false); }
                pointer = event.getPointerId(0);
                downX = event.getRawX();
                downY = event.getRawY();
                originX = layout.x + layout.width/2f;
                originY = layout.y + layout.height;
                stage.ui.postDelayed(hold, ViewConfiguration.getLongPressTimeout());
            }
            case MotionEvent.ACTION_MOVE -> {
                if (!pressed || longPressed || event.getPointerId(0) != pointer) return true;
                float dx = event.getRawX() - downX, dy = event.getRawY() - downY;
                if (!dragging && dx*dx + dy*dy <= slop*slop) return true;
                dragging = true;
                stage.ui.removeCallbacks(hold);
                dock = 0;
                boolean horizontal = Math.abs(dx) > Math.abs(dy) * 1.3f;
                if (cat != null) {
                    play(horizontal ? "walk" : "held", false);
                    if (horizontal) flip = dx < 0;
                }
                x = Motion.clamp(originX + dx, stage.area.left(), stage.area.right());
                y = stage.area.feet(originY + dy, fullHeight);
                stage.render();
            }
            case MotionEvent.ACTION_POINTER_UP -> {
                if (event.getPointerId(event.getActionIndex()) == pointer) release(true);
            }
            case MotionEvent.ACTION_UP -> release(false);
            case MotionEvent.ACTION_CANCEL -> release(true);
        }
        return true;
    }

    private void release(boolean cancel) {
        stage.ui.removeCallbacks(hold);
        if (!pressed) return;
        pressed = false;
        if (dragging) {
            dragging = false;
            // Use idle width for the edge decision. Walking can be twice as wide.
            play("idle", false);
            Catalog.Size resting = size(0);
            int edge = stage.area.edge(x, resting.width(), stage.dp(12));
            x = stage.area.center(x, resting.width());
            y = stage.area.feet(y, resting.height());
            if (edge != 0 && !cancel) {
                x = stage.area.center(edge < 0 ? stage.area.left() : stage.area.right(), resting.width());
                slide(edge);
            } else if (!cancel && stage.prefs.enabled(Prefs.FALL)) {
                fall = new Motion.Fall(y, stage.area.bottom(), stage.density);
                fallStart = SystemClock.uptimeMillis();
                landed = false;
                play("jump", false);
            } else savePosition();
        } else if (!cancel && !longPressed) view.performClick();
        stage.render();
    }

    void detach() {
        stage.ui.removeCallbacks(hold);
        if (pressed || fall != null || sliding) {
            if (sliding) dock = slideTo;
            if (fall != null) y = stage.area.bottom();
            pressed = dragging = sliding = false;
            fall = null;
            play("idle", false);
            savePosition();
        }
        if (attached) {
            attached = false;
            stage.remove(view);
        }
    }
}
