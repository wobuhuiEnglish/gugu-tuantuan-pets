package io.github.wobuhuienglish.gugutuantuanpets;

import android.content.res.AssetManager;
import android.graphics.Bitmap;
import android.graphics.BitmapFactory;
import android.os.Handler;
import android.os.Looper;
import android.util.Log;
import android.util.LruCache;
import java.io.IOException;
import java.io.InputStream;
import java.util.HashSet;
import java.util.Set;
import java.util.concurrent.ExecutorService;
import java.util.concurrent.Executors;

/** One decoder for both windows. The cache is byte-bounded and never recycles a displayed bitmap. */
final class Frames {
    private final AssetManager assets;
    private final ExecutorService decoder = Executors.newSingleThreadExecutor();
    private final Handler ui = new Handler(Looper.getMainLooper());
    private final Set<String> loading = new HashSet<>();
    private final Runnable changed;
    private boolean closed;
    private final LruCache<String, Bitmap> cache = new LruCache<>(
            (int) Math.min(Runtime.getRuntime().maxMemory() / 12, 12 * 1024 * 1024)) {
        @Override protected int sizeOf(String key, Bitmap image) { return image.getAllocationByteCount(); }
    };

    Frames(AssetManager assets, Runnable changed) {
        this.assets = assets;
        this.changed = changed;
    }

    Bitmap get(String key) {
        Bitmap hit = cache.get(key);
        if (hit != null || closed || !loading.add(key)) return hit;
        decoder.execute(() -> {
            try (InputStream input = assets.open("cats/" + key)) {
                Bitmap bitmap = BitmapFactory.decodeStream(input);
                if (bitmap == null) throw new IOException(key);
                ui.post(() -> {
                    loading.remove(key);
                    if (closed) return;
                    cache.put(key, bitmap);
                    changed.run();
                });
            } catch (IOException e) {
                Log.e("CatPets", "无法载入 " + key, e);
                ui.post(() -> loading.remove(key));
            }
        });
        return null;
    }

    void trim() { cache.evictAll(); }

    void close() {
        closed = true;
        decoder.shutdownNow();
        trim();
    }
}
