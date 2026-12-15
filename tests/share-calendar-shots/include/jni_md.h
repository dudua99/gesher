/* Copyright (C) 2026 The Gesher Authors. SPDX-License-Identifier: Apache-2.0 */
/* The screenshot harness loads the production chooser natives into a HotSpot JVM,
 * which calls Java_* entry points with the Microsoft x64 ABI. Production builds use
 * compat/credentials/include/jni_md.h, whose GESHER_NATIVE selects ART's System V
 * ABI; everything else here is the same. */
#ifndef GESHER_JNI_MD_H
#define GESHER_JNI_MD_H
#define JNIEXPORT __declspec(dllexport)
#define JNIIMPORT __declspec(dllimport)
#define JNICALL
#define GESHER_NATIVE
typedef int jint;
typedef long long jlong;
typedef signed char jbyte;
#endif
