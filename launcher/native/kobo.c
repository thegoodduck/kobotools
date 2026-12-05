// Claude Apps launcher, Kobo side: draws the UI with FBInk and reads the touch panel via evdev.
// Usage: kt-home <apps.txt> <koreader plugins dir> <regular.ttf> <bold.ttf> [state file]
// Prints the chosen app's name and exits 0; exits 1 on Exit, the power button or idle timeout.
// Expects Nickel to be stopped already (claude-apps.sh does that).
#include "fbink.h"
#include "ui.h"
#include <dirent.h>
#include <errno.h>
#include <fcntl.h>
#include <linux/input.h>
#include <poll.h>
#include <stdarg.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/stat.h>
#include <time.h>
#include <unistd.h>

#define IDLE_MS (10 * 60 * 1000) // back to Nickel (which handles sleep) after 10 idle minutes
#define SWIPE_PX 160
#define MAX_DEV 16
#define BIT(arr, b) ((arr[(b) / (8 * sizeof(long))] >> ((b) % (8 * sizeof(long)))) & 1)

static const char *plugin_dir;
static FILE *logf;

static void lg(const char *fmt, ...)
{
    if (!logf) return;
    va_list ap;
    va_start(ap, fmt);
    vfprintf(logf, fmt, ap);
    va_end(ap);
    fputc('\n', logf);
    fflush(logf);
}

static int keep(const char *name)
{
    char p[512];
    struct stat st;
    snprintf(p, sizeof p, "%s/kt_%s.koplugin/main.lua", plugin_dir, name);
    return stat(p, &st) == 0;
}

// --- touch ---------------------------------------------------------------------------------------

typedef struct {
    int fd, touch;
    int max_x, max_y; // raw ABS_MT_POSITION_X/Y maxima
} Dev;

static Dev devs[MAX_DEV];
static int ndevs;

static void open_inputs(void)
{
    for (int i = 0; i < 32 && ndevs < MAX_DEV; i++) {
        char p[64];
        snprintf(p, sizeof p, "/dev/input/event%d", i);
        int fd = open(p, O_RDONLY | O_NONBLOCK | O_CLOEXEC);
        if (fd < 0) continue;
        unsigned long ev[1] = {0}, abs[(ABS_MAX + 1) / (8 * sizeof(long)) + 1] = {0};
        unsigned long key[(KEY_MAX + 1) / (8 * sizeof(long)) + 1] = {0};
        ioctl(fd, EVIOCGBIT(0, sizeof ev), ev);
        ioctl(fd, EVIOCGBIT(EV_ABS, sizeof abs), abs);
        ioctl(fd, EVIOCGBIT(EV_KEY, sizeof key), key);
        Dev d = { fd, 0, 0, 0 };
        if (BIT(ev, EV_ABS) && (BIT(abs, ABS_MT_POSITION_X) || BIT(abs, ABS_X))) {
            struct input_absinfo ax = {0}, ay = {0};
            int mt = BIT(abs, ABS_MT_POSITION_X);
            ioctl(fd, EVIOCGABS(mt ? ABS_MT_POSITION_X : ABS_X), &ax);
            ioctl(fd, EVIOCGABS(mt ? ABS_MT_POSITION_Y : ABS_Y), &ay);
            d.touch = 1;
            d.max_x = ax.maximum;
            d.max_y = ay.maximum;
        } else if (!(BIT(ev, EV_KEY) && BIT(key, KEY_POWER))) {
            close(fd);
            continue;
        }
        char name[128] = "?";
        ioctl(fd, EVIOCGNAME(sizeof name), name);
        lg("input %s: %s touch=%d max=%d,%d", p, name, d.touch, d.max_x, d.max_y);
        // Grab so nothing else (e.g. a leftover Nickel helper) sees our taps.
        ioctl(fd, EVIOCGRAB, 1);
        devs[ndevs++] = d;
    }
}

// Raw panel coords -> screen coords. Same transform KOReader uses on this family
// (touch_switch_xy + touch_mirrored_x), scaled in case the panel range differs from the screen.
// KT_TOUCH=<swap><mirx><miry> (e.g. "110") overrides, for other models.
static int t_swap = 1, t_mirx = 1, t_miry = 0;

