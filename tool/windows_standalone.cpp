#define WIN32_LEAN_AND_MEAN
#define NOMINMAX
#include <windows.h>
#include <shlobj.h>

#include <algorithm>
#include <array>
#include <cstdint>
#include <cstring>
#include <filesystem>
#include <fstream>
#include <memory>
#include <set>
#include <stdexcept>
#include <string>
#include <vector>

#include "7z.h"
#include "7zAlloc.h"
#include "7zCrc.h"
#include "package_version.h"

namespace {
namespace fs = std::filesystem;
constexpr std::uintmax_t kMaxExpanded = 512 * 1024 * 1024;
const ISzAlloc kAllocator{SzAlloc, SzFree};

struct ArchiveStream {
  ILookInStream methods{Look, Skip, Read, Seek};
  const Byte* data;
  size_t size;
  size_t position = 0;

  ArchiveStream(const Byte* payload, size_t length) : data(payload), size(length) {}

  static const ArchiveStream& Get(ILookInStreamPtr stream) {
    return *reinterpret_cast<const ArchiveStream*>(stream);
  }
  static SRes Look(ILookInStreamPtr stream, const void** buffer, size_t* length) {
    const auto& self = Get(stream);
    *length = std::min(*length, self.size - self.position);
    *buffer = self.data + self.position;
    return SZ_OK;
  }
  static SRes Skip(ILookInStreamPtr stream, size_t length) {
    auto& self = const_cast<ArchiveStream&>(Get(stream));
    if (length > self.size - self.position) return SZ_ERROR_INPUT_EOF;
    self.position += length;
    return SZ_OK;
  }
  static SRes Read(ILookInStreamPtr stream, void* buffer, size_t* length) {
    const void* source;
    Look(stream, &source, length);
    if (*length) std::memcpy(buffer, source, *length);
    return Skip(stream, *length);
  }
  static SRes Seek(ILookInStreamPtr stream, Int64* position, ESzSeek origin) {
    auto& self = const_cast<ArchiveStream&>(Get(stream));
    const Int64 base = origin == SZ_SEEK_SET ? 0 :
        origin == SZ_SEEK_CUR ? self.position : self.size;
    if (*position < -base || *position > static_cast<Int64>(self.size) - base)
      return SZ_ERROR_INPUT_EOF;
    *position += base;
    self.position = static_cast<size_t>(*position);
    return SZ_OK;
  }
};

struct Entry {
  fs::path path;
  UInt32 index;
  std::uintmax_t size;
  UInt32 crc;
};

std::wstring LowerAscii(std::wstring text) {
  for (auto& letter : text) if (letter >= L'A' && letter <= L'Z') letter += L'a' - L'A';
  return text;
}

bool SafePath(const std::wstring& path) {
  if (path.empty() || path.back() == L'/') return false;
  for (size_t start = 0; start < path.size();) {
    const auto end = path.find(L'/', start);
    auto part = path.substr(start, end - start);
    if (part.empty() || part.back() == L'.' || part.back() == L' ' ||
        part.find_first_not_of(L"ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789_-.+ ") !=
            std::wstring::npos) return false;
    part = LowerAscii(part.substr(0, part.find(L'.')));
    if (part == L"con" || part == L"prn" || part == L"aux" || part == L"nul" ||
        (part.size() == 4 && (part.compare(0, 3, L"com") == 0 || part.compare(0, 3, L"lpt") == 0) &&
         part.back() >= L'0' && part.back() <= L'9')) return false;
    if (end == std::wstring::npos) break;
    start = end + 1;
  }
  return true;
}

struct Package {
  ArchiveStream stream;
  CSzArEx archive;
  std::vector<Entry> files;
  std::set<std::wstring> directories;

  explicit Package(ArchiveStream source) : stream(source) { SzArEx_Init(&archive); }
  ~Package() { SzArEx_Free(&archive, &kAllocator); }

