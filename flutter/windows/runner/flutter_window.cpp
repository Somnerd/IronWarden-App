#ifndef WIN32_LEAN_AND_MEAN
#define WIN32_LEAN_AND_MEAN
#endif
#include <winsock2.h>
#include <ws2tcpip.h>
#include <windows.h>
#include <wininet.h>
#include <iphlpapi.h>

#include "flutter_window.h"

#include <flutter/encodable_value.h>
#include <flutter/method_channel.h>
#include <flutter/standard_method_codec.h>

#include <cstdint>
#include <cwchar>
#include <cwctype>
#include <memory>
#include <optional>
#include <string>
#include <unordered_set>
#include <utility>
#include <variant>
#include <vector>

#include "flutter/generated_plugin_registrant.h"

namespace {

constexpr const wchar_t* kInetSettingsSubkey =
    L"Software\\Microsoft\\Windows\\CurrentVersion\\Internet Settings";
constexpr const wchar_t* kAutoConfigValueName = L"AutoConfigURL";
constexpr const char* kWinProxyChannelName = "dev.ironwarden.app/win_proxy";

struct PacState {
  DWORD flags = PROXY_TYPE_DIRECT;
  std::wstring auto_config_url;
};

std::wstring Utf8ToWide(const std::string& utf8) {
  if (utf8.empty()) {
    return L"";
  }
  const int needed = ::MultiByteToWideChar(
      CP_UTF8, 0, utf8.data(), static_cast<int>(utf8.size()), nullptr, 0);
  if (needed <= 0) {
    return L"";
  }
  std::wstring out(static_cast<size_t>(needed), L'\0');
  ::MultiByteToWideChar(CP_UTF8, 0, utf8.data(),
                        static_cast<int>(utf8.size()), out.data(), needed);
  return out;
}

std::string WideToUtf8(const std::wstring& wide) {
  if (wide.empty()) {
    return "";
  }
  const int needed = ::WideCharToMultiByte(
      CP_UTF8, 0, wide.data(), static_cast<int>(wide.size()), nullptr, 0,
      nullptr, nullptr);
  if (needed <= 0) {
    return "";
  }
  std::string out(static_cast<size_t>(needed), '\0');
  ::WideCharToMultiByte(CP_UTF8, 0, wide.data(),
                        static_cast<int>(wide.size()), out.data(), needed,
                        nullptr, nullptr);
  return out;
}

bool EqualsIgnoreCaseAsciiAt(const std::wstring& haystack, size_t offset,
                             const wchar_t* needle) noexcept {
  const size_t needle_len = std::wcslen(needle);
  if (offset + needle_len > haystack.size()) {
    return false;
  }
  for (size_t i = 0; i < needle_len; ++i) {
    if (std::towlower(haystack[offset + i]) != std::towlower(needle[i])) {
      return false;
    }
  }
  return true;
}

// Matches http://127.0.0.1:<port>/proxy.pac with or without ?v=... query.
bool IsIronWardenLoopbackPacUrl(const std::wstring& url) noexcept {
  constexpr const wchar_t* kPrefix = L"http://127.0.0.1:";
  constexpr const wchar_t* kPath = L"/proxy.pac";
  const size_t prefix_len = std::wcslen(kPrefix);
  const size_t path_len = std::wcslen(kPath);

  if (!EqualsIgnoreCaseAsciiAt(url, 0, kPrefix)) {
    return false;
  }
  size_t pos = prefix_len;
  const size_t digits_start = pos;
  while (pos < url.size() && url[pos] >= L'0' && url[pos] <= L'9') {
    ++pos;
  }
  if (pos == digits_start) {
    return false;
  }
  if (!EqualsIgnoreCaseAsciiAt(url, pos, kPath)) {
    return false;
  }
  pos += path_len;
  return pos == url.size() || url[pos] == L'?';
}

void BroadcastProxySettingsChanged() noexcept {
  ::InternetSetOptionW(nullptr, INTERNET_OPTION_PROXY_SETTINGS_CHANGED, nullptr,
                       0);
  ::InternetSetOptionW(nullptr, INTERNET_OPTION_SETTINGS_CHANGED, nullptr, 0);
  ::InternetSetOptionW(nullptr, INTERNET_OPTION_REFRESH, nullptr, 0);
  ::SendNotifyMessageW(HWND_BROADCAST, WM_SETTINGCHANGE, 0,
                       reinterpret_cast<LPARAM>(L"Internet Settings"));
}

std::wstring ReadRegistryAutoConfigUrl() {
  wchar_t buffer[2048] = {0};
  DWORD size = sizeof(buffer);
  const LSTATUS status = ::RegGetValueW(
      HKEY_CURRENT_USER, kInetSettingsSubkey, kAutoConfigValueName,
      RRF_RT_REG_SZ, nullptr, buffer, &size);
  if (status != ERROR_SUCCESS) {
    return L"";
  }
  return std::wstring(buffer);
}

PacState QueryWinInetPacState() {
  PacState state;
  INTERNET_PER_CONN_OPTIONW opts[2] = {};
  opts[0].dwOption = INTERNET_PER_CONN_FLAGS;
  opts[1].dwOption = INTERNET_PER_CONN_AUTOCONFIG_URL;
  opts[1].Value.pszValue = nullptr;

  INTERNET_PER_CONN_OPTION_LISTW list = {};
  list.dwSize = sizeof(list);
  list.pszConnection = nullptr;
  list.dwOptionCount = 2;
  list.dwOptionError = 0;
  list.pOptions = opts;

  DWORD list_size = sizeof(list);
  if (::InternetQueryOptionW(nullptr, INTERNET_OPTION_PER_CONNECTION_OPTION,
                             &list, &list_size)) {
    state.flags = opts[0].Value.dwValue;
    if (opts[1].Value.pszValue != nullptr) {
      state.auto_config_url = opts[1].Value.pszValue;
      ::GlobalFree(opts[1].Value.pszValue);
    }
  }
  if (state.auto_config_url.empty()) {
    state.auto_config_url = ReadRegistryAutoConfigUrl();
  }
  return state;
}

bool ApplyWinInetPacOptions(DWORD flags, const std::wstring& pac_url) {
  wchar_t empty_url[] = L"";
  std::wstring url_copy = pac_url;

  INTERNET_PER_CONN_OPTIONW opts[2] = {};
  opts[0].dwOption = INTERNET_PER_CONN_FLAGS;
  opts[0].Value.dwValue = flags;
  opts[1].dwOption = INTERNET_PER_CONN_AUTOCONFIG_URL;
  opts[1].Value.pszValue = url_copy.empty() ? empty_url : url_copy.data();

  INTERNET_PER_CONN_OPTION_LISTW list = {};
  list.dwSize = sizeof(list);
  list.pszConnection = nullptr;
  list.dwOptionCount = 2;
  list.dwOptionError = 0;
  list.pOptions = opts;

  const BOOL ok = ::InternetSetOptionW(
      nullptr, INTERNET_OPTION_PER_CONNECTION_OPTION, &list, sizeof(list));

  if (!pac_url.empty()) {
    const DWORD bytes =
        static_cast<DWORD>((pac_url.size() + 1) * sizeof(wchar_t));
    ::RegSetKeyValueW(HKEY_CURRENT_USER, kInetSettingsSubkey,
                      kAutoConfigValueName, REG_SZ, pac_url.c_str(), bytes);
  } else {
    ::RegDeleteKeyValueW(HKEY_CURRENT_USER, kInetSettingsSubkey,
                         kAutoConfigValueName);
  }

  BroadcastProxySettingsChanged();
  return ok != FALSE;
}

void ClearStaleLoopbackAutoConfigUrl() noexcept {
  try {
    const PacState state = QueryWinInetPacState();
    if (!IsIronWardenLoopbackPacUrl(state.auto_config_url)) {
      return;
    }
    const DWORD clean_flags = PROXY_TYPE_DIRECT;
    ApplyWinInetPacOptions(clean_flags, L"");
  } catch (...) {
    // Best-effort cleanup during OS session end.
  }
}

int32_t ReadInt32Arg(const flutter::EncodableMap& args, const char* key,
                     int32_t fallback) {
  const auto it = args.find(flutter::EncodableValue(key));
  if (it == args.end()) {
    return fallback;
  }
  if (const auto* i32 = std::get_if<int32_t>(&it->second)) {
    return *i32;
  }
  if (const auto* i64 = std::get_if<int64_t>(&it->second)) {
    return static_cast<int32_t>(*i64);
  }
  return fallback;
}

std::string ReadStringArg(const flutter::EncodableMap& args, const char* key) {
  const auto it = args.find(flutter::EncodableValue(key));
  if (it == args.end()) {
    return "";
  }
  if (const auto* str = std::get_if<std::string>(&it->second)) {
    return *str;
  }
  return "";
}

std::pair<int32_t, int32_t> EvictDirectAiSockets(
    const flutter::EncodableList& ipv4_list) {
  std::unordered_set<DWORD> target_addrs;
  for (const auto& entry : ipv4_list) {
    const auto* ip = std::get_if<std::string>(&entry);
    if (!ip || ip->empty()) {
      continue;
    }
    IN_ADDR parsed = {};
    if (::inet_pton(AF_INET, ip->c_str(), &parsed) == 1) {
      target_addrs.insert(parsed.S_un.S_addr);
    }
  }
  if (target_addrs.empty()) {
    return {0, 0};
  }

  DWORD table_size = 0;
  std::vector<BYTE> buffer;
  DWORD query_rc = ERROR_INSUFFICIENT_BUFFER;
  for (int attempt = 0; attempt < 3; ++attempt) {
    query_rc = ::GetExtendedTcpTable(
        buffer.empty() ? nullptr : buffer.data(), &table_size, FALSE, AF_INET,
        TCP_TABLE_OWNER_PID_CONNECTIONS, 0);
    if (query_rc == NO_ERROR) {
      break;
    }
    if (query_rc != ERROR_INSUFFICIENT_BUFFER || table_size == 0) {
      return {0, 0};
    }
    buffer.resize(table_size);
  }
  if (query_rc != NO_ERROR || buffer.empty()) {
    return {0, 0};
  }

  const auto* table =
      reinterpret_cast<const MIB_TCPTABLE_OWNER_PID*>(buffer.data());
  const DWORD self_pid = ::GetCurrentProcessId();
  const DWORD https_port = static_cast<DWORD>(::htons(443));

  int32_t matched = 0;
  int32_t closed = 0;
  for (DWORD i = 0; i < table->dwNumEntries; ++i) {
    const MIB_TCPROW_OWNER_PID& row = table->table[i];
    if (row.dwOwningPid == self_pid) {
      continue;
    }
    if (row.dwState != MIB_TCP_STATE_ESTAB) {
      continue;
    }
    if ((row.dwRemotePort & 0xFFFFu) != https_port) {
      continue;
    }
    if (target_addrs.find(row.dwRemoteAddr) == target_addrs.end()) {
      continue;
    }
    ++matched;

    MIB_TCPROW delete_row = {};
    delete_row.dwState = MIB_TCP_STATE_DELETE_TCB;
    delete_row.dwLocalAddr = row.dwLocalAddr;
    delete_row.dwLocalPort = row.dwLocalPort;
    delete_row.dwRemoteAddr = row.dwRemoteAddr;
    delete_row.dwRemotePort = row.dwRemotePort;
    if (::SetTcpEntry(&delete_row) == NO_ERROR) {
      ++closed;
    }
  }
  return {matched, closed};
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

  win_proxy_channel_ =
      std::make_unique<flutter::MethodChannel<flutter::EncodableValue>>(
          flutter_controller_->engine()->messenger(), kWinProxyChannelName,
          &flutter::StandardMethodCodec::GetInstance());
  win_proxy_channel_->SetMethodCallHandler(
      [](const flutter::MethodCall<flutter::EncodableValue>& call,
         std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>>
             result) {
        const std::string& method = call.method_name();
        if (method == "queryPacState") {
          const PacState state = QueryWinInetPacState();
          flutter::EncodableMap response;
          response[flutter::EncodableValue("flags")] =
              flutter::EncodableValue(static_cast<int32_t>(state.flags));
          response[flutter::EncodableValue("auto_config_url")] =
              flutter::EncodableValue(WideToUtf8(state.auto_config_url));
          result->Success(flutter::EncodableValue(response));
          return;
        }

        if (method == "enablePacProxy") {
          const auto* args =
              std::get_if<flutter::EncodableMap>(call.arguments());
          if (!args) {
            result->Error("invalid_args", "Expected map arguments");
            return;
          }
          const std::string pac_url = ReadStringArg(*args, "pac_url");
          if (pac_url.empty()) {
            result->Error("invalid_args", "Missing pac_url");
            return;
          }
          const PacState cur = QueryWinInetPacState();
          const DWORD new_flags = (cur.flags & ~PROXY_TYPE_AUTO_DETECT) |
                                  PROXY_TYPE_DIRECT | PROXY_TYPE_AUTO_PROXY_URL;
          const bool ok = ApplyWinInetPacOptions(new_flags, Utf8ToWide(pac_url));
          flutter::EncodableMap response;
          response[flutter::EncodableValue("ok")] = flutter::EncodableValue(ok);
          response[flutter::EncodableValue("previous_flags")] =
              flutter::EncodableValue(static_cast<int32_t>(cur.flags));
          result->Success(flutter::EncodableValue(response));
          return;
        }

        if (method == "disablePacProxy") {
          const auto* args =
              std::get_if<flutter::EncodableMap>(call.arguments());
          const int32_t prev_flags_i32 =
              args ? ReadInt32Arg(*args, "previous_flags",
                                  static_cast<int32_t>(PROXY_TYPE_DIRECT))
                   : static_cast<int32_t>(PROXY_TYPE_DIRECT);
          const std::wstring prev_pac_wide =
              args ? Utf8ToWide(ReadStringArg(*args, "previous_pac_url")) : L"";
          const DWORD prev_flags = static_cast<DWORD>(prev_flags_i32);

          bool ok = false;
          if (!prev_pac_wide.empty() &&
              !IsIronWardenLoopbackPacUrl(prev_pac_wide)) {
            const DWORD restore_flags = prev_flags | PROXY_TYPE_AUTO_PROXY_URL;
            ok = ApplyWinInetPacOptions(restore_flags, prev_pac_wide);
          } else {
            const DWORD clean_flags =
                (prev_flags &
                 ~(PROXY_TYPE_AUTO_PROXY_URL | PROXY_TYPE_AUTO_DETECT)) |
                PROXY_TYPE_DIRECT;
            ok = ApplyWinInetPacOptions(clean_flags, L"");
          }

          flutter::EncodableMap response;
          response[flutter::EncodableValue("ok")] = flutter::EncodableValue(ok);
          result->Success(flutter::EncodableValue(response));
          return;
        }

        if (method == "evictDirectAiSockets") {
          const auto* args =
              std::get_if<flutter::EncodableMap>(call.arguments());
          if (!args) {
            result->Error("invalid_args", "Expected map arguments");
            return;
          }
          const auto it = args->find(flutter::EncodableValue("ipv4_list"));
          if (it == args->end()) {
            result->Error("invalid_args", "Missing ipv4_list");
            return;
          }
          const auto* list =
              std::get_if<flutter::EncodableList>(&it->second);
          if (!list) {
            result->Error("invalid_args", "ipv4_list must be a list");
            return;
          }
          const auto [matched, closed] = EvictDirectAiSockets(*list);
          flutter::EncodableMap response;
          response[flutter::EncodableValue("matched")] =
              flutter::EncodableValue(matched);
          response[flutter::EncodableValue("closed")] =
              flutter::EncodableValue(closed);
          result->Success(flutter::EncodableValue(response));
          return;
        }

        result->NotImplemented();
      });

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
  if (win_proxy_channel_) {
    win_proxy_channel_->SetMethodCallHandler(nullptr);
    win_proxy_channel_.reset();
  }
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
