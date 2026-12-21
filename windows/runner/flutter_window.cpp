#include "flutter_window.h"

#include <optional>
#include <flutter/method_channel.h>
#include <flutter/standard_method_codec.h>

#include "flutter/generated_plugin_registrant.h"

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
  flutter::MethodChannel<flutter::EncodableValue> pip(
      flutter_controller_->engine()->messenger(), "sabuflix/pip",
      &flutter::StandardMethodCodec::GetInstance());
  pip.SetMethodCallHandler([this](const auto& call, auto result) {
    HWND hwnd = GetHandle();
    if (call.method_name() == "enter" && !mini_) {
      placement_.length = sizeof(WINDOWPLACEMENT);
      GetWindowPlacement(hwnd, &placement_);
      MONITORINFO info = {};
      info.cbSize = sizeof(info);
      GetMonitorInfo(MonitorFromWindow(hwnd, MONITOR_DEFAULTTONEAREST), &info);
      ShowWindow(hwnd, SW_RESTORE);
      SetWindowPos(hwnd, HWND_TOPMOST, info.rcWork.right - 464,
                   info.rcWork.bottom - 314, 440, 290, SWP_SHOWWINDOW);
      mini_ = true;
    } else if (call.method_name() == "leave" && mini_) {
      SetWindowPos(hwnd, HWND_NOTOPMOST, 0, 0, 0, 0, SWP_NOMOVE | SWP_NOSIZE);
      SetWindowPlacement(hwnd, &placement_);
      mini_ = false;
    }
    result->Success();
  });
  flutter::MethodChannel<flutter::EncodableValue> downloads(
      flutter_controller_->engine()->messenger(), "sabuflix/downloads",
      &flutter::StandardMethodCodec::GetInstance());
  downloads.SetMethodCallHandler([this](const auto& call, auto result) {
    downloading_ = call.method_name() == "active";
    SetWindowTextW(GetHandle(), downloading_ ? L"Sabuflix - Baixando" : L"Sabuflix");
    result->Success();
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
  if (flutter_controller_) {
    flutter_controller_ = nullptr;
  }

  Win32Window::OnDestroy();
}

LRESULT
FlutterWindow::MessageHandler(HWND hwnd, UINT const message,
                              WPARAM const wparam,
                              LPARAM const lparam) noexcept {
  if (message == WM_CLOSE && downloading_) {
    const int choice = MessageBoxW(
        hwnd, L"Minimizar o Sabuflix para continuar baixando?\n\n"
              L"Se escolher N\u00e3o, o aplicativo vai fechar e interromper os downloads.",
        L"Downloads em andamento", MB_YESNOCANCEL | MB_ICONQUESTION);
    if (choice == IDYES) {
      ShowWindow(hwnd, SW_MINIMIZE);
      return 0;
    }
    if (choice != IDNO) return 0;
  }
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
    case WM_FONTCHANGE:
      flutter_controller_->engine()->ReloadSystemFonts();
      break;
  }

  return Win32Window::MessageHandler(hwnd, message, wparam, lparam);
}
