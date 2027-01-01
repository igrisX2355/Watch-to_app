#include "playback_bridge.h"

#include <d3d11.h>
#include <d3d11_4.h>
#include <shellapi.h>
#include <wrl/client.h>
#include <atomic>
#include <algorithm>
#include <chrono>
#include <cstring>
#include <mutex>
#include <string>
#include <thread>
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
  struct Slot {
    ComPtr<ID3D11Texture2D> texture;
    FlutterDesktopGpuSurfaceDescriptor descriptor{};
    FlutterDesktopPixelBuffer pixels{};
    std::vector<uint8_t> rgba;
  };
  using FrameRef = std::shared_ptr<Slot>;
  FrameRef frames[3];
  int latest = -1;
  int acquired = -1;
  bool software = false;
  bool has_adapter = false;
  DXGI_ADAPTER_DESC adapter{};
  std::string adapter_name;
  std::string driver;
  std::atomic<uint64_t> received{0};
  std::atomic<uint64_t> skipped{0};
  std::mutex producer;
  std::mutex mutex;
  std::atomic<bool> closing{false};
  void* session = nullptr;
  std::atomic<int64_t> present_gap_us{0}, present_max_gap_us{0}, copy_max_us{0};
  std::chrono::steady_clock::time_point previous_present{};
  using Retained = std::shared_ptr<Surface>;
  using Present = bool (*)(uintptr_t, void*, UINT, UINT, UINT);
  void* (*open)(const char*, uint64_t, int64_t, uintptr_t, Present, void (*)(uintptr_t)) = nullptr;
  bool (*control)(void*, const char*) = nullptr;
  bool (*status)(void*, char*, size_t) = nullptr;
  void (*close)(void*) = nullptr;

  static void Release(void* data) { delete static_cast<FrameRef*>(data); }

  bool Allocate(Slot& slot, UINT width, UINT height) {
    D3D11_TEXTURE2D_DESC desc{};
    desc.Width = width;
    desc.Height = height;
    desc.MipLevels = desc.ArraySize = desc.SampleDesc.Count = 1;
    desc.Format = DXGI_FORMAT_B8G8R8A8_UNORM;
    desc.BindFlags = D3D11_BIND_RENDER_TARGET | D3D11_BIND_SHADER_RESOURCE;
    desc.MiscFlags = D3D11_RESOURCE_MISC_SHARED;
    ComPtr<IDXGIResource> resource;
    HANDLE shared = nullptr;
    if (FAILED(device->CreateTexture2D(&desc, nullptr, &slot.texture)) ||
        FAILED(slot.texture.As(&resource)) || FAILED(resource->GetSharedHandle(&shared))) {
      return false;
    }
    auto& descriptor = slot.descriptor;
    descriptor.struct_size = sizeof(descriptor);
    descriptor.handle = shared;
    descriptor.width = descriptor.visible_width = width;
    descriptor.height = descriptor.visible_height = height;
    descriptor.format = kFlutterDesktopPixelFormatBGRA8888;
    descriptor.release_callback = Release;
    return true;
  }

  bool Copy(Slot& slot, ID3D11Resource* source, UINT index, UINT width, UINT height) {
    ComPtr<ID3D11Texture2D> image;
    if (FAILED(source->QueryInterface(IID_PPV_ARGS(&image)))) return false;
    D3D11_TEXTURE2D_DESC desc{};
    image->GetDesc(&desc);
    if (desc.Format != DXGI_FORMAT_B8G8R8A8_UNORM || desc.Width < width || desc.Height < height ||
        desc.MipLevels != 1 || index >= desc.ArraySize || desc.SampleDesc.Count != 1) return false;
    ComPtr<ID3D11Device> frame_device;
    source->GetDevice(&frame_device);
    if (frame_device.Get() != device.Get()) {
      ComPtr<IDXGIDevice> dxgi;
      ComPtr<IDXGIAdapter> actual;
      DXGI_ADAPTER_DESC info{};
      if (FAILED(frame_device.As(&dxgi)) || FAILED(dxgi->GetAdapter(&actual)) ||
          FAILED(actual->GetDesc(&info)) || (has_adapter &&
          std::memcmp(&adapter.AdapterLuid, &info.AdapterLuid, sizeof(LUID)) != 0)) return false;
      device = frame_device;
      device->GetImmediateContext(&context);
      ComPtr<ID3D11Multithread> safety;
      if (FAILED(context.As(&safety))) return false;
      safety->SetMultithreadProtected(TRUE);
    }
    ComPtr<ID3D11Device> owner;
    if (slot.texture) slot.texture->GetDevice(&owner);
    if (owner.Get() != device.Get() || slot.descriptor.width != width || slot.descriptor.height != height) {
      if (!Allocate(slot, width, height)) return false;
    }
    D3D11_BOX box{0, 0, 0, width, height, 1};
    context->CopySubresourceRegion(slot.texture.Get(), 0, 0, 0, 0, source, index, &box);
    context->Flush();
    return SUCCEEDED(device->GetDeviceRemovedReason());
  }

  static bool Show(uintptr_t token, void* source, UINT index, UINT width, UINT height) {
    const auto& surface = *reinterpret_cast<Retained*>(token);
    if (!source || !width || !height || width > 16384 || height > 16384) return false;
    {
      std::lock_guard<std::mutex> writer(surface->producer);
      std::unique_lock<std::mutex> lock(surface->mutex);
      if (surface->closing.load()) return true;
      const auto copy_started = std::chrono::steady_clock::now();
      // Never copy into the published or compositor-owned slot. GPU work and
      // RGBA copies must not hold the lock used by Flutter's raster thread or
      // by detach on the platform thread. Three reusable slots bound memory.
      int next = -1;
      for (int candidate = 0; candidate < 3; ++candidate) {
        if (candidate != surface->latest && candidate != surface->acquired &&
            (!surface->frames[candidate] || surface->frames[candidate].use_count() == 1)) {
          next = candidate;
          break;
        }
      }
      if (next < 0) {
        ++surface->skipped;
        return true;
      }
      auto& slot = surface->frames[next];
      if (!slot) slot = std::make_shared<Slot>();
      lock.unlock();
      if (surface->software) {
        const auto* bytes = static_cast<const uint8_t*>(source);
        const size_t row_bytes = static_cast<size_t>(width) * 4;
        if (index < row_bytes) return false;
        slot->rgba.resize(row_bytes * height);
        if (index == row_bytes) {
          std::memcpy(slot->rgba.data(), bytes, slot->rgba.size());
        } else {
          for (size_t row = 0; row < height; ++row) {
            std::memcpy(slot->rgba.data() + row * row_bytes,
                        bytes + row * index, row_bytes);
          }
        }
        slot->pixels.buffer = slot->rgba.data();
        slot->pixels.width = width;
        slot->pixels.height = height;
        slot->pixels.release_callback = Release;
      } else if (!surface->Copy(*slot, static_cast<ID3D11Resource*>(source), index, width, height)) {
        return false;
      }
      lock.lock();
      if (surface->closing.load()) return true;
      const auto now = std::chrono::steady_clock::now();
      const auto copy_us = std::chrono::duration_cast<std::chrono::microseconds>(now - copy_started).count();
      if (copy_us > surface->copy_max_us.load()) surface->copy_max_us.store(copy_us);
      if (surface->previous_present.time_since_epoch().count() != 0) {
        const auto gap = std::chrono::duration_cast<std::chrono::microseconds>(now - surface->previous_present).count();
        surface->present_gap_us.store(gap);
        if (gap > surface->present_max_gap_us.load()) surface->present_max_gap_us.store(gap);
      }
      surface->previous_present = now;
      if (surface->latest == next) ++surface->skipped;
      surface->latest = next;
    }
    FlutterDesktopTextureRegistrarMarkExternalTextureFrameAvailable(surface->registrar, surface->id);
    return true;
  }

  template <typename Descriptor, Descriptor Slot::*member>
  static const Descriptor* Frame(size_t, size_t, void* data) {
    auto* surface = static_cast<Surface*>(data);
    std::lock_guard<std::mutex> lock(surface->mutex);
    if (surface->closing.load() || surface->latest < 0) return nullptr;
    if (surface->acquired != surface->latest) {
      surface->acquired = surface->latest;
      ++surface->received;
    }
    const auto& frame = surface->frames[surface->latest];
    auto& descriptor = frame.get()->*member;
    descriptor.release_context = new FrameRef(frame);
    return &descriptor;
  }

  static HMODULE Library() {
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
    return module;
  }

  bool Attach(FlutterDesktopPluginRegistrarRef plugin) {
    const auto module = Library();
    if (!module || !Bind(module, "comparison_open", open) ||
        !Bind(module, "comparison_control", control) ||
        !Bind(module, "comparison_status", status) ||
        !Bind(module, "comparison_close", close)) return false;
    registrar = FlutterDesktopRegistrarGetTextureRegistrar(plugin);
    if (!registrar) return false;
    FlutterDesktopTextureInfo info{};
    ComPtr<IDXGIAdapter> graphics;
    if (FlutterDesktopPluginRegistrarGetGraphicsAdapter(plugin, &graphics) && graphics &&
        SUCCEEDED(graphics->GetDesc(&adapter))) {
      has_adapter = true;
      char name[512]{};
      WideCharToMultiByte(CP_UTF8, 0, adapter.Description, -1, name, 512, nullptr, nullptr);
      adapter_name = name;
      LARGE_INTEGER version{};
      if (SUCCEEDED(graphics->CheckInterfaceSupport(__uuidof(IDXGIDevice), &version))) {
        driver = std::to_string(HIWORD(version.HighPart)) + "." + std::to_string(LOWORD(version.HighPart)) +
            "." + std::to_string(HIWORD(version.LowPart)) + "." + std::to_string(LOWORD(version.LowPart));
      }
    }
    if (software) {
      info.type = kFlutterDesktopPixelBufferTexture;
      info.pixel_buffer_config.callback = Frame<FlutterDesktopPixelBuffer, &Slot::pixels>;
      info.pixel_buffer_config.user_data = this;
    } else {
      info.type = kFlutterDesktopGpuSurfaceTexture;
      info.gpu_surface_config = {sizeof(FlutterDesktopGpuSurfaceTextureConfig),
          kFlutterDesktopGpuSurfaceTypeDxgiSharedHandle,
          Frame<FlutterDesktopGpuSurfaceDescriptor, &Slot::descriptor>, this};
    }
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
    if (call.method_name() == "diagnosticSample") {
      static ULARGE_INTEGER previous_cpu{}, previous_wall{};
      FILETIME created{}, exited{}, kernel{}, user{}, wall{};
      flutter::EncodableMap sample;
      if (GetProcessTimes(GetCurrentProcess(), &created, &exited, &kernel, &user)) {
        GetSystemTimeAsFileTime(&wall);
        ULARGE_INTEGER k{}, u{}, current_wall{};
        k.LowPart = kernel.dwLowDateTime; k.HighPart = kernel.dwHighDateTime;
        u.LowPart = user.dwLowDateTime; u.HighPart = user.dwHighDateTime;
        current_wall.LowPart = wall.dwLowDateTime; current_wall.HighPart = wall.dwHighDateTime;
        const auto total = k.QuadPart + u.QuadPart;
        SYSTEM_INFO system{}; GetSystemInfo(&system);
        if (previous_wall.QuadPart && current_wall.QuadPart > previous_wall.QuadPart) {
          const double cpu = 100.0 * static_cast<double>(total - previous_cpu.QuadPart) /
              static_cast<double>(current_wall.QuadPart - previous_wall.QuadPart) /
              static_cast<double>(system.dwNumberOfProcessors ? system.dwNumberOfProcessors : 1);
          sample[Value("cpuPercent")] = Value(cpu);
        }
        previous_cpu.QuadPart = total; previous_wall = current_wall;
      }
      int64_t copy_max = 0, gap_max = 0;
      for (const auto& entry : surfaces_) {
        copy_max = (std::max)(copy_max, entry.second->copy_max_us.load());
        gap_max = (std::max)(gap_max, entry.second->present_max_gap_us.load());
      }
      sample[Value("copyMaxUs")] = Value(copy_max);
      sample[Value("presentMaxGapUs")] = Value(gap_max);
      result->Success(Value(sample));
      return;
    }
    if (call.method_name() == "gstWarm") {
      std::thread([] {
        void (*warm)() = nullptr;
        const auto module = Surface::Library();
        if (module && Bind(module, "comparison_warm", warm)) warm();
      }).detach();
      result->Success();
      return;
    }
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
      surface->software = values->size() == 2 && std::get<bool>(values->at(1));
      if (!json || !surface->Attach(plugin)) {
        result->Error("renderer");
        return;
      }
      MEMORYSTATUSEX memory{};
      memory.dwLength = sizeof(memory);
      GlobalMemoryStatusEx(&memory);
      int64_t adapter_luid = 0;
      static_assert(sizeof(adapter_luid) == sizeof(LUID));
      std::memcpy(&adapter_luid, &surface->adapter.AdapterLuid, sizeof(adapter_luid));
      surface->session = surface->open(json->c_str(), memory.ullAvailPhys, adapter_luid,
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
      char status[2048]{};
      if (surface->status(surface->session, status, sizeof(status))) {
        result->Success(Value(flutter::EncodableList{Value(std::string(status)),
            Value(surface->adapter_name), Value(surface->driver),
            Value(static_cast<int64_t>(surface->received.load())),
            Value(static_cast<int64_t>(surface->skipped.load()))}));
      }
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
