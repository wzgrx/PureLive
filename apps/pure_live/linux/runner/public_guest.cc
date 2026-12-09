#include "public_guest.h"

#include <cstring>
#include <memory>
#include <regex>
#include <set>
#include <string>
#include <vector>

#ifdef PURELIVE_WEBKIT_HEADERS
#include <dlfcn.h>
#include <webkit2/webkit2.h>

namespace {

// Only function-pointer types depend on the development headers. No WebKit
// symbol becomes a mandatory ELF dependency of the ordinary application.
#define GUEST_WEBKIT_SYMBOLS(X) \
  X(webkit_web_context_new_ephemeral) \
  X(webkit_web_context_get_website_data_manager) \
  X(webkit_website_data_manager_is_ephemeral) \
  X(webkit_website_data_manager_set_network_proxy_settings) \
  X(webkit_website_data_manager_clear) \
  X(webkit_website_data_manager_clear_finish) \
  X(webkit_network_proxy_settings_new) \
  X(webkit_network_proxy_settings_free) \
  X(webkit_web_view_new_with_context) \
  X(webkit_web_view_is_ephemeral) \
  X(webkit_web_view_get_user_content_manager) \
  X(webkit_web_view_get_settings) \
  X(webkit_settings_set_enable_javascript) \
  X(webkit_settings_set_user_agent) \
  X(webkit_settings_set_javascript_can_open_windows_automatically) \
  X(webkit_settings_set_media_playback_requires_user_gesture) \
  X(webkit_settings_set_allow_modal_dialogs) \
  X(webkit_web_view_set_is_muted) \
  X(webkit_user_script_new) \
  X(webkit_user_script_unref) \
  X(webkit_user_content_manager_add_script) \
  X(webkit_web_view_load_uri) \
  X(webkit_web_view_load_alternate_html) \
  X(webkit_web_view_get_uri) \
  X(webkit_web_view_stop_loading) \
  X(webkit_web_view_terminate_web_process) \
  X(webkit_web_view_call_async_javascript_function) \
  X(webkit_web_view_call_async_javascript_function_finish) \
  X(webkit_policy_decision_ignore) \
  X(webkit_response_policy_decision_is_main_frame_main_resource) \
  X(webkit_response_policy_decision_get_response) \
  X(webkit_uri_response_get_uri) \
  X(webkit_download_cancel) \
  X(webkit_script_dialog_close) \
  X(jsc_value_is_string) \
  X(jsc_value_to_string) \
  X(jsc_value_is_object) \
  X(jsc_value_get_context) \
  X(jsc_value_new_from_json) \
  X(jsc_value_object_get_property) \
  X(jsc_value_object_set_property) \
  X(jsc_value_new_string) \
  X(jsc_value_to_json) \
  X(webkit_web_context_get_cookie_manager) \
  X(webkit_cookie_manager_get_cookies) \
  X(webkit_cookie_manager_get_cookies_finish) \
  X(soup_cookie_to_cookie_header) \
  X(soup_cookie_free)

struct Api {
#define DECLARE(name) decltype(&::name) name = nullptr;
  GUEST_WEBKIT_SYMBOLS(DECLARE)
#undef DECLARE
  bool attempted = false;
  bool available = false;
  void* library = nullptr;

