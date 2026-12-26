package io.github.wobuhuienglish.gugutuantuanpets;

import android.content.Intent;
import android.net.Uri;
import android.provider.Settings;
import java.util.ArrayList;
import java.util.List;

final class PermissionRoutes {
    enum Page { OVERLAY, NOTIFICATIONS, STARTUP, BATTERY, BATTERY_LIST, DETAILS }

    record Route(String action, String component, String uri, String extra) {
        Intent intent(String pkg) {
            Intent intent = new Intent(action);
            if (uri != null) intent.setData(Uri.parse(uri));
            if (component != null) intent.setClassName("com.miui.securitycenter", component);
            if (extra != null) intent.putExtra(extra, pkg);
            return intent;
        }
    }

    static List<Route> routes(Page page, String pkg) {
        String app = "package:" + pkg;
        List<Route> options = new ArrayList<>();
        switch (page) {
            case STARTUP -> {
                options.add(new Route(Intent.ACTION_MAIN,
                        "com.miui.permcenter.autostart.AutoStartManagementActivity", null, "package_name"));
                options.add(new Route("miui.intent.action.APP_PERM_EDITOR",
                        "com.miui.permcenter.permissions.PermissionsEditorActivity", null, "extra_pkgname"));
                options.add(new Route("miui.intent.action.APP_PERM_EDITOR",
                        "com.miui.permcenter.permissions.AppPermissionsEditorActivity", null, "extra_pkgname"));
            }
            case OVERLAY -> options.add(new Route(Settings.ACTION_MANAGE_OVERLAY_PERMISSION, null, app, null));
            case NOTIFICATIONS -> options.add(new Route(Settings.ACTION_APP_NOTIFICATION_SETTINGS,
                    null, null, Settings.EXTRA_APP_PACKAGE));
            case BATTERY -> options.add(new Route(Settings.ACTION_REQUEST_IGNORE_BATTERY_OPTIMIZATIONS,
                    null, app, null));
            case BATTERY_LIST -> options.add(new Route(Settings.ACTION_IGNORE_BATTERY_OPTIMIZATION_SETTINGS,
                    null, null, null));
            case DETAILS -> { }
        }
        options.add(new Route(Settings.ACTION_APPLICATION_DETAILS_SETTINGS, null, app, null));
        return options;
    }

    interface Launcher { void start(Route route); }

    // Direct attempts also work on Android 11+ without requesting package visibility.
    static boolean open(Page page, String pkg, Launcher launcher) {
        for (Route option : routes(page, pkg)) {
            try {
                launcher.start(option);
                return true;
            } catch (RuntimeException ignored) {
                // Missing component, unexported MIUI activity or restricted Settings page.
            }
        }
        return false;
    }
}
