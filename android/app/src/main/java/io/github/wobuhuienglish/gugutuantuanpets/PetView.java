package io.github.wobuhuienglish.gugutuantuanpets;

import android.content.Context;
import android.graphics.Bitmap;
import android.graphics.Canvas;
import android.graphics.Paint;
import android.graphics.Rect;
import android.graphics.Region;
import android.os.Build;
import android.view.View;

final class PetView extends View {
    private final Paint paint = new Paint(Paint.ANTI_ALIAS_FLAG | Paint.FILTER_BITMAP_FLAG);
    private final Rect dest = new Rect();
    private Bitmap bitmap;
    private boolean mirror, maskDirty;

    PetView(Context context) {
        super(context);
        setClickable(true);
    }

    @Override public boolean performClick() { return super.performClick(); }

    void picture(Bitmap image, Motion.Box box, int fullWidth, boolean flip) {
        if (bitmap == image && mirror == flip && dest.left == box.drawX()
                && dest.width() == fullWidth && dest.height() == box.height()) return;
        dest.set(box.drawX(), 0, box.drawX() + fullWidth, box.height());
        bitmap = image;
        mirror = flip;
        maskDirty = true;
        invalidate();
    }

    @Override protected void onDraw(Canvas canvas) {
        if (bitmap == null) return;
        if (mirror) canvas.scale(-1, 1, dest.exactCenterX(), 0);
        canvas.drawBitmap(bitmap, null, dest, paint);
        if (maskDirty && Build.VERSION.SDK_INT >= 33 && getRootSurfaceControl() != null) {
            // Restrict touch to the silhouette, including gaps between the legs and under the tail.
            getRootSurfaceControl().setTouchableRegion(touchMask());
            maskDirty = false;
        }
    }

    @Override protected void onAttachedToWindow() {
        super.onAttachedToWindow();
        maskDirty = true;
    }

    @Override protected void onSizeChanged(int w, int h, int oldw, int oldh) { maskDirty = true; }

    private Region touchMask() {
        Region region = new Region();
        int sw = bitmap.getWidth(), sh = bitmap.getHeight();
        int[] row = new int[sw];
        for (int y = 0; y < getHeight(); y++) {
            bitmap.getPixels(row, 0, sw, 0, Math.min(sh - 1, y * sh / dest.height()), sw, 1);
            int start = -1;
            for (int x = 0; x <= getWidth(); x++) {
                int u = (x - dest.left) * sw / dest.width();
                boolean solid = x < getWidth() && u >= 0 && u < sw
                        && (row[mirror ? sw - 1 - u : u] >>> 24) >= 24;
                if (solid && start < 0) start = x;
                if (!solid && start >= 0) {
                    region.op(start, y, x, y + 1, Region.Op.UNION);
                    start = -1;
                }
            }
        }
        return region;
    }
}