static void map_touch(const Dev *d, int rx, int ry, int W, int H, int *sx, int *sy)
{
    int ax = rx, ay = ry, amx = d->max_x, amy = d->max_y;
    if (t_swap) { ax = ry; ay = rx; amx = d->max_y; amy = d->max_x; }
    int x = amx > 0 && amx + 1 != W ? (int)((long)ax * (W - 1) / amx) : ax;
    int y = amy > 0 && amy + 1 != H ? (int)((long)ay * (H - 1) / amy) : ay;
    if (t_mirx) x = W - 1 - x;
    if (t_miry) y = H - 1 - y;
    *sx = x;
    *sy = y;
}

// --- display -------------------------------------------------------------------------------------

static int fbfd = -1;
static FBInkConfig cfg;
static int color_panel = 0;

static void blit(const Canvas *c, int x, int y, int w, int h, int flash)
{
    FBInkConfig k = cfg;
    k.is_flashing = flash;
    // Kaleido: GCC16 is the colour-image waveform; plain GC16 elsewhere.
    k.wfm_mode = flash ? (color_panel ? WFM_GCC16 : WFM_GC16) : WFM_AUTO;
    if (x == 0 && y == 0 && w == c->w && h == c->h) {
        fbink_print_raw_data(fbfd, c->px, c->w, c->h, (size_t)c->w * c->h * CANVAS_BPP, 0, 0, &k);
        return;
    }
    // Sub-rectangle: copy it out, since raw data must be contiguous.
    if (x < 0) { w += x; x = 0; }
    if (y < 0) { h += y; y = 0; }
    if (x + w > c->w) w = c->w - x;
    if (y + h > c->h) h = c->h - y;
    if (w <= 0 || h <= 0) return;
    unsigned char *b = malloc((size_t)w * h * CANVAS_BPP);
    if (!b) return;
    for (int j = 0; j < h; j++)
        memcpy(b + (size_t)j * w * CANVAS_BPP, c->px + ((size_t)(y + j) * c->w + x) * CANVAS_BPP, (size_t)w * CANVAS_BPP);
    fbink_print_raw_data(fbfd, b, w, h, (size_t)w * h * CANVAS_BPP, x, y, &k);
    free(b);
}

static void save_state(const char *path, const UI *ui)
{
    if (!path) return;
    FILE *f = fopen(path, "w");
    if (!f) return;
    fprintf(f, "%d %d %s\n", ui->cat, ui->page, ui->cats[ui->cat]); // the name: tabs come and go
    fclose(f);
}

static void load_state(const char *path, UI *ui)
{
    FILE *f = path ? fopen(path, "r") : NULL;
    int cat = 0, page = 0;
    char name[32] = "";
    if (f) {
        if (fscanf(f, "%d %d %31s", &cat, &page, name) < 2) cat = page = 0;
        fclose(f);
    }
    if (name[0]) { // a tab that is gone (no game in progress any more): back to All
        int i = ui_find_cat(ui, name);
        if (i < 0) cat = page = 0; else cat = i;
    }
    ui_set_cat(ui, cat);
    if (page >= 0 && page < ui_pages(ui)) ui->page = page;
}

// Recently launched apps live next to apps.txt (on the user partition, survives reboots).
static char recent_path[512];
static char recent_names[MAX_RECENT][48];
static int nrecent_names;

static void load_recent(const char *apps_txt)
{
    snprintf(recent_path, sizeof recent_path, "%s", apps_txt);
    char *slash = strrchr(recent_path, '/');
    if (slash) snprintf(slash + 1, sizeof recent_path - (slash + 1 - recent_path), "recent.txt");
    else snprintf(recent_path, sizeof recent_path, "recent.txt");
    FILE *f = fopen(recent_path, "r");
    nrecent_names = 0;
    if (!f) return;
    char line[64];
    while (nrecent_names < MAX_RECENT && fgets(line, sizeof line, f)) {
        line[strcspn(line, "\r\n")] = 0;
        if (line[0]) snprintf(recent_names[nrecent_names++], 48, "%.47s", line);
    }
    fclose(f);
}

static void save_recent(const char *name)
{
    FILE *f = fopen(recent_path, "w");
    if (!f) return;
    fprintf(f, "%s\n", name);
    int n = 1;
    for (int i = 0; i < nrecent_names && n < MAX_RECENT; i++)
        if (strcmp(recent_names[i], name)) { fprintf(f, "%s\n", recent_names[i]); n++; }
    fclose(f);
}

