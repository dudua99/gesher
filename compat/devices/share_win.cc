// Gesher (devices track): Windows' Share UI through its ABI (share_win.h,
// docs/windows-share.md).
//
// IDataTransferManagerInterop::GetForWindow / ShowShareUIForWindow are the
// desktop forms of DataTransferManager.GetForCurrentView / ShowShareUI
// ("except that you specify a window"). The window is a transparent anchor
// owned by the application's window and created on this module's STA thread,
// so DataRequested arrives on the thread that owns the window.

#include "share_win.h"

#include <atomic>
#include <chrono>
#include <condition_variable>
#include <mutex>
#include <new>
#include <thread>
#include <utility>

#include "share_abi.h"
#include "winrt.h"

namespace gesher::devices::share {

using namespace abi;
using winrt::IAsyncOperation;

struct Content {
  Payload payload;
  std::vector<IStorageItem*> items;
  Content() = default;
  Content(const Content&) = delete;
  Content& operator=(const Content&) = delete;
  ~Content() {
    for (IStorageItem* item : items) item->Release();
  }
};

namespace {

constexpr wchar_t kDataTransferManager[] =
    L"Windows.ApplicationModel.DataTransfer.DataTransferManager";
constexpr wchar_t kHtmlFormatHelper[] = L"Windows.ApplicationModel.DataTransfer.HtmlFormatHelper";
constexpr wchar_t kStorageFile[] = L"Windows.Storage.StorageFile";
constexpr wchar_t kAnchorClass[] = L"GesherShareAnchor";
constexpr wchar_t kShareFailed[] = L"This content could not be shared.";
constexpr DWORD kResolveMs = 30 * 1000;
constexpr UINT kEventMessage = WM_APP + 0x51;  // wParam: Event, or kStop
constexpr WPARAM kStop = 0x100;

bool Same(REFIID a, REFIID b) { return IsEqualGUID(a, b) != FALSE; }

// An HSTRING owned for one call.
class String {
 public:
  explicit String(const std::wstring& s) { hr_ = winrt::CreateString(s.data(), s.size(), &s_); }
  ~String() { winrt::DeleteString(s_); }
  String(const String&) = delete;
  String& operator=(const String&) = delete;
  HRESULT hr() const { return hr_; }
  HSTRING get() const { return s_; }

 private:
  HSTRING s_ = nullptr;
  HRESULT hr_ = E_FAIL;
};

// The IInspectable/IAgileObject boilerplate of Gesher's own immutable objects.
template <typename Self, typename Interface>
class Object : public Interface {
 public:
  ULONG STDMETHODCALLTYPE AddRef() override { return ++refs_; }
  ULONG STDMETHODCALLTYPE Release() override {
    ULONG left = --refs_;
    if (left == 0) delete static_cast<Self*>(this);
    return left;
  }

 protected:
  virtual ~Object() = default;
  // `iid` is this object's interface; IAgileObject: free-threaded, never marshaled.
  HRESULT Query(REFIID riid, REFIID iid, bool inspectable, void** out) {
    if (out == nullptr) return E_POINTER;
    if (Same(riid, IID_IUnknown) || Same(riid, iid) || Same(riid, IID_IAgileObject) ||
        (inspectable && Same(riid, IID_IInspectable))) {
      *out = static_cast<Interface*>(this);
      AddRef();
      return S_OK;
    }
    *out = nullptr;
    return E_NOINTERFACE;
  }

