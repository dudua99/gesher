/* Copyright (C) 2026 The Gesher Authors. SPDX-License-Identifier: Apache-2.0 */
/*
 * Captures the account or intent chooser dialog of one process with PrintWindow, then
 * cancels it. Fork-only UI review harness (.github/workflows/chooser-rtl-shots.yml).
 *
 * Usage: capture_chooser.exe <pid> <out.bmp>
 * Prints the dialog's rows and every window's text (as \u escapes, so the log needs no
 * code page), position and right-to-left styles, and on which side of the caption the
 * dialog's own hit testing reports the Close button.
 * Exit 0: captured; 2: the process ended without a dialog.
 */
#ifndef WIN32_LEAN_AND_MEAN
#define WIN32_LEAN_AND_MEAN
#endif
#include <windows.h>
#include <stdio.h>
#include <wchar.h>

#ifndef PW_RENDERFULLCONTENT
#define PW_RENDERFULLCONTENT 0x00000002
#endif

enum { CHOOSER_LIST = 1001, WAIT_MS = 30000 };

typedef struct {
  DWORD pid;
  HWND dialog;
} DialogSearch;

static BOOL CALLBACK FindDialog(HWND window, LPARAM parameter) {
  DialogSearch* search = (DialogSearch*)parameter;
  DWORD pid = 0;
  WCHAR klass[16];
  GetWindowThreadProcessId(window, &pid);
  if (pid == search->pid && IsWindowVisible(window) && GetClassNameW(window, klass, 16) > 0
      && wcscmp(klass, L"#32770") == 0) {
    search->dialog = window;
    return FALSE;
  }
  return TRUE;
}

/* The chooser once it is visible and its list is filled; NULL if the process ends first. */
static HWND AwaitChooser(HANDLE process, DWORD pid) {
  ULONGLONG deadline = GetTickCount64() + WAIT_MS;
  while (GetTickCount64() < deadline) {
    DialogSearch search = {pid, NULL};
    EnumWindows(FindDialog, (LPARAM)&search);
    HWND list = search.dialog != NULL ? GetDlgItem(search.dialog, CHOOSER_LIST) : NULL;
    if (list != NULL && SendMessageW(list, LB_GETCOUNT, 0, 0) > 0) return search.dialog;
    if (WaitForSingleObject(process, 50) == WAIT_OBJECT_0) return NULL;
  }
  return NULL;
}

static void PrintEscaped(const WCHAR* text) {
  for (; *text != 0; ++text) {
    if (*text >= 0x20 && *text < 0x7f) putchar((int)*text);
    else printf("\\u%04x", (unsigned)*text);
  }
  putchar('\n');
}

static void PrintRows(HWND dialog) {
  WCHAR text[2048];
  HWND list = GetDlgItem(dialog, CHOOSER_LIST);
  LRESULT count = SendMessageW(list, LB_GETCOUNT, 0, 0);
  printf("rows: %ld\n", (long)count);
  for (LRESULT i = 0; i < count; ++i) {
    if (SendMessageW(list, LB_GETTEXTLEN, (WPARAM)i, 0) >= 2048) continue;
    SendMessageW(list, LB_GETTEXT, (WPARAM)i, (LPARAM)text);
    printf("row %ld: ", (long)i);
    PrintEscaped(text);
  }
  printf("right-to-left reading: %s\n",
         (GetWindowLongW(dialog, GWL_EXSTYLE) & WS_EX_RTLREADING) != 0 ? "yes" : "no");
}

static void PrintWindowFacts(HWND window, HWND dialog, const char* role) {
  WCHAR text[512];
  RECT bounds;
  const LONG_PTR extended = GetWindowLongPtrW(window, GWL_EXSTYLE);
  GetWindowRect(window, &bounds);
  MapWindowPoints(HWND_DESKTOP, dialog, (POINT*)&bounds, 2);
  if (GetWindowTextW(window, text, 512) == 0) text[0] = 0;
  printf("%s id=%d x=%ld..%ld layout-rtl=%s rtl-reading=%s right=%s text=", role,
         GetDlgCtrlID(window), bounds.left, bounds.right,
         (extended & WS_EX_LAYOUTRTL) != 0 ? "yes" : "no",
         (extended & WS_EX_RTLREADING) != 0 ? "yes" : "no",
         (extended & WS_EX_RIGHT) != 0 ? "yes" : "no");
  PrintEscaped(text);
}

static BOOL CALLBACK PrintChild(HWND child, LPARAM dialog) {
  PrintWindowFacts(child, (HWND)dialog, "control");
  return TRUE;
}