// Apps opened at least once (for the "New" tag), next to apps.txt: one name per line.
static char opened_path[512];
static char (*opened_names)[48];
static int nopened;

static void load_opened(const char *apps_txt)
{
    snprintf(opened_path, sizeof opened_path, "%s", apps_txt);
    char *slash = strrchr(opened_path, '/');
    if (slash) snprintf(slash + 1, sizeof opened_path - (slash + 1 - opened_path), "opened.txt");
    else snprintf(opened_path, sizeof opened_path, "opened.txt");
    opened_names = calloc(MAX_APPS, sizeof *opened_names);
    FILE *f = opened_names ? fopen(opened_path, "r") : NULL;
    if (!f) return;
    char line[64];
    while (nopened < MAX_APPS && fgets(line, sizeof line, f)) {
        line[strcspn(line, "\r\n")] = 0;
        if (line[0]) snprintf(opened_names[nopened++], 48, "%.47s", line);
    }
    fclose(f);
}

static int was_opened(const char *name)
{
    for (int i = 0; i < nopened; i++) if (!strcmp(opened_names[i], name)) return 1;
    for (int i = 0; i < nrecent_names; i++) if (!strcmp(recent_names[i], name)) return 1;
    return 0;
}

static void note_opened(const char *name)
{
    if (was_opened(name)) return;
    FILE *f = fopen(opened_path, "a");
    if (!f) return;
    fprintf(f, "%s\n", name);
    fclose(f);
}