 private:
  std::atomic<ULONG> refs_{1};
};

template <typename Self, typename Interface>
class Inspectable : public Object<Self, Interface> {
 public:
  HRESULT STDMETHODCALLTYPE GetIids(ULONG* count, IID** iids) override {
    *count = 0;
    *iids = nullptr;
    return S_OK;
  }
  HRESULT STDMETHODCALLTYPE GetRuntimeClassName(HSTRING* name) override {
    *name = nullptr;
    return E_NOTIMPL;
  }
  HRESULT STDMETHODCALLTYPE GetTrustLevel(int* level) override {
    *level = 0;  // BaseTrust
    return S_OK;
  }
};

// IIterator<IStorageItem> over the resolved items.
class ItemIterator final : public Inspectable<ItemIterator, IIterator<IStorageItem*>> {
 public:
  explicit ItemIterator(std::shared_ptr<const Content> content) : content_(std::move(content)) {}
  HRESULT STDMETHODCALLTYPE QueryInterface(REFIID riid, void** out) override {
    return this->Query(riid, IID_IIterator_IStorageItem, true, out);
  }
  HRESULT STDMETHODCALLTYPE get_Current(IStorageItem** value) override {
    std::lock_guard<std::mutex> lock(mutex_);
    *value = nullptr;
    if (at_ >= content_->items.size()) return E_BOUNDS;
    *value = content_->items[at_];
    (*value)->AddRef();
    return S_OK;
  }
  HRESULT STDMETHODCALLTYPE get_HasCurrent(boolean_t* value) override {
    std::lock_guard<std::mutex> lock(mutex_);
    *value = at_ < content_->items.size();
    return S_OK;
  }
  HRESULT STDMETHODCALLTYPE MoveNext(boolean_t* value) override {
    std::lock_guard<std::mutex> lock(mutex_);
    if (at_ < content_->items.size()) ++at_;
    *value = at_ < content_->items.size();
    return S_OK;
  }
  HRESULT STDMETHODCALLTYPE GetMany(UINT32 capacity, IStorageItem** items, UINT32* count) override {
    std::lock_guard<std::mutex> lock(mutex_);
    UINT32 n = 0;
    while (n < capacity && at_ < content_->items.size()) {
      items[n] = content_->items[at_++];
      items[n++]->AddRef();
    }
    *count = n;
    return S_OK;
  }

 private:
  std::shared_ptr<const Content> content_;
  std::mutex mutex_;
  size_t at_ = 0;
};

// IIterable<IStorageItem>, the argument of DataPackage.SetStorageItems.
class ItemList final : public Inspectable<ItemList, IIterable<IStorageItem*>> {
 public:
  explicit ItemList(std::shared_ptr<const Content> content) : content_(std::move(content)) {}
  HRESULT STDMETHODCALLTYPE QueryInterface(REFIID riid, void** out) override {
    return this->Query(riid, IID_IIterable_IStorageItem, true, out);
  }
  HRESULT STDMETHODCALLTYPE First(IIterator<IStorageItem*>** value) override {
    *value = new (std::nothrow) ItemIterator(content_);
    return *value != nullptr ? S_OK : E_OUTOFMEMORY;
  }

 private:
  std::shared_ptr<const Content> content_;
};

// A DataPackage event handler: reports `event` to the sink.
class PackageHandler final : public Object<PackageHandler, ITypedEventHandler> {
 public:
  PackageHandler(REFIID iid, std::shared_ptr<Sink> sink, int event)
      : iid_(iid), sink_(std::move(sink)), event_(event) {}
  HRESULT STDMETHODCALLTYPE QueryInterface(REFIID riid, void** out) override {
    return this->Query(riid, iid_, false, out);
  }
  HRESULT STDMETHODCALLTYPE Invoke(IInspectable*, IInspectable*) override {
    if (sink_) sink_->On(event_);
    return S_OK;
  }

