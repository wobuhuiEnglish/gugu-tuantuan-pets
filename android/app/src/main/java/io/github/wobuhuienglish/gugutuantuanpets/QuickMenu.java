package io.github.wobuhuienglish.gugutuantuanpets;

import android.graphics.Color;
import android.view.*;
import android.widget.*;
import java.util.*;

final class QuickMenu {
    private final Stage stage;
    private final Ui u;
    private ScrollView window;
    private final Runnable timeout = this::dismiss;

    QuickMenu(Stage stage) {
        this.stage = stage;
        u = new Ui(stage.context);
    }

    boolean visible() { return window != null; }

    void dismiss() {
        stage.ui.removeCallbacks(timeout);
        if (window == null) return;
        ScrollView old = window;
        window = null;
        stage.remove(old);
    }

    private Button option(String label, Runnable action) {
        return u.button(label, false, () -> { dismiss(); action.run(); });
    }

    void show(Sprite pet) {
        dismiss();
        LinearLayout list = u.stack(false);
        u.pad(list, 8, 8);
        if (pet.cat != null) {
            list.addView(option("换动作", () -> showActions(pet)), u.fill(0));
        } else {
            list.addView(option("分开玩", () -> { stage.separate(); stage.render(); }), u.fill(0));
        }
        list.addView(option("双猫互动", () -> showPairs(pet)), u.fill(4));
        LinearLayout sizes = u.stack(true);
        sizes.addView(option("缩小", () -> scale(-10)), u.share(0));
        sizes.addView(option("放大", () -> scale(10)), u.share(4));
        list.addView(sizes, u.fill(4));
        list.addView(option("暂时隐藏", stage.service::hidePets), u.fill(4));
        list.addView(option("打开设置", stage::openSettings), u.fill(4));
        popup(pet, list);
    }

    private void scale(int delta) {
        stage.prefs.setSize(stage.prefs.size() + delta);
        stage.render();
    }

    private void showActions(Sprite pet) {
        LinearLayout list = u.stack(false);
        u.pad(list, 8, 8);
        Set<String> ids = new LinkedHashSet<>(pet.cat.order);
        ids.addAll(pet.cat.actions.keySet());
        for (String id : ids) list.addView(option(pet.cat.actions.get(id).label,
                () -> stage.single(pet.cat.id, id)), u.fill(3));
        popup(pet, list);
    }

    private void showPairs(Sprite pet) {
        LinearLayout list = u.stack(false);
        u.pad(list, 8, 8);
        for (String group : stage.catalog.groups.keySet())
            list.addView(option(Catalog.groupLabel(group), () -> stage.pair(group)), u.fill(4));
        popup(pet, list);
    }

    private void popup(Sprite pet, LinearLayout list) {
        ScrollView scroll = new ScrollView(stage.context) {
            @Override public boolean dispatchTouchEvent(MotionEvent event) {
                if (event.getActionMasked() == MotionEvent.ACTION_OUTSIDE) {
                    stage.ui.post(QuickMenu.this::dismiss);
                    return true;
                }
                return super.dispatchTouchEvent(event);
            }
        };
        scroll.setBackground(u.rounded(Color.WHITE, 18));
        scroll.addView(list);
        WindowManager.LayoutParams p = stage.window("CatPets/menu");
        p.flags |= WindowManager.LayoutParams.FLAG_WATCH_OUTSIDE_TOUCH;
        Motion.Area a = stage.area;
        p.width = Math.min(a.width(), u.dp(186));
        scroll.measure(View.MeasureSpec.makeMeasureSpec(p.width, View.MeasureSpec.EXACTLY),
                View.MeasureSpec.makeMeasureSpec(Math.min(a.height(),u.dp(350)), View.MeasureSpec.AT_MOST));
        p.height = scroll.getMeasuredHeight();
        p.x = (int) Motion.clamp(pet.layout.x + (pet.layout.width-p.width)/2f, a.left(), a.right()-p.width);
        int above = pet.layout.y - p.height - u.dp(4);
        p.y = above >= a.top() ? above : Math.min(a.bottom()-p.height, pet.layout.y+pet.layout.height+u.dp(4));
        try {
            stage.wm.addView(scroll, p);
            window = scroll;
            stage.ui.postDelayed(timeout, 15000);
        } catch (RuntimeException e) { stage.service.failed(e); }
    }
}
