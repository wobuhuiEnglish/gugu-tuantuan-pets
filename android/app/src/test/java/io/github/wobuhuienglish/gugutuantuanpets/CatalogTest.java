package io.github.wobuhuienglish.gugutuantuanpets;

import static org.junit.Assert.*;

import org.json.JSONArray;
import org.json.JSONObject;
import org.junit.BeforeClass;
import org.junit.Test;
import java.nio.file.Files;
import java.nio.file.Path;
import java.security.MessageDigest;
import java.util.ArrayList;
import java.util.HashSet;
import java.util.HexFormat;
import java.util.List;
import java.util.Set;

public class CatalogTest {
    static final Path ROOT = Path.of("src/main/assets/cats");
    static Catalog catalog;
    static List<Catalog.Action> all;

    @BeforeClass public static void load() throws Exception {
        catalog = new Catalog(name -> Files.newInputStream(ROOT.resolve(name)));
        all = new ArrayList<>();
        catalog.cats.values().forEach(c -> all.addAll(c.actions.values()));
        catalog.pairs.values().forEach(p -> all.add(p.action()));
    }

    @Test public void completeSnapshotMatchesOriginalBytes() throws Exception {
        Set<String> remaining = new HashSet<>();
        try (var files = Files.walk(ROOT)) {
            files.filter(Files::isRegularFile).forEach(f -> remaining.add(ROOT.relativize(f).toString()));
        }
        assertEquals(282, remaining.size());
        MessageDigest digest = MessageDigest.getInstance("SHA-256");
        int png = 0, json = 0;
        for (String line : Files.readAllLines(Path.of("src/test/assets.sha256"))) {
            String name = line.substring(66);
            assertTrue(name, remaining.remove(name));
            Path file = ROOT.resolve(name);
            assertEquals(name, line.substring(0,64), HexFormat.of().formatHex(digest.digest(Files.readAllBytes(file))));
            if (name.endsWith(".png")) {
                byte[] bytes = Files.readAllBytes(file);
                assertArrayEquals(name, new byte[]{-119,80,78,71,13,10,26,10},
                        java.util.Arrays.copyOf(bytes, 8));
                assertEquals(name, 6, bytes[25]); // RGBA
                png++;
            } else {
                if (name.equals("manifest.json")) new JSONObject(new String(Files.readAllBytes(file), java.nio.charset.StandardCharsets.UTF_8));
                else new JSONArray(new String(Files.readAllBytes(file), java.nio.charset.StandardCharsets.UTF_8));
                json++;
            }
        }
        assertTrue(remaining.isEmpty());
        assertEquals(233, png);
        assertEquals(49, json);
    }

    @Test public void allReferencesAndGroups() {
        assertEquals(16, catalog.cats.get("gugu").actions.size());
        assertEquals(17, catalog.cats.get("tuantuan").actions.size());
        assertEquals(7, catalog.pairs.size());
        assertEquals(Set.of("sleep", "eat", "lounge", "lick"), catalog.groups.keySet());
        assertEquals(3, catalog.groups.get("lounge").size());
        assertEquals(10, catalog.pairs.get("eatback").seconds());
        Set<String> unique = new HashSet<>();
        for (Catalog.Action action : all) for (Catalog.Frame f : action.frames) {
            assertTrue(f.path(), Files.isRegularFile(ROOT.resolve(f.path())));
            assertTrue(f.ms() > 0);
            unique.add(f.path());
        }
        assertEquals(135, unique.size());
    }

    @Test public void manualSleepIsUntimedAndTimedPairsRespectTheManifest() {
        for (Catalog.Pair p : catalog.pairs.values()) {
            long start = 367123;
            if (p.group().equals("sleep")) {
                assertEquals(0, p.deadline(start, false));
                assertEquals(start + 30000, p.deadline(start, true));
            } else {
                int seconds = switch (p.group()) {
                    case "eat" -> 10;
                    case "lick" -> 30;
                    case "lounge" -> 45;
                    default -> throw new AssertionError(p.group());
                };
                assertEquals(start + seconds * 1000L, p.deadline(start, true));
                assertEquals(p.deadline(start, true), p.deadline(start, false));
            }
        }
    }

    @Test public void timelineAtEveryBoundaryAndAfterLongDelay() {
        for (Catalog.Action a : all) {
            long start = 0;
            for (int i = 0; i < a.frames.length; i++) {
                assertEquals(new Catalog.Moment(i, a.frames[i].ms()), a.at(start));
                start += a.frames[i].ms();
                assertEquals(new Catalog.Moment(i, 1), a.at(start - 1));
            }
            assertEquals(start, a.duration);
            if (a.loop) {
                assertEquals(a.at(0), a.at(start));
                assertEquals(a.at(23), a.at(start * 9000000L + 23));
            } else {
                assertNull(a.at(start));
                assertNull(a.at(start + 1));
            }
        }
    }

    @Test public void exactManifestTimingOrderAndScale() {
        Catalog.Cat g = catalog.cats.get("gugu");
        Catalog.Action idle = g.actions.get("idle");
        assertEquals(6970, idle.duration);
        assertEquals("gugu/idle/f-1.png", idle.frames[idle.at(3200).index()].path());
        assertEquals("gugu/idle/f-1.png", idle.frames[idle.at(3460).index()].path());
        assertEquals(99.9, g.actions.get("belly-groom").height, .0001);
        assertEquals(118, catalog.cats.get("tuantuan").actions.get("idle").height, 0);
        assertEquals(180, catalog.pairs.get("sleephug").action().height, 0);
    }

    @Test public void fitsScreenWithoutFrameByFrameRescaling() {
        for (Catalog.Action a : all) {
            for (int i = 0; i < a.frames.length; i++) {
                var small = a.size(i, 2f, 99, 70);
                assertTrue(small.width() <= 99 && small.height() <= 70);
                var frame = a.frames[i];
                var size = a.size(i, 2f, 2000, 2000);
                assertEquals(frame.height() * 2 * a.height / a.maxHeight, size.height(), .5001);
                assertEquals(frame.width() * 2 * a.height / a.maxHeight, size.width(), .5001);
            }
        }
    }
}
