#include <windows.h>
#include <winhttp.h>

#include <cstdint>
#include <cwchar>

namespace {
class Handle {
 public:
  explicit Handle(HINTERNET value) : value_(value) {}
  Handle(const Handle&) = delete;
  Handle& operator=(const Handle&) = delete;
  ~Handle() {
    if (value_) ::WinHttpCloseHandle(value_);
  }
  HINTERNET get() const { return value_; }

 private:
  HINTERNET value_;
};
}  // namespace

// Called synchronously by a worker isolate. There is deliberately no URL,
// text, credential or header parameter. The numeric routes are public GETs.
extern "C" __declspec(dllexport) int32_t AstraDirectory(
    uint32_t route, uint32_t page, uint64_t area, uint8_t* buffer,
    uint32_t capacity, uint32_t* length) {
  if (!length || !buffer || capacity == 0 || capacity > (4u << 20) ||
      page == 0 || page > 10000 || area > 999999999999ULL) return 0;
  *length = 0;
  wchar_t path[256]{};
  const wchar_t* host = L"api.live.bilibili.com";
  const wchar_t* referer = L"https://live.bilibili.com/";
  switch (route) {
    case 1:
      swprintf_s(path, L"/xlive/web-interface/v1/webMain/getMoreRecList?platform=web&page=%u", page);
      break;
    case 2:
      swprintf_s(path, L"/room/v1/Area/getList?need_entrance=1&parent_id=0");
      break;
    case 3:
      swprintf_s(path, L"/room/v1/area/getRoomList?area_id=%llu&page=%u&page_size=30&sort_type=online",
                 static_cast<unsigned long long>(area), page);
      break;
    case 4:
    case 5:
    case 6:
      host = route == 5 ? L"m.douyu.com" : L"www.douyu.com";
      referer = L"https://www.douyu.com/";
      if (route == 4) {
        swprintf_s(path, L"/japi/weblist/apinc/allpage/6/%u", page);
      } else if (route == 5) {
        swprintf_s(path, L"/api/cate/list");
      } else {
        swprintf_s(path, L"/gapi/rkc/directory/mixList/2_%llu/%u",
                   static_cast<unsigned long long>(area), page);
      }
      break;
    default:
      return 0;
  }
  Handle session(::WinHttpOpen(L"Mozilla/5.0", WINHTTP_ACCESS_TYPE_NO_PROXY,
      WINHTTP_NO_PROXY_NAME, WINHTTP_NO_PROXY_BYPASS, 0));
  if (!session.get() || !::WinHttpSetTimeouts(session.get(), 3000, 4000, 3000, 4000)) return 0;
  Handle connection(::WinHttpConnect(session.get(), host, INTERNET_DEFAULT_HTTPS_PORT, 0));
  if (!connection.get()) return 0;
  Handle request(::WinHttpOpenRequest(connection.get(), L"GET", path, nullptr,
      referer, WINHTTP_DEFAULT_ACCEPT_TYPES, WINHTTP_FLAG_SECURE));
  if (!request.get()) return 0;
  DWORD disabled = WINHTTP_DISABLE_COOKIES | WINHTTP_DISABLE_REDIRECTS |
                   WINHTTP_DISABLE_AUTHENTICATION;
  if (!::WinHttpSetOption(request.get(), WINHTTP_OPTION_DISABLE_FEATURE,
                         &disabled, sizeof(disabled))) return 0;
  const auto start = ::GetTickCount64();
  const wchar_t* headers = route < 4
      ? L"Accept-Encoding: identity\r\nAccept: application/json\r\n"
      : L"Accept-Encoding: identity\r\nAccept: application/json\r\nOrigin: https://www.douyu.com\r\n";
  if (!::WinHttpSendRequest(request.get(), headers, static_cast<DWORD>(wcslen(headers)),
          WINHTTP_NO_REQUEST_DATA, 0, 0, 0) || !::WinHttpReceiveResponse(request.get(), nullptr)) {
    return ::GetLastError() == ERROR_WINHTTP_SECURE_FAILURE ? -1 : 0;
  }
  DWORD status = 0, bytes = sizeof(status);
  if (!::WinHttpQueryHeaders(request.get(), WINHTTP_QUERY_STATUS_CODE | WINHTTP_QUERY_FLAG_NUMBER,
          WINHTTP_HEADER_NAME_BY_INDEX, &status, &bytes, WINHTTP_NO_HEADER_INDEX)) return 0;
  if (status != 200) return static_cast<int32_t>(status);
  while (::GetTickCount64() - start < 9500) {
    DWORD read = 0;
    if (*length == capacity) {
      uint8_t extra = 0;
      if (!::WinHttpReadData(request.get(), &extra, 1, &read) || read) return 0;
      return 200;
    }
    const DWORD room = capacity - *length;
    if (!::WinHttpReadData(request.get(), buffer + *length, room > 32768 ? 32768 : room, &read)) return 0;
    if (read == 0) return 200;
    *length += read;
  }
  return 0;
}
