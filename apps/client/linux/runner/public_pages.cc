// One account-free renderer per process. The parent can select a public
// page, poll its fixed projection or close stdin. It cannot submit script.
#include <gtk/gtk.h>
#include <webkit2/webkit2.h>
#include <cstdio>
#include <cstring>
#include <string>

namespace {
WebKitWebView* page = nullptr;
GtkWidget* surface = nullptr;
std::string target;
bool reading = false;
bool committed = false;
gint64 activity = 0;

void reply(const char* text) {
  std::puts(text);
  std::fflush(stdout);
}
void terminate(const char* error) {
  if (error) reply(error);
  if (gtk_main_level()) gtk_main_quit();
}
bool matches(const char* value, const char* pattern) {
  return g_regex_match_simple(pattern, value, static_cast<GRegexCompileFlags>(0), static_cast<GRegexMatchFlags>(0));
}

// Routing is by validated URL, independent of any task properties. The
// observer also checks the requested room or video in its own document.
const char* asset(const std::string& url) {
  if (url.size() > 4096 || url.find_first_of("\r\n\t \\?") != std::string::npos) return nullptr;
  const char* s = url.c_str();
  if (url == "https://live.baidu.com/") return "baidu_live.js";
  if (matches(s, R"(^https://www\.xiaohongshu\.com/(livelist|livestream/[1-9][0-9]{0,19})$)"))
    return "xhs.js";
  if (matches(s, R"(^https://lives\.jd\.com/#/[1-9][0-9]{4,17}$)") ||
      matches(s, R"(^https://www\.tiktok\.com/@[a-zA-Z0-9_][a-zA-Z0-9._]{0,23}/live$)"))
    return "room_text.js";
  if (matches(s, R"(^https://www\.tiktok\.com/live(/category/(gaming|lifestyle|action)(/[^/#]+)?)?$)")) {
    g_autofree gchar* last = g_uri_unescape_segment(std::strrchr(s, '/')+1,nullptr,"/\\%?#");
    if (!last || !g_utf8_validate(last,-1,nullptr) || g_utf8_strlen(last,-1)>128 ||
        !std::strcmp(last,".") || !std::strcmp(last,"..") || std::strpbrk(last,"\r\n\t")) return nullptr;
    return "tiktok_live.js";
  }
  if (matches(s,R"(^https://v\.douyu\.com/(show/[A-Za-z0-9]{1,64})?$)") ||
      matches(s,R"(^https://www\.douyin\.com/(jingxuan|video/[1-9][0-9]{0,22})$)") ||
      matches(s,R"(^https://www\.kuaishou\.com/(brilliant|short-video/[A-Za-z0-9_-]{1,96})$)") ||
      matches(s,R"(^https://www\.xiaohongshu\.com/explore(/[A-Fa-f0-9]{24})?$)") ||
      matches(s,R"(^https://www\.instagram\.com/(explore|reel/[A-Za-z0-9_-]{1,96})/$)") ||
      matches(s,R"(^https://www\.tiktok\.com/(explore|@[a-zA-Z0-9_][a-zA-Z0-9._]{0,23}/video/[1-9][0-9]{0,21})$)"))
    return "public_videos.js";
  return nullptr;
}

// Normalize only official public live routes, never video or profile
// pages. The caller verifies protocol, host and port before comparing.
std::string live_path(const char* raw) {
  std::string path(raw ? raw : "");
  if (!path.empty() && path.back()=='/') path.pop_back();
  if (path.rfind("/@",0)==0 && path.size()>7 && path.compare(path.size()-5,5,"/live")==0) {
    for (char& c : path) c=g_ascii_tolower(c);
  }
  if (path.rfind("/live/category/gaming/",0)!=0) return path;
  std::string result;
  bool space=false;
  for (const char* p=path.c_str(); *p; p=g_utf8_next_char(p)) {
    if (g_unichar_isspace(g_utf8_get_char(p))) {
      if (!space) result.push_back('_');
      space=true;
    } else {
      result.append(p,static_cast<size_t>(g_utf8_next_char(p)-p));
      space=false;
    }
  }
  return result;
}

bool same_page(const char* value, bool resource=false) {
  if (!value || !*value) return false;
  g_autoptr(GUri) uri = g_uri_parse(value, G_URI_FLAGS_NONE, nullptr);
  g_autoptr(GUri) expected = g_uri_parse(target.c_str(), G_URI_FLAGS_NONE, nullptr);
  if (!uri || !expected || g_uri_get_userinfo(uri) || g_uri_get_port(uri)!=-1 ||
      g_strcmp0(g_uri_get_scheme(uri),"https") ||
      g_strcmp0(g_uri_get_host(uri),g_uri_get_host(expected))) return false;
  const char* path=g_uri_get_path(expected);
  if (!g_strcmp0(g_uri_get_host(expected),"www.tiktok.com") &&
      (g_str_equal(path,"/live") || g_str_has_prefix(path,"/live/category/") ||
       (g_str_has_prefix(path,"/@") && g_str_has_suffix(path,"/live")))) {
    if (matches(value,R"(^[^?#]*%(?:2[fF]|5[cC]))")) return false;
    return live_path(g_uri_get_path(uri))==live_path(path);
  }
  if (g_strcmp0(g_uri_get_path(uri),path)) return false;
  if (!g_uri_get_fragment(expected)) return true;
  auto fragment = g_uri_get_fragment(uri);
  // URI fragments do not go over HTTP. Check the exact room again on read.
  if (!fragment) return resource;
  std::string room(fragment);
  const auto route=room.substr(0,room.find_first_of("?&"));
  const std::string show(g_uri_get_fragment(expected));
  return route==show || route==show+"/" || route==show+"/live";
}

gboolean decide(WebKitWebView*, WebKitPolicyDecision* decision,
                WebKitPolicyDecisionType type, gpointer) {
  if (type==WEBKIT_POLICY_DECISION_TYPE_NAVIGATION_ACTION) {
    auto* nav=WEBKIT_NAVIGATION_POLICY_DECISION(decision);
    auto* action=webkit_navigation_policy_decision_get_navigation_action(nav);
    auto* request=webkit_navigation_action_get_request(action);
    if (same_page(webkit_uri_request_get_uri(request))) return FALSE;
  } else if (type==WEBKIT_POLICY_DECISION_TYPE_RESPONSE) {
    auto* result=WEBKIT_RESPONSE_POLICY_DECISION(decision);
    if (!webkit_response_policy_decision_is_main_frame_main_resource(result)) return FALSE;
    auto* response=webkit_response_policy_decision_get_response(result);
    const auto status=webkit_uri_response_get_status_code(response);
    if (status>=400) {
      const auto code="status "+std::to_string(status);
      terminate(code.c_str());
    } else if (same_page(webkit_uri_response_get_uri(response),true) &&
               webkit_response_policy_decision_is_mime_type_supported(result)) {
      return FALSE;
    }
  }
  // No popups, downloads, or transitions to other rooms or sign-in pages.
  webkit_policy_decision_ignore(decision);
  return TRUE;
}

void projected(GObject* object,GAsyncResult* result,gpointer) {
  reading=false;
  g_autoptr(GError) error=nullptr;
  g_autoptr(JSCValue) value=webkit_web_view_evaluate_javascript_finish(
      WEBKIT_WEB_VIEW(object),result,&error);
  if (!same_page(webkit_web_view_get_uri(page))) { terminate("closed"); return; }
  if (!value || !jsc_value_is_string(value)) { reply("empty"); return; }
  g_autoptr(GBytes) text=jsc_value_to_string_as_bytes(value);
  if (!text) { reply("empty"); return; }
  gsize size=0;
  const auto* bytes=static_cast<const guchar*>(g_bytes_get_data(text,&size));
  if (!size) { reply("empty"); return; }
  if (size>2097152) { terminate("oversize"); return; }
  g_autofree gchar* data=g_base64_encode(bytes,size);
  std::fputs("data ",stdout);
  reply(data);
}

void poll_page() {
  if (reading) { terminate("busy"); return; }
  if (!committed) { reply("empty"); return; }
  if (!same_page(webkit_web_view_get_uri(page))) { terminate("closed"); return; }
  reading=true;
  webkit_web_view_evaluate_javascript(page,
      "typeof window.__astraPublicItems==='function' ? window.__astraPublicItems() : ''",
      -1,nullptr,nullptr,nullptr,projected,nullptr);
}

bool open_page(const std::string& command) {
  const auto split=command.find('\t');
  if (split==std::string::npos || split+1>=command.size()) return false;
  target=command.substr(0,split);
  const auto* name=asset(target);
  if (!name || !same_page(target.c_str())) return false;
  g_autofree gchar* executable=g_file_read_link("/proc/self/exe",nullptr);
  if (!executable) return false;
  g_autofree gchar* app=g_path_get_dirname(executable);
  g_autofree gchar* path=g_build_filename(app,"data","flutter_assets","assets","guest",name,nullptr);
  g_autofree gchar* raw=nullptr;
  gsize size=0;
  if (!g_file_get_contents(path,&raw,&size,nullptr) || size>131072) return false;
  std::string observer(raw,size);
  constexpr char marker[]="__VISITOR_TASK__";
  const auto index=observer.find(marker);
  if (index==std::string::npos) return false;
  g_autofree gchar* job=g_uri_escape_string(command.c_str()+split+1,nullptr,FALSE);
  observer.replace(index,sizeof(marker)-1,std::string("JSON.parse(decodeURIComponent('")+job+"'))");

  g_autoptr(WebKitWebContext) context=webkit_web_context_new_ephemeral();
  g_signal_connect(context,"download-started",G_CALLBACK(+[](WebKitWebContext*,WebKitDownload* download,gpointer) {
    webkit_download_cancel(download);
  }),nullptr);
  page=WEBKIT_WEB_VIEW(webkit_web_view_new_with_context(context));
  if (!webkit_web_view_is_ephemeral(page)) return false;
  WebKitSettings* settings=webkit_web_view_get_settings(page);
  webkit_settings_set_javascript_can_open_windows_automatically(settings,FALSE);
  webkit_settings_set_enable_write_console_messages_to_stdout(settings,FALSE);
  webkit_settings_set_media_playback_requires_user_gesture(settings,TRUE);
  webkit_settings_set_enable_media_stream(settings,FALSE);
  // These windows are used for DOM layout only. Avoid a second video surface
  // and accelerated compositing in a GTK offscreen window.
  webkit_settings_set_hardware_acceleration_policy(settings,WEBKIT_HARDWARE_ACCELERATION_POLICY_NEVER);
  webkit_settings_set_allow_file_access_from_file_urls(settings,FALSE);
  webkit_settings_set_allow_universal_access_from_file_urls(settings,FALSE);
  webkit_web_view_set_is_muted(page,TRUE);
  auto* manager=webkit_web_view_get_user_content_manager(page);
  WebKitUserScript* script=webkit_user_script_new(observer.c_str(),
      WEBKIT_USER_CONTENT_INJECT_TOP_FRAME,WEBKIT_USER_SCRIPT_INJECT_AT_DOCUMENT_START,nullptr,nullptr);
  webkit_user_content_manager_add_script(manager,script);
  webkit_user_script_unref(script);
  g_signal_connect(page,"decide-policy",G_CALLBACK(decide),nullptr);
  g_signal_connect(page,"permission-request",G_CALLBACK(+[](WebKitWebView*,WebKitPermissionRequest* request,gpointer)->gboolean {
    webkit_permission_request_deny(request);
    return TRUE;
  }),nullptr);
  g_signal_connect(page,"run-file-chooser",G_CALLBACK(+[](WebKitWebView*,WebKitFileChooserRequest* request,gpointer)->gboolean {
    webkit_file_chooser_request_cancel(request);
    return TRUE;
  }),nullptr);
  g_signal_connect(page,"script-dialog",G_CALLBACK(+[](WebKitWebView*,WebKitScriptDialog*,gpointer)->gboolean {
    return TRUE;
  }),nullptr);
  g_signal_connect(page,"load-changed",G_CALLBACK(+[](WebKitWebView*,WebKitLoadEvent event,gpointer) {
    if (event==WEBKIT_LOAD_STARTED) committed=false;
    if (event==WEBKIT_LOAD_COMMITTED) committed=true;
  }),nullptr);
  g_signal_connect(page,"load-failed",G_CALLBACK(+[](WebKitWebView*,WebKitLoadEvent,const gchar* uri,GError*,gpointer)->gboolean {
    if (same_page(uri,true)) terminate("closed");
    return TRUE;
  }),nullptr);
  g_signal_connect(page,"web-process-terminated",G_CALLBACK(+[](WebKitWebView*,WebKitWebProcessTerminationReason,gpointer) {
    terminate("closed");
  }),nullptr);
  surface=gtk_offscreen_window_new();
  gtk_widget_set_size_request(GTK_WIDGET(page),1280,900);
  gtk_container_add(GTK_CONTAINER(surface),GTK_WIDGET(page));
  gtk_widget_show_all(surface);
  webkit_web_view_load_uri(page,target.c_str());
  return true;
}

gboolean input(GIOChannel* channel,GIOCondition condition,gpointer) {
  if (condition & (G_IO_HUP|G_IO_ERR|G_IO_NVAL)) {
    terminate(nullptr);
    return G_SOURCE_REMOVE;
  }
  while (true) {
    g_autofree gchar* line=nullptr;
    gsize length=0;
    auto state=g_io_channel_read_line(channel,&line,&length,nullptr,nullptr);
    if (state==G_IO_STATUS_AGAIN) return G_SOURCE_CONTINUE;
    if (state!=G_IO_STATUS_NORMAL || !length || length>12289 || line[length-1]!='\n') {
      terminate(nullptr);
      return G_SOURCE_REMOVE;
    }
    activity=g_get_monotonic_time();
    std::string command(line,length-1);
    if (!page) {
      if (open_page(command)) continue;
      terminate("unsupported");
    } else if (command=="read") {
      poll_page();
      continue;
    } else {
      terminate(nullptr);
    }
    return G_SOURCE_REMOVE;
  }
}
}  // namespace

int main() {
  if (!gtk_init_check(nullptr,nullptr)) { reply("unsupported"); return 1; }
  GIOChannel* parent=g_io_channel_unix_new(0);
  g_io_channel_set_encoding(parent,nullptr,nullptr);
  g_io_channel_set_flags(parent,static_cast<GIOFlags>(g_io_channel_get_flags(parent)|G_IO_FLAG_NONBLOCK),nullptr);
  g_io_add_watch(parent,static_cast<GIOCondition>(G_IO_IN|G_IO_HUP|G_IO_ERR|G_IO_NVAL),input,nullptr);
  activity=g_get_monotonic_time();
  g_timeout_add_seconds(15,[](gpointer)->gboolean {
    if (g_get_monotonic_time()-activity>45*G_USEC_PER_SEC) terminate(nullptr);
    return G_SOURCE_CONTINUE;
  },nullptr);
  gtk_main();
  if (surface) gtk_widget_destroy(surface);
  g_io_channel_unref(parent);
  return 0;
}
