// SPDX-License-Identifier: GPL-3.0-or-later
// Real pointer input for a nested KWin session, through KWin's fake input
// protocol, with xdotool's command syntax:
//   kopypast-input mousemove X Y mousedown 1 sleep 0.2 mouseup 1 click 1
// X and Y are global compositor coordinates. KWin only offers the protocol
// to clients whose desktop file lists org_kde_kwin_fake_input in
// X-KDE-Wayland-Interfaces, or with KWIN_WAYLAND_NO_PERMISSION_CHECKS set,
// as panel-session.sh does for its test compositor.
#include "fake-input-client-protocol.h"

#include <linux/input-event-codes.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>
#include <wayland-client.h>

static struct org_kde_kwin_fake_input *fake;
static uint32_t fakeVersion;

static void global(void *data, struct wl_registry *registry, uint32_t name, const char *interface, uint32_t version)
{
    (void)data;
    if (strcmp(interface, org_kde_kwin_fake_input_interface.name) == 0) {
        fakeVersion = version < 5 ? version : 5;
        fake = wl_registry_bind(registry, name, &org_kde_kwin_fake_input_interface, fakeVersion);
    }
}

static void globalRemove(void *data, struct wl_registry *registry, uint32_t name)
{
    (void)data;
    (void)registry;
    (void)name;
}

static const struct wl_registry_listener registryListener = {global, globalRemove};

static void pause(double seconds)
{
    struct timespec delay = {(time_t)seconds, (long)((seconds - (time_t)seconds) * 1e9)};
    nanosleep(&delay, NULL);
}

static uint32_t buttonCode(const char *value)
{
    switch (atoi(value)) {
    case 2: return BTN_MIDDLE;
    case 3: return BTN_RIGHT;
    default: return BTN_LEFT;
    }
}

int main(int argc, char **argv)
{
    struct wl_display *display = wl_display_connect(NULL);
    if (!display) {
        fprintf(stderr, "kopypast-input: no Wayland display\n");
        return 2;
    }
    struct wl_registry *registry = wl_display_get_registry(display);
    wl_registry_add_listener(registry, &registryListener, NULL);
    wl_display_roundtrip(display);
    if (!fake) {
        fprintf(stderr, "kopypast-input: the compositor offers no org_kde_kwin_fake_input to this client\n");
        return 2;
    }
    if (fakeVersion < 3) {
        fprintf(stderr, "kopypast-input: fake input version %u has no absolute motion\n", fakeVersion);
        return 2;
    }
    org_kde_kwin_fake_input_authenticate(fake, "kopypast-input", "Kopypast panel tests");
    wl_display_roundtrip(display);

    for (int i = 1; i < argc; ++i) {
        const char *command = argv[i];
        if (strcmp(command, "mousemove") == 0 && i + 2 < argc) {
            org_kde_kwin_fake_input_pointer_motion_absolute(fake, wl_fixed_from_double(atof(argv[i + 1])),
                                                            wl_fixed_from_double(atof(argv[i + 2])));
            i += 2;
        } else if ((strcmp(command, "mousedown") == 0 || strcmp(command, "mouseup") == 0) && i + 1 < argc) {
            org_kde_kwin_fake_input_button(fake, buttonCode(argv[i + 1]),
                                           strcmp(command, "mousedown") == 0 ? WL_POINTER_BUTTON_STATE_PRESSED
                                                                             : WL_POINTER_BUTTON_STATE_RELEASED);
            i += 1;
        } else if (strcmp(command, "click") == 0 && i + 1 < argc) {
            const uint32_t button = buttonCode(argv[i + 1]);
            org_kde_kwin_fake_input_button(fake, button, WL_POINTER_BUTTON_STATE_PRESSED);
            wl_display_roundtrip(display);
            pause(0.05);
            org_kde_kwin_fake_input_button(fake, button, WL_POINTER_BUTTON_STATE_RELEASED);
            i += 1;
        } else if (strcmp(command, "sleep") == 0 && i + 1 < argc) {
            wl_display_roundtrip(display);
            pause(atof(argv[i + 1]));
            i += 1;
        } else {
            fprintf(stderr, "kopypast-input: unknown command %s\n", command);
            return 2;
        }
        wl_display_roundtrip(display);
    }
    if (fakeVersion >= 5)
        org_kde_kwin_fake_input_destroy(fake);
    wl_display_roundtrip(display);
    wl_display_disconnect(display);
    return 0;
}
