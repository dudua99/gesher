/* Copyright (C) 2026 The Gesher Authors. SPDX-License-Identifier: Apache-2.0 */
package com.gesher.server;

import com.gesher.app.locale.UiMessages;
import java.util.Arrays;
import java.util.List;

/**
 * Opens the production intent chooser dialog (compat/credentials/account_chooser.inc)
 * with the rows Gesher's IntentChooser builds for two requests, for a screenshot.
 * Fork-only UI review harness: never packaged, no Android app. The class name is the
 * system-server role account_crypto.c's JNI_OnLoad accepts.
 *
 * <p>Usage: SystemServer &lt;chooser library&gt; share-send|calendar-insert.
 */
public final class SystemServer {
    private SystemServer() {}

    /** One chooser request as ActivityTaskManagerService hands it to the dialog. */
    private record Scene(String requester, String title, List<String> rows) {}

    public static void main(String[] args) {
        String library = args[0];
        Scene scene = scene(args[1], System.getenv("GESHER_LOCALES"));
        System.out.println("shot rows: " + scene.rows().size());
        System.load(library);
        String[] rows = scene.rows().toArray(String[]::new);
        boolean[] enabled = new boolean[rows.length];
        Arrays.fill(enabled, true);
        int result = IntentChooser.nativeChoose(scene.requester(), scene.title(), rows, enabled,
                0, () -> true);
        System.out.println("shot result: " + result);
    }

    private static Scene scene(String name, String languageTags) {
        return switch (name) {
            case "share-send" -> shareText(languageTags);
            case "calendar-insert" -> addToCalendar();
            default -> throw new IllegalArgumentException("Unknown scene " + name);
        };
    }

    /**
     * An app's createChooser(ACTION_SEND text/plain, "Share via") with two Android
     * targets. IntentChooser lists installed activities as "label (package)" and adds
     * Windows Share after them, with WindowsShare.label()'s text in the PC's language.
     */
    private static Scene shareText(String languageTags) {
        return new Scene("com.example.sender", "Share via", List.of(
                "Messages (com.example.messages)",
                "Notes (com.example.notes)",
                UiMessages.text("intent_chooser_windows_share", languageTags)));
    }

    /**
     * tests/apps/calendarinsert's ChooserActivity: createChooser(ACTION_INSERT of an
     * event, "Add to calendar") with EXTRA_AUTO_LAUNCH_SINGLE_CHOICE false, so the one
     * target, WindowsUriHandlers' calendar activity, is shown instead of launched. Its
     * label is not translated, as WindowsUriHandlers.Handler.CALENDAR gives it.
     */
    private static Scene addToCalendar() {
        return new Scene("com.gesher.calendarinsert", "Add to calendar", List.of(
                "Windows calendar app (com.gesher.urihandlers)"));
    }
}