int main(int argc, char **argv)
{
    if (argc < 5) {
        fprintf(stderr, "usage: %s apps.txt plugins-dir regular.ttf bold.ttf [state]\n", argv[0]);
        return 2;
    }
    plugin_dir = argv[2];
    const char *state = argc > 5 ? argv[5] : NULL;
    const char *lp = getenv("KT_HOME_LOG");
    if (lp) logf = fopen(lp, "a");
    const char *tt = getenv("KT_TOUCH");
    if (tt && strlen(tt) == 3) { t_swap = tt[0] == '1'; t_mirx = tt[1] == '1'; t_miry = tt[2] == '1'; }
    int debug_touch = getenv("KT_TOUCH_DEBUG") != NULL;

    static UI ui;
    if (ui_fonts(argv[3], argv[4])) { lg("font load failed: %s %s", argv[3], argv[4]); return 3; }
    if (ui_load(&ui, argv[1], keep) < 0) { lg("can't read %s", argv[1]); return 3; }
    load_recent(argv[1]);
    ui_mark_saved(&ui, getenv("KT_DATA") ? getenv("KT_DATA") : "/mnt/onboard/.kobotools");
    ui_set_recent(&ui, recent_names, nrecent_names);
    load_opened(argv[1]);
    {
        char today[16] = "";
        time_t now = time(NULL);
        struct tm tmv;
        if (localtime_r(&now, &tmv)) strftime(today, sizeof today, "%Y-%m-%d", &tmv);
        if (getenv("KT_TODAY")) snprintf(today, sizeof today, "%.15s", getenv("KT_TODAY"));
        ui_mark_new(&ui, today, was_opened);
    }
    load_state(state, &ui);

    /* KT_SELFTEST=1: draw the home screen into memory and exit 0, without touching the screen or
     * the touch panel. The session script runs a newly downloaded kt-home this way before it
     * replaces the old one (wrong CPU / libc / broken build = keep the old launcher). */
    if (getenv("KT_SELFTEST")) {
        Canvas t = { 1072, 1448, malloc((size_t)1072 * 1448 * CANVAS_BPP) };
        if (!t.px) return 3;
        ui_render(&ui, &t);
        printf("selftest ok: %d apps, tab %s page %d\n", ui.napps, ui.cats[ui.cat], ui.page + 1);
        return 0;
    }

    fbfd = fbink_open();
    cfg.is_quiet = true;
    if (fbfd < 0 || fbink_init(fbfd, &cfg) < 0) { lg("fbink init failed"); return 3; }
    FBInkState st;
    fbink_get_state(&cfg, &st);
    int W = st.view_width, H = st.view_height;
    lg("screen %dx%d (fb %ux%u rota %u), %d apps", W, H, st.screen_width, st.screen_height, st.current_rota, ui.napps);
    color_panel = st.has_color_panel;
    Canvas c = { W, H, malloc((size_t)W * H * CANVAS_BPP) };
    if (!c.px) return 3;

    open_inputs();
    ui_render(&ui, &c);
    blit(&c, 0, 0, W, H, 1);

    struct pollfd pfd[MAX_DEV];
    for (int i = 0; i < ndevs; i++) pfd[i] = (struct pollfd){ devs[i].fd, POLLIN, 0 };

    int down = 0, pending = 0, lift = 0, rx = 0, ry = 0, sx0 = 0, sy0 = 0, ret = 1;
    for (;;) {
        int n = poll(pfd, ndevs, IDLE_MS);
        if (n == 0) { lg("idle timeout"); break; }
        if (n < 0) { if (errno == EINTR) continue; break; }
        int action = -1, ax = 0, ay = 0, quit = 0;
        for (int i = 0; i < ndevs; i++) {
            if (!(pfd[i].revents & POLLIN)) continue;
            struct input_event ev;
            while (read(devs[i].fd, &ev, sizeof ev) == sizeof ev) {
                if (debug_touch) lg("ev %d type=%d code=%d value=%d", i, ev.type, ev.code, ev.value);
                if (!devs[i].touch) {
                    if (ev.type == EV_KEY && ev.code == KEY_POWER && ev.value == 1) quit = 1;
                    continue;
                }
                if (ev.type == EV_ABS) {
                    if (ev.code == ABS_MT_POSITION_X || ev.code == ABS_X) rx = ev.value;
                    else if (ev.code == ABS_MT_POSITION_Y || ev.code == ABS_Y) ry = ev.value;
                    else if (ev.code == ABS_MT_TRACKING_ID) {
                        if (ev.value >= 0 && !down) pending = 1;
                        else if (ev.value == -1 && down) lift = 1;
                    }
                } else if (ev.type == EV_KEY && ev.code == BTN_TOUCH) {
                    // "Snow" panels never send TRACKING_ID -1; BTN_TOUCH 0 is their lift.
                    if (ev.value && !down) pending = 1;
                    else if (!ev.value && down) lift = 1;
                } else if (ev.type == EV_SYN && ev.code == SYN_REPORT) {
                    if (pending) { // first frame of a contact: remember where it started (for swipes)
                        pending = 0;
                        down = 1;
                        map_touch(&devs[i], rx, ry, W, H, &sx0, &sy0);
                    }
                    if (lift) {
                        lift = 0;
                        down = 0;
                        action = i;
                        map_touch(&devs[i], rx, ry, W, H, &ax, &ay);
                        break;
                    }
                }
            }
        }
        if (quit) { lg("power button"); break; }
        if (action < 0) continue;

        lg("tap %d,%d (from %d,%d)", ax, ay, sx0, sy0);
        int dx = ax - sx0, dy = ay - sy0;
        const Hit *h;
        Hit swipe = { 0, 0, 0, 0, dx < 0 ? HIT_NEXT : HIT_PREV, 0 };
        Hit vjump = { 0, 0, 0, 0, HIT_JUMP, dy < 0 ? 5 : -5 }; // vertical swipe: jump 5 pages
        if (abs(dx) > SWIPE_PX && abs(dx) > abs(dy)) h = &swipe;
        else if (abs(dy) > SWIPE_PX * 2 && abs(dy) > abs(dx)) h = &vjump;
        else h = ui_hit(&ui, ax, ay);
        if (!h) continue;

        if (h->kind == HIT_APP || h->kind == HIT_EXIT) {
            ui_press(&ui, &c, h); // flash the tile so the tap feels registered
            blit(&c, h->x, h->y, h->w, h->h, 0);
        }
        int r = ui_apply(&ui, h);
        if (r == UI_REDRAW) {
            ui_render(&ui, &c);
            blit(&c, 0, 0, W, H, 0);
            save_state(state, &ui);
        } else if (r == UI_EXIT) {
            break;
        } else if (r == UI_LAUNCH) {
            save_state(state, &ui);
            save_recent(ui.apps[h->arg].name);
            if (ui.apps[h->arg].isnew) note_opened(ui.apps[h->arg].name);
            printf("%s\n", ui.apps[h->arg].name);
            ret = 0;
            break;
        }
    }
    for (int i = 0; i < ndevs; i++) { ioctl(devs[i].fd, EVIOCGRAB, 0); close(devs[i].fd); }
    fbink_close(fbfd);
    return ret;
}
