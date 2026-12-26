package io.github.wobuhuienglish.gugutuantuanpets;

import org.junit.Test;
import static org.junit.Assert.*;

public class MotionTest {
    final Motion.Area a = new Motion.Area(12, 30, 372, 730);

    @Test public void clampingHonorsSystemBars() {
        assertEquals(62, a.center(-50, 100), 0);
        assertEquals(322, a.center(500, 100), 0);
        assertEquals(130, a.feet(20, 100), 0);
        assertEquals(730, a.feet(999, 100), 0);
        assertEquals(new Motion.Box(92, 400, 100, 100, 0), a.place(142,500,100,100,0));
    }

    @Test public void snapThresholdAndClippedWindow() {
        assertEquals(-1, a.edge(72, 100, 10));
        assertEquals(0, a.edge(73, 100, 10));
        assertEquals(0, a.edge(311, 100, 10));
        assertEquals(1, a.edge(312, 100, 10));
        assertEquals(new Motion.Box(12, 630, 50, 100, -50), a.place(62,730,100,100,-1));
        assertEquals(new Motion.Box(322, 630, 50, 100, 0), a.place(322,730,100,100,1));
        for (int s = -100; s <= 100; s++) {
            var box = a.place(0, -100, 103, 70, s / 100f);
            assertTrue(box.left() >= 12 && box.left()+box.width() <= 372);
            assertTrue(box.width() >= 51 && box.width() <= 103);
        }
    }

    @Test public void obeysCombinedObscuringLimitWhenCatsOverlap() {
        assertEquals(1, Motion.allowedOpacity(1, true), 0);
        for (float limit : new float[]{.6f,.75f,.8f,.9f}) {
            float one = Motion.allowedOpacity(limit, false), each = Motion.allowedOpacity(limit,true);
            assertTrue(one <= limit && each > 0 && each < one);
            assertTrue(1 - (1-each)*(1-each) <= limit);
        }
    }

    @Test public void fallingBouncesOnceAndSettles() {
        Motion.Fall f = new Motion.Fall(100, 730, 1);
        boolean hit = false, bounced = false;
        float previous = 100;
        for (int i = 0; i < 2000; i++) {
            float t = i / 1000f, y = f.y(t);
            assertTrue(y >= 100 && y <= 730);
            if (!f.touched(t)) assertTrue(y >= previous);
            else if (!f.done(t)) {
                hit = true;
                if (y < 725) bounced = true;
            } else assertEquals(730, y, 0);
            previous = y;
        }
        assertTrue(hit && bounced && f.done(2));
        assertTrue(new Motion.Fall(731,730,1).done(0));
    }
}