/* Where WM_NCHITTEST answers HTCLOSE along the middle of the title bar. */
static void PrintCloseButton(HWND dialog) {
  TITLEBARINFO title;
  ZeroMemory(&title, sizeof(title));
  title.cbSize = sizeof(title);
  if (!GetTitleBarInfo(dialog, &title)) {
    printf("caption close: no title bar\n");
    return;
  }
  const LONG y = (title.rcTitleBar.top + title.rcTitleBar.bottom) / 2;
  LONG first = -1, last = -1;
  for (LONG x = title.rcTitleBar.left; x < title.rcTitleBar.right; ++x) {
    const LPARAM point = MAKELPARAM((WORD)(SHORT)x, (WORD)(SHORT)y);
    if (SendMessageW(dialog, WM_NCHITTEST, 0, point) != HTCLOSE) continue;
    if (first < 0) first = x;
    last = x;
  }
  if (first < 0) {
    printf("caption close: not found\n");
    return;
  }
  const BOOL left = first + last < title.rcTitleBar.left + title.rcTitleBar.right;
  printf("caption close: %s x=%ld..%ld of width %ld\n", left ? "left" : "right",
         first - title.rcTitleBar.left, last - title.rcTitleBar.left,
         title.rcTitleBar.right - title.rcTitleBar.left);
}

/* The dialog's own strings and right-to-left styles, so the log shows which language
 * and layout the shot holds without anyone opening the image. */
static void PrintLayout(HWND dialog) {
  PrintWindowFacts(dialog, dialog, "dialog");
  EnumChildWindows(dialog, PrintChild, (LPARAM)dialog);
  PrintCloseButton(dialog);
}

/* A 32-bit top-down BMP of the whole dialog, title bar included. */
static BOOL SaveWindow(HWND window, const WCHAR* path) {
  RECT bounds;
  if (!GetWindowRect(window, &bounds)) return FALSE;
  const LONG width = bounds.right - bounds.left, height = bounds.bottom - bounds.top;
  BITMAPINFOHEADER header = {(DWORD)sizeof(BITMAPINFOHEADER), width, -height, 1, 32, BI_RGB, 0, 0, 0, 0, 0};
  void* pixels = NULL;
  HDC screen = GetDC(NULL);
  HDC memory = CreateCompatibleDC(screen);
  HBITMAP bitmap = CreateDIBSection(screen, (BITMAPINFO*)&header, DIB_RGB_COLORS, &pixels, NULL, 0);
  BOOL saved = FALSE;
  if (memory != NULL && bitmap != NULL) {
    HGDIOBJ previous = SelectObject(memory, bitmap);
    if (PrintWindow(window, memory, PW_RENDERFULLCONTENT)) {
      GdiFlush();
      const DWORD bytes = (DWORD)width * (DWORD)height * 4;
      BITMAPFILEHEADER file = {0x4d42, (DWORD)(sizeof(file) + sizeof(header)) + bytes, 0, 0,
                               (DWORD)(sizeof(file) + sizeof(header))};
      HANDLE out = CreateFileW(path, GENERIC_WRITE, 0, NULL, CREATE_ALWAYS, FILE_ATTRIBUTE_NORMAL, NULL);
      DWORD written = 0;
      if (out != INVALID_HANDLE_VALUE) {
        saved = WriteFile(out, &file, (DWORD)sizeof(file), &written, NULL)
                && WriteFile(out, &header, (DWORD)sizeof(header), &written, NULL)
                && WriteFile(out, pixels, bytes, &written, NULL) && written == bytes;
        CloseHandle(out);
      }
    }
    SelectObject(memory, previous);
  }
  if (bitmap != NULL) DeleteObject(bitmap);
  if (memory != NULL) DeleteDC(memory);
  ReleaseDC(NULL, screen);
  return saved;
}

int wmain(int argc, WCHAR** argv) {
  if (argc != 3) {
    fprintf(stderr, "usage: capture_chooser <pid> <out.bmp>\n");
    return 1;
  }
  const DWORD pid = (DWORD)wcstoul(argv[1], NULL, 10);
  HANDLE process = OpenProcess(SYNCHRONIZE | PROCESS_QUERY_LIMITED_INFORMATION, FALSE, pid);
  if (process == NULL) {
    fprintf(stderr, "cannot open process %lu\n", pid);
    return 1;
  }
  HWND dialog = AwaitChooser(process, pid);
  CloseHandle(process);
  if (dialog == NULL) {
    printf("no chooser dialog\n");
    return 2;
  }
  /* The list is filled in WM_INITDIALOG; let the first paint finish. */
  Sleep(700);
  PrintRows(dialog);
  PrintLayout(dialog);
  const BOOL saved = SaveWindow(dialog, argv[2]);
  PostMessageW(dialog, WM_COMMAND, MAKEWPARAM(IDCANCEL, BN_CLICKED), 0);
  if (!saved) {
    fprintf(stderr, "PrintWindow capture failed (%lu)\n", GetLastError());
    return 1;
  }
  printf("captured\n");
  return 0;
}
