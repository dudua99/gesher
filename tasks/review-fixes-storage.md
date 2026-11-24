# Review fixes on two open PRs: #416 (DownloadManager) and #450 (MediaStore)

A reviewer left findings on our open upstream PRs. Fix each on its own PR branch in the fork
(plain `git push origin <branch>`, never force). For every finding follow the bug-fix procedure:
reproduce it in the host harness, commit a regression test that fails, then the root-cause fix,
run the branch's whole host suite, push. Topic for notes branch: `review-replies-storage`; put
one `REPLY_<pr>.md` per PR there (what was wrong, what changed, commit SHAs, test counts
before/after, what is still not verified).

## PR #416, branch `feat/download-manager` (head dc207e9f)
### Finding 1, merge blocker, `app/java/com/gesher/server/DownloadQueue.java:172`
"Honor accepted charging and idle requirements. `DownloadRequests` stores the request flags. Queue
admission checks latency and the network, so a request with `setRequiresCharging(true)` can start
on battery and one with `setRequiresDeviceIdle(true)` can start while the user is active. Apply
both constraints before starting the transfer and wake waiting jobs when the conditions change.
If either constraint is unavailable, return an explicit unsupported outcome for the affected
request."
- Read how AOSP evaluates them: DownloadProvider passes `FLAG_REQUIRES_CHARGING` /
  `FLAG_REQUIRES_DEVICE_IDLE` to `JobInfo` (`Helpers.scheduleJob`), and JobScheduler's
  `BatteryController` / `IdleController` (+ `DeviceIdlenessTracker`, its inactivity threshold
  config) decide. Quote the lines.
- Use real Windows state through what Gesher already has before adding natives: find Gesher's
  battery and power services (BatteryManager / PowerManager stand-ins, any JobScheduler
  implementation: upstream merged scheduled jobs in #156/#284, check how its charging and idle
  constraints are evaluated and reuse the same source so both agree). Charging on a PC without a
  battery follows what AOSP reports for a battery-less device on AC power (verify, quote).
  Device idle maps to real user inactivity / display off / session lock as that existing source
  defines it.
- Waiting downloads stay `STATUS_PENDING`/paused as on Android and start when the condition
  changes (listen to the same change notifications; no polling loops that never end).
- Only if a constraint truly cannot be evaluated: refuse it at `enqueue` in an explicit,
  documented way rather than accepting and ignoring it. Prefer real support.

### Finding 2 [P2], `app/java/com/gesher/server/DownloadRequests.java:1212`
"Make the Windows host path check separator-aware. On Windows OpenJDK the existing contract test
throws `SecurityException: Unsupported path` for
`Android\data\<requesting package>\files\Download\file.bin`. The canonical paths use backslashes
and this guard appends a literal slash. The suite passes under Ubuntu. Use path-component
containment on canonical paths and apply the same approach to `relative()`, which also splits on
literal slashes. Add a Windows host run to distinguish this from the guest ART path behavior."
- Fix with component-wise containment (`java.io.File` / `java.nio.file.Path` on canonical
  paths), make the harness pass on a Windows JVM too, and add the harness to `ci.yml`
  `windows-host-contracts` (it has Python and JDK 21) in addition to the Linux job.

## PR #450, branch `feat/media-provider` (head 44bacd04)
Finding [P1], `app/java/com/gesher/server/MediaStoreIndex.java:1369`: "Keep file moves
consistent with a rolled-back update. I reproduced this with two owned PNGs in the same directory
and a collection update setting both display names to `same.png`. The first rename moves its
file. The second finds the target and throws. SQLite rolls both rows back, leaving the first
item's URI pointing to the old, missing path. Keep a journal of successful moves and reverse them
if the transaction fails, or restructure the update so the database and the filesystem can recover
together. Add the two-row collision case to the host suite."
- Also cover: a crash between the file move and the commit (what the next start does with the
  mismatch; AOSP MediaProvider reconciles by scanning, quote what you rely on), and the same
  class of problem in delete and in pending -> published transitions. Fix what you find; list
  what you audited.
- Make this harness pass on a Windows JVM as well (same separator concern as #416) and add it to
  `windows-host-contracts`.
