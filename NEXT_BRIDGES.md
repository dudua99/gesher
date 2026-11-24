# Next 20 Windows bridges for Gesher

These are ranked by user value × feasibility × truthfulness, on top of
`gesher-runtime/gesher` main at `95fab797` (2026-11-24). Bridges with an upstream PR
already open are excluded, because landing them comes first: #340/#366 (auth and
Windows Hello), #416 (DownloadManager), #450 (MediaStore), #451 (TTS), #452 (print),
#122 (UserDictionary), #149/#158/#164 (NSD) and #245 (NDK sensors).

The source is `docs/bridges/catalog.md` §6 on branch `feat/bridge-kit`, which also has
the full service, provider and intent map with code references. For a ranked
bridge, start with `tools/new_bridge.py`:
`service` for 1, 4, 8, 9, 10, 11, 13, 14, 16, 18, 19 and 20, `provider` for 7, and by
hand for the engine packages (2, 17) and the intents (3, 6, 12).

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

The truthful-capability rule applies to every row (CONTRIBUTING.md): when Windows
lacks the capability, the app gets Android's unavailable answer, never a synthetic
success, capability or consent.
