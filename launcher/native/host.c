// PC test driver for the Claude Apps launcher: renders to PNG and replays taps.
// Usage: kt-home-host <apps.txt> <regular.ttf> <bold.ttf> <out-prefix> [step ...]
// Steps: "x,y" taps, "Lx,y" long-presses (the app menu: Open, Pin, Hide). Writes <out-prefix>-0.png, then one PNG per
// step; prints "launch <app>" / "exit".
// Preview knobs (environment):
//   KT_DATA=<dir>          mark games in progress (<dir>/<app>/game.lua)
//   KT_RECENT=a,b,c        recently opened apps          KT_FAVS=a,b   pinned apps   KT_HIDDEN=a,b hidden apps
//   KT_USES="chess 5;sudoku 2"  times opened                KT_MENU=<app> open that app's menu (press and hold)
//   KT_GROUPS="Puzzles|sudoku,chess;Daily|weather"  groups   KT_SHEET=1  the menu's group sheet   KT_GNAME=<name> (KT_MODE=name)
//   KT_TODAY=YYYY-MM-DD    "New" tags                    KT_NOW="YYYY-MM-DD HH:MM" clock
//   KT_SET="theme=Night;layout=Grid"  settings
//   KT_STATUS=batt,charging,mem_total,mem_avail,disk_total,disk_free,temp,cpu,wifi,wifi_q,light,light_max
//   KT_MODE=home|apps|search|settings   KT_CAT=<tab name>   KT_QUERY=<search text>
//   KT_W / KT_H            canvas size (default 1072x1448)   KT_TIMING=1  print the render time
#include "ui.h"
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>

#define STB_IMAGE_WRITE_IMPLEMENTATION
#include "stb_image_write.h"

static void save(Canvas *c, const char *prefix, int n)
{
    char path[512];
    snprintf(path, sizeof path, "%s-%d.png", prefix, n);
    stbi_write_png(path, c->w, c->h, CANVAS_BPP, c->px, c->w * CANVAS_BPP);
}

static int split(const char *s, char names[][48], int max)
{
    int n = 0;
    char buf[4096];
    snprintf(buf, sizeof buf, "%s", s);
    for (char *t = strtok(buf, ","); t && n < max; t = strtok(NULL, ",")) snprintf(names[n++], 48, "%s", t);
    return n;
}

static double ms(void)
{
    struct timespec t;
    clock_gettime(CLOCK_MONOTONIC, &t);
    return t.tv_sec * 1e3 + t.tv_nsec / 1e6;
}

