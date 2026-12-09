/**
 * This file is a part of media_kit (https://github.com/media-kit/media-kit).
 * <p>
 * Copyright © 2021 & onwards, Hitesh Kumar Saini <saini123hitesh@gmail.com>.
 * All rights reserved.
 * Use of this source code is governed by MIT license that can be found in the LICENSE file.
 */
package com.alexmercerind.media_kit_video;

import android.app.Activity;
import android.util.Log;

import androidx.annotation.Nullable;

import java.util.HashMap;
import java.util.Locale;
import java.util.Objects;

import io.flutter.view.TextureRegistry;

public class VideoOutputManager {
    private static final String TAG = "VideoOutputManager";

    private final HashMap<Long, VideoOutput> videoOutputs = new HashMap<>();
    private final NativeSurfaceViewHost surfaceViewHost = new NativeSurfaceViewHost();
    private final TextureRegistry textureRegistryReference;
    private final Object lock = new Object();
    private boolean disposed = false;

    VideoOutputManager(TextureRegistry textureRegistryReference) {
        this.textureRegistryReference = textureRegistryReference;
    }

    public void setActivity(@Nullable Activity activity) {
        surfaceViewHost.setActivity(activity);
    }

    public boolean create(
            long handle,
            boolean enableSurfaceProducer,
            boolean useSurfaceView,
            TextureUpdateCallback textureUpdateCallback
    ) {
        final boolean trySurfaceView;
        synchronized (lock) {
            if (disposed) return false;
            Log.i(TAG, String.format(
                    Locale.ENGLISH,
                    "com.alexmercerind.media_kit_video.VideoOutputManager.create: %d (surfaceView=%s)",
                    handle,
                    useSurfaceView
            ));
            trySurfaceView = useSurfaceView;
        }
        // Create SurfaceView outside VideoOutputManager.lock so View attachment
        // and NativeSurfaceViewHost locks never nest inside VideoOutputManager.
        if (trySurfaceView && surfaceViewHost.create(handle, textureUpdateCallback)) {
            final boolean alreadyDisposed;
            synchronized (lock) {
                alreadyDisposed = disposed;
            }
            if (alreadyDisposed) {
                surfaceViewHost.dispose(handle);
                return false;
            }
            return true;
        }
        synchronized (lock) {
            if (disposed) return false;
            if (!videoOutputs.containsKey(handle)) {
                final VideoOutput videoOutput = new VideoOutput(textureRegistryReference, enableSurfaceProducer, textureUpdateCallback);
                videoOutputs.put(handle, videoOutput);
            }
            return false;
        }
    }

    public void dispose(long handle) {
        Log.i(TAG, String.format(Locale.ENGLISH, "com.alexmercerind.media_kit_video.VideoOutputManager.dispose: %d", handle));
        if (surfaceViewHost.dispose(handle)) {
            return;
        }
        synchronized (lock) {
            if (videoOutputs.containsKey(handle)) {
                Objects.requireNonNull(videoOutputs.get(handle)).dispose();
                videoOutputs.remove(handle);
            }
        }
    }

    /** Releases all textures and native SurfaceViews before Flutter detaches its JNI. */
    public void disposeAll() {
        final VideoOutput[] snapshot;
        synchronized (lock) {
            if (disposed) return;
            disposed = true;
            Log.i(TAG, "VideoOutputManager.disposeAll: " + videoOutputs.size());
            snapshot = videoOutputs.values().toArray(new VideoOutput[0]);
            videoOutputs.clear();
        }
        surfaceViewHost.disposeAll();
        for (VideoOutput output : snapshot) {
            try {
                output.dispose();
            } catch (Throwable error) {
                Log.e(TAG, "Unable to release detached video output", error);
            }
        }
    }

    public void setSurfaceSize(long handle, int width, int height) {
        if (surfaceViewHost.hasOutput(handle)) {
            return;
        }
        synchronized (lock) {
            Log.i(TAG, String.format(Locale.ENGLISH, "com.alexmercerind.media_kit_video.VideoOutputManager.setSurfaceSize: %d %d %d", handle, width, height));
            if (videoOutputs.containsKey(handle)) {
                Objects.requireNonNull(videoOutputs.get(handle)).setSurfaceSize(width, height);
            }
        }
    }

    public void setSurfaceViewport(long handle, int left, int top, int width, int height) {
        setSurfaceViewport(handle, left, top, width, height, true, false);
    }

    public void setSurfaceViewport(
            long handle, int left, int top, int width, int height,
            boolean visible, boolean mirrored
    ) {
        surfaceViewHost.setSurfaceViewport(handle, left, top, width, height, visible, mirrored);
    }
}
