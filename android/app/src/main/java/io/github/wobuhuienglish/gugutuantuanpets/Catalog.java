package io.github.wobuhuienglish.gugutuantuanpets;

import org.json.JSONArray;
import org.json.JSONException;
import org.json.JSONObject;

import java.io.IOException;
import java.io.InputStream;
import java.io.InputStreamReader;
import java.nio.charset.StandardCharsets;
import java.util.ArrayList;
import java.util.Iterator;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;

/** Keeps only timing and unscaled geometry in memory. PNGs are opened by Frames on demand. */
final class Catalog {
    interface Source { InputStream open(String path) throws IOException; }

    record Frame(String path, int width, int height, int ms) {}
    record Moment(int index, long remaining) {}
    record Size(int width, int height) {}

    static final class Action {
        final String label;
        final boolean loop;
        final Frame[] frames;
        final int duration;
        final double height;
        final int maxWidth, maxHeight;

        Action(JSONObject spec, int base, Source source) throws JSONException, IOException {
            label = spec.getString("label");
            loop = spec.optBoolean("loop", false);
            height = base * spec.optDouble("scale", 1);
            String dir = spec.getString("dir") + "/";
            JSONArray metadata = new JSONArray(read(source, dir + "f.json"));
            JSONArray seq = spec.getJSONArray("seq");
            if (seq.length() == 0 || !(height > 0)) throw new JSONException(dir);
            frames = new Frame[seq.length()];
            int w = 0, h = 0, total = 0;
            for (int i = 0; i < frames.length; i++) {
                JSONArray step = seq.getJSONArray(i);
                int index = step.getInt(0), ms = step.getInt(1);
                JSONObject info = metadata.getJSONObject(index);
                int fw = info.getInt("width"), fh = info.getInt("height");
                String file = info.getString("file");
                if (ms <= 0 || fw <= 0 || fh <= 0 || !file.equals("f-" + index + ".png"))
                    throw new JSONException(dir + file);
                frames[i] = new Frame(dir + file, fw, fh, ms);
                w = Math.max(w, fw);
                h = Math.max(h, fh);
                total = Math.addExact(total, ms);
            }
            maxWidth = w;
            maxHeight = h;
            duration = total;
        }

        // Absolute clock prevents asynchronous decoding or a late UI callback from slowing the loop.
        Moment at(long elapsed) {
            if (!loop && elapsed >= duration) return null;
            long offset = Math.max(0, elapsed) % duration;
            for (int i = 0; i < frames.length; i++) {
                if (offset < frames[i].ms) return new Moment(i, frames[i].ms - offset);
                offset -= frames[i].ms;
            }
            throw new AssertionError();
        }

        // f.json records original cell sizes. PNGs were individually resampled for the Mac app.
        // Keep one scale throughout a sequence to preserve crouch and walk height differences.
        Size size(int index, float unit, int availableWidth, int availableHeight) {
            double scale = Math.min(Math.min(height * unit, availableHeight) / maxHeight,
                    (double) availableWidth / maxWidth);
            Frame f = frames[index];
            return new Size(Math.max(1, (int) Math.round(f.width * scale)),
                    Math.max(1, (int) Math.round(f.height * scale)));
        }
    }

    static final class Cat {
        final String id, name;
        final Map<String, Action> actions = new LinkedHashMap<>();
        final List<String> order, click;

        Cat(JSONObject data, Source src) throws JSONException, IOException {
            id = data.getString("id");
            name = data.getString("name");
            order = list(data.getJSONArray("order"));
            click = list(data.getJSONArray("click"));
            JSONObject specs = data.getJSONObject("actions");
            for (Iterator<String> it = specs.keys(); it.hasNext();) {
                String key = it.next();
                actions.put(key, new Action(specs.getJSONObject(key), data.getInt("height"), src));
            }
            if (order.isEmpty() || click.isEmpty() || !actions.keySet().containsAll(order)
                    || !actions.keySet().containsAll(click)) throw new JSONException(id);
            for (String key : new String[]{"idle", "walk", "held", "jump", "land"})
                if (!actions.containsKey(key)) throw new JSONException(id + "/" + key);
        }
    }

    record Pair(String id, String group, Action action, int seconds) {
        long deadline(long start, boolean automatic) {
            if (seconds > 0) return start + seconds * 1000L;
            // Untimed manual sleep lasts until tapped. Automatic cuddles finish in 30 seconds.
            return automatic ? start + 30000 : 0;
        }
    }
    final Map<String, Cat> cats = new LinkedHashMap<>();
    final Map<String, Pair> pairs = new LinkedHashMap<>();
    final Map<String, List<Pair>> groups = new LinkedHashMap<>();

    Catalog(Source source) throws JSONException, IOException {
        JSONObject manifest = new JSONObject(read(source, "manifest.json"));
        JSONArray singles = manifest.getJSONArray("cats");
        for (int i = 0; i < singles.length(); i++) {
            Cat cat = new Cat(singles.getJSONObject(i), source);
            cats.put(cat.id, cat);
        }
        JSONArray together = manifest.getJSONArray("pairs");
        for (int i = 0; i < together.length(); i++) {
            JSONObject p = together.getJSONObject(i);
            String id = p.getString("id");
            // These two resting poses predate the group field.
            String group = p.optString("group",
                    id.equals("cushion") || id.equals("bowl-reclined") ? "lounge" : id);
            Pair pair = new Pair(id, group, new Action(p.getJSONObject("action"),
                    p.getInt("height"), source), p.optInt("seconds", 0));
            pairs.put(id, pair);
            groups.computeIfAbsent(group, key -> new ArrayList<>()).add(pair);
        }
        if (!cats.containsKey("gugu") || !cats.containsKey("tuantuan") || pairs.isEmpty())
            throw new JSONException("缺少桌宠动作");
    }

    static String groupLabel(String group) {
        return switch (group) {
            case "sleep" -> "睡觉";
            case "eat" -> "吃饭";
            case "lounge" -> "瘫着";
            case "lick" -> "舔毛";
            default -> group;
        };
    }

    private static List<String> list(JSONArray data) throws JSONException {
        List<String> items = new ArrayList<>();
        for (int i = 0; i < data.length(); i++) items.add(data.getString(i));
        return items;
    }

    private static String read(Source source, String path) throws IOException {
        try (InputStreamReader input = new InputStreamReader(source.open(path), StandardCharsets.UTF_8)) {
            StringBuilder result = new StringBuilder();
            char[] buf = new char[4096];
            for (int n; (n = input.read(buf)) != -1;) result.append(buf, 0, n);
            return result.toString();
        }
    }
}
