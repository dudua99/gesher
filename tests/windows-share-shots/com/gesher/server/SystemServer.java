/* Copyright (C) 2026 The Gesher Authors. SPDX-License-Identifier: Apache-2.0 */
package com.gesher.server;

import com.gesher.app.locale.UiMessages;
import java.util.ArrayList;
import java.util.Arrays;
import java.util.List;
import java.util.Optional;

/**
 * Opens the production intent chooser dialog (compat/credentials/account_chooser.inc)
 * for a screenshot. Fork-only UI review harness: never packaged, no Android app.
 * The class name is the system-server role account_crypto.c's JNI_OnLoad accepts.
 *
 * <p>Usage: SystemServer &lt;chooser library&gt; two|only. "two": a SEND chooser with two
 * Android rows; "only": one whose Android targets are all excluded. The Windows Share
 * row is added when the tree under test has its catalog text, as its IntentChooser
 * offers it after the Android rows.
 */
public final class SystemServer {
    private SystemServer() {}

    public static void main(String[] args) {
        String library = args[0];
        String scene = args[1];
        List<String> rows = rows(scene, System.getenv("GESHER_LOCALES"));
        System.out.println("shot rows: " + rows.size());
        if (rows.isEmpty()) {
            System.out.println("shot: no choice, so the chooser does not open (START_INTENT_NOT_RESOLVED)");
            return;
        }
        System.load(library);
        boolean[] enabled = new boolean[rows.size()];
        Arrays.fill(enabled, true);
        int result = IntentChooser.nativeChoose("com.example.sender", "Share via",
                rows.toArray(String[]::new), enabled, 0, () -> true);
        System.out.println("shot result: " + result);
    }

    /** IntentChooser's row text for installed activities is "label (package)". */
    private static List<String> rows(String scene, String languageTags) {
        List<String> rows = new ArrayList<>();
        if (scene.equals("two")) {
            rows.add("Messages (com.example.messages)");
            rows.add("Notes (com.example.notes)");
        }
        windowsShareRow(languageTags).ifPresent(rows::add);
        return rows;
    }

    private static Optional<String> windowsShareRow(String languageTags) {
        try {
            return Optional.of(UiMessages.text("intent_chooser_windows_share", languageTags));
        } catch (IllegalArgumentException notInThisTree) {
            return Optional.empty();
        }
    }
}