  bool Load() {
    if (attempted) return available;
    attempted = true;
    // GTypes and late GLib callbacks outlive an individual job. Keep the
    // library resident; destroying a visitor is not unloading its engine.
    library = dlopen("libwebkit2gtk-4.1.so.0", RTLD_LAZY | RTLD_LOCAL | RTLD_NODELETE);
    if (!library) return false;
#define LOAD(name) \
    name = reinterpret_cast<decltype(name)>(dlsym(library, #name)); \
    if (!name) return false;
    GUEST_WEBKIT_SYMBOLS(LOAD)
#undef LOAD
    available = true;
    return true;
  }
};

Api& WebKit() {
  static Api api;
  return api;
}

std::string Text(FlValue* args, const char* key) {
  FlValue* value = args && fl_value_get_type(args) == FL_VALUE_TYPE_MAP
                       ? fl_value_lookup_string(args, key) : nullptr;
  return value && fl_value_get_type(value) == FL_VALUE_TYPE_STRING
             ? fl_value_get_string(value) : "";
}

std::string Origin(const char* value) {
  if (!value) return "";
  g_autoptr(GUri) uri = g_uri_parse(value, G_URI_FLAGS_NONE, nullptr);
  if (!uri || g_strcmp0(g_uri_get_scheme(uri), "https") ||
      g_uri_get_userinfo(uri) || !g_uri_get_host(uri) ||
      (g_uri_get_port(uri) != -1 && g_uri_get_port(uri) != 443)) return "";
  return std::string("https://") + g_uri_get_host(uri);
}

bool InstagramPath(const std::string& path) {
  std::string normalized = path;
  if (!normalized.empty() && normalized.back() == '/') normalized.pop_back();
  if (normalized == "/explore" || normalized == "/popular") return true;
  if (normalized.rfind("/reel/", 0) == 0)
    return std::regex_match(normalized.substr(6), std::regex("[A-Za-z0-9_-]{1,64}"));
  if (normalized.rfind("/popular/", 0) != 0) return false;
  const auto keyword = normalized.substr(9);
  if (keyword.empty() || keyword == "." || keyword == ".." ||
      !g_utf8_validate(keyword.c_str(), keyword.size(), nullptr) ||
      g_utf8_strlen(keyword.c_str(), keyword.size()) > 128 ||
      g_utf8_strchr(keyword.c_str(), -1, 0xfeff)) return false;
  const auto first = g_utf8_get_char(keyword.c_str());
  const auto last = g_utf8_get_char(g_utf8_find_prev_char(keyword.c_str(), keyword.c_str() + keyword.size()));
  if (g_unichar_isspace(first) || g_unichar_isspace(last) || first == 0xfeff || last == 0xfeff) return false;
  for (const unsigned char character : keyword)
    if (character < 32 || character == 127 || character == 35 || character == 37 ||
        character == 47 || character == 63 || character == 92) return false;
  return true;
}

bool Entry(const std::string& value, std::string* origin) {
  if (value.size() > 4096 || !g_utf8_validate(value.c_str(), -1, nullptr)) return false;
  g_autoptr(GUri) uri = g_uri_parse(value.c_str(), G_URI_FLAGS_NONE, nullptr);
  *origin = Origin(value.c_str());
  if (!uri || origin->empty() || g_uri_get_fragment(uri)) return false;
  const std::string path = g_uri_get_path(uri) ? g_uri_get_path(uri) : "";
  const char* query = g_uri_get_query(uri);
  if (*origin == "https://www.xiaohongshu.com") {
    if (!query && (path == "/livelist" || std::regex_match(path, std::regex("/livestream/[0-9]{9,20}")))) return true;
    if (path != "/explore" && !std::regex_match(path, std::regex("/explore/[0-9a-f]{24}"))) return false;
    std::set<std::string> seen;
    if (query) {
      g_auto(GStrv) parts = g_strsplit(query, "&", -1);
      for (gchar** item = parts; *item; ++item) {
        const std::string field = *item;
        if (field.empty()) continue;
        const auto at = field.find('=');
        g_autofree char* key = g_uri_unescape_string(field.substr(0, at).c_str(), nullptr);
        g_autofree char* data = g_uri_unescape_string(at == std::string::npos ? "" : field.c_str() + at + 1, nullptr);
        if (!key || !data || (std::strcmp(key, "xsec_token") && std::strcmp(key, "xsec_source")) ||
            std::strlen(data) > 1024 || !seen.insert(key).second) return false;
      }
    }
    return true;
  }
  if (query) return false;
  if (*origin == "https://www.instagram.com") return InstagramPath(path);
  if (*origin == "https://www.tiktok.com") return path == "/explore" || path == "/live" ||
      std::regex_match(path, std::regex("/live/category/[a-z0-9_-]{1,64}")) ||
      std::regex_match(path, std::regex("/@[A-Za-z0-9_.]{1,24}/live"));
  if (*origin == "https://www.douyin.com") return path == "/jingxuan" || path == "/discover" ||
      std::regex_match(path, std::regex("/video/[0-9]{1,20}"));
  if (*origin == "https://www.kuaishou.com") return path == "/brilliant" ||
      std::regex_match(path, std::regex("/short-video/[A-Za-z0-9_-]{1,64}"));
  return false;
}

struct Host;
struct Job {
  std::weak_ptr<Host> host;
  FlMethodCall* call = nullptr;
  std::vector<FlMethodCall*> waiters;
  std::vector<std::pair<GObject*, gulong>> signals;
  std::string id, origin, script, body, error;
  WebKitWebContext* context = nullptr;
  WebKitWebsiteDataManager* manager = nullptr;
  GtkWidget* window = nullptr;
  GtkWidget* view = nullptr;
  GCancellable* operation = nullptr;
  guint deadline = 0;
  guint cleanup_deadline = 0;
  unsigned document = 0;
  bool fixture = false;
  bool closing = false;
  bool finished = false;
  ~Job() {
    if (call) g_object_unref(call);
    for (auto* waiter : waiters) g_object_unref(waiter);
    if (view) g_object_unref(view);
    if (manager) g_object_unref(manager);
    if (context) g_object_unref(context);
    if (operation) g_object_unref(operation);
  }
};
using Lease = std::shared_ptr<Job>;

void RespondError(FlMethodCall* call, const char* code) {
  g_autoptr(FlValue) details = fl_value_new_map();
  fl_value_set_string_take(details, "backend", fl_value_new_string("webkitgtk"));
  fl_method_call_respond_error(call, code, "Temporary visitor operation failed", details, nullptr);
}
void Finish(Lease job, const char* error, std::string body = "");
void Cleared(const Lease& job, bool clean);

struct Host : std::enable_shared_from_this<Host> {
  Lease active;
  bool poisoned = false;
  bool disposed = false;
  void Close() {
    disposed = true;
    if (active) Finish(active, "cancelled");
  }
};

void Cleared(const Lease& job, bool clean) {
  auto host = job->host.lock();
  if (clean && host) host->poisoned = false;
  if (job->finished) return;
  job->finished = true;
  if (job->cleanup_deadline) { g_source_remove(job->cleanup_deadline); job->cleanup_deadline = 0; }
  if (host) {
    if (!clean) host->poisoned = true;
    if (host->active == job) host->active.reset();
  }
  if (!clean) RespondError(job->call, "cleanup");
  else if (!job->error.empty()) RespondError(job->call, job->error.c_str());
  else {
    g_autoptr(FlValue) value = fl_value_new_string(job->body.c_str());
    fl_method_call_respond_success(job->call, value, nullptr);
  }
  for (auto* waiter : job->waiters) {
    fl_method_call_respond_success(waiter, nullptr, nullptr);
    g_object_unref(waiter);
  }
  job->waiters.clear();
}

void Finish(Lease job, const char* error, std::string body) {
  if (job->closing) return;
  job->closing = true;
  job->error = error ? error : "";
  job->body = std::move(body);
  if (job->deadline) { g_source_remove(job->deadline); job->deadline = 0; }
  for (const auto& signal : job->signals) g_signal_handler_disconnect(signal.first, signal.second);
  job->signals.clear();
  if (job->operation) g_cancellable_cancel(job->operation);
  auto& api = WebKit();
  if (job->view) {
    auto* view = reinterpret_cast<WebKitWebView*>(job->view);
    api.webkit_web_view_stop_loading(view);
    api.webkit_web_view_terminate_web_process(view);
  }
  if (job->window) { gtk_widget_destroy(job->window); job->window = nullptr; }
  if (!job->manager) { Cleared(job, true); return; }
  job->cleanup_deadline = g_timeout_add_full(G_PRIORITY_DEFAULT, 4000, [](gpointer data) -> gboolean {
    Lease job = *static_cast<Lease*>(data);
    job->cleanup_deadline = 0;
    Cleared(job, false);
    return G_SOURCE_REMOVE;
  }, new Lease(job), [](gpointer data) { delete static_cast<Lease*>(data); });
  // Never pass the cancelled operation token to this independent cleanup.
  api.webkit_website_data_manager_clear(job->manager, WEBKIT_WEBSITE_DATA_ALL, 0, nullptr,
      [](GObject* source, GAsyncResult* result, gpointer data) {
        std::unique_ptr<Lease> lease(static_cast<Lease*>(data));
        g_autoptr(GError) error = nullptr;
        const bool clean = WebKit().webkit_website_data_manager_clear_finish(
            reinterpret_cast<WebKitWebsiteDataManager*>(source), result, &error);
        Cleared(*lease, clean);
      }, new Lease(job));
}

void Connect(const Lease& job, gpointer object, const char* name, GCallback callback,
             gpointer data, GClosureNotify destroy, GConnectFlags flags) {
  const gulong id = g_signal_connect_data(object, name, callback, data, destroy, flags);
  job->signals.emplace_back(G_OBJECT(object), id);
}

struct Execution { Lease job; unsigned document; };

// The visitor context is ephemeral. CookieManager applies the target URI's
// host/path rules, including HttpOnly cookies that JavaScript cannot export.
struct CookieTransfer {
  Lease job;
  unsigned document;
  JSCValue* envelope;
  JSCValue* value;
  ~CookieTransfer() { g_object_unref(value); g_object_unref(envelope); }
};

std::string JsonString(JSCValue* object, const char* key) {
  auto& api = WebKit();
  g_autoptr(JSCValue) value = api.jsc_value_object_get_property(object, key);
  if (!value || !api.jsc_value_is_string(value)) return "";
  g_autofree char* text = api.jsc_value_to_string(value);
  return text ? text : "";
}

void CompleteScript(const Lease& job, unsigned document, JSCContext* context, const char* body) {
  if (job->origin != "https://www.tiktok.com") { Finish(job, nullptr, body); return; }
  auto& api = WebKit();
  g_autoptr(JSCValue) envelope = api.jsc_value_new_from_json(context, body);
  if (!envelope || !api.jsc_value_is_object(envelope)) { Finish(job, "invalid"); return; }
  g_autoptr(JSCValue) value = api.jsc_value_object_get_property(envelope, "value");
  if (!value || !api.jsc_value_is_object(value)) { Finish(job, nullptr, body); return; }
  const auto kind = JsonString(value, "kind");
  if (kind != "bootstrap" && kind != "native_request") { Finish(job, nullptr, body); return; }
  const auto location = JsonString(value, "location");
  g_autoptr(GUri) uri = location.size() <= 16384 ? g_uri_parse(location.c_str(), G_URI_FLAGS_NONE, nullptr) : nullptr;
  if (!uri || g_uri_get_userinfo(uri) || g_uri_get_fragment(uri) ||
      (g_uri_get_port(uri) != -1 && g_uri_get_port(uri) != 443) || !g_uri_get_host(uri)) { Finish(job, "invalid"); return; }
  const std::string host = g_uri_get_host(uri), path = g_uri_get_path(uri) ? g_uri_get_path(uri) : "";
  const bool socket = kind == "bootstrap" && !g_strcmp0(g_uri_get_scheme(uri), "wss") &&
      std::set<std::string>{"webcast-ws.us.tiktok.com", "webcast-ws.eu.tiktok.com", "webcast-ws.tiktok.com"}.count(host) &&
      path == "/webcast/im/ws_proxy/ws_reuse_supplement/";
  const bool read = kind == "native_request" && !g_strcmp0(g_uri_get_scheme(uri), "https") &&
      std::set<std::string>{"www.tiktok.com", "webcast.us.tiktok.com", "webcast.eu.tiktok.com", "webcast.tiktok.com"}.count(host) &&
      (path == "/webcast/feed/" || path == "/webcast/feed/drawer_tabs/");
  if (!socket && !read) { Finish(job, "invalid"); return; }
  const std::string target = "https://" + host + path;
  auto* transfer = new CookieTransfer{job, document,
      reinterpret_cast<JSCValue*>(g_object_ref(envelope)), reinterpret_cast<JSCValue*>(g_object_ref(value))};
  api.webkit_cookie_manager_get_cookies(api.webkit_web_context_get_cookie_manager(job->context), target.c_str(), job->operation,
      [](GObject* source, GAsyncResult* result, gpointer data) {
        std::unique_ptr<CookieTransfer> transfer(static_cast<CookieTransfer*>(data));
        auto& api = WebKit();
        g_autoptr(GError) error = nullptr;
        GList* cookies = api.webkit_cookie_manager_get_cookies_finish(reinterpret_cast<WebKitCookieManager*>(source), result, &error);
        std::string header;
        unsigned count = 0;
        for (GList* row = cookies; row; row = row->next) {
          g_autofree char* part = api.soup_cookie_to_cookie_header(static_cast<SoupCookie*>(row->data));
          if (part) { if (!header.empty()) header += "; "; header += part; }
          ++count;
          if (header.size() > 16384 || count > 256) break;
        }
        g_list_free_full(cookies, reinterpret_cast<GDestroyNotify>(api.soup_cookie_free));
        const auto& job = transfer->job;
        if (job->closing || transfer->document != job->document) return;
        if (error || count > 256 || header.size() > 16384 || header.find_first_of("\r\n") != std::string::npos ||
            g_regex_match_simple("(^|;)[ \\t]*(sessionid|sessionid_ss|sid_tt|sid_guard)[ \\t]*=", header.c_str(), G_REGEX_CASELESS, G_REGEX_MATCH_DEFAULT)) {
          Finish(job, "invalid"); return;
        }
        g_autoptr(JSCValue) headers = api.jsc_value_object_get_property(transfer->value, "headers");
        if (!headers || !api.jsc_value_is_object(headers)) { Finish(job, "invalid"); return; }
        g_autoptr(JSCValue) cookie = api.jsc_value_new_string(api.jsc_value_get_context(transfer->envelope), header.c_str());
        api.jsc_value_object_set_property(headers, "cookie", cookie);
        g_autofree char* body = api.jsc_value_to_json(transfer->envelope, 0);
        if (!body || std::strlen(body) > 2162688) { Finish(job, "invalid"); return; }
        Finish(job, nullptr, body);
      }, transfer);
}



void Execute(const Lease& job) {
  if (job->closing || !job->view) return;
  auto& api = WebKit();
  auto* view = reinterpret_cast<WebKitWebView*>(job->view);
  if (!job->fixture && Origin(api.webkit_web_view_get_uri(view)) != job->origin) { Finish(job, "invalid"); return; }
  const std::string wrapper = "const value=await(async()=>{" + job->script +
      "})();const result=JSON.stringify({ok:true,value});if(result.length>2162688)throw new Error('bounds');return result;";
  api.webkit_web_view_call_async_javascript_function(view, wrapper.c_str(), wrapper.size(), nullptr, nullptr,
      "purelive-visitor", job->operation, [](GObject* source, GAsyncResult* result, gpointer data) {
        std::unique_ptr<Execution> execution(static_cast<Execution*>(data));
        Lease job = execution->job;
        g_autoptr(GError) error = nullptr;
        JSCValue* value = WebKit().webkit_web_view_call_async_javascript_function_finish(
            reinterpret_cast<WebKitWebView*>(source), result, &error);
        if (job->closing || execution->document != job->document) { if (value) g_object_unref(value); return; }
        if (!value || error || !WebKit().jsc_value_is_string(value)) {
          if (value) g_object_unref(value);
          Finish(job, "failed"); return;
        }
        g_autofree char* text = WebKit().jsc_value_to_string(value);
        if (!text || std::strlen(text) > 2162688 || !g_utf8_validate(text, -1, nullptr)) {
          g_object_unref(value); Finish(job, "invalid"); return;
        }
        CompleteScript(job, execution->document, WebKit().jsc_value_get_context(value), text);
        g_object_unref(value);
      }, new Execution{job, job->document});
}

void Start(const std::shared_ptr<Host>& host, FlMethodCall* call, FlValue* args, bool fixture = false) {
  auto& api = WebKit();
  if (host->disposed) { RespondError(call, "unavailable"); return; }
  if (host->active || host->poisoned) { RespondError(call, "busy"); return; }
  std::string origin;
  const auto id = Text(args, "id"), url = Text(args, "url"), capture = Text(args, "capture"), script = Text(args, "script");
  FlValue* duration = args && fl_value_get_type(args) == FL_VALUE_TYPE_MAP ? fl_value_lookup_string(args, "timeoutMillis") : nullptr;
  const int64_t timeout = duration && fl_value_get_type(duration) == FL_VALUE_TYPE_INT ? fl_value_get_int(duration) : 29000;
  if (id.empty() || id.size() > 100 || !Entry(url, &origin) || capture.size() > 32768 || script.size() > 65536 ||
      timeout < 5000 || timeout > 60000) { RespondError(call, "invalid"); return; }
  if (!api.Load()) { RespondError(call, "unsupported"); return; }
  const auto proxy = Text(args, "proxyRule");
  if (!proxy.empty()) {
    g_autoptr(GUri) parsed = g_uri_parse(("http://" + proxy).c_str(), G_URI_FLAGS_NONE, nullptr);
    if (!parsed || g_uri_get_userinfo(parsed) || !g_uri_get_host(parsed) || g_uri_get_port(parsed) < 1 ||
        g_uri_get_port(parsed) > 65535 || (g_uri_get_path(parsed) && *g_uri_get_path(parsed)) || proxy.size() > 300 || g_uri_get_query(parsed) || g_uri_get_fragment(parsed)) {
      RespondError(call, "invalid"); return;
    }
  }
  Lease job = std::make_shared<Job>();
  job->fixture = fixture;
  job->host = host; job->id = id; job->origin = origin; job->script = script;
  job->call = reinterpret_cast<FlMethodCall*>(g_object_ref(call));
  job->operation = g_cancellable_new();
  host->active = job;
  job->context = api.webkit_web_context_new_ephemeral();
  job->manager = api.webkit_web_context_get_website_data_manager(job->context);
  if (job->manager) g_object_ref(job->manager);
  if (!job->manager || !api.webkit_website_data_manager_is_ephemeral(job->manager)) { Finish(job, "unsupported"); return; }
  WebKitNetworkProxySettings* settings = proxy.empty() ? nullptr : api.webkit_network_proxy_settings_new(("http://" + proxy).c_str(), nullptr);
  api.webkit_website_data_manager_set_network_proxy_settings(job->manager,
      proxy.empty() ? WEBKIT_NETWORK_PROXY_MODE_NO_PROXY : WEBKIT_NETWORK_PROXY_MODE_CUSTOM, settings);
  if (settings) api.webkit_network_proxy_settings_free(settings);
  job->view = api.webkit_web_view_new_with_context(job->context);
  g_object_ref_sink(job->view);
  auto* view = reinterpret_cast<WebKitWebView*>(job->view);
  if (!api.webkit_web_view_is_ephemeral(view)) { Finish(job, "unsupported"); return; }
  WebKitSettings* web_settings = api.webkit_web_view_get_settings(view);
  api.webkit_settings_set_enable_javascript(web_settings, TRUE);
  api.webkit_settings_set_user_agent(web_settings, "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36");
  api.webkit_settings_set_javascript_can_open_windows_automatically(web_settings, FALSE);
  api.webkit_settings_set_media_playback_requires_user_gesture(web_settings, TRUE);
  api.webkit_settings_set_allow_modal_dialogs(web_settings, FALSE);
  api.webkit_web_view_set_is_muted(view, TRUE);
  const std::string pattern = origin + "/*";
  const char* allow[] = {pattern.c_str(), nullptr};
  WebKitUserScript* user_script = api.webkit_user_script_new(capture.c_str(), WEBKIT_USER_CONTENT_INJECT_TOP_FRAME,
      WEBKIT_USER_SCRIPT_INJECT_AT_DOCUMENT_START, allow, nullptr);
  api.webkit_user_content_manager_add_script(api.webkit_web_view_get_user_content_manager(view), user_script);
  api.webkit_user_script_unref(user_script);
  auto keep = [job]() { return new Lease(job); };
  auto release = [](gpointer data, GClosure*) { delete static_cast<Lease*>(data); };
  Connect(job, view, "load-changed", G_CALLBACK(+[](WebKitWebView*, WebKitLoadEvent event, gpointer data) {
    Lease job = *static_cast<Lease*>(data);
    if (job->closing) return;
    if (event == WEBKIT_LOAD_STARTED) ++job->document;
    if (event == WEBKIT_LOAD_COMMITTED) Execute(job);
  }), keep(), release, G_CONNECT_DEFAULT);
  Connect(job, view, "load-failed", G_CALLBACK(+[](WebKitWebView*, WebKitLoadEvent, gchar*, GError*, gpointer data) -> gboolean {
    Finish(*static_cast<Lease*>(data), "network"); return TRUE;
  }), keep(), release, G_CONNECT_DEFAULT);
  Connect(job, view, "web-process-terminated", G_CALLBACK(+[](WebKitWebView*, WebKitWebProcessTerminationReason, gpointer data) {
    Finish(*static_cast<Lease*>(data), "failed");
  }), keep(), release, G_CONNECT_DEFAULT);
  Connect(job, view, "decide-policy", G_CALLBACK(+[](WebKitWebView*, WebKitPolicyDecision* decision, WebKitPolicyDecisionType type, gpointer data) -> gboolean {
    Lease job = *static_cast<Lease*>(data);
    if (type == WEBKIT_POLICY_DECISION_TYPE_NEW_WINDOW_ACTION) {
      WebKit().webkit_policy_decision_ignore(decision); return TRUE;
    }
    if (!job->fixture && type == WEBKIT_POLICY_DECISION_TYPE_RESPONSE) {
      auto* response = reinterpret_cast<WebKitResponsePolicyDecision*>(decision);
      if (WebKit().webkit_response_policy_decision_is_main_frame_main_resource(response) &&
          Origin(WebKit().webkit_uri_response_get_uri(WebKit().webkit_response_policy_decision_get_response(response))) != job->origin) {
        WebKit().webkit_policy_decision_ignore(decision); Finish(job, "invalid"); return TRUE;
      }
    }
    return FALSE;
  }), keep(), release, G_CONNECT_DEFAULT);
  Connect(job, view, "script-dialog", G_CALLBACK(+[](WebKitWebView*, WebKitScriptDialog* dialog, gpointer) -> gboolean {
    WebKit().webkit_script_dialog_close(dialog); return TRUE;
  }), keep(), release, G_CONNECT_DEFAULT);
  Connect(job, job->context, "download-started", G_CALLBACK(+[](WebKitWebContext*, WebKitDownload* download, gpointer) {
    WebKit().webkit_download_cancel(download);
  }), keep(), release, G_CONNECT_DEFAULT);
  // This container never takes the user's focus. Its actual SDK visibility
  // is verified independently; a GTK allocation alone is not a website pass.
  job->window = gtk_offscreen_window_new();
  gtk_widget_set_size_request(job->view, 1280, 900);
  gtk_container_add(GTK_CONTAINER(job->window), job->view);
  gtk_widget_show_all(job->window);
  job->deadline = g_timeout_add_full(G_PRIORITY_DEFAULT, timeout, [](gpointer data) -> gboolean {
    Lease job = *static_cast<Lease*>(data); job->deadline = 0; Finish(job, "timeout"); return G_SOURCE_REMOVE;
  }, new Lease(job), [](gpointer data) { delete static_cast<Lease*>(data); });
#ifndef NDEBUG
  if (fixture) {
    const auto html = Text(args, "fixture");
    if (html.size() > 65536) { Finish(job, "invalid"); return; }
    api.webkit_web_view_load_alternate_html(view, html.c_str(), url.c_str(), origin.c_str());
    return;
  }
#endif
  api.webkit_web_view_load_uri(view, url.c_str());
}

void Handle(FlMethodChannel*, FlMethodCall* call, gpointer data) {
  auto host = *static_cast<std::shared_ptr<Host>*>(data);
  const char* method = fl_method_call_get_name(call);
  FlValue* args = fl_method_call_get_args(call);
  if (!std::strcmp(method, "capabilities")) {
    g_autoptr(FlValue) result = fl_value_new_map();
    fl_value_set_string_take(result, "available", fl_value_new_bool(WebKit().Load()));
    fl_value_set_string_take(result, "backend", fl_value_new_string("webkitgtk-4.1"));
    fl_value_set_string_take(result, "active", fl_value_new_bool(host->active != nullptr));
    fl_value_set_string_take(result, "poisoned", fl_value_new_bool(host->poisoned));
    fl_method_call_respond_success(call, result, nullptr);
  }
#ifndef NDEBUG
  else if (!std::strcmp(method, "runFixture")) Start(host, call, args, true);
#endif
  else if (!std::strcmp(method, "run")) Start(host, call, args);
  else if (!std::strcmp(method, "cancel")) {
    Lease job = host->active;
    if (!job || job->id != Text(args, "id")) fl_method_call_respond_success(call, nullptr, nullptr);
    else { job->waiters.push_back(reinterpret_cast<FlMethodCall*>(g_object_ref(call))); Finish(job, "cancelled"); }
  } else fl_method_call_respond_not_implemented(call, nullptr);
}
}  // namespace
#endif

void register_public_guest(FlBinaryMessenger* messenger) {
  g_autoptr(FlStandardMethodCodec) codec = fl_standard_method_codec_new();
  g_autoptr(FlMethodChannel) channel = fl_method_channel_new(messenger, "pure_live/xiaohongshu_guest", FL_METHOD_CODEC(codec));
#ifdef PURELIVE_WEBKIT_HEADERS
  auto* owner = new std::shared_ptr<Host>(std::make_shared<Host>());
  fl_method_channel_set_method_call_handler(channel, Handle, owner, [](gpointer data) {
    auto* host = static_cast<std::shared_ptr<Host>*>(data); (*host)->Close(); delete host;
  });
#else
  fl_method_channel_set_method_call_handler(channel, [](FlMethodChannel*, FlMethodCall* call, gpointer) {
    const char* method = fl_method_call_get_name(call);
    if (!std::strcmp(method, "cancel")) fl_method_call_respond_success(call, nullptr, nullptr);
    else if (!std::strcmp(method, "capabilities")) {
      g_autoptr(FlValue) result = fl_value_new_map();
      fl_value_set_string_take(result, "available", fl_value_new_bool(FALSE));
      fl_value_set_string_take(result, "backend", fl_value_new_string("webkitgtk-unavailable"));
      fl_method_call_respond_success(call, result, nullptr);
    } else {
      g_autoptr(FlValue) details = fl_value_new_map();
      fl_value_set_string_take(details, "backend", fl_value_new_string("webkitgtk"));
      fl_method_call_respond_error(call, "unsupported", "Temporary website backend unavailable", details, nullptr);
    }
  }, nullptr, nullptr);
#endif
}
