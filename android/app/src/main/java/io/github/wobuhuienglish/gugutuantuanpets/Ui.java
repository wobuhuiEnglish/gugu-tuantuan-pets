package io.github.wobuhuienglish.gugutuantuanpets;

import android.content.Context;
import android.graphics.Color;
import android.graphics.Typeface;
import android.graphics.drawable.GradientDrawable;
import android.graphics.drawable.RippleDrawable;
import android.content.res.ColorStateList;
import android.view.Gravity;
import android.view.View;
import android.widget.Button;
import android.widget.LinearLayout;
import android.widget.TextView;

final class Ui {
    static final int INK = 0xff192e48, MUTED = 0xff526780, BLUE = 0xff215da3,
            PALE = 0xffe7f1ff, GREEN = 0xff16705b;
    private final Context context;
    Ui(Context context) { this.context = context; }

    int dp(int n) { return Math.round(context.getResources().getDisplayMetrics().density * n); }

    GradientDrawable rounded(int color, int radius) {
        GradientDrawable bg = new GradientDrawable();
        bg.setColor(color);
        bg.setCornerRadius(dp(radius));
        return bg;
    }

    LinearLayout stack(boolean horizontal) {
        LinearLayout box = new LinearLayout(context);
        box.setOrientation(horizontal ? LinearLayout.HORIZONTAL : LinearLayout.VERTICAL);
        if (horizontal) box.setGravity(Gravity.CENTER_VERTICAL);
        return box;
    }

    LinearLayout.LayoutParams fill(int gap) {
        LinearLayout.LayoutParams params = new LinearLayout.LayoutParams(-1, -2);
        params.topMargin = dp(gap);
        return params;
    }

    LinearLayout.LayoutParams share(int gap) {
        LinearLayout.LayoutParams p = new LinearLayout.LayoutParams(0, -2, 1);
        p.setMarginStart(dp(gap));
        return p;
    }

    <V extends TextView> V style(V v, String text, int sp, int color, boolean bold) {
        v.setText(text);
        v.setTextSize(sp);
        v.setTextColor(color);
        if (bold) v.setTypeface(Typeface.create("sans-serif-medium", Typeface.NORMAL));
        return v;
    }

    TextView text(String text, int sp, int color, boolean bold) {
        return style(new TextView(context), text, sp, color, bold);
    }

    Button button(String title, boolean primary, Runnable action) {
        Button b = style(new Button(context), title, primary ? 16 : 14,
                primary ? Color.WHITE : BLUE, true);
        b.setAllCaps(false);
        b.setMinWidth(0);
        b.setMinHeight(dp(primary ? 52 : 48));
        b.setPadding(dp(10),dp(6),dp(10),dp(6));
        b.setStateListAnimator(null);
        b.setBackground(new RippleDrawable(ColorStateList.valueOf(0x3028547f),
                rounded(primary ? BLUE : PALE, 14), null));
        b.setOnClickListener(v -> action.run());
        return b;
    }

    void pad(View view, int h, int v) { view.setPadding(dp(h),dp(v),dp(h),dp(v)); }
}
