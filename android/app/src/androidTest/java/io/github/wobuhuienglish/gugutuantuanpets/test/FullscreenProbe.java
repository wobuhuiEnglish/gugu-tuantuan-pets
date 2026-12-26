package io.github.wobuhuienglish.gugutuantuanpets.test;

import android.app.Activity;
import android.os.Build;
import android.os.Bundle;
import android.view.Gravity;
import android.view.WindowInsets;
import android.widget.TextView;

/** Independent test window for immersive mode and transparent-corner taps. Excluded from release. */
public final class FullscreenProbe extends Activity {
    @Override protected void onCreate(Bundle state) {
        super.onCreate(state);
        TextView label = new TextView(this);
        label.setGravity(Gravity.CENTER);
        label.setText("全屏测试");
        label.setOnClickListener(v -> label.setText("已收到点击"));
        setContentView(label);
        if (Build.VERSION.SDK_INT >= 30) {
            getWindow().setDecorFitsSystemWindows(false);
            getWindow().getInsetsController().hide(WindowInsets.Type.systemBars());
        }
    }
}
