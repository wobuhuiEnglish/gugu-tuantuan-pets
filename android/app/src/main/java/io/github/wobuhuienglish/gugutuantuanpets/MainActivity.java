package io.github.wobuhuienglish.gugutuantuanpets;

import android.Manifest;
import android.app.*;
import android.content.*;
import android.content.pm.PackageManager;
import android.graphics.Color;
import android.os.*;
import android.provider.Settings;
import android.view.*;
import android.widget.*;
import java.util.*;
import static io.github.wobuhuienglish.gugutuantuanpets.Ui.*;
import static io.github.wobuhuienglish.gugutuantuanpets.PermissionRoutes.Page;

public final class MainActivity extends Activity {
    private Ui u;
    private Prefs prefs;
    private Catalog catalog;
    private LinearLayout content;
    private Button master, show, overlay, notifications, battery;
    private TextView status, overlayStatus, noticeStatus, powerStatus, scale;
    private SeekBar slider;
    private final Map<String, Switch> switches = new HashMap<>();
    private boolean binding, startAfterGrant;
    private final Runnable serviceState = this::refresh;
    private final SharedPreferences.OnSharedPreferenceChangeListener listener = (data, key) -> refresh();

    @Override protected void onCreate(Bundle saved) {
        super.onCreate(saved);
        prefs = new Prefs(this);
        u = new Ui(this);
        startAfterGrant = saved != null && saved.getBoolean("startAfterGrant");
        try {
            catalog = new Catalog(name -> getAssets().open("cats/" + name));
        } catch (Exception e) {
            toast("无法读取动作清单，请重新安装完整版本");
            finish();
            return;
        }

        ScrollView root = new ScrollView(this);
        root.setId(android.R.id.list);
        root.setClipToPadding(true);
        root.setOnApplyWindowInsetsListener((v, bars) -> {
            if (Build.VERSION.SDK_INT >= 30) {
                var insets = bars.getInsets(WindowInsets.Type.systemBars() | WindowInsets.Type.displayCutout());
                v.setPadding(insets.left, insets.top, insets.right, insets.bottom);
            }
            return bars;
        });
        if (Build.VERSION.SDK_INT >= 30) getWindow().setDecorFitsSystemWindows(false);
        if (Build.VERSION.SDK_INT >= 29) getWindow().getDecorView().setForceDarkAllowed(false);
        content = u.stack(false);
        u.pad(content, 16, 22);
        int width = Math.min(getResources().getDisplayMetrics().widthPixels, u.dp(600));
        root.addView(content, new FrameLayout.LayoutParams(width, -2, Gravity.CENTER_HORIZONTAL));
        setContentView(root);
        header();
        permissions();
        preferences();
        previews();
        TextView footer = u.text("轻点逗猫，长按打开菜单。拖到屏幕边缘可藏起半身，再点一下就出来。", 13, MUTED, false);
        u.pad(footer, 6, 4);
        content.addView(footer, u.fill(12));
        refresh();
    }

    private void header() {
        LinearLayout title = u.stack(true);
        ImageView icon = new ImageView(this);
        icon.setImageResource(R.mipmap.ic_launcher);
        title.addView(icon, new LinearLayout.LayoutParams(u.dp(60), u.dp(60)));
        LinearLayout text = u.stack(false);
        text.addView(u.text("赛博儿的", 25, INK, true));
        text.addView(status = u.text("", 14, MUTED, false), u.fill(2));
        title.addView(text, u.share(10));
        content.addView(title, u.fill(0));

        LinearLayout row = u.stack(true);
        master = u.button("开启桌宠", true, () -> {
            if (PetService.running) send(PetService.STOP, null, null);
            else if (Settings.canDrawOverlays(this)) send(PetService.START, null, null);
            else {
                startAfterGrant = true;
                open(Page.OVERLAY);
            }
        });
        row.addView(master, u.share(0));
        show = u.button("显示桌宠", false, () -> send(PetService.TOGGLE, null, null));
        row.addView(show, u.share(8));
        content.addView(row, u.fill(14));
    }

    private LinearLayout card(String heading) {
        LinearLayout card = u.stack(false);
        card.setBackground(u.rounded(Color.WHITE, 20));
        u.pad(card, 16, 16);
        card.addView(u.text(heading, 18, INK, true), u.fill(0));
        content.addView(card, u.fill(16));
        return card;
    }

    private void divider(LinearLayout card) {
        View divider = new View(this);
        divider.setBackgroundColor(0xffe8eef5);
        LinearLayout.LayoutParams p = u.fill(12);
        p.height = u.dp(1);
        card.addView(divider, p);
    }

