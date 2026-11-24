// Copyright (C) 2026 The Gesher Authors
// SPDX-License-Identifier: Apache-2.0
// Windows host contracts for compat/devices/winrt_await.h (docs/bridges/README.md),
// against the real Windows Runtime and without showing any UI:
//  - HString round-trips UTF-16 through combase, empty is null, moves own once;
//  - Await completes a real IAsyncOperation<int>
//    (UserConsentVerifier.CheckAvailabilityAsync, which never prompts);
//  - a requested cancellation or an expired time-out never reports a success
//    Windows did not report: either the operation's own completion (S_OK, it
//    won the race) or E_ABORT / ERROR_TIMEOUT.

#include <windows.h>
#include <stdio.h>

#include "winrt.h"
#include "winrt_await.h"

using namespace gesher::devices;
using bridge::Await;
using bridge::CancelToken;
using bridge::HString;
using bridge::Ref;

namespace {

int failures, checks;

void Check(bool ok, const char* what) {
  checks++;
  if (!ok) failures++;
  printf("%s %s\n", ok ? "PASS" : "FAIL", what);
}

// windows.security.credentials.ui.idl
struct IUserConsentVerifierStatics : winrt::IInspectable {
  virtual HRESULT STDMETHODCALLTYPE CheckAvailabilityAsync(
      winrt::IAsyncOperation<int>** result) = 0;
  virtual HRESULT STDMETHODCALLTYPE RequestVerificationAsync(
      winrt::HSTRING message, winrt::IAsyncOperation<int>** result) = 0;
};
const IID IID_IUserConsentVerifierStatics = {
    0xAF4F3F91, 0x564C, 0x4DDC, {0xB8, 0xB5, 0x97, 0x34, 0x47, 0x62, 0x7C, 0x65}};

HRESULT StartAvailability(winrt::IAsyncOperation<int>** operation) {
  Ref<IUserConsentVerifierStatics> statics;
  HRESULT hr = winrt::GetActivationFactory(
      L"Windows.Security.Credentials.UI.UserConsentVerifier", IID_IUserConsentVerifierStatics,
      statics.put_void());
  if (FAILED(hr)) return hr;
  return statics->CheckAvailabilityAsync(operation);
}

}  // namespace

int main() {
  // --- HString ---
  const wchar_t text[] = L"Gesher גשר";
  HString s;
  HRESULT hr = HString::Create(text, wcslen(text), &s);
  Check(SUCCEEDED(hr) && s.get() != nullptr, "HString::Create makes an HSTRING");
  Check(s.str() == text, "HString round-trips UTF-16 through combase");
  HString moved(std::move(s));
  Check(s.get() == nullptr && moved.str() == text, "a moved HString has one owner");
  HString empty;
  hr = HString::Create(L"", 0, &empty);
  Check(hr == S_OK && empty.get() == nullptr && empty.str().empty(), "empty is the null HSTRING");

  // --- Await ---
  Check(Await(nullptr, 0, nullptr) == E_POINTER, "Await(nullptr) is E_POINTER");

  Ref<winrt::IAsyncOperation<int>> operation;
  hr = StartAvailability(operation.put());
  Check(SUCCEEDED(hr), "CheckAvailabilityAsync starts");
  if (SUCCEEDED(hr)) {
    hr = Await(operation.get(), bridge::kNoTimeout, nullptr);
    int availability = -1;
    if (hr == S_OK) hr = operation->GetResults(&availability);
    printf("availability=%d hr=0x%08lx\n", availability, static_cast<unsigned long>(hr));
    Check(hr == S_OK && availability >= 0 && availability <= 4,
          "Await completes a real operation with Windows' own result");
  }

  CancelToken token;
  token.Cancel();
  operation.reset();
  hr = StartAvailability(operation.put());
  if (SUCCEEDED(hr)) {
    hr = Await(operation.get(), bridge::kNoTimeout, &token);
    int availability = -1;
    bool completed = hr == S_OK && SUCCEEDED(operation->GetResults(&availability)) &&
                     availability >= 0 && availability <= 4;
    printf("pre-canceled: hr=0x%08lx\n", static_cast<unsigned long>(hr));
    Check(completed || hr == E_ABORT,
          "a requested cancellation is E_ABORT unless Windows completed first");
  }

  operation.reset();
  hr = StartAvailability(operation.put());
  if (SUCCEEDED(hr)) {
    hr = Await(operation.get(), 0, nullptr);
    int availability = -1;
    bool completed = hr == S_OK && SUCCEEDED(operation->GetResults(&availability));
    printf("zero time-out: hr=0x%08lx\n", static_cast<unsigned long>(hr));
    Check(completed || hr == HRESULT_FROM_WIN32(ERROR_TIMEOUT),
          "an expired time-out is ERROR_TIMEOUT unless Windows completed first");
  }

  printf("%d checks, %d failures\n", checks, failures);
  return failures == 0 ? 0 : 1;
}
