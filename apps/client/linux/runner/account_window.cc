// The sign-in process has a single, ephemeral WebKit context. It can open
// only the named platform. The app reads the result over a private pipe.
#include <gtk/gtk.h>
#include <webkit2/webkit2.h>
#include <sys/stat.h>
#include <unistd.h>
#include <fcntl.h>
#include <string>
#include <cstring>

namespace {
struct Site { const char *id, *base, *home, *api; };
const Site sites[] = {
    {"bilibili","bilibili.com","passport.bilibili.com/login","api.bilibili.com"},
    {"douyu","douyu.com","www.douyu.com/","www.douyu.com"},
    {"huya","huya.com","www.huya.com/","www.huya.com"},
    {"douyin","douyin.com","live.douyin.com/","live.douyin.com"},
    {"kuaishou","kuaishou.com","live.kuaishou.com/","live.kuaishou.com"},
    {"yy","yy.com","www.yy.com/","www.yy.com"},
    {"twitch","twitch.tv","www.twitch.tv/","www.twitch.tv"},
    {"soop","sooplive.com","www.sooplive.com/","www.sooplive.com"},
    {"xiaohongshu","xiaohongshu.com","www.xiaohongshu.com/","www.xiaohongshu.com"},
};
const Site* target = nullptr;
WebKitWebView* browser = nullptr;
GtkWidget* status = nullptr;
GtkWidget* confirm = nullptr;
bool saved = false;
int result_fd = -1;

bool approved(const char* input) {
  GUri* uri = input ? g_uri_parse(input, G_URI_FLAGS_NONE, nullptr) : nullptr;
  if (!uri) return false;
  auto host = g_uri_get_host(uri);
  const std::string suffix = std::string(".") + target->base;
  const int port = g_uri_get_port(uri);
  const bool ok = host && !g_strcmp0(g_uri_get_scheme(uri),"https") &&
      (port == 443 || port == -1) && !g_uri_get_userinfo(uri) &&
      (!g_strcmp0(host,target->base) || g_str_has_suffix(host,suffix.c_str()));
  g_uri_unref(uri);
  return ok;
}

gboolean decide(WebKitWebView*, WebKitPolicyDecision* decision, WebKitPolicyDecisionType type, gpointer) {
  if (type == WEBKIT_POLICY_DECISION_TYPE_NEW_WINDOW_ACTION) {
    webkit_policy_decision_ignore(decision);
    return TRUE;
  }
  if (type != WEBKIT_POLICY_DECISION_TYPE_NAVIGATION_ACTION) return FALSE;
  auto* nav = WEBKIT_NAVIGATION_POLICY_DECISION(decision);
  auto* action = webkit_navigation_policy_decision_get_navigation_action(nav);
  auto* req = webkit_navigation_action_get_request(action);
  if (approved(webkit_uri_request_get_uri(req))) return FALSE;
  webkit_policy_decision_ignore(decision);
  return TRUE;
}

void receive(GObject* src, GAsyncResult* result, gpointer) {
  GError* error = nullptr;
  GList* items = webkit_cookie_manager_get_cookies_finish(WEBKIT_COOKIE_MANAGER(src),result,&error);
  std::string line;
  for (auto* p = items; p; p = p->next) {
    auto* cookie = static_cast<SoupCookie*>(p->data);
    if (!line.empty()) line += "; ";
    line += soup_cookie_get_name(cookie);
    line += '=';
    line += soup_cookie_get_value(cookie);
    if (line.size() > 32768) break;
  }
  g_list_free_full(items,reinterpret_cast<GDestroyNotify>(soup_cookie_free));
  if (error) g_error_free(error);
  if (!browser) return;
  if (line.empty() || line.size()>32768 || !approved(webkit_web_view_get_uri(browser))) {
    gtk_label_set_text(GTK_LABEL(status),"请完成登录再保存");
    gtk_widget_set_sensitive(confirm,TRUE);
    return;
  }
  size_t offset = 0;
  while (offset < line.size()) {
    const ssize_t sent = write(result_fd,line.data()+offset,line.size()-offset);
    if (sent <= 0) { gtk_main_quit(); return; }
    offset += static_cast<size_t>(sent);
  }
  saved = true;
  gtk_main_quit();
}

void submit(GtkButton*,gpointer) {
  if (!approved(webkit_web_view_get_uri(browser))) return;
  auto* context = webkit_web_view_get_context(browser);
  auto* jar = webkit_web_context_get_cookie_manager(context);
  auto url = std::string("https://") + target->api + "/";
  gtk_widget_set_sensitive(confirm,FALSE);
  webkit_cookie_manager_get_cookies(jar,url.c_str(),nullptr,receive,nullptr);
}
}  // namespace

int main(int argc,char** argv) {
  struct stat st{};
  if (argc != 2 || fstat(STDOUT_FILENO,&st) != 0 || (!S_ISFIFO(st.st_mode) && !S_ISSOCK(st.st_mode))) return 2;
  for (auto& item : sites) if (std::strcmp(item.id,argv[1]) == 0) target = &item;
  if (!target) return 2;
  result_fd = fcntl(STDOUT_FILENO,F_DUPFD_CLOEXEC,3);
  if (result_fd < 0) return 2;
  if (dup2(STDERR_FILENO,STDOUT_FILENO) < 0) return 2;
  if (!gtk_init_check(nullptr,nullptr)) return 2;
  auto* window = gtk_window_new(GTK_WINDOW_TOPLEVEL);
  gtk_window_set_default_size(GTK_WINDOW(window),960,720);
  gtk_window_set_title(GTK_WINDOW(window),"PureLive · 平台登录");
  auto* stack = gtk_box_new(GTK_ORIENTATION_VERTICAL,6);
  auto* top = gtk_box_new(GTK_ORIENTATION_HORIZONTAL,8);
  gtk_container_set_border_width(GTK_CONTAINER(top),10);
  gtk_container_add(GTK_CONTAINER(window),stack);
  gtk_box_pack_start(GTK_BOX(stack),top,FALSE,FALSE,0);
  status = gtk_label_new(target->base);
  confirm = gtk_button_new_with_label("已登录，保存到本机");
  gtk_box_pack_start(GTK_BOX(top),status,TRUE,TRUE,0);
  gtk_box_pack_end(GTK_BOX(top),confirm,FALSE,FALSE,0);
  WebKitWebContext* ephemeral = webkit_web_context_new_ephemeral();
  browser = WEBKIT_WEB_VIEW(webkit_web_view_new_with_context(ephemeral));
  g_object_unref(ephemeral);
  gtk_box_pack_end(GTK_BOX(stack),GTK_WIDGET(browser),TRUE,TRUE,0);
  g_signal_connect(browser,"decide-policy",G_CALLBACK(decide),nullptr);
  g_signal_connect(confirm,"clicked",G_CALLBACK(submit),nullptr);
  g_signal_connect(window,"destroy",G_CALLBACK(+[](GtkWidget*,gpointer) {
    browser = nullptr;
    gtk_main_quit();
  }),nullptr);
  auto page = std::string("https://") + target->home;
  webkit_web_view_load_uri(browser,page.c_str());
  gtk_widget_show_all(window);
  gtk_main();
  close(result_fd);
  return saved ? 0 : 1;
}
