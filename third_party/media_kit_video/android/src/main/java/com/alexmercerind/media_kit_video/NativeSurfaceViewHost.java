/**
 * This file is a part of media_kit (https://github.com/media-kit/media-kit).
 * <p>
 * PureLive addition: Android native SurfaceView underlay host for direct
 * hardware video overlay (e.g. MediaTek TV DispLink / hwRender:1) behind a
 * transparent FlutterSurfaceView.
 */
package com.alexmercerind.media_kit_video;

import android.app.Activity;
import android.graphics.Color;
import android.graphics.Rect;
import android.os.Handler;
import android.os.Looper;
import android.util.Log;
import android.view.Gravity;
import android.view.Surface;
import android.view.SurfaceHolder;
import android.view.SurfaceView;
import android.view.View;
import android.view.ViewGroup;
import android.widget.FrameLayout;

import androidx.annotation.NonNull;
import androidx.annotation.Nullable;

import com.alexmercerind.mediakitandroidhelper.MediaKitAndroidHelper;

import java.lang.ref.WeakReference;
import java.util.HashMap;
import java.util.Locale;

public class NativeSurfaceViewHost {
    private static final String TAG = "NativeSurfaceViewHost";
    private static final Handler mainHandler = new Handler(Looper.getMainLooper());
    private static final Object activeSurfaceLock = new Object();
    @Nullable
    private static Surface currentActiveSurface;

    private final HashMap<Long, SurfaceViewOutput> outputs = new HashMap<>();
    private final Object lock = new Object();

    @NonNull
    private WeakReference<Activity> activityRef = new WeakReference<>(null);
    @Nullable
    private FrameLayout backdrop;

    /** Returns the active native video Surface, if any, for display refresh-rate hints. */
    @Nullable
    public static Surface activeSurface() {
        synchronized (activeSurfaceLock) {
            final Surface surface = currentActiveSurface;
            return surface != null && surface.isValid() ? surface : null;
        }
    }

    private static void setActiveSurface(@Nullable Surface surface) {
        synchronized (activeSurfaceLock) {
            currentActiveSurface = surface;
        }
    }

    private static void clearActiveSurfaceIfMatches(@Nullable Surface surface) {
        synchronized (activeSurfaceLock) {
            if (currentActiveSurface == surface) {
                currentActiveSurface = null;
            }
        }
    }

    public void setActivity(@Nullable Activity activity) {
        // Activity callbacks and every View mutation share the main-thread owner.
        runOnMainThread(() -> {
            final SurfaceViewOutput[] snapshot;
            final FrameLayout oldBackdrop;
            synchronized (lock) {
                if (activityRef.get() == activity) {
                    return;
                }
                activityRef = new WeakReference<>(activity);
                snapshot = outputs.values().toArray(new SurfaceViewOutput[0]);
                oldBackdrop = backdrop;
                backdrop = null;
            }
            // Keep handles for reattachment, without retaining an old Activity View.
            for (SurfaceViewOutput output : snapshot) {
                output.detachViewOnly();
            }
            if (oldBackdrop != null) {
                detachBackdrop(oldBackdrop);
            }
            if (activity != null) {
                for (SurfaceViewOutput output : snapshot) {
                    attachOutput(activity, output);
                }
            }
        });
    }

    public boolean hasActivity() {
        final Activity activity = activityRef.get();
        return activity != null && !activity.isFinishing() && !activity.isDestroyed();
    }

    public boolean create(long handle, TextureUpdateCallback callback) {
        final Activity activity = activityRef.get();
        if (activity == null || activity.isFinishing() || activity.isDestroyed()) {
            Log.w(TAG, "Cannot create SurfaceView output without an active Activity; falling back.");
            return false;
        }
        final SurfaceViewOutput output;
        synchronized (lock) {
            if (outputs.containsKey(handle)) {
                return true;
            }
            Log.i(TAG, String.format(Locale.ENGLISH, "Android video output rendering path: SurfaceView (handle=%d)", handle));
            output = new SurfaceViewOutput(this, handle, callback);
            outputs.put(handle, output);
        }
        // Always post asynchronously outside locks so VideoOutputManager.Create
        // resolves on Dart's MethodChannel before SurfaceHolder callbacks can
        // emit VideoOutput.Resize.
        mainHandler.post(() -> attachOutput(activity, output));
        return true;
    }

