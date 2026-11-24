// Copyright (C) 2026 The Gesher Authors
// SPDX-License-Identifier: Apache-2.0
// Gesher (devices track, docs/bridges/README.md): helpers for new Windows
// bridges written over the Windows Runtime ABI, next to winrt.h:
//  - HString: an owned HSTRING (WindowsCreateString/WindowsDeleteString),
//  - Ref<T>: an owned COM pointer,
//  - CancelToken and Await: waiting for an IAsyncOperation/IAsyncAction with
//    an optional time-out and a cancellation that another thread requests.
//
// Header-only and additive: existing callers keep using winrt::Wait. combase's
// string functions are looked up at run time, as winrt.cc does, so a runtime
// that includes this still starts on Windows editions without them.
//
// Truthfulness (CONTRIBUTING.md): Await reports what Windows reports. A
// cancellation that loses the race with completion returns S_OK, because the
// operation did complete; a canceled or failed operation never returns S_OK.
#pragma once

#include <windows.h>
#include <stdint.h>

#include <atomic>
#include <string>
#include <utility>

#include "winrt.h"

namespace gesher::devices::bridge {

using winrt::HSTRING;
using winrt::IAsyncInfo;

// IAsyncInfo::get_Status values (Windows.Foundation.AsyncStatus).
constexpr int kAsyncStarted = 0;
constexpr int kAsyncCompleted = 1;
constexpr int kAsyncCanceled = 2;
constexpr int kAsyncError = 3;

namespace detail {

struct StringApi {
  HRESULT(WINAPI* create)(const wchar_t* s, UINT32 length, HSTRING* out) = nullptr;
  HRESULT(WINAPI* destroy)(HSTRING s) = nullptr;
  const wchar_t*(WINAPI* raw)(HSTRING s, UINT32* length) = nullptr;
  bool ok = false;
};

template <typename F>
inline void Find(HMODULE module, const char* name, F& f) {
  f = reinterpret_cast<F>(reinterpret_cast<void*>(GetProcAddress(module, name)));
}

inline const StringApi& Strings() {
  static const StringApi api = [] {
    StringApi a;
    HMODULE combase = LoadLibraryExW(L"combase.dll", nullptr, LOAD_LIBRARY_SEARCH_SYSTEM32);
    if (combase == nullptr) return a;
    Find(combase, "WindowsCreateString", a.create);
    Find(combase, "WindowsDeleteString", a.destroy);
    Find(combase, "WindowsGetStringRawBuffer", a.raw);
    a.ok = a.create != nullptr && a.destroy != nullptr && a.raw != nullptr;
    return a;
  }();
  return api;
}

}  // namespace detail

// An owned HSTRING. Empty (null) is the empty string, as in WinRT.
class HString {
 public:
  HString() = default;
  ~HString() { reset(); }
  HString(const HString&) = delete;
  HString& operator=(const HString&) = delete;
  HString(HString&& other) noexcept : s_(std::exchange(other.s_, nullptr)) {}
  HString& operator=(HString&& other) noexcept {
    if (this != &other) {
      reset();
      s_ = std::exchange(other.s_, nullptr);
    }
    return *this;
  }

  // Copies `length` UTF-16 units of `s` into a new HSTRING. E_NOTIMPL when
  // combase has no string functions; E_INVALIDARG above UINT32's range.
  static HRESULT Create(const wchar_t* s, size_t length, HString* out) {
    out->reset();
    const detail::StringApi& api = detail::Strings();
    if (!api.ok) return E_NOTIMPL;
    if (length > 0xFFFFFFFFu) return E_INVALIDARG;
    if (length == 0) return S_OK;
    return api.create(s, static_cast<UINT32>(length), &out->s_);
  }
  static HRESULT Create(const std::wstring& s, HString* out) {
    return Create(s.c_str(), s.size(), out);
  }

  HSTRING get() const { return s_; }
  // For an out parameter: releases the current string first.
  HSTRING* put() {
    reset();
    return &s_;
  }
  void reset() {
    if (s_ != nullptr && detail::Strings().ok) detail::Strings().destroy(s_);
    s_ = nullptr;
  }
  std::wstring str() const {
    const detail::StringApi& api = detail::Strings();
    if (s_ == nullptr || !api.ok) return std::wstring();
    UINT32 length = 0;
    const wchar_t* chars = api.raw(s_, &length);
    return chars != nullptr ? std::wstring(chars, length) : std::wstring();
  }

