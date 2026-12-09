#include "utils.h"

#include <flutter_windows.h>
#include <io.h>
#include <stdio.h>
#include <windows.h>

#include <iostream>

void CreateAndAttachConsole() {
  if (::AllocConsole()) {
    FILE* unused;
    if (freopen_s(&unused, "CONOUT$", "w", stdout)) {
      _dup2(_fileno(stdout), 1);
    }
    if (freopen_s(&unused, "CONOUT$", "w", stderr)) {
      _dup2(_fileno(stdout), 2);
    }
    std::ios::sync_with_stdio();
    FlutterDesktopResyncOutputStreams();
  }
}

std::vector<std::string> GetCommandLineArguments() {
  int argc;
  wchar_t** argv = ::CommandLineToArgvW(::GetCommandLineW(), &argc);
  if (argv == nullptr) {
    return std::vector<std::string>();
  }

  std::vector<std::string> command_line_arguments;

  for (int i = 1; i < argc; i++) {
    command_line_arguments.push_back(Utf8FromUtf16(argv[i]));
  }

  ::LocalFree(argv);

  return command_line_arguments;
}

std::string Utf8FromUtf16(const wchar_t* utf16_string) {
  if (utf16_string == nullptr) {
    return std::string();
  }
  unsigned int target_length = ::WideCharToMultiByte(
      CP_UTF8, WC_ERR_INVALID_CHARS, utf16_string, -1, nullptr, 0, nullptr,
      nullptr) -
      1;
  int input_length = static_cast<int>(wcslen(utf16_string));
  std::string utf8_string;
  if (target_length == 0 || target_length > utf8_string.max_size()) {
    return utf8_string;
  }
  utf8_string.resize(target_length);
  int converted_length = ::WideCharToMultiByte(
      CP_UTF8, WC_ERR_INVALID_CHARS, utf16_string, input_length,
      utf8_string.data(), target_length, nullptr, nullptr);
  if (converted_length == 0) {
    return std::string();
  }
  return utf8_string;
}
namespace {

WNDPROC g_previous_view_proc = nullptr;

LRESULT CALLBACK SuppressedViewProc(HWND hwnd, UINT message, WPARAM wparam,
                                    LPARAM lparam) {
  if (message == WM_GETOBJECT && !AccessibilityBridgeAllowed()) {
    const LONG object_id = static_cast<LONG>(lparam);
    // -25 是 UIA 的 UiaRootObjectId；-4 是 OBJID_CLIENT。
    constexpr LONG kUiaRootObjectId = -25;
    if (object_id == OBJID_CLIENT || object_id == kUiaRootObjectId) {
      return 0;
    }
  }
  if (g_previous_view_proc == nullptr) {
    return DefWindowProcW(hwnd, message, wparam, lparam);
  }
  return CallWindowProcW(g_previous_view_proc, hwnd, message, wparam, lparam);
}

}  // namespace

bool AccessibilityBridgeAllowed() {
  static const bool allowed = [] {
    char buffer[8] = {};
    const DWORD length =
        GetEnvironmentVariableA("MCONNECT_ENABLE_A11Y", buffer, sizeof(buffer));
    return length == 1 && buffer[0] == '1';
  }();
  return allowed;
}

void SuppressFlutterViewAccessibility(HWND view) {
  if (view == nullptr || AccessibilityBridgeAllowed()) {
    return;
  }
  if (g_previous_view_proc != nullptr) {
    return;  // 已经挂过，别叠加
  }
  g_previous_view_proc = reinterpret_cast<WNDPROC>(SetWindowLongPtrW(
      view, GWLP_WNDPROC, reinterpret_cast<LONG_PTR>(&SuppressedViewProc)));
}