 private:
  IID iid_;
  std::shared_ptr<Sink> sink_;
  int event_;
};

HRESULT Watch(IDataPackage* package, std::shared_ptr<Sink> sink) {
  // ShareCompleted (UniversalApiContract 4) and ShareCanceled (10) are absent
  // on older Windows; Destroyed and the session's bound still end the share.
  EventRegistrationToken token{};
  HRESULT hr = S_OK;
  IDataPackage3* package3 = nullptr;
  if (SUCCEEDED(package->QueryInterface(IID_IDataPackage3, reinterpret_cast<void**>(&package3)))) {
    auto* handler = new (std::nothrow) PackageHandler(IID_ShareCompletedHandler, sink, kCompleted);
    hr = handler == nullptr ? E_OUTOFMEMORY : package3->add_ShareCompleted(handler, &token);
    if (handler != nullptr) handler->Release();
    package3->Release();
    if (FAILED(hr)) return hr;
  }
  IDataPackage4* package4 = nullptr;
  if (SUCCEEDED(package->QueryInterface(IID_IDataPackage4, reinterpret_cast<void**>(&package4)))) {
    auto* handler = new (std::nothrow) PackageHandler(IID_DataPackageHandler, sink, kCanceled);
    hr = handler == nullptr ? E_OUTOFMEMORY : package4->add_ShareCanceled(handler, &token);
    if (handler != nullptr) handler->Release();
    package4->Release();
    if (FAILED(hr)) return hr;
  }
  auto* handler = new (std::nothrow) PackageHandler(IID_DataPackageHandler, sink, kReleased);
  hr = handler == nullptr ? E_OUTOFMEMORY : package->add_Destroyed(handler, &token);
  if (handler != nullptr) handler->Release();
  return hr;
}

class DataRequestedHandler final : public Object<DataRequestedHandler, ITypedEventHandler> {
 public:
  DataRequestedHandler(std::shared_ptr<const Content> content, std::shared_ptr<Sink> sink)
      : content_(std::move(content)), sink_(std::move(sink)) {}
  HRESULT STDMETHODCALLTYPE QueryInterface(REFIID riid, void** out) override {
    return this->Query(riid, IID_DataRequestedHandler, false, out);
  }
  HRESULT STDMETHODCALLTYPE Invoke(IInspectable*, IInspectable* args) override {
    if (args == nullptr) return E_INVALIDARG;
    IDataRequestedEventArgs* event = nullptr;
    HRESULT hr = args->QueryInterface(IID_IDataRequestedEventArgs, reinterpret_cast<void**>(&event));
    if (FAILED(hr)) return hr;
    IDataRequest* request = nullptr;
    hr = event->get_Request(&request);
    event->Release();
    if (FAILED(hr)) return hr;
    if (request == nullptr) return E_POINTER;
    IInspectable* data = nullptr;
    hr = request->get_Data(&data);
    IDataPackage* package = nullptr;
    if (SUCCEEDED(hr) && data != nullptr) {
      hr = data->QueryInterface(IID_IDataPackage, reinterpret_cast<void**>(&package));
    } else if (SUCCEEDED(hr)) {
      hr = E_POINTER;
    }
    winrt::Release(data);
    if (SUCCEEDED(hr)) hr = Fill(content_, package);
    if (SUCCEEDED(hr) && sink_) hr = Watch(package, sink_);
    if (FAILED(hr)) {
      // The Share UI then shows Windows' failure text instead of empty targets.
      String text(kShareFailed);
      if (SUCCEEDED(text.hr())) request->FailWithDisplayText(text.get());
    }
    winrt::Release(package);
    request->Release();
    return hr;
  }

 private:
  std::shared_ptr<const Content> content_;
  std::shared_ptr<Sink> sink_;
};

bool VisibleWindowStation() {
  USEROBJECTFLAGS flags = {};
  DWORD bytes = 0;
  HWINSTA station = GetProcessWindowStation();
  return station != nullptr &&
         GetUserObjectInformationW(station, UOI_FLAGS, &flags, sizeof(flags), &bytes) &&
         (flags.dwFlags & WSF_VISIBLE) != 0;
}

struct OwnerSearch {
  DWORD pid;
  HWND window;
};

BOOL CALLBACK FindOwner(HWND window, LPARAM parameter) {
  auto* search = reinterpret_cast<OwnerSearch*>(parameter);
  DWORD pid = 0;
  GetWindowThreadProcessId(window, &pid);
  if (pid == search->pid && IsWindowVisible(window) && GetWindow(window, GW_OWNER) == nullptr) {
    search->window = window;
    return FALSE;
  }
  return TRUE;
}

// The application's window: its foreground top-level window when it has the
// foreground, otherwise its first visible unowned top-level window.
HWND OwnerWindow(DWORD pid) {
  if (pid == 0) return nullptr;
  HWND foreground = GetForegroundWindow();
  DWORD foreground_pid = 0;
  if (foreground != nullptr && GetWindowThreadProcessId(foreground, &foreground_pid) != 0 &&
      foreground_pid == pid) {
    HWND root = GetAncestor(foreground, GA_ROOTOWNER);
    return root != nullptr ? root : foreground;
  }
  OwnerSearch search{pid, nullptr};
  EnumWindows(FindOwner, reinterpret_cast<LPARAM>(&search));
  return search.window;
}

LRESULT CALLBACK AnchorProc(HWND window, UINT message, WPARAM wparam, LPARAM lparam) {
  if (message == WM_MOUSEACTIVATE) return MA_NOACTIVATE;
  if (message == WM_NCHITTEST) return HTTRANSPARENT;
  return DefWindowProcW(window, message, wparam, lparam);
}

ATOM AnchorClass() {
  static ATOM atom = [] {
    WNDCLASSEXW c = {};
    c.cbSize = sizeof(c);
    c.lpfnWndProc = AnchorProc;
    c.hInstance = GetModuleHandleW(nullptr);
    c.lpszClassName = kAnchorClass;
    return RegisterClassExW(&c);
  }();
  return atom;
}

// Posts the events to the anchor window while it exists.
class WindowSink final : public Sink {
 public:
  void Attach(HWND window) {
    std::lock_guard<std::mutex> lock(mutex_);
    window_ = window;
  }
  void Detach() {
    std::lock_guard<std::mutex> lock(mutex_);
    window_ = nullptr;
  }
  void On(int event) override {
    std::lock_guard<std::mutex> lock(mutex_);
    if (window_ != nullptr) PostMessageW(window_, kEventMessage, static_cast<WPARAM>(event), 0);
  }

