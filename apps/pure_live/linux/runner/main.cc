#include "my_application.h"

#include <cstdlib>
#include <unistd.h>

int main(int argc, char** argv) {
  // media_kit_libs_linux compiles libasound with a build-container prefix
  // (`/workspace/prebuilt/.../alsa.conf`). Point to the host system config
  // when available and not explicitly overridden by the user.
  if (std::getenv("ALSA_CONFIG_PATH") == nullptr && access("/usr/share/alsa/alsa.conf", R_OK) == 0) {
    setenv("ALSA_CONFIG_PATH", "/usr/share/alsa/alsa.conf", 0);
  }
  g_autoptr(MyApplication) app = my_application_new();
  return g_application_run(G_APPLICATION(app), argc, argv);
}
