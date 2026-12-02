#include "media_controls.h"

#include <flutter/standard_method_codec.h>
#include <systemmediatransportcontrolsinterop.h>
#include <winrt/Windows.Foundation.h>
#include <winrt/Windows.Storage.Streams.h>

#include "resource.h"

namespace {

using winrt::Windows::Media::MediaPlaybackStatus;
using winrt::Windows::Media::MediaPlaybackType;
using winrt::Windows::Media::SystemMediaTransportControls;
using winrt::Windows::Media::SystemMediaTransportControlsButton;
using winrt::Windows::Media::SystemMediaTransportControlsButtonPressedEventArgs;

constexpr UINT kButtonMessage = WM_APP + 0x41;
constexpr WPARAM kPrevious = 1;
constexpr WPARAM kPlay = 2;
constexpr WPARAM kPause = 3;
constexpr WPARAM kNext = 4;
constexpr WPARAM kToggle = 5;
constexpr UINT kThumbPrevious = 0;
constexpr UINT kThumbToggle = 1;
constexpr UINT kThumbNext = 2;
constexpr UINT kThumbCount = 3;

const char* ButtonName(WPARAM button) {
  switch (button) {
    case kPrevious:
      return "previous";
    case kPlay:
      return "play";
    case kPause:
      return "pause";
    case kNext:
      return "next";
    default:
      return "toggle";
  }
}

std::string StringArgument(const flutter::EncodableMap& arguments, const char* key) {
  auto found = arguments.find(flutter::EncodableValue(key));
  if (found == arguments.end()) return std::string();
  if (const auto* value = std::get_if<std::string>(&found->second)) return *value;
  return std::string();
}

bool BoolArgument(const flutter::EncodableMap& arguments, const char* key) {
  auto found = arguments.find(flutter::EncodableValue(key));
  if (found == arguments.end()) return false;
  if (const auto* value = std::get_if<bool>(&found->second)) return *value;
  return false;
}

HICON LoadThumbIcon(int resource) {
  int size = GetSystemMetrics(SM_CXSMICON);
  return static_cast<HICON>(
      LoadImage(GetModuleHandle(nullptr), MAKEINTRESOURCE(resource), IMAGE_ICON, size, size, 0));
}

}

MediaControls::MediaControls(HWND window, flutter::BinaryMessenger* messenger)
    : window_(window), taskbar_created_message_(RegisterWindowMessage(L"TaskbarButtonCreated")) {
  previous_icon_ = LoadThumbIcon(IDI_THUMB_PREVIOUS);
  play_icon_ = LoadThumbIcon(IDI_THUMB_PLAY);
  pause_icon_ = LoadThumbIcon(IDI_THUMB_PAUSE);
  next_icon_ = LoadThumbIcon(IDI_THUMB_NEXT);

  channel_ = std::make_unique<flutter::MethodChannel<flutter::EncodableValue>>(
      messenger, "aux/windows_media", &flutter::StandardMethodCodec::GetInstance());
  channel_->SetMethodCallHandler(
      [this](const flutter::MethodCall<flutter::EncodableValue>& call,
             std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>> result) {
        if (call.method_name() == "update") {
          if (const auto* arguments = std::get_if<flutter::EncodableMap>(call.arguments())) {
            Update(*arguments);
          }
          result->Success();
          return;
        }
        result->NotImplemented();
      });

  try {
    auto interop = winrt::get_activation_factory<SystemMediaTransportControls, ISystemMediaTransportControlsInterop>();
    winrt::check_hresult(interop->GetForWindow(window_, winrt::guid_of<SystemMediaTransportControls>(),
                                               winrt::put_abi(controls_)));
    controls_.IsPlayEnabled(true);
    controls_.IsPauseEnabled(true);
    controls_.IsNextEnabled(true);
    controls_.IsPreviousEnabled(true);
    controls_.IsEnabled(false);
    HWND target = window_;
    button_token_ = controls_.ButtonPressed(
        [target](const SystemMediaTransportControls&, const SystemMediaTransportControlsButtonPressedEventArgs& args) {
          WPARAM button = kToggle;
          switch (args.Button()) {
            case SystemMediaTransportControlsButton::Play:
              button = kPlay;
              break;
            case SystemMediaTransportControlsButton::Pause:
              button = kPause;
              break;
            case SystemMediaTransportControlsButton::Next:
              button = kNext;
              break;
            case SystemMediaTransportControlsButton::Previous:
              button = kPrevious;
              break;
            default:
              break;
          }
          PostMessage(target, kButtonMessage, button, 0);
        });
  } catch (const winrt::hresult_error&) {
    controls_ = nullptr;
  }
}

