// PC test driver for the Claude Apps launcher: renders to PNG and replays taps.
// Usage: kt-home-host <apps.txt> <regular.ttf> <bold.ttf> <out-prefix> [x,y ...]
// Writes <out-prefix>-0.png, then one PNG per tap; prints "launch <app>" / "exit".
#include "ui.h"
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#define STB_IMAGE_WRITE_IMPLEMENTATION
#include "stb_image_write.h"

static void save(Canvas *c, const char *prefix, int n)
{
    char path[512];
    snprintf(path, sizeof path, "%s-%d.png", prefix, n);
    stbi_write_png(path, c->w, c->h, CANVAS_BPP, c->px, c->w * CANVAS_BPP);
}

int main(int argc, char **argv)
{
    if (argc < 5) {
        fprintf(stderr, "usage: %s apps.txt regular.ttf bold.ttf out-prefix [x,y ...]\n", argv[0]);
        return 2;
    }
    static UI ui;
    if (ui_fonts(argv[2], argv[3])) { fprintf(stderr, "font load failed\n"); return 1; }
    if (ui_load(&ui, argv[1], NULL) < 0) { fprintf(stderr, "can't read %s\n", argv[1]); return 1; }
    if (getenv("KT_DATA")) ui_mark_saved(&ui, getenv("KT_DATA")); // preview the "Continue" tags
    const char *rp = getenv("KT_RECENT"); // comma-separated app names, for previewing the Recent tab
    if (rp) {
        static char names[MAX_RECENT][48];
        int n = 0;
        char buf[1024];
        snprintf(buf, sizeof buf, "%s", rp);
        for (char *t = strtok(buf, ","); t && n < MAX_RECENT; t = strtok(NULL, ",")) snprintf(names[n++], 48, "%s", t);
        ui_set_recent(&ui, names, n);
        ui_set_cat(&ui, 0);
    }
    if (getenv("KT_TODAY")) { ui_mark_new(&ui, getenv("KT_TODAY"), NULL); ui_set_cat(&ui, 0); } // preview "New"
    Canvas c = { 1072, 1448, malloc(1072 * 1448 * CANVAS_BPP) };
    ui_render(&ui, &c);
    save(&c, argv[4], 0);
    for (int i = 5; i < argc; i++) {
        int x, y;
        if (sscanf(argv[i], "%d,%d", &x, &y) != 2) continue;
        const Hit *h = ui_hit(&ui, x, y);
        int r = ui_apply(&ui, h);
        if (r == UI_EXIT) { puts("exit"); return 0; }
        if (r == UI_LAUNCH) { printf("launch %s\n", ui.apps[h->arg].name); return 0; }
        ui_render(&ui, &c);
        save(&c, argv[4], i - 4);
    }
    return 0;
}
