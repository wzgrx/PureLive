// Manual native audio probe. Use only generated media and isolated audio servers.
#include <mpv/client.h>
#include <dlfcn.h>
#include <stdio.h>
#include <string.h>
#include <time.h>

struct client_api {
    __typeof__(&mpv_create) create;
    __typeof__(&mpv_initialize) initialize;
    __typeof__(&mpv_set_option_string) option;
    __typeof__(&mpv_command) command;
    __typeof__(&mpv_get_property) property;
    __typeof__(&mpv_get_property_string) string;
    __typeof__(&mpv_free) free;
    __typeof__(&mpv_free_node_contents) free_node;
    __typeof__(&mpv_wait_event) wait;
    __typeof__(&mpv_terminate_destroy) destroy;
};
static double monotonic_seconds(void) {
    struct timespec value;
    clock_gettime(CLOCK_MONOTONIC, &value);
    return value.tv_sec + value.tv_nsec / 1000000000.0;
}
int main(int argc, char **argv) {
    if (argc != 5) return 2;
    void *library = dlopen(argv[1], RTLD_NOW | RTLD_LOCAL);
    if (!library) { puts("{\"loaded\":false}"); return 3; }
    struct client_api api;
#define LOAD(field, name) do { \
    api.field = (__typeof__(api.field))dlsym(library, #name); \
    if (!api.field) return 4; \
} while (0)
    LOAD(create, mpv_create); LOAD(initialize, mpv_initialize);
    LOAD(option, mpv_set_option_string); LOAD(command, mpv_command);
    LOAD(property, mpv_get_property); LOAD(string, mpv_get_property_string);
    LOAD(free, mpv_free); LOAD(free_node, mpv_free_node_contents);
    LOAD(wait, mpv_wait_event); LOAD(destroy, mpv_terminate_destroy);
    mpv_handle *context = api.create();
    if (!context) return 5;
    api.option(context, "vo", "null");
    api.option(context, "hwdec", "no");
    api.option(context, "volume", "100");
    api.option(context, "msg-level", "all=error");
    if (strcmp(argv[2], "auto")) api.option(context, "ao", argv[2]);
    int initialized = api.initialize(context) >= 0;
    mpv_node devices = {0};
    int device_query = initialized ? api.property(context, "audio-device-list", MPV_FORMAT_NODE, &devices) : -1;
    if (device_query >= 0) api.free_node(&devices);
    const char *command[] = {"loadfile", argv[3], "replace", NULL};
    int opened = initialized && api.command(context, command) >= 0;
    double position = 0, until = monotonic_seconds() + 20;
    int ended_error = 0;
    while (opened && position < 2 && monotonic_seconds() < until) {
        mpv_event *event = api.wait(context, 1.0);
        if (event && event->event_id == MPV_EVENT_END_FILE) {
            mpv_event_end_file *end = event->data;
            if (end && end->error < 0) { ended_error = end->error; break; }
        }
        api.property(context, "time-pos", MPV_FORMAT_DOUBLE, &position);
    }
    char *output = initialized ? api.string(context, "current-ao") : NULL;
    int correct = output && !strcmp(output, argv[4]);
    const char *safe = output && !strcmp(output, "pipewire") ? "pipewire" :
                       output && !strcmp(output, "pulse") ? "pulse" : "other";
    printf("{\"loaded\":true,\"initialized\":%s,\"device_query_ok\":%s,"
           "\"advanced\":%s,\"position_ms\":%.0f,\"current_ao\":\"%s\","
           "\"expected_output\":%s,\"end_error\":%d,\"hardware_tested\":false}\n",
           initialized ? "true" : "false", device_query >= 0 ? "true" : "false",
           position >= 2 ? "true" : "false", position * 1000, safe,
           correct ? "true" : "false", ended_error);
    if (output) api.free(output);
    api.destroy(context);
    return initialized && device_query >= 0 && position >= 2 && correct ? 0 : 1;
}
