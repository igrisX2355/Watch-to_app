#include "playback_bridge.h"

#include <d3d11.h>
#include <shellapi.h>
#include <wrl/client.h>
#include <atomic>
#include <cstring>
#include <mutex>
#include <string>

using Microsoft::WRL::ComPtr;
using Value = flutter::EncodableValue;

namespace {
struct Param {
  int kind;
  void* data;
};

template <typename Function>
bool Bind(HMODULE module, const char* name, Function& target) {
  const auto address = GetProcAddress(module, name);
  static_assert(sizeof(address) == sizeof(target));
  std::memcpy(&target, &address, sizeof(target));
  return target != nullptr;
}
}

struct PlaybackBridge::Surface {
  FlutterDesktopTextureRegistrarRef registrar = nullptr;
  int64_t id = -1;
  ComPtr<ID3D11Device> device;
  ComPtr<ID3D11DeviceContext> context;
  ComPtr<ID3D11Texture2D> texture;
  FlutterDesktopGpuSurfaceDescriptor descriptor{};
  std::mutex mutex;
  std::atomic<bool> closing{false};
  UINT width = 640;
  UINT height = 360;
  void* renderer = nullptr;
  int (*create)(void**, void*, Param*) = nullptr;
  int (*render)(void*, Param*) = nullptr;
  void (*set_callback)(void*, void (*)(void*), void*) = nullptr;
  void (*destroy)(void*) = nullptr;

  ~Surface() {
    if (renderer) destroy(renderer);
  }

  bool Allocate() {
    D3D11_TEXTURE2D_DESC desc{};
    desc.Width = width;
    desc.Height = height;
    desc.MipLevels = desc.ArraySize = desc.SampleDesc.Count = 1;
    desc.Format = DXGI_FORMAT_B8G8R8A8_UNORM;
    desc.BindFlags = D3D11_BIND_RENDER_TARGET | D3D11_BIND_SHADER_RESOURCE;
    desc.MiscFlags = D3D11_RESOURCE_MISC_SHARED;
    ComPtr<ID3D11Texture2D> next;
    ComPtr<IDXGIResource> resource;
    HANDLE shared = nullptr;
    if (FAILED(device->CreateTexture2D(&desc, nullptr, &next)) ||
        FAILED(next.As(&resource)) || FAILED(resource->GetSharedHandle(&shared))) {
      return false;
    }
    texture = next;
    descriptor.struct_size = sizeof(descriptor);
    descriptor.handle = shared;
    descriptor.width = descriptor.visible_width = width;
    descriptor.height = descriptor.visible_height = height;
    descriptor.format = kFlutterDesktopPixelFormatBGRA8888;
    return true;
  }

  static void Updated(void* data) {
    auto* surface = static_cast<Surface*>(data);
    if (!surface->closing.load()) {
      FlutterDesktopTextureRegistrarMarkExternalTextureFrameAvailable(
          surface->registrar, surface->id);
    }
  }

  static const FlutterDesktopGpuSurfaceDescriptor* Frame(size_t, size_t, void* data) {
    auto* surface = static_cast<Surface*>(data);
    std::lock_guard<std::mutex> lock(surface->mutex);
    if (surface->closing.load()) return nullptr;
    if ((surface->descriptor.width != surface->width ||
         surface->descriptor.height != surface->height) && !surface->Allocate()) {
      return nullptr;
    }
    auto* target = surface->texture.Get();
    int block = 0;
    Param args[] = {{22, &target}, {12, &block}, {0, nullptr}};
    if (surface->render(surface->renderer, args) < 0) return nullptr;
    surface->context->Flush();
    return &surface->descriptor;
  }

  bool Attach(FlutterDesktopPluginRegistrarRef plugin, void* player) {
    const auto module = GetModuleHandleW(L"libmpv-2.dll");
    if (!module || !Bind(module, "mpv_render_context_create", create) ||
        !Bind(module, "mpv_render_context_render", render) ||
        !Bind(module, "mpv_render_context_free", destroy) ||
        !Bind(module, "mpv_render_context_set_update_callback", set_callback)) return false;
    registrar = FlutterDesktopRegistrarGetTextureRegistrar(plugin);
    ComPtr<IDXGIAdapter> adapter;
    if (!registrar || !FlutterDesktopPluginRegistrarGetGraphicsAdapter(plugin, &adapter)) return false;
    if (FAILED(D3D11CreateDevice(adapter.Get(), D3D_DRIVER_TYPE_UNKNOWN, nullptr,
        D3D11_CREATE_DEVICE_BGRA_SUPPORT | D3D11_CREATE_DEVICE_VIDEO_SUPPORT,
        nullptr, 0, D3D11_SDK_VERSION, &device, nullptr, &context)) || !Allocate()) return false;
    auto* raw = device.Get();
    char api[] = "d3d11";
    Param params[] = {{1, api}, {21, &raw}, {0, nullptr}};
    if (create(&renderer, player, params) < 0) return false;
    FlutterDesktopTextureInfo info{};
    info.type = kFlutterDesktopGpuSurfaceTexture;
    info.gpu_surface_config = {sizeof(FlutterDesktopGpuSurfaceTextureConfig),
        kFlutterDesktopGpuSurfaceTypeDxgiSharedHandle, Frame, this};
    id = FlutterDesktopTextureRegistrarRegisterExternalTexture(registrar, &info);
    if (id < 0) return false;
    set_callback(renderer, Updated, this);
    return true;
  }