 private:
  HSTRING s_ = nullptr;
};

// An owned COM pointer.
template <typename T>
class Ref {
 public:
  Ref() = default;
  ~Ref() { reset(); }
  Ref(const Ref&) = delete;
  Ref& operator=(const Ref&) = delete;
  Ref(Ref&& other) noexcept : p_(std::exchange(other.p_, nullptr)) {}
  Ref& operator=(Ref&& other) noexcept {
    if (this != &other) {
      reset();
      p_ = std::exchange(other.p_, nullptr);
    }
    return *this;
  }
  T* get() const { return p_; }
  T* operator->() const { return p_; }
  explicit operator bool() const { return p_ != nullptr; }
  // For an out parameter of type T**.
  T** put() {
    reset();
    return &p_;
  }
  // For an out parameter of type void** (QueryInterface, activation factories).
  void** put_void() { return reinterpret_cast<void**>(put()); }
  void reset() {
    if (p_ != nullptr) p_->Release();
    p_ = nullptr;
  }
  T* detach() { return std::exchange(p_, nullptr); }

 private:
  T* p_ = nullptr;
};

// A cancellation another thread requests (a binder thread handling the app's
// cancel while a worker awaits). Cheap, thread-safe, never reset.
class CancelToken {
 public:
  void Cancel() { canceled_.store(true, std::memory_order_release); }
  bool canceled() const { return canceled_.load(std::memory_order_acquire); }

 private:
  std::atomic<bool> canceled_{false};
};

// No time-out: wait until the operation ends or `cancel` is requested (a user
// prompt may take minutes).
constexpr int64_t kNoTimeout = -1;

// After asking Windows to cancel, how long to wait for the operation to reach
// its final status before giving up on it.
constexpr int64_t kCancelGraceMs = 5000;

// Waits for an IAsyncOperation<T>/IAsyncAction to end, polling its IAsyncInfo
// with a 1 -> 20 ms back-off (as winrt::Wait). When `timeoutMs` (>= 0) passes or
// `cancel` is requested, asks Windows to cancel once and keeps waiting up to
// kCancelGraceMs for the final status. Returns:
//  - S_OK: Completed (call GetResults);
//  - E_ABORT: Canceled because `cancel` was requested;
//  - HRESULT_FROM_WIN32(ERROR_TIMEOUT): canceled (or still running) after the time-out;
//  - the operation's error code when it failed (E_FAIL if it gave none);
//  - a QueryInterface or get_Status failure.
// Does not Close() the operation: the caller still reads its results.
inline HRESULT Await(IUnknown* async, int64_t timeoutMs, const CancelToken* cancel) {
  if (async == nullptr) return E_POINTER;
  Ref<IAsyncInfo> info;
  HRESULT hr = async->QueryInterface(winrt::IID_IAsyncInfo, info.put_void());
  if (FAILED(hr)) return hr;
  const ULONGLONG start = GetTickCount64();
  ULONGLONG cancelAt = 0;
  bool timedOut = false;
  DWORD pause = 1;
  int status = kAsyncStarted;
  for (;;) {
    hr = info->get_Status(&status);
    if (FAILED(hr)) return hr;
    if (status != kAsyncStarted) break;
    const ULONGLONG now = GetTickCount64();
    if (cancelAt == 0) {
      const bool expired = timeoutMs >= 0 && now - start >= static_cast<ULONGLONG>(timeoutMs);
      if (expired || (cancel != nullptr && cancel->canceled())) {
        timedOut = expired;
        cancelAt = now;
        info->Cancel();
      }
    } else if (now - cancelAt >= static_cast<ULONGLONG>(kCancelGraceMs)) {
      // Windows did not settle the canceled operation in time: never a success.
      return timedOut ? HRESULT_FROM_WIN32(ERROR_TIMEOUT) : E_ABORT;
    }
    Sleep(pause);
    if (pause < 20) pause *= 2;
  }
  switch (status) {
    case kAsyncCompleted:
      return S_OK;
    case kAsyncCanceled:
      return timedOut ? HRESULT_FROM_WIN32(ERROR_TIMEOUT) : E_ABORT;
    default: {
      HRESULT code = E_FAIL;
      info->get_ErrorCode(&code);
      return FAILED(code) ? code : E_FAIL;
    }
  }
}

}  // namespace gesher::devices::bridge
