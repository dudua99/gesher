/* Copyright (C) 2026 The Gesher Authors. SPDX-License-Identifier: Apache-2.0 */
package com.gesher.server;

import android.content.Intent;
import android.net.Uri;
import android.os.Parcelable;
import java.io.File;
import java.io.IOException;
import java.io.InputStream;
import java.util.ArrayList;
import java.util.Collections;
import java.util.List;
import java.util.function.BooleanSupplier;

/**
 * Windows' Share UI as a system choice of an ACTION_CHOOSER whose target is
 * ACTION_SEND or ACTION_SEND_MULTIPLE (docs/windows-share.md).
 *
 * <p>It is not an Android component. Like the chooser's copy action or the system
 * picker, choosing it launches no activity, sends no chosen-component callback
 * (IntentResolver's ChooserActivity.maybeSendShareResult reports only a resolved
 * component) and ends the chooser, whose result recipient then receives
 * RESULT_CANCELED as when ChooserActivity finishes without forwarding a target.
 * ACTION_SEND itself has no result.
 *
 * <p>Windows receives exactly the application's content: EXTRA_SUBJECT (or the
 * share's title) as the DataPackage title, EXTRA_TEXT as text, EXTRA_HTML_TEXT as
 * HTML and each EXTRA_STREAM as a read-only file copy. A stream is read only when
 * the sender could grant it to a recipient that has no access of its own, the
 * check Android applies when the chooser forwards the stream to a chosen app. A
 * payload Windows cannot represent faithfully (a non-content stream, several
 * texts) gets no Windows Share choice rather than a reduced or altered share.
 */
final class WindowsShare {
    static final String LABEL = "Windows Share";
    private static final int TITLE_CHARS = 1024;

    /** The share content of a SEND target, as the sender supplied it. */
    static final class Payload {
        final CharSequence subject, title;
        final String text, html, type;
        final List<Uri> streams;
        Payload(CharSequence subject, CharSequence title, String text, String html, String type,
                List<Uri> streams) {
            this.subject = subject; this.title = title; this.text = text; this.html = html;
            this.type = type; this.streams = Collections.unmodifiableList(streams);
        }
    }

    /** A sender's streams, read only after its delegation was checked. */
    interface Streams {
        InputStream open(Uri uri) throws IOException;
        /** OpenableColumns.DISPLAY_NAME, or null. */
        String displayName(Uri uri);
        /** The provider's MIME type, or null. */
        String type(Uri uri);
    }

    interface Backend {
        boolean available();
        /**
         * Shows Windows' Share UI for this content from the window of {@code ownerPid}.
         * Returns once the UI is showing; throws when it cannot be shown (or
         * {@code active} turned false first), after releasing its native state.
         */
        Session show(String title, String text, String html, List<File> files, int ownerPid,
                BooleanSupplier active) throws IOException;
    }

    interface Session {
        /** Blocks until Windows has released the shared package; called once. */
        void awaitEnd();
    }

    private WindowsShare() {}

    /** The payload of an implicit SEND/SEND_MULTIPLE target, or null when not offered. */
    static Payload payload(Intent target) {
        if (target == null || target.getComponent() != null || target.getPackage() != null
                || target.getSelector() != null) return null;
        String action = target.getAction();
        boolean multiple = Intent.ACTION_SEND_MULTIPLE.equals(action);
        if (!multiple && !Intent.ACTION_SEND.equals(action)) return null;
        try {
            String text = single(target.getExtra(Intent.EXTRA_TEXT));
            String html = single(target.getExtra(Intent.EXTRA_HTML_TEXT));
            if (text == INVALID || html == INVALID) return null;
            Object subject = target.getExtra(Intent.EXTRA_SUBJECT);
            Object title = target.getExtra(Intent.EXTRA_TITLE);
            if (subject != null && !(subject instanceof CharSequence)) return null;
            if (title != null && !(title instanceof CharSequence)) return null;
            List<Uri> streams = new ArrayList<>();
            Object raw = target.getExtra(Intent.EXTRA_STREAM);
            if (raw != null) {
                if (!multiple) {
                    if (!(raw instanceof Uri)) return null;
                    streams.add((Uri) raw);
                } else {
                    if (!(raw instanceof ArrayList<?>)) return null;
                    for (Object item : (ArrayList<?>) raw) {
                        if (!(item instanceof Uri)) return null;
                        streams.add((Uri) item);
                    }
                }
            }
            if (streams.size() > WindowsShareFiles.MAX_FILES) return null;
            for (Uri uri : streams) {
                // file:// and other schemes expose paths the sender alone may read;
                // only provider URIs carry Android's delegable access.
                if (!"content".equals(uri.getScheme()) || uri.getAuthority() == null) return null;
            }
            if (text == null && html == null && streams.isEmpty()) return null;
            return new Payload((CharSequence) subject, (CharSequence) title, text, html,
                    target.getType(), streams);
        } catch (RuntimeException unreadable) {
            return null;  // e.g. a Parcelable the server cannot unparcel
        }
    }

