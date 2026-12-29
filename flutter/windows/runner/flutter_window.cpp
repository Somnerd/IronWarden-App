#include "flutter_window.h"

#include <windows.h>

#include <optional>
#include <string>

#include "flutter/generated_plugin_registrant.h"

namespace {

void ClearStaleLoopbackAutoConfigUrl() noexcept {
  constexpr const wchar_t* kInetSettingsSubkey =
      L"Software\\Microsoft\\Windows\\CurrentVersion\\Internet Settings";
  constexpr const wchar_t* kValueName = L"AutoConfigURL";

  wchar_t buffer[1024] = {0};
  DWORD size = sizeof(buffer);
  const LSTATUS status = ::RegGetValueW(
      HKEY_CURRENT_USER, kInetSettingsSubkey, kValueName, RRF_RT_REG_SZ,
      nullptr, buffer, &size);
  if (status != ERROR_SUCCESS) {
    return;
  }

  const std::wstring current(buffer);
  constexpr const wchar_t* kPrefix = L"http://127.0.0.1:";
  constexpr const wchar_t* kSuffix = L"/proxy.pac";
  const bool starts_with_prefix = current.rfind(kPrefix, 0) == 0;
  const bool ends_with_suffix =
      current.size() >= wcslen(kSuffix) &&
      current.compare(current.size() - wcslen(kSuffix), wcslen(kSuffix),
                      kSuffix) == 0;
  if (starts_with_prefix && ends_with_suffix) {
    ::RegDeleteKeyValueW(HKEY_CURRENT_USER, kInetSettingsSubkey, kValueName);
  }
}

}  // namespace

FlutterWindow::FlutterWindow(const flutter::DartProject& project)
    : project_(project) {}

FlutterWindow::~FlutterWindow() {}

bool FlutterWindow::OnCreate() {
  if (!Win32Window::OnCreate()) {
    return false;
  }

  RECT frame = GetClientArea();

  // The size here must match the window dimensions to avoid unnecessary surface
  // creation / destruction in the startup path.
  flutter_controller_ = std::make_unique<flutter::FlutterViewController>(
      frame.right - frame.left, frame.bottom - frame.top, project_);
  // Ensure that basic setup of the controller was successful.
  if (!flutter_controller_->engine() || !flutter_controller_->view()) {
    return false;
  }
  RegisterPlugins(flutter_controller_->engine());
  SetChildContent(flutter_controller_->view()->GetNativeWindow());

  flutter_controller_->engine()->SetNextFrameCallback([&]() {
    this->Show();
  });

  // Flutter can complete the first frame before the "show window" callback is
  // registered. The following call ensures a frame is pending to ensure the
  // window is shown. It is a no-op if the first frame hasn't completed yet.
  flutter_controller_->ForceRedraw();

  return true;
}

void FlutterWindow::OnDestroy() {
  if (flutter_controller_) {
    flutter_controller_ = nullptr;
  }

  Win32Window::OnDestroy();
}

LRESULT
FlutterWindow::MessageHandler(HWND hwnd, UINT const message,
                              WPARAM const wparam,
                              LPARAM const lparam) noexcept {
  // Give Flutter, including plugins, an opportunity to handle window messages.
  if (flutter_controller_) {
    std::optional<LRESULT> result =
        flutter_controller_->HandleTopLevelWindowProc(hwnd, message, wparam,
                                                      lparam);
    if (result) {
      return *result;
    }
  }

  switch (message) {
    case WM_QUERYENDSESSION:
      return TRUE;
    case WM_ENDSESSION:
      if (wparam != FALSE) {
        ClearStaleLoopbackAutoConfigUrl();
      }
      return 0;
    case WM_FONTCHANGE:
      flutter_controller_->engine()->ReloadSystemFonts();
      break;
  }

  return Win32Window::MessageHandler(hwnd, message, wparam, lparam);
}
