package com.alexmercerind.mediakitandroidhelper;

import android.content.Context;
import android.content.Intent;
import android.content.pm.PackageManager;
import android.net.Uri;
import android.os.ParcelFileDescriptor;
import android.os.Process;
import androidx.annotation.Keep;
import java.io.IOException;

/**
 * JNI names and static surface callbacks are part of the Android ABI used
 * by libmediakitandroidhelper and media_kit_video's VideoOutput. Loading is
 * initiated only by an explicit compatibility playback request.
 */
@Keep
public final class MediaKitAndroidHelper {
    private MediaKitAndroidHelper() {}
    private static volatile Context attached;

    public static synchronized void prepare(Context context) {
        if (attached != null) return;
        Context app = context.getApplicationContext();
        System.loadLibrary("mpv");
        System.loadLibrary("mediakitandroidhelper");
        setApplicationContextNative(app);
        attached = app;
    }

    private static native void setApplicationContextNative(Context context);
    public static native long newGlobalObjectRef(Object surface);
    public static native void deleteGlobalObjectRef(long reference);

    // The native content provider calls this method by name. Never interpret
    // an arbitrary string as a local path or request additional access here.
    public static int openFileDescriptorJava(String raw) {
        Context context = attached;
        if (context == null || raw == null || raw.length() > 16384) return -1;
        try {
            Uri document = Uri.parse(raw);
            if (!"content".equals(document.getScheme()) || document.getAuthority() == null ||
                context.checkUriPermission(document, Process.myPid(), Process.myUid(),
                    Intent.FLAG_GRANT_READ_URI_PERMISSION) != PackageManager.PERMISSION_GRANTED) return -1;
            try (ParcelFileDescriptor fd = context.getContentResolver().openFileDescriptor(document, "r")) {
                return fd == null ? -1 : fd.detachFd();
            }
        } catch (RuntimeException | IOException ignored) {
            return -1;
        }
    }
}
