#ifndef RUNNER_MEDIA_CONTROLS_H_
#define RUNNER_MEDIA_CONTROLS_H_

#include <unknwn.h>
#include <windows.h>
#include <shobjidl.h>

#include <flutter/binary_messenger.h>
#include <flutter/encodable_value.h>
#include <flutter/method_channel.h>
#include <winrt/Windows.Media.h>

#include <memory>
#include <string>

class MediaControls {
 public:
  MediaControls(HWND window, flutter::BinaryMessenger* messenger);
  ~MediaControls();

  bool HandleMessage(UINT message, WPARAM wparam, LPARAM lparam);

 private:
  void Update(const flutter::EncodableMap& arguments);
  void AddThumbButtons();
  void RefreshThumbButtons();
  void Send(WPARAM button);

  HWND window_;
  std::unique_ptr<flutter::MethodChannel<flutter::EncodableValue>> channel_;
  winrt::Windows::Media::SystemMediaTransportControls controls_{nullptr};
  winrt::event_token button_token_{};
  winrt::com_ptr<ITaskbarList3> taskbar_;
  UINT taskbar_created_message_;
  bool thumb_buttons_added_ = false;
  bool playing_ = false;
  bool has_song_ = false;
  HICON previous_icon_ = nullptr;
  HICON play_icon_ = nullptr;
  HICON pause_icon_ = nullptr;
  HICON next_icon_ = nullptr;
};

#endif