 private:
  std::mutex mutex_;
  HWND window_ = nullptr;
};

}  // namespace

struct Session {
  Payload payload;
  DWORD owner_pid = 0;
  std::shared_ptr<WindowSink> sink = std::make_shared<WindowSink>();
  std::mutex mutex;
  std::condition_variable changed;
  int state = kPreparing;
  HRESULT error = S_OK;
  bool canceled = false;
  std::thread thread;

  void Publish(int next, HRESULT failure) {
    std::lock_guard<std::mutex> lock(mutex);
    state = next;
    error = failure;
    changed.notify_all();
  }
  bool Canceled() {
    std::lock_guard<std::mutex> lock(mutex);
    return canceled;
  }
  void Run();
};

HRESULT Resolve(const Payload& payload, std::shared_ptr<const Content>* out) {
  out->reset();
  auto content = std::make_shared<Content>();
  content->payload = payload;
  if (payload.title.empty()) return E_INVALIDARG;  // "Setting this property is mandatory."
  if (!payload.files.empty()) {
    IStorageFileStatics* files = nullptr;
    HRESULT hr = winrt::GetActivationFactory(kStorageFile, IID_IStorageFileStatics,
                                             reinterpret_cast<void**>(&files));
    if (FAILED(hr)) return hr;
    for (const std::wstring& path : payload.files) {
      String name(path);
      hr = name.hr();
      IInspectable* operation = nullptr;
      if (SUCCEEDED(hr)) hr = files->GetFileFromPathAsync(name.get(), &operation);
      if (SUCCEEDED(hr)) hr = winrt::Wait(operation, kResolveMs);
      IAsyncOperation<IInspectable*>* typed = nullptr;
      if (SUCCEEDED(hr)) {
        hr = operation->QueryInterface(IID_IAsyncOperation_StorageFile,
                                       reinterpret_cast<void**>(&typed));
      }
      IInspectable* file = nullptr;
      if (SUCCEEDED(hr)) hr = typed->GetResults(&file);
      IStorageItem* item = nullptr;
      if (SUCCEEDED(hr) && file == nullptr) hr = E_POINTER;
      if (SUCCEEDED(hr)) hr = file->QueryInterface(IID_IStorageItem, reinterpret_cast<void**>(&item));
      winrt::Release(file);
      winrt::Release(typed);
      winrt::Release(operation);
      if (FAILED(hr)) {
        files->Release();
        return hr;
      }
      content->items.push_back(item);
    }
    files->Release();
  }
  *out = std::move(content);
  return S_OK;
}

HRESULT Fill(const std::shared_ptr<const Content>& content, IUnknown* data_package) {
  if (data_package == nullptr || !content) return E_POINTER;
  IDataPackage* package = nullptr;
  HRESULT hr = data_package->QueryInterface(IID_IDataPackage, reinterpret_cast<void**>(&package));
  if (FAILED(hr)) return hr;
  const Payload& payload = content->payload;
  IDataPackagePropertySet* properties = nullptr;
  hr = package->get_Properties(&properties);
  if (SUCCEEDED(hr) && properties == nullptr) hr = E_POINTER;
  if (SUCCEEDED(hr)) {
    String title(payload.title);
    hr = title.hr();
    if (SUCCEEDED(hr)) hr = properties->put_Title(title.get());
  }
  winrt::Release(properties);
  if (SUCCEEDED(hr) && payload.has_text) {
    String text(payload.text);
    hr = text.hr();
    if (SUCCEEDED(hr)) hr = package->SetText(text.get());
  }
  if (SUCCEEDED(hr) && payload.has_html) {
    // SetHtmlFormat takes the clipboard HTML format; the helper wraps the fragment.
    IHtmlFormatHelperStatics* helper = nullptr;
    hr = winrt::GetActivationFactory(kHtmlFormatHelper, IID_IHtmlFormatHelperStatics,
                                     reinterpret_cast<void**>(&helper));
    HSTRING format = nullptr;
    if (SUCCEEDED(hr)) {
      String fragment(payload.html);
      hr = fragment.hr();
      if (SUCCEEDED(hr)) hr = helper->CreateHtmlFormat(fragment.get(), &format);
    }
    if (SUCCEEDED(hr)) hr = package->SetHtmlFormat(format);
    winrt::DeleteString(format);
    winrt::Release(helper);
  }
  if (SUCCEEDED(hr) && !content->items.empty()) {
    // The items are the shared copies: Windows targets get read-only access.
    auto* list = new (std::nothrow) ItemList(content);
    hr = list == nullptr ? E_OUTOFMEMORY : package->SetStorageItems(list, TRUE);
    winrt::Release(list);
  }
  package->Release();
  return hr;
}

HRESULT CreateDataRequestedHandler(std::shared_ptr<const Content> content,
                                   std::shared_ptr<Sink> sink, IUnknown** handler) {
  *handler = nullptr;
  if (!content) return E_INVALIDARG;
  auto* made = new (std::nothrow) DataRequestedHandler(std::move(content), std::move(sink));
  if (made == nullptr) return E_OUTOFMEMORY;
  *handler = made;
  return S_OK;
}

bool Available() {
  if (!VisibleWindowStation()) return false;
  IDataTransferManagerStatics2* statics = nullptr;
  if (FAILED(winrt::GetActivationFactory(kDataTransferManager, IID_IDataTransferManagerStatics2,
                                         reinterpret_cast<void**>(&statics)))) {
    return false;
  }
  boolean_t supported = 0;
  HRESULT hr = statics->IsSupported(&supported);
  statics->Release();
  if (FAILED(hr) || !supported) return false;
  IDataTransferManagerInterop* interop = nullptr;
  if (FAILED(winrt::GetActivationFactory(kDataTransferManager, IID_IDataTransferManagerInterop,
                                         reinterpret_cast<void**>(&interop)))) {
    return false;
  }
  interop->Release();
  return true;
}

void Session::Run() {
  HRESULT hr = CoInitializeEx(nullptr, COINIT_APARTMENTTHREADED);
  bool initialized = SUCCEEDED(hr);
  if (hr == RPC_E_CHANGED_MODE) hr = S_OK;
  std::shared_ptr<const Content> content;
  if (SUCCEEDED(hr)) hr = Resolve(payload, &content);
  if (SUCCEEDED(hr) && Canceled()) hr = E_ABORT;
  HWND anchor = nullptr;
  if (SUCCEEDED(hr) && AnchorClass() == 0) hr = HRESULT_FROM_WIN32(GetLastError());
  if (SUCCEEDED(hr)) {
    HWND owner = OwnerWindow(owner_pid);
    RECT bounds = {};
    if (owner == nullptr || !GetWindowRect(owner, &bounds)) {
      SystemParametersInfoW(SPI_GETWORKAREA, 0, &bounds, 0);
    }
    // Transparent to input and to sight: the Share UI is the only visible part.
    anchor = CreateWindowExW(WS_EX_TOOLWINDOW | WS_EX_LAYERED | WS_EX_TRANSPARENT, kAnchorClass,
                             L"", WS_POPUP, bounds.left, bounds.top, bounds.right - bounds.left,
                             bounds.bottom - bounds.top, owner, nullptr, GetModuleHandleW(nullptr),
                             nullptr);
    if (anchor == nullptr) {
      hr = HRESULT_FROM_WIN32(GetLastError());
    } else {
      SetLayeredWindowAttributes(anchor, 0, 0, LWA_ALPHA);
      ShowWindow(anchor, SW_SHOWNOACTIVATE);
      sink->Attach(anchor);
    }
  }
  IDataTransferManagerInterop* interop = nullptr;
  IDataTransferManager* manager = nullptr;
  IUnknown* handler = nullptr;
  EventRegistrationToken token{};
  bool registered = false;
  if (SUCCEEDED(hr)) {
    hr = winrt::GetActivationFactory(kDataTransferManager, IID_IDataTransferManagerInterop,
                                     reinterpret_cast<void**>(&interop));
  }
  if (SUCCEEDED(hr)) {
    hr = interop->GetForWindow(anchor, IID_IDataTransferManager, reinterpret_cast<void**>(&manager));
  }
  if (SUCCEEDED(hr)) hr = CreateDataRequestedHandler(content, sink, &handler);
  if (SUCCEEDED(hr)) registered = SUCCEEDED(hr = manager->add_DataRequested(handler, &token));
  if (SUCCEEDED(hr) && Canceled()) hr = E_ABORT;
  if (SUCCEEDED(hr)) hr = interop->ShowShareUIForWindow(anchor);
  if (SUCCEEDED(hr)) {
    Publish(kShowing, S_OK);
    ULONGLONG deadline = GetTickCount64() + kMaxShareMs;
    bool done = false;
    while (!done) {
      ULONGLONG now = GetTickCount64();
      if (now >= deadline) break;
      DWORD wait = static_cast<DWORD>(deadline - now);
      MsgWaitForMultipleObjectsEx(0, nullptr, wait, QS_ALLINPUT, MWMO_INPUTAVAILABLE);
      MSG message;
      while (PeekMessageW(&message, nullptr, 0, 0, PM_REMOVE)) {
        if (message.message == WM_QUIT) {
          done = true;
          break;
        }
        if (message.hwnd == anchor && message.message == kEventMessage) {
          done = true;  // completed, canceled, released, or kStop
          continue;
        }
        TranslateMessage(&message);
        DispatchMessageW(&message);
      }
    }
  }
  sink->Detach();
  if (registered) manager->remove_DataRequested(token);
  winrt::Release(handler);
  winrt::Release(manager);
  winrt::Release(interop);
  if (anchor != nullptr) DestroyWindow(anchor);
  content.reset();  // releases the StorageFiles before the owner removes the copies
  if (initialized) CoUninitialize();
  {
    std::lock_guard<std::mutex> lock(mutex);
    if (state == kShowing) {
      state = kEnded;
    } else {
      state = kFailed;
      error = FAILED(hr) ? hr : E_FAIL;
    }
    changed.notify_all();
  }
}

Session* Start(Payload payload, DWORD owner_pid) {
  auto* session = new (std::nothrow) Session();
  if (session == nullptr) return nullptr;
  session->payload = std::move(payload);
  session->owner_pid = owner_pid;
  try {
    session->thread = std::thread([session] { session->Run(); });
  } catch (...) {
    delete session;
    return nullptr;
  }
  return session;
}

int Await(Session* session, int seen, DWORD timeout_ms, HRESULT* error) {
  std::unique_lock<std::mutex> lock(session->mutex);
  session->changed.wait_for(lock, std::chrono::milliseconds(timeout_ms),
                            [&] { return session->state != seen; });
  if (error != nullptr) *error = session->error;
  return session->state;
}

void Cancel(Session* session) {
  {
    std::lock_guard<std::mutex> lock(session->mutex);
    session->canceled = true;
  }
  session->sink->On(static_cast<int>(kStop));
}

void Release(Session* session) {
  if (session == nullptr) return;
  if (session->thread.joinable()) session->thread.join();
  delete session;
}

}  // namespace gesher::devices::share
