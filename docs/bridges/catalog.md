# Bridge catalog

A living map of Android contracts and their Gesher bridges: what applications reach,
what Gesher serves on `upstream/main`, the Windows API that would back each contract,
and the work in flight. Update it in the same PR as the bridge it describes. The recipe
for writing a bridge is [README.md](README.md).

- **Snapshot:** `gesher-runtime/gesher` main at `95fab797` (2026-11-24). Open and
  closed PRs were read from `git ls-remote upstream 'refs/pull/*/head'` and the GitHub
  search API on the same day.
- **AOSP source:** [`SystemServiceRegistry.java`](https://github.com/msft-mirror-aosp/platform.frameworks.base/blob/android-16.0.0_r4/core/java/android/app/SystemServiceRegistry.java)
  at `android-16.0.0_r4`, from the GitHub mirror `msft-mirror-aosp/platform.frameworks.base`
  (SHA-256 `bcac18fa2dbea89020be2925c2e1bb67b254e00a97f57de257c4e1bb1e31af52`).
  android.googlesource.com is not reachable from CI. Service names are the string values
  of the `Context` constants in [`Context.java`](https://github.com/msft-mirror-aosp/platform.frameworks.base/blob/android-16.0.0_r4/core/java/android/content/Context.java)
  at the same tag.

Status values:

- **implemented**: a Gesher service with real behavior is registered.
- **stand-in**: registered, but it answers mostly `Default` values or device defaults. These
  are usually correct for a PC, but read the note.
- **missing**: nothing is registered, so `getSystemService` returns a manager without a
  service, or null.

"Correctly absent" means AOSP gives the same answer on a device without that hardware.
A missing service is never a reason to fabricate one. The truthful-capability checklist
in [README.md](README.md#2-the-truthful-capability-checklist) applies to every row.

## 1. Services registered by `SystemServiceRegistry` (152)

The table lists every `registerService` call in the static block of
`SystemServiceRegistry`, in source order (the "SSR line" column links to it). At this
snapshot: 36 implemented, 7 stand-in, 109 missing.

| Service | Manager | AIDL (when the fetcher names it) | SSR line | Gesher | Code / note | Natural Windows backend | In flight |
| --- | --- | --- | --- | --- | --- | --- | --- |
| `accessibility` | `AccessibilityManager` |  | [364](https://github.com/msft-mirror-aosp/platform.frameworks.base/blob/android-16.0.0_r4/core/java/android/app/SystemServiceRegistry.java#L364) | **missing** |  AccessibilityManager gets no service: no accessibility events reach Windows | UI Automation (UIA providers) / Narrator |  |
| `captioning` | `CaptioningManager` |  | [371](https://github.com/msft-mirror-aosp/platform.frameworks.base/blob/android-16.0.0_r4/core/java/android/app/SystemServiceRegistry.java#L371) | **missing** |   | Windows.Media.ClosedCaptioning.ClosedCaptionProperties |  |
| `account` | `AccountManager` | `IAccountManager` | [378](https://github.com/msft-mirror-aosp/platform.frameworks.base/blob/android-16.0.0_r4/core/java/android/app/SystemServiceRegistry.java#L378) | **implemented** | [Services.java:268](../../app/java/com/gesher/server/Services.java#L268) AccountManagerService |  |  |
| `activity` | `ActivityManager` |  | [387](https://github.com/msft-mirror-aosp/platform.frameworks.base/blob/android-16.0.0_r4/core/java/android/app/SystemServiceRegistry.java#L387) | **implemented** | [Services.java:117](../../app/java/com/gesher/server/Services.java#L117)  |  |  |
| `activity_task` | `ActivityTaskManager` |  | [394](https://github.com/msft-mirror-aosp/platform.frameworks.base/blob/android-16.0.0_r4/core/java/android/app/SystemServiceRegistry.java#L394) | **implemented** | [Services.java:119](../../app/java/com/gesher/server/Services.java#L119)  |  |  |
| `uri_grants` | `UriGrantsManager` |  | [401](https://github.com/msft-mirror-aosp/platform.frameworks.base/blob/android-16.0.0_r4/core/java/android/app/SystemServiceRegistry.java#L401) | **implemented** | [Services.java:114](../../app/java/com/gesher/server/Services.java#L114)  |  |  |
| `alarm` | `AlarmManager` | `IAlarmManager` | [409](https://github.com/msft-mirror-aosp/platform.frameworks.base/blob/android-16.0.0_r4/core/java/android/app/SystemServiceRegistry.java#L409) | **implemented** | [Services.java:182](../../app/java/com/gesher/server/Services.java#L182) AlarmManagerService (exact alarms, docs/exact-alarms.md) |  |  |
| `audio` | `AudioManager` |  | [418](https://github.com/msft-mirror-aosp/platform.frameworks.base/blob/android-16.0.0_r4/core/java/android/app/SystemServiceRegistry.java#L418) | **implemented** | [Services.java:148](../../app/java/com/gesher/server/Services.java#L148) AudioService over WASAPI (docs/media.md) | WASAPI / IMMDeviceEnumerator |  |
| `audio_device_volume` | `AudioDeviceVolumeManager` |  | [425](https://github.com/msft-mirror-aosp/platform.frameworks.base/blob/android-16.0.0_r4/core/java/android/app/SystemServiceRegistry.java#L425) | **missing** |   | IAudioEndpointVolume |  |
| `media_router` | `MediaRouter` |  | [432](https://github.com/msft-mirror-aosp/platform.frameworks.base/blob/android-16.0.0_r4/core/java/android/app/SystemServiceRegistry.java#L432) | **implemented** | [Services.java:152](../../app/java/com/gesher/server/Services.java#L152)  |  |  |
| `hdmi_control` | `HdmiControlManager` | `IHdmiControlService` | [439](https://github.com/msft-mirror-aosp/platform.frameworks.base/blob/android-16.0.0_r4/core/java/android/app/SystemServiceRegistry.java#L439) | **missing** |  correctly absent: no HDMI-CEC | — |  |
| `textclassification` | `TextClassificationManager` |  | [447](https://github.com/msft-mirror-aosp/platform.frameworks.base/blob/android-16.0.0_r4/core/java/android/app/SystemServiceRegistry.java#L447) | **missing** |   | Windows.Globalization / on-device AI (no 1:1) |  |
| `selection_toolbar` | `SelectionToolbarManager` | `ISelectionToolbarManager` | [454](https://github.com/msft-mirror-aosp/platform.frameworks.base/blob/android-16.0.0_r4/core/java/android/app/SystemServiceRegistry.java#L454) | **missing** |   |  |  |
| `font` | `FontManager` | `IFontManager` | [481](https://github.com/msft-mirror-aosp/platform.frameworks.base/blob/android-16.0.0_r4/core/java/android/app/SystemServiceRegistry.java#L481) | **missing** |  IFontManager (system font updates); Typeface works from bundled fonts (docs/fonts.md) | DirectWrite IDWriteFontCollection |  |
| `clipboard` | `ClipboardManager` |  | [489](https://github.com/msft-mirror-aosp/platform.frameworks.base/blob/android-16.0.0_r4/core/java/android/app/SystemServiceRegistry.java#L489) | **implemented** | [Services.java:199](../../app/java/com/gesher/server/Services.java#L199) ClipboardService over the Windows clipboard | Win32 clipboard |  |
| `pac_proxy` | `PacProxyManager` | `IPacProxyManager` | [502](https://github.com/msft-mirror-aosp/platform.frameworks.base/blob/android-16.0.0_r4/core/java/android/app/SystemServiceRegistry.java#L502) | **missing** |   |  |  |
| `netd` | `IBinder` |  | [511](https://github.com/msft-mirror-aosp/platform.frameworks.base/blob/android-16.0.0_r4/core/java/android/app/SystemServiceRegistry.java#L511) | **missing** |   |  |  |
| `tethering` | `TetheringManager` |  | [518](https://github.com/msft-mirror-aosp/platform.frameworks.base/blob/android-16.0.0_r4/core/java/android/app/SystemServiceRegistry.java#L518) | **missing** |   | Windows.Networking.NetworkOperators.NetworkOperatorTetheringManager |  |
| `vpn_management` | `VpnManager` | `IVpnManager` | [526](https://github.com/msft-mirror-aosp/platform.frameworks.base/blob/android-16.0.0_r4/core/java/android/app/SystemServiceRegistry.java#L526) | **missing** |   | Windows.Networking.Vpn |  |
| `country_detector` | `CountryDetector` | `ICountryDetector` | [540](https://github.com/msft-mirror-aosp/platform.frameworks.base/blob/android-16.0.0_r4/core/java/android/app/SystemServiceRegistry.java#L540) | **missing** |  placeholder class in app/compat-java | Windows.System.UserProfile.GlobalizationPreferences.HomeGeographicRegion |  |
| `device_policy` | `DevicePolicyManager` | `IDevicePolicyManager` | [548](https://github.com/msft-mirror-aosp/platform.frameworks.base/blob/android-16.0.0_r4/core/java/android/app/SystemServiceRegistry.java#L548) | **stand-in** | [Services.java:286](../../app/java/com/gesher/server/Services.java#L286) DeviceServices.DevicePolicyService: an unmanaged device | MDM (Windows.Management) — only if really managed |  |
| `download` | `DownloadManager` |  | [556](https://github.com/msft-mirror-aosp/platform.frameworks.base/blob/android-16.0.0_r4/core/java/android/app/SystemServiceRegistry.java#L556) | **missing** |  no content://downloads: DownloadManager.enqueue fails "Unknown URL" | WinHTTP / BackgroundTransfer | #416 |
| `batterymanager` | `BatteryManager` | `IBatteryStats` | [563](https://github.com/msft-mirror-aosp/platform.frameworks.base/blob/android-16.0.0_r4/core/java/android/app/SystemServiceRegistry.java#L563) | **implemented** | [Services.java](../../app/java/com/gesher/server/Services.java) (`BatteryStats.SERVICE_NAME`) IBatteryStats + batteryproperties (BatteryService, ADR 0038) | GetSystemPowerStatus / Windows.Devices.Power.Battery |  |
| `dropbox` | `DropBoxManager` | `IDropBoxManagerService` | [574](https://github.com/msft-mirror-aosp/platform.frameworks.base/blob/android-16.0.0_r4/core/java/android/app/SystemServiceRegistry.java#L574) | **stand-in** | [Services.java:272](../../app/java/com/gesher/server/Services.java#L272) DropBoxManagerService stand-in | — |  |
| `transparency` | `BinaryTransparencyManager` | `IBinaryTransparencyService` | [583](https://github.com/msft-mirror-aosp/platform.frameworks.base/blob/android-16.0.0_r4/core/java/android/app/SystemServiceRegistry.java#L583) | **missing** |   |  |  |
| `input` | `InputManager` |  | [595](https://github.com/msft-mirror-aosp/platform.frameworks.base/blob/android-16.0.0_r4/core/java/android/app/SystemServiceRegistry.java#L595) | **implemented** | [Services.java:142](../../app/java/com/gesher/server/Services.java#L142)  | Raw input / pointer |  |
| `display` | `DisplayManager` |  | [602](https://github.com/msft-mirror-aosp/platform.frameworks.base/blob/android-16.0.0_r4/core/java/android/app/SystemServiceRegistry.java#L602) | **implemented** | [Services.java:124](../../app/java/com/gesher/server/Services.java#L124)  | DXGI / EnumDisplayMonitors |  |
| `color_display` | `ColorDisplayManager` |  | [609](https://github.com/msft-mirror-aosp/platform.frameworks.base/blob/android-16.0.0_r4/core/java/android/app/SystemServiceRegistry.java#L609) | **missing** |   |  |  |
| `input_method` | `InputMethodManager` |  | [621](https://github.com/msft-mirror-aosp/platform.frameworks.base/blob/android-16.0.0_r4/core/java/android/app/SystemServiceRegistry.java#L621) | **implemented** | [Services.java:159](../../app/java/com/gesher/server/Services.java#L159) InputMethodManagerService over Windows text input (TSF) | TSF |  |
| `textservices` | `TextServicesManager` |  | [628](https://github.com/msft-mirror-aosp/platform.frameworks.base/blob/android-16.0.0_r4/core/java/android/app/SystemServiceRegistry.java#L628) | **implemented** | [Services.java:161](../../app/java/com/gesher/server/Services.java#L161) spell checker catalog/sessions | ISpellChecker (Windows Spell Checking API) |  |
| `keyguard` | `KeyguardManager` |  | [641](https://github.com/msft-mirror-aosp/platform.frameworks.base/blob/android-16.0.0_r4/core/java/android/app/SystemServiceRegistry.java#L641) | **stand-in** |  KeyguardManager answers from ITrustManager/IWindowManager stand-ins; isDeviceSecure from trust | Windows Hello availability (UserConsentVerifier) | #340/#366 (device credential) |
| `layout_inflater` | `LayoutInflater` |  | [648](https://github.com/msft-mirror-aosp/platform.frameworks.base/blob/android-16.0.0_r4/core/java/android/app/SystemServiceRegistry.java#L648) | **missing** |   |  |  |
| `location` | `LocationManager` | `ILocationManager` | [655](https://github.com/msft-mirror-aosp/platform.frameworks.base/blob/android-16.0.0_r4/core/java/android/app/SystemServiceRegistry.java#L655) | **implemented** | [Services.java:222](../../app/java/com/gesher/server/Services.java#L222) LocationManagerService over WindowsLocation | Windows.Devices.Geolocation.Geolocator |  |
| `netpolicy` | `NetworkPolicyManager` | `INetworkPolicyManager` | [663](https://github.com/msft-mirror-aosp/platform.frameworks.base/blob/android-16.0.0_r4/core/java/android/app/SystemServiceRegistry.java#L663) | **missing** |   | Windows.Networking.Connectivity (ConnectionCost) |  |
| `notification` | `NotificationManager` |  | [671](https://github.com/msft-mirror-aosp/platform.frameworks.base/blob/android-16.0.0_r4/core/java/android/app/SystemServiceRegistry.java#L671) | **implemented** | [Services.java:164](../../app/java/com/gesher/server/Services.java#L164) NotificationManagerService → Windows toasts | Windows.UI.Notifications (AppNotification) |  |
| `people` | `PeopleManager` |  | [687](https://github.com/msft-mirror-aosp/platform.frameworks.base/blob/android-16.0.0_r4/core/java/android/app/SystemServiceRegistry.java#L687) | **missing** |   |  |  |
| `power` | `PowerManager` | `IPowerManager` | [694](https://github.com/msft-mirror-aosp/platform.frameworks.base/blob/android-16.0.0_r4/core/java/android/app/SystemServiceRegistry.java#L694) | **implemented** | [Services.java:174](../../app/java/com/gesher/server/Services.java#L174)  | PowerSetRequest / SetThreadExecutionState |  |
| `performance_hint` | `PerformanceHintManager` |  | [706](https://github.com/msft-mirror-aosp/platform.frameworks.base/blob/android-16.0.0_r4/core/java/android/app/SystemServiceRegistry.java#L706) | **missing** |   |  |  |
| `recovery` | `RecoverySystem` | `IRecoverySystem` | [714](https://github.com/msft-mirror-aosp/platform.frameworks.base/blob/android-16.0.0_r4/core/java/android/app/SystemServiceRegistry.java#L714) | **missing** |   |  |  |
| `search` | `SearchManager` |  | [723](https://github.com/msft-mirror-aosp/platform.frameworks.base/blob/android-16.0.0_r4/core/java/android/app/SystemServiceRegistry.java#L723) | **implemented** | [Services.java:196](../../app/java/com/gesher/server/Services.java#L196)  |  |  |
| `security_state` | `SecurityStateManager` | `ISecurityStateManager` | [731](https://github.com/msft-mirror-aosp/platform.frameworks.base/blob/android-16.0.0_r4/core/java/android/app/SystemServiceRegistry.java#L731) | **missing** |   |  |  |
| `sensor` | `SensorManager` |  | [742](https://github.com/msft-mirror-aosp/platform.frameworks.base/blob/android-16.0.0_r4/core/java/android/app/SystemServiceRegistry.java#L742) | **implemented** | [sensors_jni.cc](../../compat/devices/sensors_jni.cc) in-process: SystemSensorManager natives (compat/devices/sensors*.cc). **Scope question:** without a Windows motion sensor a synthetic "Gesher Stationary Accelerometer" is listed (docs/devices.md); CONTRIBUTING lists synthetic inputs as production defaults as out of scope and maintainer approval does not waive it | Windows.Devices.Sensors | #245 (NDK queues), #421 (FEATURE_SENSOR_*) |
| `sensor_privacy` | `SensorPrivacyManager` | `ISensorPrivacyManager` | [750](https://github.com/msft-mirror-aosp/platform.frameworks.base/blob/android-16.0.0_r4/core/java/android/app/SystemServiceRegistry.java#L750) | **missing** |   | Windows privacy settings (camera/microphone capability access) |  |
| `statusbar` | `StatusBarManager` |  | [761](https://github.com/msft-mirror-aosp/platform.frameworks.base/blob/android-16.0.0_r4/core/java/android/app/SystemServiceRegistry.java#L761) | **implemented** | [Services.java:190](../../app/java/com/gesher/server/Services.java#L190)  |  |  |
| `storage` | `StorageManager` |  | [768](https://github.com/msft-mirror-aosp/platform.frameworks.base/blob/android-16.0.0_r4/core/java/android/app/SystemServiceRegistry.java#L768) | **implemented** | [Services.java](../../app/java/com/gesher/server/Services.java) (`"mount"`) IStorageManager registered as "mount" | Windows.Storage / GetVolumeInformation |  |
| `storagestats` | `StorageStatsManager` | `IStorageStatsManager` | [775](https://github.com/msft-mirror-aosp/platform.frameworks.base/blob/android-16.0.0_r4/core/java/android/app/SystemServiceRegistry.java#L775) | **implemented** | [Services.java:283](../../app/java/com/gesher/server/Services.java#L283)  |  |  |
| `system_update` | `SystemUpdateManager` | `ISystemUpdateManager` | [784](https://github.com/msft-mirror-aosp/platform.frameworks.base/blob/android-16.0.0_r4/core/java/android/app/SystemServiceRegistry.java#L784) | **missing** |   |  |  |
| `system_config` | `SystemConfigManager` |  | [795](https://github.com/msft-mirror-aosp/platform.frameworks.base/blob/android-16.0.0_r4/core/java/android/app/SystemServiceRegistry.java#L795) | **missing** |   |  |  |
| `telephony_registry` | `TelephonyRegistryManager` |  | [802](https://github.com/msft-mirror-aosp/platform.frameworks.base/blob/android-16.0.0_r4/core/java/android/app/SystemServiceRegistry.java#L802) | **stand-in** | [Services.java](../../app/java/com/gesher/server/Services.java) (`"telephony.registry"`) DeviceServices.TelephonyRegistryService, registered as "telephony.registry" (binder name) | Windows.Networking.NetworkOperators (MobileBroadbandModem) | #421 |
| `telecom` | `TelecomManager` |  | [809](https://github.com/msft-mirror-aosp/platform.frameworks.base/blob/android-16.0.0_r4/core/java/android/app/SystemServiceRegistry.java#L809) | **missing** |  TelecomManager null service: no calls | — (Phone Link has no public API) |  |
| `mms` | `MmsManager` |  | [816](https://github.com/msft-mirror-aosp/platform.frameworks.base/blob/android-16.0.0_r4/core/java/android/app/SystemServiceRegistry.java#L816) | **missing** |   |  |  |
| `uimode` | `UiModeManager` |  | [823](https://github.com/msft-mirror-aosp/platform.frameworks.base/blob/android-16.0.0_r4/core/java/android/app/SystemServiceRegistry.java#L823) | **implemented** | [Services.java:167](../../app/java/com/gesher/server/Services.java#L167) night mode from Windows (WindowsNightModeSource) | Windows.UI.ViewManagement.UISettings |  |
| `usb` | `UsbManager` | `IUsbManager` | [830](https://github.com/msft-mirror-aosp/platform.frameworks.base/blob/android-16.0.0_r4/core/java/android/app/SystemServiceRegistry.java#L830) | **implemented** | [Services.java:215](../../app/java/com/gesher/server/Services.java#L215) UsbService | Windows.Devices.Usb / SetupAPI | #414 (USB storage) |
| `adb` | `AdbManager` | `IAdbManager` | [838](https://github.com/msft-mirror-aosp/platform.frameworks.base/blob/android-16.0.0_r4/core/java/android/app/SystemServiceRegistry.java#L838) | **missing** |   |  |  |
| `serial` | `SerialManager` | `ISerialManager` | [848](https://github.com/msft-mirror-aosp/platform.frameworks.base/blob/android-16.0.0_r4/core/java/android/app/SystemServiceRegistry.java#L848) | **missing** |   |  |  |
| `serial` | `SerialManager` | `ISerialManager` | [859](https://github.com/msft-mirror-aosp/platform.frameworks.base/blob/android-16.0.0_r4/core/java/android/app/SystemServiceRegistry.java#L859) | **missing** |   |  |  |
| `vibrator_manager` | `VibratorManager` |  | [871](https://github.com/msft-mirror-aosp/platform.frameworks.base/blob/android-16.0.0_r4/core/java/android/app/SystemServiceRegistry.java#L871) | **implemented** | [Services.java:218](../../app/java/com/gesher/server/Services.java#L218) no vibrators (correct for a PC): getVibratorIds() empty | Windows.Devices.Haptics (pen/gamepad) — only real actuators |  |
| `vibrator` | `Vibrator` |  | [878](https://github.com/msft-mirror-aosp/platform.frameworks.base/blob/android-16.0.0_r4/core/java/android/app/SystemServiceRegistry.java#L878) | **implemented** | via `vibrator_manager` via vibrator_manager: hasVibrator() false |  |  |
| `theme` | `ThemeManager` |  | [885](https://github.com/msft-mirror-aosp/platform.frameworks.base/blob/android-16.0.0_r4/core/java/android/app/SystemServiceRegistry.java#L885) | **missing** |   |  |  |
| `wallpaper` | `WallpaperManager` | `IWallpaperManager` | [893](https://github.com/msft-mirror-aosp/platform.frameworks.base/blob/android-16.0.0_r4/core/java/android/app/SystemServiceRegistry.java#L893) | **missing** |  WallpaperManager without service | Windows.System.UserProfile.UserProfilePersonalizationSettings / IDesktopWallpaper |  |
| `wifinl80211` | `WifiNl80211Manager` |  | [920](https://github.com/msft-mirror-aosp/platform.frameworks.base/blob/android-16.0.0_r4/core/java/android/app/SystemServiceRegistry.java#L920) | **missing** |   |  |  |
| `window` | `WindowManager` |  | [928](https://github.com/msft-mirror-aosp/platform.frameworks.base/blob/android-16.0.0_r4/core/java/android/app/SystemServiceRegistry.java#L928) | **implemented** | [Services.java:122](../../app/java/com/gesher/server/Services.java#L122)  |  |  |
| `user` | `UserManager` | `IUserManager` | [935](https://github.com/msft-mirror-aosp/platform.frameworks.base/blob/android-16.0.0_r4/core/java/android/app/SystemServiceRegistry.java#L935) | **implemented** | [Services.java:126](../../app/java/com/gesher/server/Services.java#L126)  |  |  |
| `appops` | `AppOpsManager` | `IAppOpsService` | [944](https://github.com/msft-mirror-aosp/platform.frameworks.base/blob/android-16.0.0_r4/core/java/android/app/SystemServiceRegistry.java#L944) | **implemented** | [Services.java:184](../../app/java/com/gesher/server/Services.java#L184)  |  |  |
| `camera` | `CameraManager` |  | [953](https://github.com/msft-mirror-aosp/platform.frameworks.base/blob/android-16.0.0_r4/core/java/android/app/SystemServiceRegistry.java#L953) | **implemented** | [CameraService.java](../../app/java/com/gesher/server/CameraService.java) CameraService as "media.camera" over Media Foundation (docs/devices.md); IMAGE_CAPTURE via gesher-camera.apk | Media Foundation / Windows.Media.Capture |  |
| `launcherapps` | `LauncherApps` |  | [960](https://github.com/msft-mirror-aosp/platform.frameworks.base/blob/android-16.0.0_r4/core/java/android/app/SystemServiceRegistry.java#L960) | **missing** |   | — |  |
| `restrictions` | `RestrictionsManager` | `IRestrictionsManager` | [967](https://github.com/msft-mirror-aosp/platform.frameworks.base/blob/android-16.0.0_r4/core/java/android/app/SystemServiceRegistry.java#L967) | **implemented** | [Services.java:128](../../app/java/com/gesher/server/Services.java#L128)  |  |  |
| `print` | `PrintManager` | `IPrintManager` | [976](https://github.com/msft-mirror-aosp/platform.frameworks.base/blob/android-16.0.0_r4/core/java/android/app/SystemServiceRegistry.java#L976) | **missing** |  PrintManager without service | winspool / XPS Print API / Windows.Graphics.Printing | #452 |
| `companiondevice` | `CompanionDeviceManager` | `ICompanionDeviceManager` | [991](https://github.com/msft-mirror-aosp/platform.frameworks.base/blob/android-16.0.0_r4/core/java/android/app/SystemServiceRegistry.java#L991) | **missing** |   | Windows.Devices.Enumeration DevicePicker |  |
| `app_function` | `AppFunctionManager` | `IAppFunctionManager` | [1007](https://github.com/msft-mirror-aosp/platform.frameworks.base/blob/android-16.0.0_r4/core/java/android/app/SystemServiceRegistry.java#L1007) | **missing** |   |  |  |
| `user_recovery` | `UserRecoveryManager` | `IUserRecoveryManager` | [1024](https://github.com/msft-mirror-aosp/platform.frameworks.base/blob/android-16.0.0_r4/core/java/android/app/SystemServiceRegistry.java#L1024) | **missing** |   |  |  |
| `virtualdevice` | `VirtualDeviceManager` | `IVirtualDeviceManager` | [1039](https://github.com/msft-mirror-aosp/platform.frameworks.base/blob/android-16.0.0_r4/core/java/android/app/SystemServiceRegistry.java#L1039) | **missing** |   |  |  |
| `consumer_ir` | `ConsumerIrManager` |  | [1053](https://github.com/msft-mirror-aosp/platform.frameworks.base/blob/android-16.0.0_r4/core/java/android/app/SystemServiceRegistry.java#L1053) | **missing** |  correctly absent | — |  |
| `trust` | `TrustManager` |  | [1060](https://github.com/msft-mirror-aosp/platform.frameworks.base/blob/android-16.0.0_r4/core/java/android/app/SystemServiceRegistry.java#L1060) | **stand-in** | [Services.java:307](../../app/java/com/gesher/server/Services.java#L307) DeviceServices.TrustService: device-credential state only | Windows Hello availability | #340 |
| `fingerprint` | `FingerprintManager` | `IFingerprintService` | [1068](https://github.com/msft-mirror-aosp/platform.frameworks.base/blob/android-16.0.0_r4/core/java/android/app/SystemServiceRegistry.java#L1068) | **missing** |  correctly absent without FEATURE_FINGERPRINT; Windows Hello names no modality (see ADR in #340) | — (Windows Hello does not expose fingerprint as a key-bound authenticator) |  |
| `face` | `FaceManager` | `IFaceService` | [1082](https://github.com/msft-mirror-aosp/platform.frameworks.base/blob/android-16.0.0_r4/core/java/android/app/SystemServiceRegistry.java#L1082) | **missing** |  correctly absent | — |  |
| `iris` | `IrisManager` | `IIrisService` | [1098](https://github.com/msft-mirror-aosp/platform.frameworks.base/blob/android-16.0.0_r4/core/java/android/app/SystemServiceRegistry.java#L1098) | **missing** |  correctly absent | — |  |
| `biometric` | `BiometricManager` | `IAuthService` | [1110](https://github.com/msft-mirror-aosp/platform.frameworks.base/blob/android-16.0.0_r4/core/java/android/app/SystemServiceRegistry.java#L1110) | **missing** |  IAuthService "auth" not registered: BiometricManager.canAuthenticate fails | Windows Hello UserConsentVerifier (device credential only) | #340 (phase 1), #366 (phase 2) |
| `authentication_policy` | `AuthenticationPolicyManager` | `IAuthenticationPolicyService` | [1123](https://github.com/msft-mirror-aosp/platform.frameworks.base/blob/android-16.0.0_r4/core/java/android/app/SystemServiceRegistry.java#L1123) | **missing** |   |  |  |
| `tv_interactive_app` | `TvInteractiveAppManager` | `ITvInteractiveAppManager` | [1137](https://github.com/msft-mirror-aosp/platform.frameworks.base/blob/android-16.0.0_r4/core/java/android/app/SystemServiceRegistry.java#L1137) | **missing** |   |  |  |
| `tv_ad` | `TvAdManager` | `ITvAdManager` | [1149](https://github.com/msft-mirror-aosp/platform.frameworks.base/blob/android-16.0.0_r4/core/java/android/app/SystemServiceRegistry.java#L1149) | **missing** |   |  |  |
| `tv_input` | `TvInputManager` | `ITvInputManager` | [1161](https://github.com/msft-mirror-aosp/platform.frameworks.base/blob/android-16.0.0_r4/core/java/android/app/SystemServiceRegistry.java#L1161) | **missing** |   |  |  |
| `tv_tuner_resource_mgr` | `TunerResourceManager` | `ITunerResourceManager` | [1170](https://github.com/msft-mirror-aosp/platform.frameworks.base/blob/android-16.0.0_r4/core/java/android/app/SystemServiceRegistry.java#L1170) | **missing** |   |  |  |
| `network_score` | `NetworkScoreManager` |  | [1181](https://github.com/msft-mirror-aosp/platform.frameworks.base/blob/android-16.0.0_r4/core/java/android/app/SystemServiceRegistry.java#L1181) | **missing** |   |  |  |
| `usagestats` | `UsageStatsManager` | `IUsageStatsManager` | [1188](https://github.com/msft-mirror-aosp/platform.frameworks.base/blob/android-16.0.0_r4/core/java/android/app/SystemServiceRegistry.java#L1188) | **implemented** | [Services.java:280](../../app/java/com/gesher/server/Services.java#L280) DesktopUsageStatsService |  |  |
| `persistent_data_block` | `PersistentDataBlockManager` | `IPersistentDataBlockService` | [1197](https://github.com/msft-mirror-aosp/platform.frameworks.base/blob/android-16.0.0_r4/core/java/android/app/SystemServiceRegistry.java#L1197) | **missing** |   |  |  |
| `oem_lock` | `OemLockManager` | `IOemLockService` | [1213](https://github.com/msft-mirror-aosp/platform.frameworks.base/blob/android-16.0.0_r4/core/java/android/app/SystemServiceRegistry.java#L1213) | **missing** |   |  |  |
| `media_projection` | `MediaProjectionManager` |  | [1227](https://github.com/msft-mirror-aosp/platform.frameworks.base/blob/android-16.0.0_r4/core/java/android/app/SystemServiceRegistry.java#L1227) | **missing** |  screen capture requests fail | Windows.Graphics.Capture (GraphicsCapturePicker) |  |
| `appwidget` | `AppWidgetManager` | `IAppWidgetService` | [1234](https://github.com/msft-mirror-aosp/platform.frameworks.base/blob/android-16.0.0_r4/core/java/android/app/SystemServiceRegistry.java#L1234) | **stand-in** | [Services.java:193](../../app/java/com/gesher/server/Services.java#L193) DeviceServices.AppWidgetService: no host | Windows Widgets board (no public third-party host API) |  |
| `midi` | `MidiManager` | `IMidiManager` | [1243](https://github.com/msft-mirror-aosp/platform.frameworks.base/blob/android-16.0.0_r4/core/java/android/app/SystemServiceRegistry.java#L1243) | **missing** |   | Windows.Devices.Midi |  |
| `broadcastradio` | `RadioManager` |  | [1251](https://github.com/msft-mirror-aosp/platform.frameworks.base/blob/android-16.0.0_r4/core/java/android/app/SystemServiceRegistry.java#L1251) | **missing** |   |  |  |
| `hardware_properties` | `HardwarePropertiesManager` | `IHardwarePropertiesManager` | [1258](https://github.com/msft-mirror-aosp/platform.frameworks.base/blob/android-16.0.0_r4/core/java/android/app/SystemServiceRegistry.java#L1258) | **missing** |   |  |  |
| `soundtrigger` | `SoundTriggerManager` | `ISoundTriggerService` | [1268](https://github.com/msft-mirror-aosp/platform.frameworks.base/blob/android-16.0.0_r4/core/java/android/app/SystemServiceRegistry.java#L1268) | **missing** |   |  |  |
| `shortcut` | `ShortcutManager` | `IShortcutService` | [1276](https://github.com/msft-mirror-aosp/platform.frameworks.base/blob/android-16.0.0_r4/core/java/android/app/SystemServiceRegistry.java#L1276) | **implemented** | [Services.java:310](../../app/java/com/gesher/server/Services.java#L310) DesktopShortcutService (Start menu shortcuts) | IShellLink |  |
| `overlay` | `OverlayManager` | `IOverlayManager` | [1284](https://github.com/msft-mirror-aosp/platform.frameworks.base/blob/android-16.0.0_r4/core/java/android/app/SystemServiceRegistry.java#L1284) | **missing** |   |  |  |
| `network_watchlist` | `NetworkWatchlistManager` | `INetworkWatchlistManager` | [1295](https://github.com/msft-mirror-aosp/platform.frameworks.base/blob/android-16.0.0_r4/core/java/android/app/SystemServiceRegistry.java#L1295) | **missing** |   |  |  |
| `systemhealth` | `SystemHealthManager` | `IBatteryStats` | [1306](https://github.com/msft-mirror-aosp/platform.frameworks.base/blob/android-16.0.0_r4/core/java/android/app/SystemServiceRegistry.java#L1306) | **missing** |   |  |  |
| `contexthub` | `ContextHubManager` | `IContextHubService` | [1318](https://github.com/msft-mirror-aosp/platform.frameworks.base/blob/android-16.0.0_r4/core/java/android/app/SystemServiceRegistry.java#L1318) | **missing** |  correctly absent | — |  |
| `incident` | `IncidentManager` |  | [1330](https://github.com/msft-mirror-aosp/platform.frameworks.base/blob/android-16.0.0_r4/core/java/android/app/SystemServiceRegistry.java#L1330) | **missing** |   |  |  |
| `bugreport` | `BugreportManager` | `IDumpstate` | [1337](https://github.com/msft-mirror-aosp/platform.frameworks.base/blob/android-16.0.0_r4/core/java/android/app/SystemServiceRegistry.java#L1337) | **missing** |   |  |  |
| `autofill` | `AutofillManager` | `IAutoFillManager` | [1347](https://github.com/msft-mirror-aosp/platform.frameworks.base/blob/android-16.0.0_r4/core/java/android/app/SystemServiceRegistry.java#L1347) | **missing** |   | Windows Hello passkeys / Credential Manager (no 1:1) |  |
| `credential` | `CredentialManager` | `ICredentialManager` | [1357](https://github.com/msft-mirror-aosp/platform.frameworks.base/blob/android-16.0.0_r4/core/java/android/app/SystemServiceRegistry.java#L1357) | **missing** |  CredentialManager without service: getCredential fails | webauthn.dll (WebAuthNAuthenticatorMakeCredential/GetAssertion) for passkeys |  |
| `music_recognition` | `MusicRecognitionManager` | `IMusicRecognitionManager` | [1370](https://github.com/msft-mirror-aosp/platform.frameworks.base/blob/android-16.0.0_r4/core/java/android/app/SystemServiceRegistry.java#L1370) | **missing** |   |  |  |
| `content_capture` | `ContentCaptureManager` | `IContentCaptureManager` | [1381](https://github.com/msft-mirror-aosp/platform.frameworks.base/blob/android-16.0.0_r4/core/java/android/app/SystemServiceRegistry.java#L1381) | **missing** |   |  |  |
| `translation` | `TranslationManager` | `ITranslationManager` | [1404](https://github.com/msft-mirror-aosp/platform.frameworks.base/blob/android-16.0.0_r4/core/java/android/app/SystemServiceRegistry.java#L1404) | **missing** |   |  |  |
| `ui_translation` | `UiTranslationManager` | `ITranslationManager` | [1418](https://github.com/msft-mirror-aosp/platform.frameworks.base/blob/android-16.0.0_r4/core/java/android/app/SystemServiceRegistry.java#L1418) | **missing** |   |  |  |
| `search_ui` | `SearchUiManager` |  | [1431](https://github.com/msft-mirror-aosp/platform.frameworks.base/blob/android-16.0.0_r4/core/java/android/app/SystemServiceRegistry.java#L1431) | **missing** |   |  |  |
| `smartspace` | `SmartspaceManager` |  | [1441](https://github.com/msft-mirror-aosp/platform.frameworks.base/blob/android-16.0.0_r4/core/java/android/app/SystemServiceRegistry.java#L1441) | **missing** |   |  |  |
| `contextual_search` | `ContextualSearchManager` |  | [1451](https://github.com/msft-mirror-aosp/platform.frameworks.base/blob/android-16.0.0_r4/core/java/android/app/SystemServiceRegistry.java#L1451) | **missing** |   |  |  |
| `app_prediction` | `AppPredictionManager` |  | [1461](https://github.com/msft-mirror-aosp/platform.frameworks.base/blob/android-16.0.0_r4/core/java/android/app/SystemServiceRegistry.java#L1461) | **missing** |   |  |  |
| `content_suggestions` | `ContentSuggestionsManager` | `IContentSuggestionsManager` | [1471](https://github.com/msft-mirror-aosp/platform.frameworks.base/blob/android-16.0.0_r4/core/java/android/app/SystemServiceRegistry.java#L1471) | **missing** |   |  |  |
| `wallpaper_effects_generation` | `WallpaperEffectsGenerationManager` | `IWallpaperEffectsGenerationManager` | [1485](https://github.com/msft-mirror-aosp/platform.frameworks.base/blob/android-16.0.0_r4/core/java/android/app/SystemServiceRegistry.java#L1485) | **missing** |   |  |  |
| `vrmanager` | `VrManager` | `IVrManager` | [1499](https://github.com/msft-mirror-aosp/platform.frameworks.base/blob/android-16.0.0_r4/core/java/android/app/SystemServiceRegistry.java#L1499) | **missing** |   |  |  |
| `task_continuity` | `TaskContinuityManager` | `ITaskContinuityManager` | [1508](https://github.com/msft-mirror-aosp/platform.frameworks.base/blob/android-16.0.0_r4/core/java/android/app/SystemServiceRegistry.java#L1508) | **missing** |   |  |  |
| `universal_clipboard` | `UniversalClipboardManager` | `IUniversalClipboardManager` | [1523](https://github.com/msft-mirror-aosp/platform.frameworks.base/blob/android-16.0.0_r4/core/java/android/app/SystemServiceRegistry.java#L1523) | **missing** |   |  |  |
| `crossprofileapps` | `CrossProfileApps` | `ICrossProfileApps` | [1537](https://github.com/msft-mirror-aosp/platform.frameworks.base/blob/android-16.0.0_r4/core/java/android/app/SystemServiceRegistry.java#L1537) | **implemented** | [Services.java:324](../../app/java/com/gesher/server/Services.java#L324)  |  |  |
| `slice` | `SliceManager` |  | [1549](https://github.com/msft-mirror-aosp/platform.frameworks.base/blob/android-16.0.0_r4/core/java/android/app/SystemServiceRegistry.java#L1549) | **missing** |   |  |  |
| `time_detector` | `TimeDetector` |  | [1559](https://github.com/msft-mirror-aosp/platform.frameworks.base/blob/android-16.0.0_r4/core/java/android/app/SystemServiceRegistry.java#L1559) | **missing** |   |  |  |
| `time_zone_detector` | `TimeZoneDetector` |  | [1567](https://github.com/msft-mirror-aosp/platform.frameworks.base/blob/android-16.0.0_r4/core/java/android/app/SystemServiceRegistry.java#L1567) | **missing** |   |  |  |
| `time_manager` | `TimeManager` |  | [1575](https://github.com/msft-mirror-aosp/platform.frameworks.base/blob/android-16.0.0_r4/core/java/android/app/SystemServiceRegistry.java#L1575) | **missing** |   |  |  |
| `permission` | `PermissionManager` |  | [1583](https://github.com/msft-mirror-aosp/platform.frameworks.base/blob/android-16.0.0_r4/core/java/android/app/SystemServiceRegistry.java#L1583) | **missing** |   |  |  |
| `legacy_permission` | `LegacyPermissionManager` |  | [1591](https://github.com/msft-mirror-aosp/platform.frameworks.base/blob/android-16.0.0_r4/core/java/android/app/SystemServiceRegistry.java#L1591) | **missing** |   |  |  |
| `permission_controller` | `PermissionControllerManager` |  | [1599](https://github.com/msft-mirror-aosp/platform.frameworks.base/blob/android-16.0.0_r4/core/java/android/app/SystemServiceRegistry.java#L1599) | **missing** |   |  |  |
| `permission_checker` | `PermissionCheckerManager` |  | [1607](https://github.com/msft-mirror-aosp/platform.frameworks.base/blob/android-16.0.0_r4/core/java/android/app/SystemServiceRegistry.java#L1607) | **implemented** | [Services.java:187](../../app/java/com/gesher/server/Services.java#L187)  |  |  |
| `permission_enforcer` | `PermissionEnforcer` |  | [1615](https://github.com/msft-mirror-aosp/platform.frameworks.base/blob/android-16.0.0_r4/core/java/android/app/SystemServiceRegistry.java#L1615) | **missing** |   |  |  |
| `dynamic_system` | `DynamicSystemManager` | `IDynamicSystemService` | [1623](https://github.com/msft-mirror-aosp/platform.frameworks.base/blob/android-16.0.0_r4/core/java/android/app/SystemServiceRegistry.java#L1623) | **missing** |   |  |  |
| `batterystats` | `BatteryStatsManager` | `IBatteryStats` | [1634](https://github.com/msft-mirror-aosp/platform.frameworks.base/blob/android-16.0.0_r4/core/java/android/app/SystemServiceRegistry.java#L1634) | **missing** |   |  |  |
| `dataloader_manager` | `DataLoaderManager` | `IDataLoaderManager` | [1644](https://github.com/msft-mirror-aosp/platform.frameworks.base/blob/android-16.0.0_r4/core/java/android/app/SystemServiceRegistry.java#L1644) | **missing** |   |  |  |
| `lights` | `LightsManager` |  | [1653](https://github.com/msft-mirror-aosp/platform.frameworks.base/blob/android-16.0.0_r4/core/java/android/app/SystemServiceRegistry.java#L1653) | **missing** |   | Windows.Devices.Lights (LampArray) |  |
| `locale` | `LocaleManager` | `ILocaleManager` | [1660](https://github.com/msft-mirror-aosp/platform.frameworks.base/blob/android-16.0.0_r4/core/java/android/app/SystemServiceRegistry.java#L1660) | **implemented** | [Services.java:229](../../app/java/com/gesher/server/Services.java#L229)  | GlobalizationPreferences |  |
| `incremental` | `IncrementalManager` | `IIncrementalService` | [1668](https://github.com/msft-mirror-aosp/platform.frameworks.base/blob/android-16.0.0_r4/core/java/android/app/SystemServiceRegistry.java#L1668) | **missing** |   |  |  |
| `file_integrity` | `FileIntegrityManager` | `IFileIntegrityService` | [1680](https://github.com/msft-mirror-aosp/platform.frameworks.base/blob/android-16.0.0_r4/core/java/android/app/SystemServiceRegistry.java#L1680) | **missing** |   |  |  |
| `attestation_verification` | `AttestationVerificationManager` | `IAttestationVerificationManagerService` | [1691](https://github.com/msft-mirror-aosp/platform.frameworks.base/blob/android-16.0.0_r4/core/java/android/app/SystemServiceRegistry.java#L1691) | **missing** |   |  |  |
| `app_hibernation` | `AppHibernationManager` |  | [1702](https://github.com/msft-mirror-aosp/platform.frameworks.base/blob/android-16.0.0_r4/core/java/android/app/SystemServiceRegistry.java#L1702) | **missing** |   |  |  |
| `dream` | `DreamManager` |  | [1709](https://github.com/msft-mirror-aosp/platform.frameworks.base/blob/android-16.0.0_r4/core/java/android/app/SystemServiceRegistry.java#L1709) | **missing** |   |  |  |
| `device_state` | `DeviceStateManager` |  | [1716](https://github.com/msft-mirror-aosp/platform.frameworks.base/blob/android-16.0.0_r4/core/java/android/app/SystemServiceRegistry.java#L1716) | **missing** |   |  |  |
| `media_metrics` | `MediaMetricsManager` | `IMediaMetricsManager` | [1723](https://github.com/msft-mirror-aosp/platform.frameworks.base/blob/android-16.0.0_r4/core/java/android/app/SystemServiceRegistry.java#L1723) | **missing** |   |  |  |
| `game` | `GameManager` | `IGameManagerService` | [1735](https://github.com/msft-mirror-aosp/platform.frameworks.base/blob/android-16.0.0_r4/core/java/android/app/SystemServiceRegistry.java#L1735) | **missing** |   |  |  |
| `domain_verification` | `DomainVerificationManager` | `IDomainVerificationManager` | [1761](https://github.com/msft-mirror-aosp/platform.frameworks.base/blob/android-16.0.0_r4/core/java/android/app/SystemServiceRegistry.java#L1761) | **stand-in** | [Services.java:316](../../app/java/com/gesher/server/Services.java#L316) DeviceServices.DomainVerificationService |  |  |
| `display_hash` | `DisplayHashManager` |  | [1774](https://github.com/msft-mirror-aosp/platform.frameworks.base/blob/android-16.0.0_r4/core/java/android/app/SystemServiceRegistry.java#L1774) | **missing** |   |  |  |
| `ambient_context` | `AmbientContextManager` | `IAmbientContextManager` | [1782](https://github.com/msft-mirror-aosp/platform.frameworks.base/blob/android-16.0.0_r4/core/java/android/app/SystemServiceRegistry.java#L1782) | **missing** |   |  |  |
| `wearable_sensing` | `WearableSensingManager` | `IWearableSensingManager` | [1794](https://github.com/msft-mirror-aosp/platform.frameworks.base/blob/android-16.0.0_r4/core/java/android/app/SystemServiceRegistry.java#L1794) | **missing** |   |  |  |
| `grammatical_inflection` | `GrammaticalInflectionManager` | `IGrammaticalInflectionManager` | [1815](https://github.com/msft-mirror-aosp/platform.frameworks.base/blob/android-16.0.0_r4/core/java/android/app/SystemServiceRegistry.java#L1815) | **implemented** | [Services.java:233](../../app/java/com/gesher/server/Services.java#L233)  |  |  |
| `shared_connectivity` | `SharedConnectivityManager` |  | [1826](https://github.com/msft-mirror-aosp/platform.frameworks.base/blob/android-16.0.0_r4/core/java/android/app/SystemServiceRegistry.java#L1826) | **missing** |   |  |  |
| `keystore` | `KeyStoreManager` |  | [1834](https://github.com/msft-mirror-aosp/platform.frameworks.base/blob/android-16.0.0_r4/core/java/android/app/SystemServiceRegistry.java#L1834) | **missing** |   |  |  |
| `contact_keys` | `E2eeContactKeysManager` |  | [1845](https://github.com/msft-mirror-aosp/platform.frameworks.base/blob/android-16.0.0_r4/core/java/android/app/SystemServiceRegistry.java#L1845) | **missing** |   |  |  |
| `supervision` | `SupervisionManager` | `ISupervisionManager` | [1857](https://github.com/msft-mirror-aosp/platform.frameworks.base/blob/android-16.0.0_r4/core/java/android/app/SystemServiceRegistry.java#L1857) | **missing** |   |  |  |
| `advanced_protection` | `AdvancedProtectionManager` | `IAdvancedProtectionService` | [1873](https://github.com/msft-mirror-aosp/platform.frameworks.base/blob/android-16.0.0_r4/core/java/android/app/SystemServiceRegistry.java#L1873) | **missing** |   |  |  |
| `background_install_control` | `BackgroundInstallControlManager` |  | [1894](https://github.com/msft-mirror-aosp/platform.frameworks.base/blob/android-16.0.0_r4/core/java/android/app/SystemServiceRegistry.java#L1894) | **missing** |   |  |  |
| `media_quality` | `MediaQualityManager` |  | [1903](https://github.com/msft-mirror-aosp/platform.frameworks.base/blob/android-16.0.0_r4/core/java/android/app/SystemServiceRegistry.java#L1903) | **missing** |   |  |  |
| `intrusion_detection` | `IntrusionDetectionManager` | `IIntrusionDetectionService` | [1916](https://github.com/msft-mirror-aosp/platform.frameworks.base/blob/android-16.0.0_r4/core/java/android/app/SystemServiceRegistry.java#L1916) | **missing** |   |  |  |
| `chooser` | `ChooserManager` |  | [1934](https://github.com/msft-mirror-aosp/platform.frameworks.base/blob/android-16.0.0_r4/core/java/android/app/SystemServiceRegistry.java#L1934) | **missing** |   |  |  |

## 2. Services registered elsewhere

**Mainline module initializers.** `SystemServiceRegistry` calls these
(`ConnectivityFrameworkInitializer`, `WifiFrameworkInitializer`,
`BluetoothFrameworkInitializer`, `TelephonyFrameworkInitializer`,
`JobSchedulerFrameworkInitializer`, `MediaFrameworkInitializer`, and others; see
[SSR line 1954](https://github.com/msft-mirror-aosp/platform.frameworks.base/blob/android-16.0.0_r4/core/java/android/app/SystemServiceRegistry.java#L1954)):

| Service | Gesher | Code / note | Windows backend | In flight |
| --- | --- | --- | --- | --- |
| `connectivity` | **implemented** | `ConnectivityService` (docs/network.md) | Windows.Networking.Connectivity, NLM | #271 (observation lifetime) |
| `wifi` | **implemented** (partial) | `WifiManager` over the internal `gesher.wifi` Binder (`IWindowsWifi`, docs/wifi.md) | Native Wifi (`WlanEnumInterfaces`, `WlanGetNetworkBssList`) | #402/#403 closed unmerged; #421 declares `android.hardware.wifi` from real WLAN |
| `bluetooth_manager` | **implemented** | `BluetoothManagerService` as `gesher.bluetooth` (docs/bluetooth.md) | Winsock AF_BTH, Windows.Devices.Bluetooth | #381 (RFCOMM/SDP fixes) |
| `phone`, `isub`, `iphonesubinfo` | **stand-in** | `DeviceServices.TelephonyService` and related: no SIM, no modem | Windows.Networking.NetworkOperators (`MobileBroadbandModem`) | #400 closed unmerged; #421 (cellular from real hardware) |
| `jobscheduler` | **implemented** | `JobSchedulerService` | — | |
| `blob_store`, `rollback` | **implemented** | `BlobStoreService`, `RollbackManagerService` | — | |
| `media_session` | **implemented** | `MediaSessionService` | Windows.Media.SystemMediaTransportControls | |
| `nfc` | **missing** | placeholder classes `app/java/android/nfc/*`; `NfcAdapter.getDefaultAdapter()` is null without the feature, correctly absent | Windows.Devices.SmartCards / Proximity, only where real NFC hardware exists | |
| `role`, `appsearch`, `statsmanager`, `uwb`, `safety_center`, `health connect`, `adservices`, `sdk_sandbox`, `ranging`, `nearby` | **missing** | absent, so managers fall back to their no-service answers | — | |

**Binder services that clients look up directly by name:**

| Name | Client | Gesher | Code |
| --- | --- | --- | --- |
| `media.camera` | `CameraManager` (`ICameraService`) | **implemented** | `CameraService` over Media Foundation (docs/devices.md) |
| `speech_recognition` | `SpeechRecognizer` | **implemented** (manager only) | `SpeechRecognitionManagerService` binds an installed `RecognitionService`. There is no Windows engine package, so recognition reports no recognizer (see ranked list, #2) |
| `mount` | `StorageManager` | **implemented** | `Services.java` |
| `package`, `permissionmgr`, `permission_checker`, `device_identifiers` | framework | **implemented / stand-in** | `Services.java` |
| `auth` | `BiometricManager`, `BiometricPrompt` | **missing** | #340 / #366 |

## 3. Content providers

| Authority | Contract | Gesher | Code / note | Windows backend / data | In flight |
| --- | --- | --- | --- | --- | --- |
| `settings` | `Settings.System/Secure/Global` | **implemented** | `SettingsProvider` | Windows settings where the meaning matches (night mode, locale) | |
| `com.android.contacts` | `ContactsContract` | **implemented** | `ContactsProvider` (SQLite, empty on a clean device), merged from ztcebuck's #295 on 2026-11-23 | own SQLite. Before syncing with Windows.ApplicationModel.Contacts, check whether it works without package identity | |
| `call_log` | `CallLog.Calls` | **implemented** | `CallLogProvider` (SQLite, `READ/WRITE_CALL_LOG`) | own SQLite | |
| `com.gesher.documents` | `DocumentsContract` (SAF) | **implemented** | `DocumentsStorageProvider` + `DocumentPicker` (Windows file dialogs) | IFileOpenDialog / IFileSaveDialog | |
| `media` | `MediaStore` | **missing** | `content://media` is unknown | index of the shared volume. Thumbnails: IShellItemImageFactory | #450 |
| `downloads` | `DownloadManager`, `Downloads.Impl` | **missing** | `enqueue` fails with "Unknown URL content://downloads/my_downloads" | WinHTTP / sockets in the system server | #416 |
| `user_dictionary` | `UserDictionary.Words` | **missing** | | own SQLite. Windows has no public user-dictionary API (ISpellChecker::Add is per-language word lists) | #122 (palmoni5) |
| `com.android.calendar` | `CalendarContract` | **missing** | | own SQLite first. Before using Windows.ApplicationModel.Appointments, check whether it works without package identity and capabilities | — (ranked #11) |
| `sms`, `mms`, `mms-sms` | `Telephony.Sms/Mms` | **missing** | correctly absent without telephony | — | |
| `com.android.blockednumber` | `BlockedNumberContract` | **missing** | | own SQLite | |
| `com.android.voicemail` | `VoicemailContract` | **missing** | correctly absent | — | |
| `media` picker (`content://media/picker`) | photo picker | **implemented** (different URIs) | `ACTION_PICK_IMAGES` returns `content://com.gesher.documents` SAF URIs with grants (docs/services.md) | IFileOpenDialog | |

## 4. Intents

| Intent | Gesher on main | Code | Windows backend | Next step |
| --- | --- | --- | --- | --- |
| `ACTION_CHOOSER` / `ACTION_SEND` | Gesher's chooser lists installed Android activities, and the selected one gets the payload and grants | `IntentChooser` (docs/intent-chooser.md) | Windows Share: `IDataTransferManagerInterop::ShowShareUIForWindow` | ranked #3: offer real Windows share targets in the chooser |
| `ACTION_VIEW` http/https | an Android browser if installed, else the Windows default browser | `ActivityTaskManagerService` (`sOpenExternalUrl`), `BrowserPackageSupport` | `ShellExecute` / `IApplicationActivationManager` | |
| `ACTION_VIEW` mailto | an implicit request with no Android handler goes to the Windows mail handler | `ActivityTaskManagerService.canDelegateExternalUrl` | registered `mailto:` protocol handler | |
| `ACTION_SENDTO` mailto, `ACTION_SEND` with `message/rfc822` | **missing**: only VIEW is delegated, so these give `ActivityNotFoundException` without an Android mail app | — | `mailto:` with to/cc/subject/body, no attachments (MAPI `MAPISendMailW` for attachments) | ranked #6 |
| `ACTION_DIAL` / `ACTION_VIEW` tel:, sms:, geo: | **missing**: `ActivityNotFoundException` (the AOSP answer without a dialer, messaging or maps app). `AppShell` treats them as system schemes | — | the Windows protocol handler, only when one is registered (`AssocQueryStringW`), e.g. Phone Link, Maps | ranked #12 |
| `MediaStore.ACTION_IMAGE_CAPTURE` | **implemented**: `gesher-camera.apk` is installed when Media Foundation reports cameras | `CameraApp`, `app/gesher-camera` | Media Foundation | `ACTION_VIDEO_CAPTURE` is not declared by the camera app (missing) |
| `ACTION_OPEN_DOCUMENT`, `CREATE_DOCUMENT`, `OPEN_DOCUMENT_TREE`, `GET_CONTENT`, `ACTION_PICK_IMAGES` | **implemented** | `DocumentPicker`, `DocumentsStorageProvider` | IFileOpenDialog / IFileSaveDialog | |
| `ACTION_PICK` contacts | **missing**: no picker activity over `ContactsProvider` | — | Gesher dialog over the local provider (no Windows contacts source) | |
| `Settings.ACTION_*` | **implemented** for mapped screens: fixed `ms-settings:` pages and the Control Center | `SettingsIntents`, `ControlCenter` | `ms-settings:` URIs | |
| `RecognizerIntent.ACTION_RECOGNIZE_SPEECH` | **missing**: no RecognitionService engine | — | Windows.Media.SpeechRecognition | ranked #2 |
| `TextToSpeech.Engine.ACTION_CHECK_TTS_DATA`, engine intent | **missing** on main | — | Windows.Media.SpeechSynthesis | #451 |
| `AlarmClock.ACTION_SET_ALARM`, `CalendarContract` `ACTION_INSERT` | **missing** | — | Windows Clock has no public API; calendar via the local provider | |

## 5. In flight (upstream PRs, open unless marked)

| PR | Author | Bridge | State on 2026-11-24 |
| --- | --- | --- | --- |
| #340 | dudua99 | `IAuthService` registered with AOSP's sensor-less answers (phase 1) | open. Its ADR number 0091 now collides with upstream's `0091-apk-bundle-selection.md`, so renumber before merging |
| #366 | dudua99 | Windows Hello backend for device-credential confirmation (phase 2, stacked on #340) | open |
| #416 | dudua99 | `content://downloads` + DownloadManager in the system server | open. Adds `ActivityManagerService.providers()`, which `new_bridge.py provider` deliberately does not rely on |
| #450 | dudua99 | `content://media` MediaStore index over the shared volume | open |
| #451 | dudua99 | TextToSpeech engine over Windows voices (`gesher-tts.apk`) | open. Adds `winrt::CreateString` to `winrt.h`, as #366 does. `winrt_await.h` uses its own `bridge::HString`, so neither conflicts |
| #452 | dudua99 | PrintManager to Windows printers | open |
| #122 | palmoni5 | UserDictionary provider (SQLite, authenticated) | open |
| #149 / #158 / #164 | palmoni5 | NSD resolution, registration, subscriptions over Windows DNS-SD | open |
| #245 | palmoni5 | NDK sensor queues over the Windows sensor hub | open |
| #414 | palmoni5 | USB storage | open |
| #421 | palmoni5 | System features from real hardware (sensors, Wi-Fi, telephony, GLES 3.0) | open. It supersedes #396 and #397 (closed unmerged) |
| #400 | palmoni5 | Telephony over a Windows cellular modem (read-only) | closed unmerged |
| #402 / #403 | palmoni5 | Wi-Fi part 1 / part 2 | closed unmerged |
| #385 | palmoni5 | APKM / APK+ split packages | merged 2026-11-23 |
| #295 | ztcebuck | SQLite ContactsProvider | merged 2026-11-23 |
| #268, #429 | ztcebuck, palmoni5 | NETLINK_ROUTE sockets | open |
| #398 | ARI212121 | speech session quota and error contracts | open |

**Open scope question (upstream code, not changed here).** `compat/devices/sensors.cc`
lists a synthetic "Gesher Stationary Accelerometer" when Windows has no motion sensor.
docs/devices.md calls it a maintainer-approved desktop default. CONTRIBUTING.md says
synthetic inputs must not become production defaults or be presented as real hardware,
and that maintainer approval does not waive this. A reviewer applying the policy would
treat it as unresolved. The Android answer without an accelerometer is no
`TYPE_ACCELEROMETER` sensor.

## 6. The next 20 bridges

Ranked by user value × feasibility × truthfulness. Value is how many common apps reach
the contract. Feasibility is a public Windows API reachable from the system server with
no package identity. Truthfulness is whether Windows' answer means the same thing as
Android's, so no result has to be invented. In-flight PRs (#340/#366, #416, #450, #451,
#452, #122, NSD, #245) are excluded: landing them comes first.

| # | Bridge | Android contract | Windows API | What the app sees |
| --- | --- | --- | --- | --- |
| 1 | Passkeys and Credential Manager | `CredentialManager` (`credential`, `ICredentialManager`) for public-key credentials | `webauthn.dll`: `WebAuthNAuthenticatorMakeCredential` / `GetAssertion`, owned by the app's HWND | `createCredential` / `getCredential` return a real WebAuthn response that Windows Hello signs. Without an authenticator, `CreateCredentialNoCreateOptionException` / `NoCredentialException`, never a synthetic credential |
| 2 | Speech recognition engine | `RecognitionService` package (+ `ACTION_RECOGNIZE_SPEECH`), bound by `SpeechRecognitionManagerService` | Windows.Media.SpeechRecognition.SpeechRecognizer (continuous dictation) | `onResults` with Windows' hypotheses and confidence. With no recognizer language installed or microphone access denied by Windows privacy, `ERROR_LANGUAGE_UNAVAILABLE` / `ERROR_INSUFFICIENT_PERMISSIONS`. The package is installed only when Windows has a recognizer |
| 3 | Windows Share targets | `ACTION_SEND` / `ACTION_SEND_MULTIPLE` through `ACTION_CHOOSER` | `IDataTransferManagerInterop::ShowShareUIForWindow`, DataPackage with text, URIs and files read through the caller's grants | a "Windows apps" row in the chooser. The payload goes to the target the user picks. Cancel is `RESULT_CANCELED` / no launch, as the chooser does |
| 4 | Screen capture | `MediaProjectionManager` (`media_projection`) | Windows.Graphics.Capture with GraphicsCapturePicker as the consent | `createScreenCaptureIntent` shows the Windows picker. `RESULT_OK` only after the user picks a display or window, then real frames into the VirtualDisplay. Cancel is `RESULT_CANCELED` |
| 5 | Keystore keys in the TPM | `AndroidKeyStore` key generation and signing | NCrypt "Microsoft Platform Crypto Provider" | keys created and used inside the TPM. Software keys when there is no TPM, reported as `SECURITY_LEVEL_SOFTWARE`. No key attestation chain is claimed (attestation is unavailable). Discuss before implementing: whether a TPM-held key may report `SECURITY_LEVEL_TRUSTED_ENVIRONMENT` |
| 6 | Mail compose | `ACTION_SENDTO mailto:`, `ACTION_SEND` `message/rfc822` | the registered `mailto:` handler (`ShellExecute`). `MAPISendMailW` when attachments are present and a MAPI client exists | the user's mail app opens with to/cc/subject/body (and attachments via MAPI). With no handler, `ActivityNotFoundException` |
| 7 | Calendar provider | `CalendarContract` (`com.android.calendar`) | own SQLite (generator: `provider`). Later, optional sync with Windows.ApplicationModel.Appointments if identity allows | an empty local calendar that apps can write and read with AOSP's permissions. No invented events |
| 8 | MIDI | `MidiManager` (`midi`, `IMidiManager`) | Windows.Devices.Midi (MidiInPort / MidiOutPort) | real USB/BLE MIDI devices in `getDevices()` and their messages. None connected means an empty list |
| 9 | Captioning preferences | `CaptioningManager` (`captioning`) | Windows.Media.ClosedCaptioning.ClosedCaptionProperties | `isEnabled`, font scale and colors as the user set them in Windows. Unknown values give `CaptionStyle` defaults |
| 10 | Wallpaper | `WallpaperManager` (`wallpaper`, `IWallpaperManager`) | `IDesktopWallpaper` (read and set, per monitor) | `getDrawable` is the real desktop image. `setBitmap` changes the Windows desktop with `SET_WALLPAPER`. Unsupported operations (lock screen without an API, live wallpapers) give AOSP's not-supported answers |
| 11 | Audio device volume | `AudioDeviceVolumeManager`, `AudioManager` per-device volume | `IAudioEndpointVolume`, `IMMNotificationClient` | real per-endpoint volume and mute, with change callbacks |
| 12 | Phone, SMS and map links | `ACTION_DIAL`/`VIEW tel:`, `sms:`, `geo:` | `AssocQueryStringW` + `ShellExecute` of the registered handler (Phone Link, Maps) | starts the Windows handler only when one is registered. Otherwise `ActivityNotFoundException` (AOSP without such an app) |
| 13 | Country detection | `CountryDetector` (`country_detector`) | `GlobalizationPreferences.HomeGeographicRegion` / `GetUserGeoID` | `Country` with source `COUNTRY_SOURCE_LOCALE`, which is truthful because it is a preference and not a detection. Location-based detection only from real geolocation |
| 14 | Companion device pairing | `CompanionDeviceManager` (`companiondevice`) | Windows.Devices.Enumeration.DevicePicker + Bluetooth pairing | the association dialog lists real nearby devices. `onAssociationCreated` only after the user picks one |
| 15 | Network policy / metered | `NetworkPolicyManager`, `ConnectivityManager.isActiveNetworkMetered`, `RESTRICT_BACKGROUND` | Windows.Networking.Connectivity `ConnectionCost` + Data Saver state | metered and restrict-background state as Windows reports it |
| 16 | Lights | `LightsManager` (`lights`) | Windows.Devices.Lights.LampArray (Dynamic Lighting) | real lamps in `getLights()`. None means an empty list |
| 17 | Video capture | `MediaStore.ACTION_VIDEO_CAPTURE` | Media Foundation capture + MF sink writer (camera app) | a real recorded video at `EXTRA_OUTPUT`. No camera means no resolver, `ActivityNotFoundException` |
| 18 | Font manager | `FontManager` (`font`) system font list | DirectWrite `IDWriteFontCollection` (system collection) | `getFontConfig` lists real Windows fonts with their files (read-only). Updates are unsupported |
| 19 | Accessibility (first step) | `AccessibilityManager` state (`accessibility`) | `SystemParametersInfo(SPI_GETSCREENREADER)`, UIA client detection, high contrast | `isTouchExplorationEnabled` / `isEnabled` reflect a real running screen reader. A full UIA bridge comes later |
| 20 | Tethering state | `TetheringManager` (`tethering`) read-only | Windows.Networking.NetworkOperators.NetworkOperatorTetheringManager | real hotspot state and clients. `startTethering` only through Windows and only when allowed, otherwise `TETHER_ERROR_UNSUPPORTED` |

For a ranked bridge, start with `tools/new_bridge.py`:
`service` for 1, 4, 8, 9, 10, 11, 13, 14, 16, 18, 19 and 20, `provider` for 7, and by
hand for the engine packages (2, 17) and the intents (3, 6, 12).
