// Copyright (C) 2026 The Gesher Authors
// SPDX-License-Identifier: Apache-2.0

// Gesher (devices track): Windows' Share UI for an Android ACTION_SEND chooser
// (docs/windows-share.md). The system server's chooser offers it as a system
// share target. The content is the application's own payload: text, HTML, a
// title and copies of content:// streams the sender could delegate.
//
// Windows.ApplicationModel.DataTransfer is reached through its ABI
// (share_abi.h).
#pragma once

#include <windows.h>
#include <objbase.h>  // IUnknown, which WIN32_LEAN_AND_MEAN leaves out

#include <memory>
#include <string>
#include <vector>

namespace gesher::devices::share {

struct Payload {
  std::wstring title;  // DataPackagePropertySet.Title, which Windows requires
  bool has_text = false;
  std::wstring text;   // DataPackage.SetText
  bool has_html = false;
  std::wstring html;   // an HTML fragment for HtmlFormatHelper.CreateHtmlFormat
  std::vector<std::wstring> files;  // absolute Win32 paths, shared read-only
};

// The payload with its files resolved as StorageFiles. Immutable once made.
struct Content;

// Resolves the payload's files (StorageFile.GetFileFromPathAsync, bounded).
HRESULT Resolve(const Payload& payload, std::shared_ptr<const Content>* content);

// Fills a DataPackage (any interface of Windows.ApplicationModel.DataTransfer.
// DataPackage) with the content.
HRESULT Fill(const std::shared_ptr<const Content>& content, IUnknown* data_package);

// Receives the shared DataPackage's ShareCompleted, ShareCanceled and
// Destroyed events, from any thread.
enum Event : int { kCompleted = 1, kCanceled = 2, kReleased = 3 };
struct Sink {
  virtual ~Sink() = default;
  virtual void On(int event) = 0;
};

// The TypedEventHandler<DataTransferManager, DataRequestedEventArgs> Gesher
// registers: it fills the request's DataPackage with `content` and reports
// that package's events to `sink` (may be null).
HRESULT CreateDataRequestedHandler(std::shared_ptr<const Content> content,
                                   std::shared_ptr<Sink> sink, IUnknown** handler);

// Whether this Windows can show the Share UI for a desktop window
// (DataTransferManager.IsSupported, and a visible window station).
bool Available();

// One Share UI. The state moves from kPreparing to kShowing or kFailed, and
// from kShowing to kEnded when Windows has released the package (completed,
// canceled, destroyed, or kMaxShareMs after showing). Only then may the
// shared files be removed.
enum State : int { kPreparing = 0, kShowing = 1, kEnded = 2, kFailed = 3 };
constexpr DWORD kMaxShareMs = 30 * 60 * 1000;

struct Session;
// Starts the UI on its own STA thread, from a window anchored to the visible
// top-level window of `owner_pid` (none: the primary monitor's work area).
Session* Start(Payload payload, DWORD owner_pid);
// Waits up to `timeout_ms` for a state other than `seen`; *error is the
// failure of kFailed.
int Await(Session* session, int seen, DWORD timeout_ms, HRESULT* error);
// Ends a session that has not shown yet, or stops waiting for Windows to
// release a shown package (the Share UI itself belongs to Windows).
void Cancel(Session* session);
// Joins the session thread and frees the session (call Cancel first unless
// the state is kEnded or kFailed).
void Release(Session* session);

}  // namespace gesher::devices::share
