# DRAFT, blocked on a scope decision: codec output into ImageReader/SurfaceTexture (#753)

**Status: no implementation yet.** Reading the AOSP sources the issue asks us to use shows that
Android 16 does not do what the issue says by default. If we built the issue as written, the
default behavior apps see would differ from Android's (it would break CONTRIBUTING's rule to
preserve Android-visible contracts). This draft records the evidence and a proposed design for
the maintainer to decide on in #753. Once the scope is decided, it becomes "Fixes #753".

Base checked: upstream `main` at `2a0d9cc81`. All AOSP quotes are from tag `android-16.0.0_r4`
(GitHub mirrors `msft-mirror-aosp/platform.frameworks.{av,native,base}`).

## Contract (what Android does)

### By default the codec's frames into an ImageReader/SurfaceTexture are droppable

`frameworks/base` `media/java/android/media/MediaCodec.java` lines 775-784:

> When rendering output to a Surface, the Surface may be configured to drop excessive frames (that
> are not consumed by the Surface in a timely manner). Or it may be configured to not drop excessive
> frames. In the latter mode if the Surface is not consuming output frames fast enough, it will
> eventually block the decoder. [...] Since {@link android.os.Build.VERSION_CODES#Q} the default
> behavior is to drop excessive frames. Applications can opt out of this behavior for non-View
> surfaces (such as ImageReader or SurfaceTexture) by targeting SDK
> {@link android.os.Build.VERSION_CODES#Q} and setting the key
> {@link MediaFormat#KEY_ALLOW_FRAME_DROP} to {@code 0} in their configure format.

The implementation matches. `frameworks/av` `media/libstagefright/MediaCodec.cpp` lines 5513-5516:

```cpp
if (!format->findInt32(KEY_ALLOW_FRAME_DROP, &mAllowFrameDroppingBySurface)) {
    // allow frame dropping by surface by default
    mAllowFrameDroppingBySurface = true;
}
```

lines 7471-7473 (connectToSurface):

```cpp
if (!mAllowFrameDroppingBySurface) {
    disableLegacyBufferDropPostQ(surface);
}
```

`media/libstagefright/SurfaceUtils.cpp` lines 360-367: `setLegacyBufferDrop(false)` is called
only when `targetSdk >= Q` (and the caller is an app):

```cpp
int targetSdk = android_get_application_target_sdk_version();
bool drop =
        targetSdk < __ANDROID_API_Q__ ||
        targetSdk == __ANDROID_API_FUTURE__;
if (!drop) {
    status_t err = igbp->setLegacyBufferDrop(false);
```

So `setLegacyBufferDrop(false)` is not something Codec2 always does; it is MediaCodec's opt-out
path. Codec2 itself sets a dequeue timeout of zero, not a positive one
(`media/codec2/sfplugin/CCodecBufferChannel.cpp` line 92 `const static size_t kDequeueTimeoutNs = 0;`,
line 2891 `newSurface->setDequeueTimeout(kDequeueTimeoutNs);`).

Whether a queued frame can be replaced (`frameworks/native` `libs/gui/BufferQueueProducer.cpp`
lines 1085-1088):

```cpp
item.mIsDroppable = mCore->mAsyncMode ||
        (mConsumerIsSurfaceFlinger && mCore->mQueueBufferCanDrop) ||
        (mCore->mLegacyBufferDrop && mCore->mQueueBufferCanDrop) ||
        (mCore->mSharedBufferMode && mCore->mSharedBufferSlot == slot);
```

`mLegacyBufferDrop` starts true (`BufferQueueCore.cpp` line 115 `mLegacyBufferDrop(true),`, and
connect resets it to true, `BufferQueueProducer.cpp` line 1457). `mQueueBufferCanDrop` is set at
connect (lines 1459-1461):

```cpp
if (mCore->mConsumerControlledByApp && producerControlledByApp) {
    mCore->mDequeueBufferCannotBlock = mDequeueTimeout < 0;
    mCore->mQueueBufferCanDrop = mDequeueTimeout <= 0;
}
```

with `mDequeueTimeout(-1)` initially (line 92). `setDequeueTimeout` clears it only for a positive
timeout (lines 1794-1796: `if (timeout > 0) { mCore->mQueueBufferCanDrop = false; }`), and Codec2's
timeout is 0. An ImageReader's consumer and its Surface are both app-controlled
(`frameworks/av` `media/ndk/NdkImageReader.cpp` line 301
`BufferItemConsumer::create(mHalUsage, mMaxImages, /*controlledByApp*/ true);`, and
`frameworks/native` `libs/gui/ConsumerBase.cpp` line 89
`mSurface = sp<Surface>::make(producer, controlledByApp);`). The result:

| Producer into ImageReader / SurfaceTexture | Queued frame droppable? |
|---|---|
| MediaCodec, default format | yes: only the newest pending frame stays |
| MediaCodec, `KEY_ALLOW_FRAME_DROP = 0`, targetSdk >= 29 | no: the decoder stalls when slots run out |
| MediaCodec, `KEY_ALLOW_FRAME_DROP = 0`, targetSdk < 29 | yes |
| App Canvas/EGL/NDK producer | yes |

When a frame is replaced, `onFrameReplaced` is called instead of `onFrameAvailable`
(`BufferQueueProducer.cpp` lines 1211-1215), so `onImageAvailable` is not called for it.

### Issue point 1: `onFrameRendered` for a frame that is never latched

For a non-display surface, Android reports the frame as rendered **when it is queued**, latched or
not. `CCodecBufferChannel.cpp` lines 1494-1502:

```cpp
if (mAreRenderMetricsEnabled && mIsSurfaceToDisplay) {
    trackReleasedFrame(qbo, mediaTimeUs, timestampNs);
    processRenderedFrames(qbo.frameTimestamps);
} else {
    // When the surface is an intermediate surface, onFrameRendered is triggered immediately
    // when the frame is queued to the non-display surface
    mCCodecCallback->onOutputFramesRendered(mediaTimeUs, timestampNs);
}
```

`mIsSurfaceToDisplay` comes from `NATIVE_WINDOW_QUEUES_TO_WINDOW_COMPOSER` (lines 1505-1511).
Only display surfaces track latch or present times (lines 1557-1582). The issue's expected
"onFrameRendered counts only latched frames" is therefore **not** Android behavior for
ImageReader/SurfaceTexture. Gesher today calls the callback after a successful delivery into the
reader (`compat/media/codec/codec_engine.cc` `ReleaseOutput`, `delivery_status == android::OK`).
That matches Android for the droppable case. In a stalling implementation, the callback belongs
where the frame is actually queued into the reader, not where the app calls
`releaseOutputBuffer`.

### Issue point 2: telling producers apart

Whether a frame is droppable is not a property of the producer API
(`NATIVE_WINDOW_API_MEDIA` vs `NATIVE_WINDOW_API_CPU`/`EGL`). It comes from the connection's
`mLegacyBufferDrop` and `mQueueBufferCanDrop`. A media producer is droppable unless MediaCodec
opted out. Gesher should carry the flag MediaCodec actually sets (the configure format's
`allow-frame-drop` plus the app's targetSdk) to the reader, not infer it from the API or from
timing.

### Issue point 3 and display surfaces

The decoder stalls only in the opt-out mode. View surfaces (SurfaceView/TextureView) always drop
excess frames (`MediaCodec.java` lines 778-779: "View surfaces (SurfaceView or TextureView) always
dropped excessive frames", and the opt-out applies to "non-View surfaces"). Gesher's
`QueueSurface` keeps only the latest frame for display and SurfaceTexture consumers, so display
playback is already droppable and must stay so.

## Gesher today (`main` at 2a0d9cc81)

- Java `ImageReader` (`compat/devices/camera_frames.cc` `EnqueueImage`): keeps up to `maxImages`
  pending, drops the oldest, and posts `onImageAvailable` for every frame, including ones later
  dropped. The codec reaches it directly for YUV readers (`QueueVideoFrame`, the codec's
  `reader_hook`), and through the reader's `QueueSurface` for RGBA/PRIVATE readers
  (`QueueRgba`).
- NDK `AImageReader` (`compat/media/ndk/image_reader.cc` `Enqueue`): keeps up to 3
  (`kPendingFrames`) pending, drops the oldest.
- `allow-frame-drop` is only listed as a format key
  (`compat/media/ndk/media_format_keys.inc:13`). The codec engine never reads it.
- History (`git log -S`): drop-oldest has been there since the first Java reader
  (483d62abd, 2026-10-25; moved by 83eb6a574 and 62d90070c #273) and since the NDK reader's
  `kPendingFrames` (12fe4f62f, #637). No version ever kept every frame, so this is a gap, not a
  regression.

So Gesher differs from Android in two ways:
1. **Default (droppable):** Android keeps only the newest pending frame and calls
   `onImageAvailable` once per frame that was not replaced. Gesher keeps up to `maxImages` (Java)
   or 3 (NDK) and notifies for every frame. A slow app sees more intermediate frames than on
   Android.
2. **Opt-out (`KEY_ALLOW_FRAME_DROP = 0`, targetSdk >= 29):** Android loses no frame and stalls
   the decoder (`dequeueOutputBuffer` returns `INFO_TRY_AGAIN_LATER`) until the app closes an
   Image or latches a SurfaceTexture frame. Gesher drops the oldest. This is the frame-exporter /
   ML case the issue describes, and it is a real bug, but only in the opt-out mode.

## Proposed design (for the maintainer to decide)

1. One small, JNI-free and Android-header-free production queue policy
   (`compat/media/surface/pending_frames.h`), used by both readers: `Offer(frame, droppable)`.
   A droppable frame replaces a droppable tail. A non-droppable frame is refused when the
   consumer's slots are full, and a "slot freed" signal fires on Image close / reader close. MSVC
   (`cl /std:c++17 /W4 /WX`) and llvm-mingw can build it, so the Windows host test drives the
   real code.
2. The codec engine reads `allow-frame-drop` at configure time. When it is 0, the app targets
   SDK >= 29 and the surface does not go to a window composer, it marks its reader deliveries
   non-droppable. A refused frame stays held by the codec; the engine's worker stops producing
   output while a held frame waits, so `dequeueOutputBuffer` returns try-again; the held frame is
   delivered (and `onFrameRendered` fires) when an Image is closed. The same applies to
   SurfaceTexture, with `updateTexImage` as the release point.
3. App producers and default codec output become "newest pending frame only", with no
   `onImageAvailable` for a replaced frame, matching Android.
4. Camera delivery into readers is unchanged (a camera producer is not app-controlled on
   Android; that is a separate question).

Question for #753: is (3) wanted? It changes what slow default-configured apps see today (fewer
intermediate frames, as on Android). Or should this change be limited to (2), the opt-out stall?

## Validation

None yet: no code was written, pending the scope decision. The AOSP quotes above come from files
fetched from the GitHub mirrors at `android-16.0.0_r4`.

## Not verified

- `frameworks/base` `media/jni/android_media_ImageReader.cpp` returned 404 at
  `android-16.0.0_r4` on the mirror. That the Java ImageReader's Surface is app-controlled is
  inferred from `ConsumerBase.cpp` line 89 and the NDK reader (line 301), not quoted from the
  Java JNI file.
- Behavior on a real Android 16 device (no device in this environment).
- How many frames an opt-out codec can queue before it stalls (it depends on Codec2's
  `maxDequeueBuffers` and `maxImages`). Only "no frame lost, try-again while full" is the contract
  to test, not an exact queue depth.
