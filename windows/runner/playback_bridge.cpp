#include "playback_bridge.h"

#include <d3d11.h>
#include <d3d11_4.h>
#include <shellapi.h>
#include <wrl/client.h>
#include <atomic>
#include <cstring>
#include <mutex>
#include <string>
#include <vector>

using Microsoft::WRL::ComPtr;
using Value = flutter::EncodableValue;

namespace {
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
  void* session = nullptr;
  using Retained = std::shared_ptr<Surface>;
  using Present = bool (*)(uintptr_t, ID3D11Resource*, UINT, UINT, UINT);
  void* (*open)(const char*, uint64_t, uintptr_t, Present, void (*)(uintptr_t)) = nullptr;
  bool (*control)(void*, const char*) = nullptr;
  bool (*status)(void*, char*, size_t) = nullptr;
  void (*close)(void*) = nullptr;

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

  static bool Show(uintptr_t token, ID3D11Resource* source, UINT index,
                   UINT frame_width, UINT frame_height) {
    const auto& surface = *reinterpret_cast<Retained*>(token);
    std::lock_guard<std::mutex> lock(surface->mutex);
    if (surface->closing.load()) return true;
    if (!source || !frame_width || !frame_height) return false;
    ComPtr<ID3D11Device> frame_device;
    source->GetDevice(&frame_device);
    if (frame_device.Get() != surface->device.Get() || frame_width != surface->width ||
        frame_height != surface->height || !surface->texture) {
      surface->device = frame_device;
      frame_device->GetImmediateContext(&surface->context);
      ComPtr<ID3D11Multithread> safety;
      if (FAILED(surface->context.As(&safety))) return false;
      safety->SetMultithreadProtected(TRUE);
      surface->width = frame_width;
      surface->height = frame_height;
      if (!surface->Allocate()) return false;
    }
    D3D11_BOX box{0, 0, 0, frame_width, frame_height, 1};
    surface->context->CopySubresourceRegion(surface->texture.Get(), 0, 0, 0, 0,
                                            source, index, &box);
    surface->context->Flush();
    FlutterDesktopTextureRegistrarMarkExternalTextureFrameAvailable(
        surface->registrar, surface->id);
    return true;
  }

  static const FlutterDesktopGpuSurfaceDescriptor* Frame(size_t, size_t, void* data) {
    auto* surface = static_cast<Surface*>(data);
    std::lock_guard<std::mutex> lock(surface->mutex);
    if (surface->closing.load() || !surface->texture) return nullptr;
    return &surface->descriptor;
  }

  bool Attach(FlutterDesktopPluginRegistrarRef plugin) {
    static const auto module = []() -> HMODULE {
      wchar_t path[32768];
      const DWORD length = GetModuleFileNameW(nullptr, path, 32768);
      if (length == 0 || length >= 32768) return nullptr;
      const std::wstring executable(path, length);
      const auto root = executable.substr(0, executable.find_last_of(L'\\')) + L"\\gst";
      SetEnvironmentVariableW(L"GST_PLUGIN_SYSTEM_PATH_1_0", (root + L"\\lib\\gstreamer-1.0").c_str());
      SetEnvironmentVariableW(L"GST_PLUGIN_PATH_1_0", L"");
      SetEnvironmentVariableW(L"GST_REGISTRY_FORK", L"no");
      SetEnvironmentVariableW(L"GIO_EXTRA_MODULES", (root + L"\\lib\\gio\\modules").c_str());
      const auto bin = root + L"\\bin";
      AddDllDirectory(bin.c_str());
      const auto size = GetEnvironmentVariableW(L"PATH", nullptr, 0);
      std::vector<wchar_t> original(size);
      if (size && GetEnvironmentVariableW(L"PATH", original.data(), size) < size) {
        SetEnvironmentVariableW(L"PATH", (bin + L";" + original.data()).c_str());
      }
      return LoadLibraryExW((bin + L"\\watchto_comparison.dll").c_str(), nullptr,
          LOAD_LIBRARY_SEARCH_DLL_LOAD_DIR | LOAD_LIBRARY_SEARCH_DEFAULT_DIRS);
    }();
    if (!module || !Bind(module, "comparison_open", open) ||
        !Bind(module, "comparison_control", control) ||
        !Bind(module, "comparison_status", status) ||
        !Bind(module, "comparison_close", close)) return false;
    registrar = FlutterDesktopRegistrarGetTextureRegistrar(plugin);
    if (!registrar) return false;
    FlutterDesktopTextureInfo info{};
    info.type = kFlutterDesktopGpuSurfaceTexture;
    info.gpu_surface_config = {sizeof(FlutterDesktopGpuSurfaceTextureConfig),
        kFlutterDesktopGpuSurfaceTypeDxgiSharedHandle, Frame, this};
    id = FlutterDesktopTextureRegistrarRegisterExternalTexture(registrar, &info);
    return id >= 0;
  }

  void Detach() {
    std::lock_guard<std::mutex> lock(mutex);
    closing.store(true);
    if (session) close(session);
    session = nullptr;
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
    if (call.method_name() == "gstOpen") {
      const auto* json = std::get_if<std::string>(&values->at(0));
      auto surface = std::make_shared<Surface>();
      if (!json || !surface->Attach(plugin)) {
        result->Error("renderer");
        return;
      }
      MEMORYSTATUSEX memory{};
      memory.dwLength = sizeof(memory);
      GlobalMemoryStatusEx(&memory);
      surface->session = surface->open(json->c_str(), memory.ullAvailPhys,
          reinterpret_cast<uintptr_t>(new Surface::Retained(surface)), Surface::Show,
          [](uintptr_t token) { delete reinterpret_cast<Surface::Retained*>(token); });
      if (!surface->session) {
        Surface::Unregister(surface);
        result->Error("source");
        return;
      }
      surfaces_[surface->id] = surface;
      result->Success(Value(surface->id));
      return;
    }
    const auto key = values->at(0).LongValue();
    auto found = surfaces_.find(key);
    if (found == surfaces_.end()) {
      if (call.method_name() == "detach") result->Success();
      else result->Error("closed");
      return;
    }
    auto surface = found->second;
    if (call.method_name() == "gstControl" && values->size() == 2) {
      const auto* json = std::get_if<std::string>(&values->at(1));
      if (json && surface->control(surface->session, json->c_str())) result->Success();
      else result->Error("control");
    } else if (call.method_name() == "gstStatus") {
      char status[1024]{};
      if (surface->status(surface->session, status, sizeof(status))) result->Success(Value(std::string(status)));
      else result->Error("status");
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
