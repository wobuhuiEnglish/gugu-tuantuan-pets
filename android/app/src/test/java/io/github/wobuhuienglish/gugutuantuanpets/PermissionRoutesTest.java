package io.github.wobuhuienglish.gugutuantuanpets;

import org.junit.Test;
import java.util.ArrayList;
import java.util.List;
import static org.junit.Assert.*;
import static io.github.wobuhuienglish.gugutuantuanpets.PermissionRoutes.*;

public class PermissionRoutesTest {
    final String pkg = "io.github.wobuhuienglish.gugutuantuanpets";
    @Test public void targetsThisPackage() {
        Route overlay = routes(Page.OVERLAY,pkg).get(0);
        assertEquals("android.settings.action.MANAGE_OVERLAY_PERMISSION", overlay.action());
        assertEquals("package:" + pkg, overlay.uri());
        Route battery = routes(Page.BATTERY,pkg).get(0);
        assertEquals("android.settings.REQUEST_IGNORE_BATTERY_OPTIMIZATIONS", battery.action());
        assertEquals(overlay.uri(), battery.uri());
        Route notify = routes(Page.NOTIFICATIONS,pkg).get(0);
        assertEquals("android.settings.APP_NOTIFICATION_SETTINGS", notify.action());
        assertEquals("android.provider.extra.APP_PACKAGE", notify.extra());
        assertEquals("com.miui.permcenter.autostart.AutoStartManagementActivity",
                routes(Page.STARTUP,pkg).get(0).component());
    }

    @Test public void restrictedXiaomiPagesFallBackToDetails() {
        List<Route> attempts = new ArrayList<>();
        assertTrue(open(Page.STARTUP, pkg, route -> {
            attempts.add(route);
            if (route.component() != null) throw new SecurityException();
        }));
        assertEquals(4, attempts.size());
        Route fallback = attempts.get(attempts.size()-1);
        assertEquals("android.settings.APPLICATION_DETAILS_SETTINGS",fallback.action());
        assertEquals("package:" + pkg, fallback.uri());
    }

    @Test public void missingAllPagesIsSafeAndSuccessShortCircuits() {
        for (Page p : Page.values()) {
            assertFalse(open(p, pkg, r -> { throw new IllegalStateException(); }));
            List<Route> seen = new ArrayList<>();
            assertTrue(open(p, pkg, seen::add));
            assertEquals(1, seen.size());
        }
    }
}