    private static final String INVALID = new String("invalid");

    /** A CharSequence extra, or a one-element list of one (SEND_MULTIPLE). */
    private static String single(Object value) {
        if (value == null) return null;
        if (value instanceof CharSequence) return value.toString();
        if (value instanceof ArrayList<?>) {
            ArrayList<?> list = (ArrayList<?>) value;
            if (list.isEmpty()) return null;
            // Windows has one text per share; joining several would alter the content.
            if (list.size() == 1 && list.get(0) instanceof CharSequence) return list.get(0).toString();
        }
        return INVALID;
    }

    /**
     * Windows requires a title. EXTRA_SUBJECT is the message subject Windows targets
     * (mail) use it for; otherwise the target's or chooser's EXTRA_TITLE, then the
     * sender's label.
     */
    static String title(Payload payload, Intent chooser, String senderLabel) {
        CharSequence chosen = payload.subject;
        if (empty(chosen)) chosen = payload.title;
        if (empty(chosen) && chooser != null) chosen = chooser.getCharSequenceExtra(Intent.EXTRA_TITLE);
        if (empty(chosen)) chosen = senderLabel;
        String value = empty(chosen) ? "Shared content" : chosen.toString();
        value = value.replace('\0', ' ').replace('\r', ' ').replace('\n', ' ').trim();
        if (value.isEmpty()) value = "Shared content";
        return value.substring(0, Math.min(TITLE_CHARS, value.length()));
    }

    private static boolean empty(CharSequence value) {
        return value == null || value.toString().trim().isEmpty();
    }

    // --- The Windows backend (compat/devices/share_jni.cc) ---------------------------

    private static final int PREPARING = 0, SHOWING = 1;

    static final Backend WINDOWS = new Backend() {
        @Override public boolean available() {
            try { return nativeAvailable(); }
            catch (LinkageError unavailable) { return false; }
        }

        @Override public Session show(String title, String text, String html, List<File> files,
                int ownerPid, BooleanSupplier active) throws IOException {
            String[] paths = new String[files.size()];
            for (int i = 0; i < paths.length; ++i) paths[i] = Zygote.windowsPath(files.get(i).getAbsolutePath());
            final long handle;
            try { handle = nativeStart(title, text, html, paths, ownerPid); }
            catch (LinkageError unavailable) { throw new IOException("Windows Share is unavailable"); }
            if (handle == 0) throw new IOException("Windows Share could not start");
            int[] error = new int[1];
            int state = PREPARING;
            boolean canceled = false;
            while (state == PREPARING) {
                state = nativeAwait(handle, PREPARING, 100, error);
                if (state == PREPARING && !canceled && !active.getAsBoolean()) {
                    nativeCancel(handle);
                    canceled = true;
                }
            }
            if (state != SHOWING) {
                nativeRelease(handle);
                throw new IOException(String.format("Windows Share failed: HRESULT 0x%08x", error[0]));
            }
            return () -> {
                int now = SHOWING;
                while (now == SHOWING) now = nativeAwait(handle, SHOWING, 60_000, error);
                nativeRelease(handle);
            };
        }
    };

    private static native boolean nativeAvailable();
    private static native long nativeStart(String title, String text, String html, String[] paths,
            int ownerPid);
    private static native int nativeAwait(long session, int seen, int timeoutMs, int[] error);
    private static native void nativeCancel(long session);
    private static native void nativeRelease(long session);
}