  void Detach() {
    closing.store(true);
    {
      std::lock_guard<std::mutex> lock(mutex);
      if (renderer) {
        set_callback(renderer, nullptr, nullptr);
        destroy(renderer);
        renderer = nullptr;
      }
    }
  }

  static void Unregister(const std::shared_ptr<Surface>& surface) {
    surface->Detach();
    auto* retained = new std::shared_ptr<Surface>(surface);
    FlutterDesktopTextureRegistrarUnregisterExternalTexture(surface->registrar, surface->id,
        [](void* data) { delete static_cast<std::shared_ptr<Surface>*>(data); }, retained);
  }
};

PlaybackBridge::PlaybackBridge(flutter::FlutterEngine* engine, HWND window)
    : window_(window), channel_(engine->messenger(), "watchto/player",
                               &flutter::StandardMethodCodec::GetInstance()) {
  const auto plugin = engine->GetRegistrarForPlugin("WatchtoPlayback");
  channel_.SetMethodCallHandler([this, plugin](const auto& call, auto result) {
    const auto* args = call.arguments();
    if (call.method_name() == "openYouTube") {
      const auto* id = args ? std::get_if<std::string>(args) : nullptr;
      if (!id || id->size() != 11 || id->find_first_not_of(
              "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789_-") != std::string::npos) {
        result->Error("arguments");
        return;
      }
      std::wstring url = L"https://www.youtube.com/watch?v=";
      for (char character : *id) url += static_cast<wchar_t>(character);
      const auto opened = ShellExecuteW(window_, L"open", url.c_str(), nullptr, nullptr, SW_SHOWNORMAL);
      if (reinterpret_cast<INT_PTR>(opened) <= 32) {
        result->Error("browser");
      } else {
        result->Success();
      }
      return;
    }
    if (call.method_name() == "fullscreen" && args && std::holds_alternative<bool>(*args)) {
      Fullscreen(std::get<bool>(*args));
      result->Success();
      return;
    }
    const auto* values = args ? std::get_if<flutter::EncodableList>(args) : nullptr;
    if (!values || values->empty()) { result->Error("arguments"); return; }
    const auto key = values->at(0).LongValue();
    if (call.method_name() == "attach") {
      auto surface = std::make_shared<Surface>();
      if (!surface->Attach(plugin, reinterpret_cast<void*>(key))) {
        result->Error("renderer");
        return;
      }
      surfaces_[surface->id] = surface;
      result->Success(Value(surface->id));
      return;
    }
    auto found = surfaces_.find(key);
    if (found == surfaces_.end()) {
      if (call.method_name() == "detach") result->Success();
      else result->Error("closed");
      return;
    }
    auto surface = found->second;
    if (call.method_name() == "resize" && values->size() == 3) {
      const auto width = values->at(1).LongValue();
      const auto height = values->at(2).LongValue();
      if (width > 0 && height > 0 && width <= 8192 && height <= 8192) {
        std::lock_guard<std::mutex> lock(surface->mutex);
        surface->width = static_cast<UINT>(width);
        surface->height = static_cast<UINT>(height);
      }
      Surface::Updated(surface.get());
      result->Success();
    } else if (call.method_name() == "detach") {
      surfaces_.erase(found);
      Surface::Unregister(surface);
      result->Success();
    } else {
      result->NotImplemented();
    }
  });
}

PlaybackBridge::~PlaybackBridge() {
  channel_.SetMethodCallHandler(nullptr);
  for (auto& entry : surfaces_) {
    Surface::Unregister(entry.second);
  }
}

void PlaybackBridge::Fullscreen(bool enable) {
  if (enable == (style_ != 0)) return;
  if (enable) {
    MONITORINFO monitor{};
    monitor.cbSize = sizeof(monitor);
    placement_.length = sizeof(placement_);
    if (!GetWindowPlacement(window_, &placement_) ||
        !GetMonitorInfo(MonitorFromWindow(window_, MONITOR_DEFAULTTONEAREST), &monitor)) return;
    style_ = GetWindowLongPtr(window_, GWL_STYLE);
    SetWindowLongPtr(window_, GWL_STYLE, style_ & ~static_cast<LONG_PTR>(WS_OVERLAPPEDWINDOW));
    const auto& rect = monitor.rcMonitor;
    SetWindowPos(window_, HWND_TOP, rect.left, rect.top, rect.right - rect.left,
                 rect.bottom - rect.top, SWP_FRAMECHANGED | SWP_NOACTIVATE);
  } else {
    SetWindowLongPtr(window_, GWL_STYLE, style_);
    SetWindowPlacement(window_, &placement_);
    SetWindowPos(window_, nullptr, 0, 0, 0, 0,
                 SWP_FRAMECHANGED | SWP_NOMOVE | SWP_NOSIZE | SWP_NOZORDER | SWP_NOACTIVATE);
    style_ = 0;
  }
}