MediaControls::~MediaControls() {
  if (controls_) {
    controls_.ButtonPressed(button_token_);
    controls_.IsEnabled(false);
  }
  for (HICON icon : {previous_icon_, play_icon_, pause_icon_, next_icon_}) {
    if (icon) DestroyIcon(icon);
  }
}

void MediaControls::Update(const flutter::EncodableMap& arguments) {
  has_song_ = BoolArgument(arguments, "hasSong");
  playing_ = BoolArgument(arguments, "playing");
  RefreshThumbButtons();
  if (!controls_) return;
  try {
    controls_.IsEnabled(has_song_);
    if (!has_song_) {
      controls_.PlaybackStatus(MediaPlaybackStatus::Closed);
      return;
    }
    controls_.PlaybackStatus(playing_ ? MediaPlaybackStatus::Playing : MediaPlaybackStatus::Paused);
    auto updater = controls_.DisplayUpdater();
    updater.Type(MediaPlaybackType::Music);
    auto music = updater.MusicProperties();
    music.Title(winrt::to_hstring(StringArgument(arguments, "title")));
    music.Artist(winrt::to_hstring(StringArgument(arguments, "artist")));
    music.AlbumTitle(winrt::to_hstring(StringArgument(arguments, "album")));
    const std::string cover = StringArgument(arguments, "cover");
    if (cover.empty()) {
      updater.Thumbnail(nullptr);
    } else {
      updater.Thumbnail(winrt::Windows::Storage::Streams::RandomAccessStreamReference::CreateFromUri(
          winrt::Windows::Foundation::Uri(winrt::to_hstring(cover))));
    }
    updater.Update();
  } catch (const winrt::hresult_error&) {
  }
}

void MediaControls::AddThumbButtons() {
  if (thumb_buttons_added_ || !taskbar_) return;
  THUMBBUTTON buttons[kThumbCount] = {};
  const HICON icons[kThumbCount] = {previous_icon_, play_icon_, next_icon_};
  const wchar_t* tips[kThumbCount] = {L"Previous", L"Play", L"Next"};
  for (UINT index = 0; index < kThumbCount; index++) {
    buttons[index].dwMask = THB_ICON | THB_TOOLTIP | THB_FLAGS;
    buttons[index].iId = index;
    buttons[index].hIcon = icons[index];
    buttons[index].dwFlags = THBF_DISABLED;
    wcscpy_s(buttons[index].szTip, tips[index]);
  }
  if (SUCCEEDED(taskbar_->ThumbBarAddButtons(window_, kThumbCount, buttons))) {
    thumb_buttons_added_ = true;
    RefreshThumbButtons();
  }
}

void MediaControls::RefreshThumbButtons() {
  if (!thumb_buttons_added_ || !taskbar_) return;
  THUMBBUTTON buttons[kThumbCount] = {};
  const HICON icons[kThumbCount] = {previous_icon_, playing_ ? pause_icon_ : play_icon_, next_icon_};
  const wchar_t* tips[kThumbCount] = {L"Previous", playing_ ? L"Pause" : L"Play", L"Next"};
  for (UINT index = 0; index < kThumbCount; index++) {
    buttons[index].dwMask = THB_ICON | THB_TOOLTIP | THB_FLAGS;
    buttons[index].iId = index;
    buttons[index].hIcon = icons[index];
    buttons[index].dwFlags = has_song_ ? THBF_ENABLED : THBF_DISABLED;
    wcscpy_s(buttons[index].szTip, tips[index]);
  }
  taskbar_->ThumbBarUpdateButtons(window_, kThumbCount, buttons);
}

void MediaControls::Send(WPARAM button) {
  channel_->InvokeMethod("button", std::make_unique<flutter::EncodableValue>(std::string(ButtonName(button))));
}

bool MediaControls::HandleMessage(UINT message, WPARAM wparam, LPARAM lparam) {
  if (message == taskbar_created_message_) {
    taskbar_ = nullptr;
    thumb_buttons_added_ = false;
    if (SUCCEEDED(CoCreateInstance(CLSID_TaskbarList, nullptr, CLSCTX_INPROC_SERVER, IID_PPV_ARGS(taskbar_.put()))) &&
        SUCCEEDED(taskbar_->HrInit())) {
      AddThumbButtons();
    }
    return true;
  }
  if (message == kButtonMessage) {
    Send(wparam);
    return true;
  }
  if (message == WM_COMMAND && HIWORD(wparam) == THBN_CLICKED) {
    switch (LOWORD(wparam)) {
      case kThumbPrevious:
        Send(kPrevious);
        return true;
      case kThumbToggle:
        Send(kToggle);
        return true;
      case kThumbNext:
        Send(kNext);
        return true;
      default:
        break;
    }
  }
  return false;
}
