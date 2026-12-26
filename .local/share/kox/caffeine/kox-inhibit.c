/* kox-inhibit — minimal Wayland idle-inhibitor holder (v2.1 Phase 3).
 *
 * Holds a zwp_idle_inhibitor_v1 on an unmapped wl_surface for as long
 * as it runs. kox-caffeine spawns it on `on` and kills it on `off`.
 * Session-liveness self-check: every poll cycle it verifies the
 * Wayland socket file still exists; if the session socket is gone it
 * exits cleanly, so no orphan inhibitor can outlive the session.
 *
 * Build (see `kox-caffeine` build_inhibitor):
 *   wayland-scanner client-header idle-inhibit-unstable-v1.xml idle-inhibit.h
 *   wayland-scanner private-code  idle-inhibit-unstable-v1.xml idle-inhibit.c
 *   gcc -O2 -o kox-inhibit kox-inhibit.c idle-inhibit.c $(pkg-config --cflags --libs wayland-client)
 */
#include <poll.h>
#include <signal.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/stat.h>
#include <unistd.h>
#include <wayland-client.h>
#include "idle-inhibit.h"

static struct zwp_idle_inhibit_manager_v1 *mgr;
static struct wl_compositor *comp;
static volatile sig_atomic_t stop_flag = 0;

static void on_signal(int sig) { (void)sig; stop_flag = 1; }

static void registry_global(void *data, struct wl_registry *r, uint32_t id,
                            const char *iface, uint32_t version) {
    (void)data; (void)version;
    if (!strcmp(iface, "zwp_idle_inhibit_manager_v1"))
        mgr = wl_registry_bind(r, id, &zwp_idle_inhibit_manager_v1_interface, 1);
    else if (!strcmp(iface, "wl_compositor"))
        comp = wl_registry_bind(r, id, &wl_compositor_interface, 4);
}
static void registry_remove(void *d, struct wl_registry *r, uint32_t id) {
    (void)d; (void)r; (void)id;
}

static int socket_alive(void) {
    const char *rt = getenv("XDG_RUNTIME_DIR");
    const char *wd = getenv("WAYLAND_DISPLAY");
    if (!rt || !wd || !*wd) return 0;
    char path[1024];
    if (snprintf(path, sizeof(path), "%s/%s", rt, wd) >= (int)sizeof(path))
        return 0;
    struct stat st;
    return stat(path, &st) == 0 && S_ISSOCK(st.st_mode);
}

int main(void) {
    signal(SIGTERM, on_signal);
    signal(SIGINT, on_signal);

    struct wl_display *disp = wl_display_connect(NULL);
    if (!disp) { fprintf(stderr, "kox-inhibit: no Wayland display\n"); return 1; }
    struct wl_registry *registry = wl_display_get_registry(disp);
    static const struct wl_registry_listener l = { registry_global, registry_remove };
    wl_registry_add_listener(registry, &l, NULL);
    wl_display_roundtrip(disp);
    if (!mgr || !comp) {
        fprintf(stderr, "kox-inhibit: idle-inhibit protocol unavailable\n");
        return 2;
    }
    struct wl_surface *surf = wl_compositor_create_surface(comp);
    struct zwp_idle_inhibitor_v1 *inh =
        zwp_idle_inhibit_manager_v1_create_inhibitor(mgr, surf);
    if (!inh) { fprintf(stderr, "kox-inhibit: create_inhibitor failed\n"); return 3; }
    wl_display_roundtrip(disp);
    printf("inhibiting\n");
    fflush(stdout);

    int fd = wl_display_get_fd(disp);
    while (!stop_flag) {
        if (!socket_alive()) break;
        struct pollfd pfd = { .fd = fd, .events = POLLIN, .revents = 0 };
        int polled = poll(&pfd, 1, 1000);
        if (polled > 0 && (pfd.revents & POLLIN)) {
            if (wl_display_dispatch(disp) < 0) break;
        }
        if (polled < 0 && !stop_flag) break;
    }
    zwp_idle_inhibitor_v1_destroy(inh);
    wl_surface_destroy(surf);
    wl_display_roundtrip(disp);
    wl_display_disconnect(disp);
    return 0;
}
