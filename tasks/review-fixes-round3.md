# Review fixes, round 3: #467, #468, #469

Same procedure as round 2 (regression test commit, fix commit, whole suite, plain push to the PR
branch). Notes branch `notes/review-replies-round3` with `REPLY_<pr>.md` per PR (short: what was
wrong, what changed, SHAs, test counts before/after, not verified).

## #467, branch `feat/country-detector-windows`
[P2] `app/java/com/gesher/server/CountryDetectorService.java:153`: "Close the first-listener
registration gap. The initial country is read and delivered before the Windows change watch is
registered. A setting change in that gap leaves the first listener holding the old country
until another event arrives. I reproduced this by changing the host country during the watch
call. Register before taking the initial snapshot, or re-read after subscription, and
serialize the initial callback with change notifications."

## #468, branch `feat/captioning-windows`
[P2] `app/java/com/gesher/server/CaptioningSettings.java:123`: "Encode zero opacity as an
explicit transparent color. White at 0% becomes `0x00FFFFFF`, which AOSP reserves for
`COLOR_UNSPECIFIED`. With other values at default, the custom preset can disappear and Android
renders the default opaque black background. I reproduced the missing preset in the Java
harness. Normalize zero-alpha values to a transparent encoding accepted by
`CaptionStyle.hasColor()` and add the white-at-zero regression through `secureValues`."
Audit every color field (foreground, background, window, edge) for the same collision.

## #469, branch `feat/metered-network-windows`
1. Merge blocker, `app/java/com/gesher/net/BackgroundRestriction.java:35`: "Publish Android's
   enabled status only when the restriction is enforced. Android defines
   `RESTRICT_BACKGROUND_STATUS_ENABLED` to mean the application is blocked from using
   background data on metered networks. This mapping returns that status on the Windows
   advisory flag even though Gesher installs no corresponding background restriction. Keep the
   truthful metering signal, and expose the restriction only once the actual Android behavior
   exists." Do exactly that: keep metered/roaming reporting from Windows' ConnectionCost;
   `getRestrictBackgroundStatus` stays `RESTRICT_BACKGROUND_STATUS_DISABLED` (what upstream
   returns today: check) until enforcement exists. Keep the native Windows reader if it is
   still needed for metering; otherwise remove the dead part (no dormant code). Update the PR
   body text in the reply accordingly and the docs.
2. [P2] `app/java/android/net/ConnectivityManager.java:412`: "Refresh policy when only network
   cost or background settings change. With a NetworkCallback registered, the getter can use
   the cached snapshot. The Windows watcher subscribes to IP interface, address and route
   changes, so toggling background-data policy on the same network can leave even a polling app
   with stale data. Invalidate on policy/cost notifications and dispatch the Android change
   broadcast. Cover a policy-only toggle while a callback stays registered." After item 1 this
   applies to cost (metered) changes: subscribe to Windows' NetworkCostChanged /
   NetworkStatusChanged as appropriate, invalidate, and deliver `onCapabilitiesChanged` for
   NET_CAPABILITY_NOT_METERED as AOSP does.
Note: the native test of this branch must compile with BOTH MSVC (CI uses `cl /W4 /WX`) and
llvm-mingw: mingw-w64 and the Windows SDK name some COM property getters differently (see
commits fc7c569d and 9e54b173 on this branch).