int main(int argc, char **argv)
{
    if (argc < 5) {
        fprintf(stderr, "usage: %s apps.txt regular.ttf bold.ttf out-prefix [x,y | Lx,y ...]\n", argv[0]);
        return 2;
    }
    static UI ui;
    if (ui_fonts(argv[2], argv[3])) { fprintf(stderr, "font load failed\n"); return 1; }
    if (ui_load(&ui, argv[1], NULL) < 0) { fprintf(stderr, "can't read %s\n", argv[1]); return 1; }
    static char names[MAX_APPS][48];
    if (getenv("KT_DATA")) ui_mark_saved(&ui, getenv("KT_DATA"));
    if (getenv("KT_RECENT")) ui_set_recent(&ui, names, split(getenv("KT_RECENT"), names, MAX_RECENT));
    ui_set_favs(&ui, names, getenv("KT_FAVS") ? split(getenv("KT_FAVS"), names, MAX_APPS) : 0);
    if (getenv("KT_TODAY")) ui_mark_new(&ui, getenv("KT_TODAY"), NULL);
    if (getenv("KT_HIDDEN")) ui_set_hidden(&ui, names, split(getenv("KT_HIDDEN"), names, MAX_APPS));
    if (getenv("KT_USES")) {
        char buf[4096];
        snprintf(buf, sizeof buf, "%s", getenv("KT_USES"));
        for (char *p = buf; *p; p++) if (*p == ';') *p = '\n';
        ui_set_uses(&ui, buf);
    }
    if (getenv("KT_GROUPS")) {
        char buf[4096];
        snprintf(buf, sizeof buf, "%s", getenv("KT_GROUPS"));
        for (char *p = buf; *p; p++) if (*p == ';') *p = '\n';
        ui_set_groups(&ui, buf);
    }
    if (getenv("KT_SET")) {
        char buf[512];
        snprintf(buf, sizeof buf, "%s", getenv("KT_SET"));
        for (char *p = buf; *p; p++) if (*p == ';') *p = '\n';
        ui_settings_parse(&ui.set, buf);
    }
    if (getenv("KT_STATUS")) {
        Status *s = &ui.st;
        sscanf(getenv("KT_STATUS"), "%d,%d,%d,%d,%d,%d,%d,%d,%d,%d,%d,%d", &s->batt, &s->charging, &s->mem_total_mb, &s->mem_avail_mb,
               &s->disk_total_mb, &s->disk_free_mb, &s->temp_c, &s->cpu_pct, &s->wifi, &s->wifi_q, &s->light, &s->light_max);
    }
    {
        time_t now = time(NULL);
        localtime_r(&now, &ui.st.now);
        ui.st.have_time = 1;
        const char *n = getenv("KT_NOW");
        if (n) {
            struct tm t = {0};
            if (sscanf(n, "%d-%d-%d %d:%d", &t.tm_year, &t.tm_mon, &t.tm_mday, &t.tm_hour, &t.tm_min) == 5) {
                t.tm_year -= 1900; t.tm_mon -= 1; t.tm_isdst = -1;
                time_t tt = mktime(&t);
                localtime_r(&tt, &ui.st.now);
            }
        }
    }
    ui_pick_tries(&ui, ui.st.now.tm_year * 366 + ui.st.now.tm_yday);
    if (getenv("KT_MODE")) {
        const char *m = getenv("KT_MODE");
        if (getenv("KT_CAT")) { int i = ui_find_cat(&ui, getenv("KT_CAT")); if (i >= 0) ui_set_cat(&ui, i); }
        ui_set_mode(&ui, !strcmp(m, "apps") ? MODE_APPS : !strcmp(m, "search") ? MODE_SEARCH : !strcmp(m, "settings") ? MODE_SETTINGS : !strcmp(m, "name") ? MODE_NAME : MODE_HOME);
        if (ui.mode == MODE_NAME) {
            ui.gname_app = getenv("KT_MENU") ? ui_find_app(&ui, getenv("KT_MENU")) : 0;
            if (getenv("KT_GNAME")) snprintf(ui.gname, sizeof ui.gname, "%s", getenv("KT_GNAME"));
        }
        if (getenv("KT_QUERY")) { snprintf(ui.query, sizeof ui.query, "%s", getenv("KT_QUERY")); ui_search(&ui); }
    }
    if (getenv("KT_MENU") && ui.mode != MODE_NAME) { int i = ui_find_app(&ui, getenv("KT_MENU")); if (i >= 0) ui.menu = i + 1; ui.menu_groups = getenv("KT_SHEET") != NULL; }
    int W = getenv("KT_W") ? atoi(getenv("KT_W")) : 1072, H = getenv("KT_H") ? atoi(getenv("KT_H")) : 1448;
    Canvas c = { W, H, malloc((size_t)W * H * CANVAS_BPP) };
    for (int pass = 0; pass < (getenv("KT_TIMING") ? 2 : 1); pass++) { // second pass: warm glyph cache
        double t0 = ms();
        ui_render(&ui, &c);
        if (getenv("KT_TIMING")) fprintf(stderr, "render %s: %.1f ms\n", pass ? "warm" : "cold", ms() - t0);
    }
    save(&c, argv[4], 0);
    for (int i = 5; i < argc; i++) {
        int x, y, lp = argv[i][0] == 'L';
        if (sscanf(argv[i] + lp, "%d,%d", &x, &y) != 2) continue;
        const Hit *h = ui_hit(&ui, x, y);
        int r = lp ? ui_longpress(&ui, h) : ui_apply(&ui, h);
        if (r == UI_EXIT) { puts("exit"); return 0; }
        if (r == UI_LAUNCH) { printf("launch %s\n", ui.apps[ui_launch_index(&ui, h)].name); return 0; }
        if (ui.dirty_favs) {
            int n = ui_fav_names(&ui, names, MAX_APPS);
            printf("favs:");
            for (int k = 0; k < n; k++) printf(" %s", names[k]);
            puts("");
            ui.dirty_favs = 0;
        }
        if (ui.dirty_hidden) {
            int n = ui_hidden_names(&ui, names, MAX_APPS);
            printf("hidden:");
            for (int k = 0; k < n; k++) printf(" %s", names[k]);
            puts("");
            ui.dirty_hidden = 0;
        }
        if (ui.dirty_groups) {
            static char buf[65536];
            ui_groups_format(&ui, buf, sizeof buf);
            for (char *p = buf; *p; p++) if (*p == '\n') *p = ';';
            printf("groups: %s\n", buf);
            ui.dirty_groups = 0;
        }
        if (ui.dirty_settings) {
            char buf[256];
            ui_settings_format(&ui.set, buf, sizeof buf);
            for (char *p = buf; *p; p++) if (*p == '\n') *p = ' ';
            printf("settings: %s\n", buf);
            ui.dirty_settings = 0;
        }
        if (ui.light_req) { printf("light %d\n", ui.light_req - 1); ui.light_req = 0; }
        ui_render(&ui, &c);
        save(&c, argv[4], i - 4);
    }
    return 0;
}
