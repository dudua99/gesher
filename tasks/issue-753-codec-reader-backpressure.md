# Issue #753: MediaCodec output into ImageReader/SurfaceTexture must stall, not drop

Read RULES.md first. Branch `fix/codec-reader-backpressure` from upstream `main` (`2a0d9cc81` or
newer). Overlap check first (open PRs, upstream branches and recent `main` commits touching
`compat/media/codec/codec_engine.cc`, `compat/media/ndk/image_reader.cc`,
`compat/devices/camera_frames.cc`, `QueueSurface`); stop and report if someone is on it.

## The issue (gesher-runtime/gesher#753, filed by palmoni5 as the #56 G02 follow-up of #748)
Android: when MediaCodec renders into an ImageReader (or SurfaceTexture), Codec2's output queue
calls `IGraphicBufferProducer::setLegacyBufferDrop(false)` and sets a dequeue timeout, so queued
frames are not droppable. When the consumer holds `maxImages` and the queue is full, the codec
stops producing output (`dequeueOutputBuffer` returns `INFO_TRY_AGAIN_LATER`) until the app
closes an Image. No decoded frame is lost; thumbnailers, ML pipelines and frame exporters rely on
this. An app's own producer (Canvas/EGL into an ImageReader) is droppable: only the newest
pending frame stays, and `onImageAvailable` is not called for a replaced frame.

Gesher (main): `QueueSurface` copies each queued frame and returns its slot at once. Java
`ImageReader` (`camera_frames.cc` `EnqueueImage`) keeps up to `maxImages` pending and drops the
oldest; NDK `AImageReader` (`image_reader.cc` `Enqueue`) keeps up to 3 and drops the oldest. So a
decoder that renders faster than the app acquires loses frames, and an app producer gets more
intermediate frames than on Android.

The issue lists three points to check; settle each from AOSP sources (quote file and lines,
GitHub mirrors of `frameworks/av`, `frameworks/native`, `frameworks/base` at android-16.0.0_r4):
1. Whether `onFrameRendered` / `AMediaCodec_setOnFrameRenderedCallback` fires for a frame that
   was never latched (Android: not reported as rendered).
2. Producer identity: the codec's frames (`NATIVE_WINDOW_API_MEDIA`) are non-droppable; an app's
   CPU/EGL frames replace the pending one. Use `NATIVE_WINDOW_API_CONNECT` or an equivalent the
   codec engine sets; never guess from timing.
3. Backpressure in the codec engine (`codec_engine.cc` `RenderFrame` path): hold the output
   buffer, stop releasing output while the reader's queue is full, resume when an Image is
   closed. The same for SurfaceTexture (`updateTexImage` latches one frame).
Also check what a display Surface (a SurfaceView/TextureView) does today. On Android a display
consumer is droppable for the codec too (`setLegacyBufferDrop` applies to the ImageReader/
SurfaceTexture consumers the codec connects to; verify). Do not change display playback
smoothness by accident.

## Tests (bug-fix procedure is binding: test first, failing on main)
1. Windows host test without UI (RULES layer 2) driving the production reader and codec-engine
   code: a codec producer into a reader with `maxImages = 2` and a slow acquirer delivers every
   frame in order (count and timestamps), `dequeueOutputBuffer` reports try-again while full and
   resumes after `Image.close`; an app CPU producer into a reader keeps only the newest pending
   frame and calls `onImageAvailable` once per latched frame; `onFrameRendered` counts only latched
   frames. For the NDK reader too.
2. If the media track (`tests/windows/tracks/*media*`) has a decode-to-ImageReader case, extend it
   with a slow consumer and an exact frame count; otherwise add one with a short test clip already
   in the tree.
3. `git log -S` on `EnqueueImage` and the NDK `Enqueue`: say whether frames were ever kept
   (expected: never; this is a gap, not a regression).

## CI
Dispatch `ci.yml` on the branch; keep a test-only branch `ci/codec-reader-backpressure-test-only`
(the tests without the fix) to show them failing. Known flakes you may rerun once: DNS 10013,
WebView2 AuthenticationException, microg-gms on one image. Never end your turn while a run you
started is running.

## Deliverables
RULES.md "Deliverables": `notes/codec-reader-backpressure-pr` with `PR_BODY.md` ("Fixes #753",
the three points answered with AOSP quotes, before/after as the app observes it, real CI output,
"Not verified") and `HUMAN_TEST.md` (a frame-exporter style check with an exact frame count).
No UI in this change. No PR and no GitHub comments from this session.
