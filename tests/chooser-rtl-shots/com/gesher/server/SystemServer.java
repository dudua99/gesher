/* Copyright (C) 2026 The Gesher Authors. SPDX-License-Identifier: Apache-2.0 */
package com.gesher.server;

import java.util.Arrays;

/**
 * Opens the production account or intent chooser dialog (compat/credentials/account_chooser.inc)
 * for a screenshot. Fork-only UI review harness: never packaged, no Android app.
 * The class name is the system-server role account_crypto.c's JNI_OnLoad accepts.
 *
 * <p>Usage: SystemServer &lt;chooser library&gt; account|intent. "account": the account
 * chooser with two accounts and Add account; "intent": a SEND chooser with two app rows.
 */
public final class SystemServer {
    private SystemServer() {}

    public static void main(String[] args) {
        String library = args[0];
        String scene = args[1];
        System.load(library);
        int result = switch (scene) {
            case "account" -> chooseAccount();
            case "intent" -> chooseApp();
            default -> throw new IllegalArgumentException("Unknown scene " + scene);
        };
        System.out.println("shot result: " + result);
    }

    /** AccountChooser's row text is "name (type)". */
    private static int chooseAccount() {
        String[] rows = {"dana@example.com (com.example.account)", "noa@example.com (com.example.account)"};
        return AccountChooser.nativeChoose("com.example.mail", rows, true, () -> true);
    }

    /** IntentChooser's row text for installed activities is "label (package)". */
    private static int chooseApp() {
        String[] rows = {"Messages (com.example.messages)", "Notes (com.example.notes)"};
        boolean[] enabled = new boolean[rows.length];
        Arrays.fill(enabled, true);
        return IntentChooser.nativeChoose("com.example.sender", "Share via", rows, enabled, 0, () -> true);
    }
}