  void Open() {
    CrcGenerateTable();
    if (SzArEx_Open(&archive, &stream.methods, &kAllocator, &kAllocator) != SZ_OK ||
        archive.NumFiles > 10000) throw std::runtime_error("Invalid archive header");
    std::set<std::wstring> paths;
    std::uintmax_t total = 0;
    for (UInt32 index = 0; index < archive.NumFiles; ++index) {
      const auto length = SzArEx_GetFileNameUtf16(&archive, index, nullptr);
      if (length < 2 || length > 220) throw std::runtime_error("Invalid archive path length");
      std::array<UInt16, 220> name{};
      SzArEx_GetFileNameUtf16(&archive, index, name.data());
      const std::wstring relative(name.begin(), name.begin() + length - 1);
      if (!SafePath(relative) || !paths.insert(LowerAscii(relative)).second || SzArEx_IsDir(&archive, index))
        throw std::runtime_error("Unexpected archive entry");
      const auto size = SzArEx_GetFileSize(&archive, index);
      if (size > kMaxExpanded - total || (size && !SzBitWithVals_Check(&archive.CRCs, index)))
        throw std::runtime_error("Invalid archive file manifest");
      total += size;
      fs::path path(relative);
      for (auto parent = path.parent_path(); !parent.empty(); parent = parent.parent_path())
        directories.insert(LowerAscii(parent.generic_wstring()));
      files.push_back({path, index, size, size ? archive.CRCs.Vals[index] : 0});
    }
    for (const auto& folder : directories)
      if (paths.count(folder)) throw std::runtime_error("Conflicting archive paths");
    if (!paths.count(L"watchto.exe") || !paths.count(L"data/app.so") || !paths.count(L"build.txt"))
      throw std::runtime_error("Incomplete application manifest");
  }

  bool IsValid(const fs::path& root) const {
    const auto attributes = GetFileAttributesW(root.c_str());
    if (attributes == INVALID_FILE_ATTRIBUTES || !(attributes & FILE_ATTRIBUTE_DIRECTORY) ||
        (attributes & FILE_ATTRIBUTE_REPARSE_POINT)) return false;
    size_t count = 0;
    std::error_code error;
    fs::recursive_directory_iterator item(root, error), end;
    for (; !error && item != end; item.increment(error)) {
      const auto flags = GetFileAttributesW(item->path().c_str());
      if (flags == INVALID_FILE_ATTRIBUTES || (flags & FILE_ATTRIBUTE_REPARSE_POINT)) return false;
      if (flags & FILE_ATTRIBUTE_DIRECTORY) {
        if (!directories.count(LowerAscii(item->path().lexically_relative(root).generic_wstring())))
          return false;
      } else if (++count > files.size()) {
        return false;
      }
    }
    if (error || count != files.size()) return false;
    std::vector<char> buffer(256 * 1024);
    for (const auto& entry : files) {
      const auto path = root / entry.path;
      if (fs::file_size(path, error) != entry.size || error) return false;
      std::ifstream input(path, std::ios::binary);
      if (!input) return false;
      UInt32 crc = CRC_INIT_VAL;
      for (auto remaining = entry.size; remaining;) {
        const auto size = static_cast<std::streamsize>(std::min<std::uintmax_t>(remaining, buffer.size()));
        if (!input.read(buffer.data(), size)) return false;
        crc = CrcUpdate(crc, buffer.data(), static_cast<size_t>(size));
        remaining -= size;
      }
      if (CRC_GET_DIGEST(crc) != entry.crc) return false;
    }
    return true;
  }

  void Extract(const fs::path& root) {
    struct Block {
      Byte* bytes = nullptr;
      ~Block() { SzFree(&kAllocator, bytes); }
    } buffer;
    UInt32 block = static_cast<UInt32>(-1);
    size_t capacity = 0;
    for (const auto& entry : files) {
      size_t offset = 0, size = 0;
      if (SzArEx_Extract(&archive, &stream.methods, entry.index, &block, &buffer.bytes,
                         &capacity, &offset, &size, &kAllocator, &kAllocator) != SZ_OK ||
          size != entry.size) throw std::runtime_error("Application decompression failed");
      const auto path = root / entry.path;
      fs::create_directories(path.parent_path());
      std::ofstream output(path, std::ios::binary | std::ios::trunc);
      if (size) output.write(reinterpret_cast<const char*>(buffer.bytes + offset), size);
      output.close();
      if (!output) throw std::runtime_error("Cannot write application cache");
    }
  }
};

struct Handle {
  HANDLE value;
  ~Handle() { if (value && value != INVALID_HANDLE_VALUE) CloseHandle(value); }
};

void RequireDirectory(const fs::path& path) {
  fs::create_directory(path);
  const auto flags = GetFileAttributesW(path.c_str());
  if (flags == INVALID_FILE_ATTRIBUTES || !(flags & FILE_ATTRIBUTE_DIRECTORY) ||
      (flags & FILE_ATTRIBUTE_REPARSE_POINT)) throw std::runtime_error("Unsafe cache directory");
}

void RemoveCache(const fs::path& path) {
  const auto flags = GetFileAttributesW(path.c_str());
  if (flags == INVALID_FILE_ATTRIBUTES) return;
  if (flags & FILE_ATTRIBUTE_DIRECTORY) {
    if (!(flags & FILE_ATTRIBUTE_REPARSE_POINT))
      for (const auto& child : fs::directory_iterator(path)) RemoveCache(child.path());
    if (RemoveDirectoryW(path.c_str())) return;
  } else if (DeleteFileW(path.c_str())) {
    return;
  }
  throw std::runtime_error("Cannot replace the old cache; close other copies of Soul Watch");
}
}  // namespace