    public boolean hasOutput(long handle) {
        synchronized (lock) {
            return outputs.containsKey(handle);
        }
    }

    public void setSurfaceViewport(long handle, int left, int top, int width, int height) {
        setSurfaceViewport(handle, left, top, width, height, true, false);
    }

    public void setSurfaceViewport(
            long handle, int left, int top, int width, int height,
            boolean visible, boolean mirrored
    ) {
        final SurfaceViewOutput output;
        synchronized (lock) {
            output = outputs.get(handle);
        }
        if (output == null) {
            return;
        }
        runOnMainThread(() -> {
            if (ownsOutput(output)) {
                output.setViewport(left, top, width, height, visible, mirrored);
            }
        });
    }

    private boolean ownsOutput(@NonNull SurfaceViewOutput output) {
        synchronized (lock) {
            return outputs.get(output.handle) == output;
        }
    }

    private boolean mayPublishDetach(@NonNull SurfaceViewOutput output) {
        synchronized (lock) {
            final SurfaceViewOutput current = outputs.get(output.handle);
            return current == null || current == output;
        }
    }

    public boolean dispose(long handle) {
        final SurfaceViewOutput output;
        synchronized (lock) {
            output = outputs.remove(handle);
        }
        if (output == null) {
            return false;
        }
        runOnMainThread(() -> {
            output.dispose();
            updateBackdropVisibility();
        });
        return true;
    }

    public void disposeAll() {
        final SurfaceViewOutput[] snapshot;
        synchronized (lock) {
            snapshot = outputs.values().toArray(new SurfaceViewOutput[0]);
            outputs.clear();
        }
        runOnMainThread(() -> {
            for (SurfaceViewOutput output : snapshot) {
                try {
                    output.dispose();
                } catch (Throwable error) {
                    Log.e(TAG, "Unable to release SurfaceView output", error);
                }
            }
            final FrameLayout currentBackdrop;
            synchronized (lock) {
                currentBackdrop = backdrop;
                backdrop = null;
            }
            if (currentBackdrop != null) {
                detachBackdrop(currentBackdrop);
            }
            setActiveSurface(null);
        });
    }

    private void attachOutput(@NonNull Activity activity, @NonNull SurfaceViewOutput output) {
        if (!ownsOutput(output) || activityRef.get() != activity
                || output.isDisposed() || activity.isFinishing() || activity.isDestroyed()) {
            return;
        }
        final FrameLayout container = ensureBackdrop(activity);
        if (container == null) {
            return;
        }
        container.setVisibility(View.VISIBLE);
        output.attachTo(activity, container);
    }

