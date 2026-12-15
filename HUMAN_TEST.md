# HUMAN_TEST: #753 codec output into ImageReader (pending the scope decision)

No implementation exists yet, so there is nothing to run. This is the planned check, to be
finalized with exact commands once the design in PR_BODY.md is approved.

Frame-exporter probe (planned): an APK targeting SDK 34 decodes a short clip already in the tree,
a fixed N frames, into an ImageReader (`YUV_420_888`, `maxImages = 2`). It does this twice:
1. Configure format with `KEY_ALLOW_FRAME_DROP = 0`, and a consumer that sleeps 100 ms before
   each `Image.close()`. Expected: `frames=N`, presentation timestamps strictly increasing with
   none missing, and at least one `dequeueOutputBuffer` returning `INFO_TRY_AGAIN_LATER` while
   the reader is full.
2. Default format, same slow consumer. Expected (Android behavior): fewer than N frames reach
   the reader, each `onImageAvailable` matches an image that can be acquired, and no
   `onImageAvailable` fires for a replaced frame.

No UI is involved, so no screenshots.