    private TextView step(LinearLayout card, String name, Button button) {
        LinearLayout row = u.stack(true);
        LinearLayout info = u.stack(false);
        info.addView(u.text(name, 16, INK, true));
        TextView state = u.text("", 13, MUTED, false);
        info.addView(state, u.fill(2));
        row.addView(info, u.share(0));
        if (button != null) row.addView(button);
        card.addView(row, u.fill(12));
        return state;
    }

    private void permissions() {
        LinearLayout card = card("小米手机设置");
        overlay = u.button("去授权", false, () -> open(Page.OVERLAY));
        overlayStatus = step(card, "1   悬浮窗", overlay);
        divider(card);
        notifications = u.button("去允许", false, this::requestNotices);
        noticeStatus = step(card, "2   通知栏控制", notifications);
        divider(card);
        powerStatus = step(card, "3   后台运行", null);
        LinearLayout row = u.stack(true);
        row.addView(u.button("自启动管理", false, () -> open(Page.STARTUP)), u.share(0));
        row.addView(battery = u.button("电池优化", false, () ->
                open(unrestricted() ? Page.BATTERY_LIST : Page.BATTERY)), u.share(8));
        card.addView(row, u.fill(10));
        card.addView(u.text("在自启动管理中允许「赛博儿的」，省电策略选「无限制」。打开最近任务，下拉卡片加锁。", 13, MUTED, false), u.fill(10));
    }

    private void toggle(LinearLayout card, String key, String name) {
        Switch control = u.style(new Switch(this), name, 15, INK, false);
        control.setMinHeight(u.dp(48));
        control.setOnCheckedChangeListener((button, checked) -> {
            if (binding) return;
            if (catalog.cats.containsKey(key) && !checked && !prefs.both()) {
                toast("至少保留一只猫，想全部收起请点顶部主开关");
                refresh();
                return;
            }
            prefs.set(key, checked);
            if (PetService.running) send(PetService.REFRESH, null, null);
        });
        switches.put(key, control);
        card.addView(control, u.fill(0));
    }

    private void preferences() {
        LinearLayout card = card("外观与互动");
        for (Catalog.Cat cat : catalog.cats.values()) toggle(card, cat.id, cat.name);
        scale = u.text("", 15, INK, false);
        card.addView(scale, u.fill(8));
        slider = new SeekBar(this);
        slider.setContentDescription("桌宠大小");
        slider.setMax(Prefs.MAX - Prefs.MIN);
        slider.setMinimumHeight(u.dp(48));
        slider.setOnSeekBarChangeListener(new SeekBar.OnSeekBarChangeListener() {
            @Override public void onProgressChanged(SeekBar b, int value, boolean fromUser) {
                if (!fromUser) return;
                prefs.setSize(value + Prefs.MIN);
                if (PetService.running) {
                    b.removeCallbacks(resize);
                    b.postOnAnimation(resize);
                }
            }
            private final Runnable resize = () -> {
                if (PetService.running) send(PetService.REFRESH, null, null);
            };
            @Override public void onStartTrackingTouch(SeekBar b) {}
            @Override public void onStopTrackingTouch(SeekBar b) {}
        });
        card.addView(slider, u.fill(0));
        toggle(card, Prefs.AUTO, "自动轮播与双猫互动");
        toggle(card, Prefs.FALL, "松手后重力落地");
        toggle(card, Prefs.AVOID, "横屏或全屏时躲开");
    }

    private void previews() {
        LinearLayout card = card("动作试播");
        LinearLayout singles = u.stack(true);
        for (Catalog.Cat cat : catalog.cats.values()) {
            singles.addView(u.button(cat.name + "动作", false, () -> {
                if (!prefs.enabled(cat.id)) { toast("请先开启" + cat.name); return; }
                Set<String> ids = new LinkedHashSet<>(cat.order);
                ids.addAll(cat.actions.keySet());
                List<String> keys = new ArrayList<>(ids);
                String[] labels = new String[keys.size()];
                for (int i = 0; i < labels.length; i++) labels[i] = cat.actions.get(keys.get(i)).label;
                new AlertDialog.Builder(this).setTitle(cat.name + "的动作")
                        .setItems(labels, (dialog, i) -> send(PetService.PLAY,cat.id,keys.get(i)))
                        .setNegativeButton("取消", null).show();
            }), u.share(singles.getChildCount() == 0 ? 0 : 8));
        }
        card.addView(singles, u.fill(12));
        card.addView(u.button("双猫一起玩", false, () -> {
            if (!prefs.both()) { toast("请先同时开启谷谷和团团"); return; }
            List<Catalog.Pair> pairs = new ArrayList<>();
            for (List<Catalog.Pair> group : catalog.groups.values()) pairs.addAll(group);
            String[] labels = new String[pairs.size()];
            for (int i = 0; i < labels.length; i++) {
                var pair = pairs.get(i);
                labels[i] = Catalog.groupLabel(pair.group()) + "  ·  " + pair.action().label;
            }
            new AlertDialog.Builder(this).setTitle("双猫互动")
                    .setItems(labels, (dialog, i) -> send(PetService.PAIR,null,pairs.get(i).id()))
                    .setNegativeButton("取消", null).show();
        }), u.fill(8));
        card.addView(u.text("试播会开启桌宠。轻点合体的猫咪，可以让它们分开玩。",13,MUTED,false),u.fill(8));
    }

