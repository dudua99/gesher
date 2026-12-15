/*
 * Copyright (C) 2026 The Gesher Authors
 * SPDX-License-Identifier: Apache-2.0
 */
package com.gesher.server;

import java.util.Collection;
import java.util.Locale;

/**
 * The inputs besides the UID that Android's {@code seapp_contexts} uses to pick an app
 * process's SELinux domain and level (android-16.0.0_r4 {@code system/sepolicy}
 * {@code private/seapp_contexts}), packed as {@code compat/binder/android_connect_policy.h}'s
 * {@code LaunchPolicy} for the broker's identity record. The broker uses it to decide who
 * may connect to an abstract AF_UNIX listener (#733). It comes from the installed packages
 * only, never from anything the guest supplies.
 */
final class AndroidLaunchPolicy {
    /** {@code AppClass::kOrdinary}: {@code untrusted_app*} by target SDK. */
    static final int ORDINARY = 1;
    /** {@code AppClass::kPrivileged}: {@code isPrivApp=true}, {@code priv_app}. */
    static final int PRIVILEGED = 2;
    /** {@code AppClass::kGmsCore}: {@code isPrivApp=true} with a GMS name, {@code gmscore_app}. */
    static final int GMS_CORE = 3;

    private static final String GMS = "com.google.android.gms";
    private static final String GSF = "com.google.android.gsf";

    private AndroidLaunchPolicy() {
    }

    /**
     * The packed policy for a process named {@code processName} of {@code pkg}. A shared UID's
     * members share one domain: Android uses their lowest target SDK and treats all of them as
     * privileged when one is ({@code SharedUserSetting.fixSeInfoLocked}). Members are the
     * installed packages with {@code pkg}'s UID, which is how Gesher assigns a shared UID.
     */
    static int of(Collection<ApkPackage> installed, ApkPackage pkg, String processName) {
        int targetSdk = pkg.parsed.getTargetSdkVersion();
        boolean privileged = pkg.isSystemAddon();
        for (ApkPackage member : installed) {
            if (member.uid() != pkg.uid()) continue;
            targetSdk = Math.min(targetSdk, member.parsed.getTargetSdkVersion());
            privileged |= member.isSystemAddon();
        }
        return pack(appClass(privileged, processName), targetSdk);
    }

    /**
     * {@code seapp_contexts} lines 201-204 select {@code gmscore_app} for a privileged process
     * named {@code com.google.android.gms}, {@code com.google.android.gms.*},
     * {@code com.google.android.gms:*} or {@code com.google.android.gsf}; libselinux compares
     * names without case. Gesher's privileged apps are its verified system addons.
     */
    static int appClass(boolean privileged, String processName) {
        if (!privileged) return ORDINARY;
        String name = processName.toLowerCase(Locale.ROOT);
        boolean gms = name.equals(GMS) || name.startsWith(GMS + ".") || name.startsWith(GMS + ":")
                || name.equals(GSF);
        return gms ? GMS_CORE : PRIVILEGED;
    }

    /**
     * The wire form: class in bits 16-23, target SDK in bits 0-15. Target SDK 0 is valid: it is
     * the manifest default ({@code ParsingUtils.DEFAULT_TARGET_SDK_VERSION}) of old applications,
     * which {@code SELinuxMMAC} puts in seinfo unclamped and {@code seapp_contexts} maps to
     * {@code untrusted_app_25}. The class bits are never zero, so the word is never "no policy".
     */
    static int pack(int appClass, int targetSdk) {
        if (appClass < ORDINARY || appClass > GMS_CORE) {
            throw new IllegalArgumentException("Unknown app class " + appClass);
        }
        if (targetSdk < 0 || targetSdk > 0xffff) {
            throw new IllegalArgumentException("Invalid target SDK " + targetSdk);
        }
        return appClass << 16 | targetSdk;
    }
}
