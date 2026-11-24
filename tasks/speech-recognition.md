# New bridge: Android speech recognition over Windows speech recognition

Branch `feat/speech-recognition-windows`, based on `upstream/main`. Topic for notes branch:
`speech-recognition`. Sibling of the text-to-speech bridge (fork branch
`feat/tts-windows-voices`, upstream PR #451): reuse its engine-package shape, WinRT-over-ABI
style (`compat/devices/speech_win.cc`) and three test layers.

## Contract
`SpeechRecognizer.createSpeechRecognizer` binds a `RecognitionService` (default from
`Settings.Secure.VOICE_RECOGNITION_SERVICE`); `RecognizerIntent.ACTION_RECOGNIZE_SPEECH`
activity. Check what Gesher has on upstream main (there is some `SpeechRecognizer` /
`IRecognitionService` code and merged "speech providers" work in #157: read it first and build
on it, do not duplicate) and what apps observe today.

## Windows backend
`Windows.Media.SpeechRecognition.SpeechRecognizer` (constructor with a `Language`,
`CompileConstraintsAsync` with the dictation topic constraint, `ContinuousRecognitionSession`
`ResultGenerated`/`Completed`, `HypothesisGenerated` for partial results,
`SupportedTopicLanguages` / `SupportedGrammarLanguages`, `RecognitionQualityDegrading`). Establish
from Microsoft docs: which languages have dictation, the online speech privacy setting
requirement and the HRESULT when it is off, microphone consent for unpackaged desktop apps, and
whether desktop (non-UWP) processes can use it without package identity. If it cannot work
without package identity, evaluate SAPI 5 (`ISpRecognizer`, in-proc, installed recognizer
languages) and choose truthfully.

## Requirements
- `RECORD_AUDIO` enforced exactly as Android (`ERROR_INSUFFICIENT_PERMISSIONS` otherwise),
  through Gesher's existing permission and microphone path.
- Languages: only what Windows really has; `ERROR_LANGUAGE_NOT_SUPPORTED` /
  `ERROR_LANGUAGE_UNAVAILABLE` otherwise; `checkRecognitionSupport` answers from real data.
  Hebrew only if Windows offers it.
- Callbacks as AOSP: `onReadyForSpeech`, `onBeginningOfSpeech`, `onRmsChanged` only from real
  levels, `onPartialResults` when requested, `onResults` with `RESULTS_RECOGNITION` and
  `CONFIDENCE_SCORES` from Windows' confidence, `onEndOfSpeech`, errors (`ERROR_NO_MATCH`,
  `ERROR_SPEECH_TIMEOUT`, `ERROR_NETWORK`, `ERROR_SERVER` when Windows reports a service
  failure, `ERROR_RECOGNIZER_BUSY`). `stopListening`, `cancel`, client death.
- `EXTRA_PREFER_OFFLINE` and on-device recognizer APIs answered truthfully.

## Tests
Java host contracts with an isolated test recognizer; Windows host test without microphone use
(enumerate recognizer languages; compiling constraints for an unsupported language fails as
mapped); manual probe `tests/speech/recognize_probe.cc` (listen 5 s in the default language,
print hypotheses and the final result) + `HUMAN_TEST.md`.
