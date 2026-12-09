/**
 * This file is a part of media_kit (https://github.com/media-kit/media-kit).
 * <p>
 * Copyright © 2021 & onwards, Hitesh Kumar Saini <saini123hitesh@gmail.com>.
 * All rights reserved.
 * Use of this source code is governed by MIT license that can be found in the LICENSE file.
 */
package com.alexmercerind.media_kit_video;

import android.app.Activity;

import androidx.annotation.NonNull;
import androidx.annotation.Nullable;

import java.util.HashMap;

import io.flutter.embedding.engine.plugins.FlutterPlugin;
import io.flutter.embedding.engine.plugins.activity.ActivityAware;
import io.flutter.embedding.engine.plugins.activity.ActivityPluginBinding;
import io.flutter.plugin.common.MethodCall;
import io.flutter.plugin.common.MethodChannel;
import io.flutter.plugin.common.MethodChannel.MethodCallHandler;
import io.flutter.plugin.common.MethodChannel.Result;

/**
 * MediaKitVideoPlugin
 */
public class MediaKitVideoPlugin implements FlutterPlugin, MethodCallHandler, ActivityAware {
    private MethodChannel channel;
    private VideoOutputManager videoOutputManager;
    @Nullable
    private Activity attachedActivity;

    @Override
    public void onAttachedToEngine(@NonNull FlutterPluginBinding flutterPluginBinding) {
        channel = new MethodChannel(flutterPluginBinding.getBinaryMessenger(), "com.alexmercerind/media_kit_video");
        channel.setMethodCallHandler(this);

        videoOutputManager = new VideoOutputManager(flutterPluginBinding.getTextureRegistry());
        videoOutputManager.setActivity(attachedActivity);
    }

    @Override
    public void onMethodCall(@NonNull MethodCall call, @NonNull Result result) {
        if (videoOutputManager == null) {
            result.error("unavailable", "Video output is detached from its engine.", null);
            return;
        }
        switch (call.method) {
            case "VideoOutputManager.Create": {
                final long handle = Long.parseLong(call.argument("handle"));
                final Boolean enableSurfaceProducer = call.argument("enableSurfaceProducer");
                final Boolean useSurfaceView = call.argument("useSurfaceView");
                final boolean surfaceViewCreated = videoOutputManager.create(
                        handle,
                        enableSurfaceProducer == null || enableSurfaceProducer,
                        Boolean.TRUE.equals(useSurfaceView),
                        (id, wid, width, height) -> {
                            final MethodChannel attachedChannel = channel;
                            if (attachedChannel == null) return;
                            attachedChannel.invokeMethod("VideoOutput.Resize", new HashMap<String, Object>() {{
                                put("handle", handle);
                                put("id", id);
                                put("wid", wid);
                                put("rect", new HashMap<String, Object>() {{
                                    put("left", 0);
                                    put("top", 0);
                                    put("width", width);
                                    put("height", height);
                                }});
                            }});
                        }
                );
                result.success(surfaceViewCreated);
                break;
            }
            case "VideoOutputManager.SetSurfaceSize": {
                final long handle = Long.parseLong(call.argument("handle"));
                final int width = Integer.parseInt(call.argument("width"));
                final int height = Integer.parseInt(call.argument("height"));
                videoOutputManager.setSurfaceSize(handle, width, height);
                result.success(null);
                break;
            }
            case "VideoOutputManager.SetSurfaceViewport": {
                final long handle = Long.parseLong(call.argument("handle"));
                final int left = Integer.parseInt(call.argument("left"));
                final int top = Integer.parseInt(call.argument("top"));
                final int width = Integer.parseInt(call.argument("width"));
                final int height = Integer.parseInt(call.argument("height"));
                final Boolean visible = call.argument("visible");
                final Boolean mirrored = call.argument("mirrored");
                videoOutputManager.setSurfaceViewport(
                        handle, left, top, width, height,
                        visible == null || visible, Boolean.TRUE.equals(mirrored)
                );
                result.success(null);
                break;
            }
            case "VideoOutputManager.Dispose": {
                final long handle = Long.parseLong(call.argument("handle"));
                videoOutputManager.dispose(handle);
                result.success(null);
                break;
            }
            case "Utils.IsEmulator": {
                result.success(Utils.isEmulator());
                break;
            }
            default: {
                result.notImplemented();
                break;
            }
        }
    }

    @Override
    public void onAttachedToActivity(@NonNull ActivityPluginBinding binding) {
        attachedActivity = binding.getActivity();
        if (videoOutputManager != null) {
            videoOutputManager.setActivity(attachedActivity);
        }
    }

    @Override
    public void onDetachedFromActivityForConfigChanges() {
        attachedActivity = null;
        if (videoOutputManager != null) {
            videoOutputManager.setActivity(null);
        }
    }

    @Override
    public void onReattachedToActivityForConfigChanges(@NonNull ActivityPluginBinding binding) {
        attachedActivity = binding.getActivity();
        if (videoOutputManager != null) {
            videoOutputManager.setActivity(attachedActivity);
        }
    }

    @Override
    public void onDetachedFromActivity() {
        attachedActivity = null;
        if (videoOutputManager != null) {
            videoOutputManager.setActivity(null);
        }
    }

    @Override
    public void onDetachedFromEngine(@NonNull FlutterPluginBinding binding) {
        final MethodChannel oldChannel = channel;
        channel = null;
        if (oldChannel != null) oldChannel.setMethodCallHandler(null);
        final VideoOutputManager outputs = videoOutputManager;
        videoOutputManager = null;
        // FlutterEngine.destroy detaches plugins before destroying FlutterJNI.
        // Release every remaining SurfaceProducer and SurfaceView while JNI is still attached.
        if (outputs != null) outputs.disposeAll();
    }
}
