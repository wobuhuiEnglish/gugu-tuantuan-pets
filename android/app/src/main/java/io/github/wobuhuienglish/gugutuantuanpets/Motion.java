package io.github.wobuhuienglish.gugutuantuanpets;

/** All coordinates refer to the horizontal centre and the foot line, in device pixels. */
final class Motion {
    record Area(int left, int top, int right, int bottom) {
        int width() { return right - left; }
        int height() { return bottom - top; }

        float center(float x, int w) {
            return clamp(x, left + w / 2f, right - w / 2f);
        }

        float feet(float y, int h) {
            return clamp(y, top + h, bottom);
        }

        int edge(float x, int w, float tolerance) {
            if (x - w / 2f <= left + tolerance) return -1;
            if (x + w / 2f >= right - tolerance) return 1;
            return 0;
        }

        // Only the visible part has a window. No negative WindowManager coordinates.
        Box place(float x, float y, int w, int h, float dock) {
            int clipped = Math.round(Math.abs(dock) * w / 2f);
            int start = Math.round(center(x, w) - w / 2f);
            if (dock < 0) start = left;
            if (dock > 0) start = right - w + clipped;
            return new Box(start, Math.round(feet(y, h)) - h, w - clipped, h,
                    dock < 0 ? -clipped : 0);
        }
    }

    record Box(int left, int top, int width, int height, int drawX) {}

    // The system combines obscuring opacity as 1 - (1 - a) * (1 - b).
    static float allowedOpacity(float limit, boolean overlap) {
        if (limit >= 1) return 1;
        return Math.max(0, (overlap ? 1 - (float)Math.sqrt(1 - limit) : limit) - 0.0001f);
    }

    static float clamp(float value, float min, float max) {
        return Math.min(Math.max(min, value), max);
    }

    static final class Fall {
        private final float start, floor, gravity, impact, rebound;
        Fall(float y, float floor, float density) {
            start = Math.min(y, floor);
            this.floor = floor;
            gravity = 2600 * density;
            impact = (float) Math.sqrt(2 * (floor - start) / gravity);
            rebound = Math.min(impact * .20f, .095f);
        }
        boolean touched(float seconds) { return seconds >= impact; }
        boolean done(float seconds) { return seconds >= impact + 2 * rebound; }
        float y(float seconds) {
            if (done(seconds)) return floor;
            if (!touched(seconds)) return Math.min(floor, start + gravity * seconds * seconds / 2);
            float t = seconds - impact;
            return floor - gravity * t * (rebound - t / 2);
        }
    }
}