    private void send(String action, String cat, String id) {
        if (!Settings.canDrawOverlays(this) && !PetService.STOP.equals(action)) {
            open(Page.OVERLAY);
            return;
        }
        Intent command = PetService.command(this, action).putExtra("cat",cat).putExtra("id",id);
        try {
            if (PetService.running) startService(command);
            else startForegroundService(command);
        } catch (RuntimeException e) { toast("无法启动桌宠，请检查系统权限"); }
    }

    private void open(Page page) {
        if (!PermissionRoutes.open(page, getPackageName(), r -> startActivity(r.intent(getPackageName()))))
            toast("请在系统设置的「应用管理」中找到赛博儿的");
    }

    private void requestNotices() {
        if (Build.VERSION.SDK_INT >= 33 && checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS)
                != PackageManager.PERMISSION_GRANTED && (!prefs.data.getBoolean(Prefs.ASKED,false)
                || shouldShowRequestPermissionRationale(Manifest.permission.POST_NOTIFICATIONS))) {
            prefs.set(Prefs.ASKED, true);
            requestPermissions(new String[]{Manifest.permission.POST_NOTIFICATIONS}, 1);
        } else open(Page.NOTIFICATIONS);
    }

    @Override public void onRequestPermissionsResult(int request, String[] permissions, int[] results) {
        super.onRequestPermissionsResult(request, permissions, results);
        refresh();
    }

    private boolean unrestricted() {
        return getSystemService(PowerManager.class).isIgnoringBatteryOptimizations(getPackageName());
    }

    private void refresh() {
        if (catalog == null) return;
        binding = true;
        boolean canDraw = Settings.canDrawOverlays(this);
        boolean running = PetService.running && canDraw;
        status.setText(!running ? "桌宠已收起" : prefs.hidden() ? "桌宠已隐藏" :
                PetService.avoiding ? "已自动躲开" : prefs.both() ? "谷谷和团团正在陪你" :
                        (prefs.enabled("gugu") ? "谷谷" : "团团") + "正在陪你");
        status.setTextColor(running ? GREEN : MUTED);
        master.setText(running ? "收起桌宠" : "开启桌宠");
        show.setVisibility(running ? View.VISIBLE : View.GONE);
        show.setText(prefs.hidden() ? "显示桌宠" : "暂时隐藏");
        overlay.setText(canDraw ? "管理" : "去授权");
        overlayStatus.setText(canDraw ? "已允许跨应用显示" : "开启桌宠需要此权限");
        overlayStatus.setTextColor(canDraw ? GREEN : MUTED);
        NotificationManager nm = getSystemService(NotificationManager.class);
        NotificationChannel channel = nm.getNotificationChannel(PetService.CHANNEL);
        boolean allowed = nm.areNotificationsEnabled() && (channel == null ||
                channel.getImportance() != NotificationManager.IMPORTANCE_NONE);
        notifications.setText(allowed ? "管理" : "去允许");
        noticeStatus.setText(allowed ? "已允许安静通知" : "允许后可快捷隐藏和关闭");
        noticeStatus.setTextColor(allowed ? GREEN : MUTED);
        boolean free = unrestricted();
        battery.setText(free ? "电池管理" : "放宽电池限制");
        powerStatus.setText(free ? "已忽略电池优化  ·  自启动需手动核对" : "电池优化中  ·  自启动需手动核对");
        for (var entry : switches.entrySet()) entry.getValue().setChecked(prefs.enabled(entry.getKey()));
        scale.setText(getString(R.string.size_label, prefs.size()));
        slider.setProgress(prefs.size() - Prefs.MIN);
        binding = false;
    }

    @Override protected void onResume() {
        super.onResume();
        PetService.observe(serviceState);
        prefs.data.registerOnSharedPreferenceChangeListener(listener);
        refresh();
        if (startAfterGrant && Settings.canDrawOverlays(this)) send(PetService.START, null, null);
        startAfterGrant = false;
    }

    @Override protected void onSaveInstanceState(Bundle state) {
        state.putBoolean("startAfterGrant", startAfterGrant);
        super.onSaveInstanceState(state);
    }

    @Override protected void onPause() {
        PetService.unobserve(serviceState);
        prefs.data.unregisterOnSharedPreferenceChangeListener(listener);
        super.onPause();
    }

    private void toast(String message) { Toast.makeText(this, message, Toast.LENGTH_SHORT).show(); }
}