    @Nullable
    private FrameLayout ensureBackdrop(@NonNull Activity activity) {
        synchronized (lock) {
            if (backdrop != null && backdrop.getParent() != null) {
                return backdrop;
            }
        }
        final ViewGroup content = activity.findViewById(android.R.id.content);
        if (content == null) {
            Log.e(TAG, "Activity content ViewGroup not found");
            return null;
        }
        final FrameLayout container = new FrameLayout(activity);
        container.setBackgroundColor(Color.BLACK);
        container.setClipChildren(true);
        container.setClipToPadding(true);
        container.setFocusable(false);
        container.setFocusableInTouchMode(false);
        container.setImportantForAccessibility(View.IMPORTANT_FOR_ACCESSIBILITY_NO_HIDE_DESCENDANTS);
        final FrameLayout.LayoutParams params = new FrameLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT,
                ViewGroup.LayoutParams.MATCH_PARENT
        );
        // Place strictly at index 0 behind FlutterView so transparent FlutterSurfaceView renders on top.
        content.addView(container, 0, params);
        synchronized (lock) {
            backdrop = container;
        }
        return container;
    }

    private void updateBackdropVisibility() {
        final boolean empty;
        final FrameLayout container;
        synchronized (lock) {
            empty = outputs.isEmpty();
            container = backdrop;
        }
        if (container != null) {
            container.setVisibility(empty ? View.GONE : View.VISIBLE);
        }
        if (empty) {
            setActiveSurface(null);
        }
    }

    private static void detachBackdrop(@NonNull FrameLayout container) {
        try {
            container.removeAllViews();
            if (container.getParent() instanceof ViewGroup) {
                ((ViewGroup) container.getParent()).removeView(container);
            }
        } catch (Throwable error) {
            Log.w(TAG, "Unable to detach video backdrop", error);
        }
    }

    private static void runOnMainThread(@NonNull Runnable action) {
        if (Looper.myLooper() == Looper.getMainLooper()) {
            action.run();
        } else {
            mainHandler.post(action);
        }
    }

    private static long newGlobalObjectRef(Object object) {
        Log.i(TAG, String.format(Locale.ENGLISH, "newGlobalRef: object = %s", object));
        try {
            return MediaKitAndroidHelper.newGlobalObjectRef(object);
        } catch (Throwable error) {
            Log.e(TAG, "newGlobalRef", error);
            return 0;
        }
    }

    private static void deleteGlobalObjectRef(long ref) {
        Log.i(TAG, String.format(Locale.ENGLISH, "deleteGlobalObjectRef: ref = %d", ref));
        try {
            MediaKitAndroidHelper.deleteGlobalObjectRef(ref);
        } catch (Throwable error) {
            Log.e(TAG, "deleteGlobalObjectRef", error);
        }
    }

    private static final class SurfaceViewOutput implements SurfaceHolder.Callback {
        private final NativeSurfaceViewHost owner;
        private final long handle;
        private final TextureUpdateCallback callback;

        private boolean disposed = false;
        @Nullable
        private SurfaceView surfaceView;
        @Nullable
        private Surface referencedSurface;
        private long wid = 0;
        private int lastWidth = 1;
        private int lastHeight = 1;

        private boolean visible = true;
        private boolean hasViewport = false;
        private int viewportLeft = 0;
        private int viewportTop = 0;
        private int viewportWidth = ViewGroup.LayoutParams.MATCH_PARENT;
        private int viewportHeight = ViewGroup.LayoutParams.MATCH_PARENT;

        SurfaceViewOutput(NativeSurfaceViewHost owner, long handle, TextureUpdateCallback callback) {
            this.owner = owner;
            this.handle = handle;
            this.callback = callback;
        }

        boolean isDisposed() {
            return disposed;
        }

        void attachTo(@NonNull Activity activity, @NonNull FrameLayout container) {
            if (disposed || surfaceView != null) {
                return;
            }
            final SurfaceView view = new SurfaceView(activity);
            view.setZOrderOnTop(false);
            view.setZOrderMediaOverlay(false);
            view.setFocusable(false);
            view.setFocusableInTouchMode(false);
            view.setImportantForAccessibility(View.IMPORTANT_FOR_ACCESSIBILITY_NO);
            // Do not call SurfaceView.setScaleX(-1f): Android hardware punch-hole
            // SurfaceView layers do not flip MediaCodec video pixels reliably and
            // can misalign/clip on TV SoCs. Runtime mirroring falls back to the
            // Flutter SurfaceProducer path at the session layer.
            view.setVisibility(visible ? View.VISIBLE : View.INVISIBLE);
            view.getHolder().addCallback(this);
            surfaceView = view;
            container.addView(view, buildLayoutParams());
        }

        void setViewport(int left, int top, int width, int height, boolean visible, boolean mirrored) {
            if (disposed) {
                return;
            }
            if (!visible) {
                // Preserve the last valid viewport geometry while hidden so returning
                // to the route restores directly without 1x1 surface churn.
                if (!this.visible) {
                    return;
                }
                this.visible = false;
                final SurfaceView view = surfaceView;
                if (view != null) {
                    view.setVisibility(View.INVISIBLE);
                }
                return;
            }
            final int clampedWidth = Math.max(1, width);
            final int clampedHeight = Math.max(1, height);
            if (hasViewport
                    && viewportLeft == left
                    && viewportTop == top
                    && viewportWidth == clampedWidth
                    && viewportHeight == clampedHeight
                    && this.visible) {
                return;
            }
            this.visible = true;
            hasViewport = true;
            viewportLeft = left;
            viewportTop = top;
            viewportWidth = clampedWidth;
            viewportHeight = clampedHeight;
            final SurfaceView view = surfaceView;
            if (view != null) {
                view.setLayoutParams(buildLayoutParams());
                view.setVisibility(View.VISIBLE);
            }
        }

        @NonNull
        private FrameLayout.LayoutParams buildLayoutParams() {
            final FrameLayout.LayoutParams params = new FrameLayout.LayoutParams(viewportWidth, viewportHeight);
            if (hasViewport) {
                params.gravity = Gravity.TOP | Gravity.START;
                params.leftMargin = viewportLeft;
                params.topMargin = viewportTop;
            } else {
                params.gravity = Gravity.CENTER;
            }
            return params;
        }

        private boolean ownsHolder(@NonNull SurfaceHolder holder) {
            final SurfaceView view = surfaceView;
            return !disposed && owner.ownsOutput(this) && view != null && view.getHolder() == holder;
        }

        @Override
        public void surfaceCreated(@NonNull SurfaceHolder holder) {
            if (!ownsHolder(holder)) {
                return;
            }
            final Rect frame = holder.getSurfaceFrame();
            final int width = frame != null && frame.width() > 0 ? frame.width() : Math.max(1, lastWidth);
            final int height = frame != null && frame.height() > 0 ? frame.height() : Math.max(1, lastHeight);
            Log.i(TAG, String.format(Locale.ENGLISH, "surfaceCreated: handle=%d size=%dx%d", handle, width, height));
            publishSurface(holder.getSurface(), width, height);
        }

        @Override
        public void surfaceChanged(@NonNull SurfaceHolder holder, int format, int width, int height) {
            if (!ownsHolder(holder)) {
                return;
            }
            final int safeWidth = Math.max(1, width);
            final int safeHeight = Math.max(1, height);
            Log.i(TAG, String.format(Locale.ENGLISH, "surfaceChanged: handle=%d size=%dx%d", handle, safeWidth, safeHeight));
            publishSurface(holder.getSurface(), safeWidth, safeHeight);
        }

        @Override
        public void surfaceDestroyed(@NonNull SurfaceHolder holder) {
            if (!ownsHolder(holder)) {
                return;
            }
            Log.i(TAG, String.format(Locale.ENGLISH, "surfaceDestroyed: handle=%d", handle));
            detachSurfaceReference();
        }

        private void publishSurface(@Nullable Surface surface, int width, int height) {
            if (disposed || !owner.ownsOutput(this)) {
                return;
            }
            lastWidth = Math.max(1, width);
            lastHeight = Math.max(1, height);
            if (surface == null || !surface.isValid()) {
                detachSurfaceReference();
                return;
            }
            if (wid == 0 || surface != referencedSurface) {
                detachSurfaceReference();
                referencedSurface = surface;
                wid = newGlobalObjectRef(surface);
            }
            setActiveSurface(surface);
            try {
                callback.onTextureUpdate(0, wid, lastWidth, lastHeight);
            } catch (Throwable error) {
                Log.e(TAG, "publishSurface callback failed", error);
            }
        }

        private void detachSurfaceReference() {
            final Surface previous = referencedSurface;
            referencedSurface = null;
            clearActiveSurfaceIfMatches(previous);
            if (wid != 0) {
                try {
                    if (owner.mayPublishDetach(this)) {
                        callback.onTextureUpdate(0, 0, lastWidth, lastHeight);
                    }
                } catch (Throwable error) {
                    Log.w(TAG, "Unable to notify detached SurfaceView", error);
                }
                final long widReference = wid;
                wid = 0;
                mainHandler.postDelayed(() -> deleteGlobalObjectRef(widReference), 5000);
            }
        }

        void detachViewOnly() {
            detachSurfaceReference();
            final SurfaceView view = surfaceView;
            surfaceView = null;
            if (view != null) {
                try {
                    view.getHolder().removeCallback(this);
                } catch (Throwable error) {
                    Log.w(TAG, "Unable to remove SurfaceHolder callback", error);
                }
                try {
                    if (view.getParent() instanceof ViewGroup) {
                        ((ViewGroup) view.getParent()).removeView(view);
                    }
                } catch (Throwable error) {
                    Log.w(TAG, "Unable to remove SurfaceView from parent", error);
                }
            }
        }

        void dispose() {
            if (disposed) {
                return;
            }
            disposed = true;
            detachViewOnly();
        }
    }
}
