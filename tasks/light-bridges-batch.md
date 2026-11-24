# Batch of small, truthful Windows bridges (one branch and one PR body each)

Base every branch on `upstream/main`. Use `tools/new_bridge.py` from fork branch
`feat/bridge-kit` where it fits. Source list: `NEXT_BRIDGES.md` on fork branch
`notes/bridge-kit-pr` (rows 6, 9, 12, 13, 15). Topic for the notes branch: `light-bridges`
(one `PR_BODY_<branch>.md` per branch, one shared `HUMAN_TEST.md`). Do them in this order and
push each branch as soon as it is done; stop cleanly if you run out of time.

1. `feat/intent-windows-handlers`: `ACTION_SENDTO mailto:`, `ACTION_VIEW`/`ACTION_DIAL` `tel:`,
   `sms:`/`smsto:`, `geo:`. An Android app resolving these intents finds a handler only when
   Windows has a registered handler for the scheme (`AssocQueryStringW` /
   `IApplicationAssociationRegistration`), and starting it launches that handler
   (`ShellExecuteExW`) with the URI mapped faithfully (mailto to/cc/bcc/subject/body; for
   `ACTION_SEND` with `message/rfc822` and attachments decide truthfully: Simple MAPI only if a
   MAPI client exists, otherwise no resolver). No handler -> `resolveActivity` null and
   `ActivityNotFoundException`, as Android without such an app. Find how Gesher already sends
   `http(s)` `ACTION_VIEW` to Windows and extend the same mechanism. Check open PRs touching
   intent resolution first.
2. `feat/country-detector-windows`: `CountryDetector` (`country_detector`) from
   `GetUserGeoID`/`GlobalizationPreferences.HomeGeographicRegion` reported with source
   `COUNTRY_SOURCE_LOCALE` (a preference, not a detection); location-based source only from
   real geolocation if Gesher's location bridge already provides a country.
3. `feat/captioning-windows`: `CaptioningManager` (`captioning` service / the Settings.Secure
   keys it reads in android-16.0.0_r4: verify which) from
   `Windows.Media.ClosedCaptioning.ClosedCaptionProperties` and the accessibility caption
   setting; change notifications; unknown values -> defaults.
4. `feat/metered-network-windows`: `ConnectivityManager.isActiveNetworkMetered`,
   `NET_CAPABILITY_NOT_METERED`, `getRestrictBackgroundStatus` from
   `Windows.Networking.Connectivity` `ConnectionCost` (`NetworkCostType`, `Roaming`,
   `BackgroundDataUsageRestricted`). Check what Gesher's connectivity service reports today and
   only fix what is not already real (fork PR #416 reads a "Windows network snapshot" for
   metered/roaming: reuse the same source, do not fork it).

Each: Java host contracts with an isolated test backend, a Windows host test without UI in
`windows-host-contracts`, real Windows results only, Android-defined answers when Windows has
nothing.