int WINAPI wWinMain(HINSTANCE module, HINSTANCE, wchar_t* arguments, int) {
  try {
    const auto resource = FindResourceW(module, MAKEINTRESOURCEW(201), MAKEINTRESOURCEW(10));
    if (!resource) throw std::runtime_error("Missing embedded application");
    const auto data = static_cast<const Byte*>(LockResource(LoadResource(module, resource)));
    if (!data) throw std::runtime_error("Cannot read embedded application");
    Package package({data, SizeofResource(module, resource)});
    package.Open();

    wchar_t* knownFolder = nullptr;
    if (FAILED(SHGetKnownFolderPath(FOLDERID_LocalAppData, 0, nullptr, &knownFolder)))
      throw std::runtime_error("Cannot locate Local AppData");
    const std::unique_ptr<wchar_t, decltype(&CoTaskMemFree)> folder(knownFolder, CoTaskMemFree);
    const auto base = fs::path(folder.get()) / L"Soul Watch";
    RequireDirectory(base);
    const auto cache = base / L"Portable";
    RequireDirectory(cache);
    const auto target = cache / WATCHTO_PACKAGE_VERSION;
    const auto stage = cache / (std::wstring(WATCHTO_PACKAGE_VERSION) + L".pending");
    const auto lockPath = cache / (std::wstring(WATCHTO_PACKAGE_VERSION) + L".lock");
    Handle lock{CreateFileW(lockPath.c_str(), GENERIC_READ | GENERIC_WRITE,
                           FILE_SHARE_READ | FILE_SHARE_WRITE, nullptr, OPEN_ALWAYS,
                           FILE_ATTRIBUTE_NORMAL | FILE_FLAG_OPEN_REPARSE_POINT, nullptr)};
    BY_HANDLE_FILE_INFORMATION lockInfo{};
    OVERLAPPED range{};
    if (lock.value == INVALID_HANDLE_VALUE || !GetFileInformationByHandle(lock.value, &lockInfo) ||
        (lockInfo.dwFileAttributes & (FILE_ATTRIBUTE_REPARSE_POINT | FILE_ATTRIBUTE_DIRECTORY)) ||
        !LockFileEx(lock.value, LOCKFILE_EXCLUSIVE_LOCK, 0, 1, 0, &range))
      throw std::runtime_error("Cannot lock the application cache");
    if (!package.IsValid(target)) {
      RemoveCache(stage);
      RequireDirectory(stage);
      package.Extract(stage);
      if (!package.IsValid(stage)) throw std::runtime_error("Application cache failed verification");
      RemoveCache(target);
      fs::rename(stage, target);
    }
    const auto executable = target / L"watchto.exe";
    auto command = L"\"" + executable.native() + L"\" " + arguments;
    STARTUPINFOW startup{};
    startup.cb = sizeof(startup);
    PROCESS_INFORMATION process{};
    if (!CreateProcessW(executable.c_str(), command.data(), nullptr, nullptr, FALSE, 0, nullptr,
                        target.c_str(), &startup, &process))
      throw std::runtime_error("Cannot start the extracted application");
    CloseHandle(process.hThread);
    CloseHandle(process.hProcess);
    return 0;
  } catch (const std::exception& error) {
    MessageBoxA(nullptr, error.what(), "Soul Watch could not start", MB_OK | MB_ICONERROR);
    return 1;
  }
}
