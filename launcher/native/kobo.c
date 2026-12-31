// Claude Apps launcher, Kobo side: draws the UI with FBInk and reads the touch panel via evdev.
// Usage: kt-home <apps.txt> <koreader plugins dir> <regular.ttf> <bold.ttf> [state file]
// Prints the chosen app's name and exits 0; exits 1 on Exit, the power button or idle timeout.
// Expects Nickel to be stopped already (claude-apps-kbmenu.sh does that).
// Files next to apps.txt: recent.txt, opened.txt, favorites.txt (pinned apps), home.conf (settings),
// usage.txt (how often each app was opened), hidden.txt (apps kept out of the lists), groups.txt
// (the user's groups: "Name|app,app" per line).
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
#include <sys/ioctl.h>
#include <sys/stat.h>
#include <sys/statvfs.h>
#include <time.h>
#include <unistd.h>

#define SWIPE_PX 160
#define LONGPRESS_MS 650
#define MAX_DEV 16
#define FLASH_EVERY 8 // a flashing full refresh every so many redraws clears e-ink ghosting
#define BIT(arr, b) ((arr[(b) / (8 * sizeof(long))] >> ((b) % (8 * sizeof(long)))) & 1)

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

static long long now_ms(void)
{
    struct timespec t;
    clock_gettime(CLOCK_MONOTONIC, &t);
    return (long long)t.tv_sec * 1000 + t.tv_nsec / 1000000;
}

// --- installed apps: one listing of the plugins folder instead of a stat() per app ----------------

static char (*installed)[48];
static int ninstalled;

static int cmp_name(const void *a, const void *b) { return strcmp(a, b); }

static void scan_plugins(const char *dir)
{
    installed = calloc(2048, sizeof *installed);
    DIR *d = installed ? opendir(dir) : NULL;
    if (!d) return;
    struct dirent *e;
    while ((e = readdir(d)) && ninstalled < 2048) {
        const char *n = e->d_name;
        size_t l = strlen(n);
        if (strncmp(n, "kt_", 3) || l < 13 || strcmp(n + l - 9, ".koplugin") || l - 12 >= 48) continue;
        snprintf(installed[ninstalled++], 48, "%.*s", (int)(l - 12), n + 3);
    }
    closedir(d);
    qsort(installed, ninstalled, sizeof *installed, cmp_name);
}

static int keep(const char *name)
{
    char key[48];
    snprintf(key, sizeof key, "%s", name);
    return bsearch(key, installed, ninstalled, sizeof *installed, cmp_name) != NULL;
}

// --- device status (/sys and /proc) ---------------------------------------------------------------

static int read_line(const char *path, char *buf, int n)
{
    FILE *f = fopen(path, "r");
    if (!f) return -1;
    int ok = fgets(buf, n, f) != NULL;
    fclose(f);
    if (!ok) return -1;
    buf[strcspn(buf, "\r\n")] = 0;
    return 0;
}

static int read_int(const char *path, int def)
{
    char b[64];
    return read_line(path, b, sizeof b) ? def : atoi(b);
}

static char bat_dir[256], light_dir[256];
static unsigned long long cpu_busy0, cpu_total0;

static void find_paths(void)
{
    char p[512], b[64];
    DIR *d = opendir("/sys/class/power_supply");
    struct dirent *e;
    while (d && (e = readdir(d))) {
        if (e->d_name[0] == '.') continue;
        snprintf(p, sizeof p, "/sys/class/power_supply/%s/type", e->d_name);
        if (read_line(p, b, sizeof b) == 0 && !strcmp(b, "Battery")) {
            snprintf(bat_dir, sizeof bat_dir, "/sys/class/power_supply/%.200s", e->d_name);
            break;
        }
    }
    if (d) closedir(d);
    // front light: the first backlight with a max_brightness (white light; warmth mixers have "color")
    d = opendir("/sys/class/backlight");
    while (d && (e = readdir(d))) {
        if (e->d_name[0] == '.') continue;
        snprintf(p, sizeof p, "/sys/class/backlight/%s/max_brightness", e->d_name);
        if (read_int(p, 0) > 0) {
            snprintf(light_dir, sizeof light_dir, "/sys/class/backlight/%.200s", e->d_name);
            break;
        }
    }
    if (d) closedir(d);
    lg("battery %s, light %s", bat_dir[0] ? bat_dir : "-", light_dir[0] ? light_dir : "-");
}

static void cpu_sample(unsigned long long *busy, unsigned long long *total)
{
    unsigned long long v[8] = {0};
    FILE *f = fopen("/proc/stat", "r");
    *busy = *total = 0;
    if (!f) return;
    if (fscanf(f, "cpu %llu %llu %llu %llu %llu %llu %llu %llu", &v[0], &v[1], &v[2], &v[3], &v[4], &v[5], &v[6], &v[7]) >= 4) {
        for (int i = 0; i < 8; i++) *total += v[i];
        *busy = *total - v[3] - v[4]; // minus idle and iowait
    }
    fclose(f);
}

static void read_status(Status *s)
{
    char p[512], b[128];
    s->batt = -1;
    s->charging = 0;
    if (bat_dir[0]) {
        snprintf(p, sizeof p, "%s/capacity", bat_dir);
        s->batt = read_int(p, -1);
        snprintf(p, sizeof p, "%s/status", bat_dir);
        if (read_line(p, b, sizeof b) == 0) s->charging = !strcmp(b, "Charging");
    }
    s->mem_total_mb = -1;
    FILE *f = fopen("/proc/meminfo", "r");
    if (f) {
        long total = 0, avail = -1, fr = 0, buf = 0, cached = 0, v;
        char k[64];
        while (fscanf(f, "%63s %ld kB\n", k, &v) == 2) {
            if (!strcmp(k, "MemTotal:")) total = v;
            else if (!strcmp(k, "MemAvailable:")) avail = v;
            else if (!strcmp(k, "MemFree:")) fr = v;
            else if (!strcmp(k, "Buffers:")) buf = v;
            else if (!strcmp(k, "Cached:")) cached = v;
        }
        fclose(f);
        if (avail < 0) avail = fr + buf + cached;
        if (total > 0) { s->mem_total_mb = total / 1024; s->mem_avail_mb = avail / 1024; }
    }
    struct statvfs vf;
    s->disk_total_mb = -1;
    if (statvfs(getenv("KT_DISK") ? getenv("KT_DISK") : "/mnt/onboard", &vf) == 0 && vf.f_blocks) {
        s->disk_total_mb = (int)((unsigned long long)vf.f_blocks * vf.f_frsize / (1024 * 1024));
        s->disk_free_mb = (int)((unsigned long long)vf.f_bavail * vf.f_frsize / (1024 * 1024));
    }
    int t = read_int("/sys/class/thermal/thermal_zone0/temp", -100000);
    s->temp_c = t == -100000 ? -1000 : (t > 1000 ? t / 1000 : t);
    unsigned long long busy, total;
    cpu_sample(&busy, &total);
    s->cpu_pct = -1;
    if (total > cpu_total0 && cpu_total0) s->cpu_pct = (int)((busy - cpu_busy0) * 100 / (total - cpu_total0));
    cpu_busy0 = busy;
    cpu_total0 = total;
    s->wifi = 0;
    if (read_line("/sys/class/net/wlan0/operstate", b, sizeof b) == 0) {
        s->wifi = !strcmp(b, "up") || !strcmp(b, "unknown");
        s->wifi_q = 0;
        f = fopen("/proc/net/wireless", "r");
        while (f && fgets(b, sizeof b, f)) {
            float q;
            if (sscanf(b, " wlan0: %*x %f", &q) == 1) s->wifi_q = (int)(q * 100 / 70);
        }
        if (f) fclose(f);
        if (s->wifi && s->wifi_q == 0) s->wifi_q = 50; // up but no quality figure
    }
    s->light = -1;
    if (light_dir[0]) {
        snprintf(p, sizeof p, "%s/max_brightness", light_dir);
        s->light_max = read_int(p, 0);
        snprintf(p, sizeof p, "%s/brightness", light_dir);
        s->light = s->light_max > 0 ? read_int(p, -1) : -1;
    }
    f = fopen("/proc/uptime", "r");
    if (f) { double up; if (fscanf(f, "%lf", &up) == 1) s->uptime_s = (long)up; fclose(f); }
    time_t now = time(NULL);
    s->have_time = localtime_r(&now, &s->now) != NULL;
}

static void set_light(int v)
{
    if (!light_dir[0]) return;
    char p[512];
    snprintf(p, sizeof p, "%s/brightness", light_dir);
    FILE *f = fopen(p, "w");
    if (!f) { lg("light: can't write %s", p); return; }
    fprintf(f, "%d\n", v);
    fclose(f);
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

// --- files next to apps.txt ------------------------------------------------------------------------

static char base_dir[512];

static void sibling(char *out, size_t n, const char *file)
{
    snprintf(out, n, "%s/%s", base_dir, file);
}

static void save_state(const char *path, const UI *ui)
{
    if (!path) return;
    FILE *f = fopen(path, "w");
    if (!f) return;
    char name[32]; // a group's name may have spaces: written with '+' (group names never have one)
    snprintf(name, sizeof name, "%s", ui->cats[ui->cat]);
    for (char *p = name; *p; p++) if (*p == ' ') *p = '+';
    fprintf(f, "%d %d %s %d\n", ui->cat, ui->page, name, ui->mode == MODE_APPS ? MODE_APPS : MODE_HOME);
    fclose(f);
}

static void load_state(const char *path, UI *ui)
{
    FILE *f = path ? fopen(path, "r") : NULL;
    int cat = 0, page = 0, mode = MODE_HOME;
    char name[32] = "";
    if (f) {
        if (fscanf(f, "%d %d %31s %d", &cat, &page, name, &mode) < 2) cat = page = 0;
        fclose(f);
    }
    for (char *p = name; *p; p++) if (*p == '+') *p = ' ';
    if (name[0]) { // a tab that is gone (no game in progress any more): back to All
        int i = ui_find_cat(ui, name);
        if (i < 0) cat = page = 0; else cat = i;
    }
    ui_set_cat(ui, cat);
    if (page >= 0 && page < ui_pages(ui)) ui->page = page;
    ui->mode = mode == MODE_APPS ? MODE_APPS : MODE_HOME;
}

static int load_names(const char *file, char (*names)[48], int max)
{
    char p[640];
    sibling(p, sizeof p, file);
    FILE *f = fopen(p, "r");
    int n = 0;
    if (!f) return 0;
    char line[64];
    while (n < max && fgets(line, sizeof line, f)) {
        line[strcspn(line, "\r\n")] = 0;
        if (line[0]) snprintf(names[n++], 48, "%.47s", line);
    }
    fclose(f);
    return n;
}

// write via a temporary file + rename, so a power cut never leaves half a file
static void save_text(const char *file, const char *text)
{
    char p[640], t[660];
    sibling(p, sizeof p, file);
    snprintf(t, sizeof t, "%s.tmp", p);
    FILE *f = fopen(t, "w");
    if (!f) return;
    fputs(text, f);
    if (fclose(f) == 0) rename(t, p);
}

static char recent_names[MAX_RECENT][48];
static int nrecent_names;
static char (*opened_names)[48];
static int nopened;

static void save_recent(const char *name)
{
    static char buf[MAX_RECENT * 50];
    int len = snprintf(buf, sizeof buf, "%s\n", name), n = 1;
    for (int i = 0; i < nrecent_names && n < MAX_RECENT; i++)
        if (strcmp(recent_names[i], name)) { len += snprintf(buf + len, sizeof buf - len, "%s\n", recent_names[i]); n++; }
    save_text("recent.txt", buf);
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
    char p[640];
    sibling(p, sizeof p, "opened.txt");
    FILE *f = fopen(p, "a");
    if (!f) return;
    fprintf(f, "%s\n", name);
    fclose(f);
}

static void save_favs(const UI *ui)
{
    static char names[MAX_APPS][48];
    static char buf[MAX_APPS * 50];
    int n = ui_fav_names(ui, names, MAX_APPS), len = 0;
    buf[0] = 0;
    for (int i = 0; i < n; i++) len += snprintf(buf + len, sizeof buf - len, "%s\n", names[i]);
    save_text("favorites.txt", buf);
}

static void save_hidden(const UI *ui)
{
    static char names[MAX_APPS][48];
    static char buf[MAX_APPS * 50];
    int n = ui_hidden_names(ui, names, MAX_APPS), len = 0;
    buf[0] = 0;
    for (int i = 0; i < n; i++) len += snprintf(buf + len, sizeof buf - len, "%s\n", names[i]);
    save_text("hidden.txt", buf);
}

static void save_groups(const UI *ui)
{
    static char buf[MAX_GROUPS * (GROUP_NAME + MAX_APPS * 49)];
    ui_groups_format(ui, buf, sizeof buf);
    save_text("groups.txt", buf);
}

static void save_settings(const UI *ui)
{
    char buf[512];
    ui_settings_format(&ui->set, buf, sizeof buf);
    save_text("home.conf", buf);
}

int main(int argc, char **argv)
{
    if (argc < 5) {
        fprintf(stderr, "usage: %s apps.txt plugins-dir regular.ttf bold.ttf [state]\n", argv[0]);
        return 2;
    }
    const char *state = argc > 5 ? argv[5] : NULL;
    const char *lp = getenv("KT_HOME_LOG");
    if (lp) logf = fopen(lp, "a");
    const char *tt = getenv("KT_TOUCH");
    if (tt && strlen(tt) == 3) { t_swap = tt[0] == '1'; t_mirx = tt[1] == '1'; t_miry = tt[2] == '1'; }
    int debug_touch = getenv("KT_TOUCH_DEBUG") != NULL;
    snprintf(base_dir, sizeof base_dir, "%s", argv[1]);
    char *slash = strrchr(base_dir, '/');
    if (slash) *slash = 0; else snprintf(base_dir, sizeof base_dir, ".");

    long long t_start = now_ms();
    static UI ui;
    if (ui_fonts(argv[3], argv[4])) { lg("font load failed: %s %s", argv[3], argv[4]); return 3; }
    scan_plugins(argv[2]);
    if (ui_load(&ui, argv[1], keep) < 0) { lg("can't read %s", argv[1]); return 3; }
    {
        char p[640], text[2048] = "";
        sibling(p, sizeof p, "home.conf");
        FILE *f = fopen(p, "r");
        if (f) { size_t n = fread(text, 1, sizeof text - 1, f); text[n] = 0; fclose(f); }
        ui_settings_parse(&ui.set, text);
    }
    nrecent_names = load_names("recent.txt", recent_names, MAX_RECENT);
    ui_mark_saved(&ui, getenv("KT_DATA") ? getenv("KT_DATA") : "/mnt/onboard/.kobotools");
    ui_set_recent(&ui, recent_names, nrecent_names);
    {
        static char favs[MAX_APPS][48];
        ui_set_favs(&ui, favs, load_names("favorites.txt", favs, MAX_APPS));
        ui_set_hidden(&ui, favs, load_names("hidden.txt", favs, MAX_APPS)); // after the pins: hiding unpins
    }
    {
        static char text[MAX_GROUPS * (GROUP_NAME + MAX_APPS * 49)];
        char p[640];
        sibling(p, sizeof p, "groups.txt");
        FILE *f = fopen(p, "r");
        if (f) { size_t n = fread(text, 1, sizeof text - 1, f); text[n] = 0; fclose(f); ui_set_groups(&ui, text); }
    }
    {
        static char text[MAX_APPS * 56];
        char p[640];
        sibling(p, sizeof p, "usage.txt");
        FILE *f = fopen(p, "r");
        if (f) { size_t n = fread(text, 1, sizeof text - 1, f); text[n] = 0; fclose(f); ui_set_uses(&ui, text); }
    }
    opened_names = calloc(MAX_APPS, sizeof *opened_names);
    if (opened_names) nopened = load_names("opened.txt", opened_names, MAX_APPS);
    find_paths();
    read_status(&ui.st);
    {
        char today[16] = "";
        if (ui.st.have_time) strftime(today, sizeof today, "%Y-%m-%d", &ui.st.now);
        if (getenv("KT_TODAY")) snprintf(today, sizeof today, "%.15s", getenv("KT_TODAY"));
        ui_mark_new(&ui, today, was_opened);
        ui_pick_tries(&ui, ui.st.have_time ? ui.st.now.tm_year * 366 + ui.st.now.tm_yday : 0);
    }
    if (ui.set.start == START_LAST) load_state(state, &ui);
    else if (ui.set.start == START_ALL) { ui_set_cat(&ui, 0); ui.mode = MODE_APPS; }
    else ui.mode = MODE_HOME;

    /* KT_SELFTEST=1: draw every screen into memory and exit 0, without touching the screen or
     * the touch panel. The session script runs a newly downloaded kt-home this way before it
     * replaces the old one (wrong CPU / libc / broken build = keep the old launcher). */
    if (getenv("KT_SELFTEST")) {
        Canvas t = { 1072, 1448, malloc((size_t)1072 * 1448 * CANVAS_BPP) };
        if (!t.px) return 3;
        int mode0 = ui.mode, timing = getenv("KT_TIMING") != NULL;
        static const char *mn[] = { "home", "apps", "search", "settings", "name" };
        for (int m = MODE_HOME; m <= MODE_NAME; m++) {
            ui_set_mode(&ui, m);
            for (int pass = 0; pass < (timing ? 2 : 1); pass++) { // KT_TIMING=1: cold and warm (glyphs cached) render times
                long long t0 = now_ms();
                ui_render(&ui, &t);
                if (timing) printf("render %s %s: %lld ms\n", mn[m], pass ? "warm" : "cold", now_ms() - t0);
            }
        }
        ui.mode = mode0;
        ui_render(&ui, &t);
        printf("selftest ok: %d apps, tab %s page %d, %lld ms\n", ui.napps, ui.cats[ui.cat], ui.page + 1, now_ms() - t_start);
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
    lg("home up in %lld ms", now_ms() - t_start);

    struct pollfd pfd[MAX_DEV];
    for (int i = 0; i < ndevs; i++) pfd[i] = (struct pollfd){ devs[i].fd, POLLIN, 0 };

    int down = 0, pending = 0, lift = 0, rx = 0, ry = 0, sx0 = 0, sy0 = 0, cx = 0, cy = 0, ret = 1;
    int long_fired = 0, redraws = 0, down_dev = 0;
    long long down_at = 0, last_input = now_ms();
    long long next_tick = now_ms() + 3000; // first status refresh soon (CPU % needs two samples)
    for (;;) {
        long long now = now_ms();
        long long idle_left = (long long)ui.set.idle_min * 60000 - (now - last_input);
        if (idle_left <= 0) { lg("idle timeout"); break; }
        long long wait = next_tick - now;
        if (wait > idle_left) wait = idle_left;
        if (down && !long_fired) {
            long long lp_left = down_at + LONGPRESS_MS - now;
            if (lp_left < wait) wait = lp_left;
        }
        if (wait < 0) wait = 0;
        int n = poll(pfd, ndevs, (int)wait);
        if (n < 0) { if (errno == EINTR) continue; break; }
        now = now_ms();

        // long press: fires while the finger is still down
        if (down && !long_fired && now - down_at >= LONGPRESS_MS && abs(cx - sx0) < SWIPE_PX / 3 && abs(cy - sy0) < SWIPE_PX / 3) {
            long_fired = 1;
            const Hit *h = ui_hit(&ui, sx0, sy0);
            if (ui_longpress(&ui, h) == UI_REDRAW) {
                lg("long press %d,%d", sx0, sy0);
                ui_render(&ui, &c);
                blit(&c, 0, 0, W, H, 0);
                if (ui.dirty_favs) { save_favs(&ui); ui.dirty_favs = 0; }
            }
        }
        // minute tick: refresh the status bar (and Home's clock card)
        if (now >= next_tick) {
            int theme_was = ui_theme_now(&ui);
            read_status(&ui.st);
            ui_render(&ui, &c);
            if (ui_theme_now(&ui) != theme_was) {
                blit(&c, 0, 0, W, H, 1); // Auto theme: day <-> night, a full flashing refresh
            } else {
                blit(&c, 0, 0, W, ui.status_h, 0);
                if (ui.clock_y1 > ui.clock_y0) blit(&c, 0, ui.clock_y0, W, ui.clock_y1 - ui.clock_y0 + 2 * ui.status_h, 0); // + gauges
            }
            time_t t = time(NULL);
            next_tick = now + (60 - t % 60) * 1000LL + 150;
        }
        if (n == 0) continue;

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
                    if (pending) { // first frame of a contact: remember where and when it started
                        pending = 0;
                        down = 1;
                        long_fired = 0;
                        down_at = now_ms();
                        down_dev = i;
                        map_touch(&devs[i], rx, ry, W, H, &sx0, &sy0);
                        cx = sx0; cy = sy0;
                    } else if (down) map_touch(&devs[i], rx, ry, W, H, &cx, &cy);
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
        (void)down_dev;
        if (quit) { lg("power button"); break; }
        if (action < 0) continue;
        last_input = now_ms();
        if (long_fired) { long_fired = 0; continue; } // the long press already acted

        lg("tap %d,%d (from %d,%d)", ax, ay, sx0, sy0);
        int dx = ax - sx0, dy = ay - sy0;
        const Hit *h;
        Hit swipe = { 0, 0, 0, 0, dx < 0 ? HIT_NEXT : HIT_PREV, 0 };
        Hit vjump = { 0, 0, 0, 0, HIT_JUMP, dy < 0 ? 5 : -5 }; // vertical swipe: jump 5 pages
        if (abs(dx) > SWIPE_PX && abs(dx) > abs(dy)) h = &swipe;
        else if (abs(dy) > SWIPE_PX * 2 && abs(dy) > abs(dx)) h = &vjump;
        else h = ui_hit(&ui, ax, ay);
        if (!h) continue;

        if (h->kind == HIT_APP || h->kind == HIT_EXIT || h->kind == HIT_KEY || h->kind == HIT_MONITOR || h->kind == HIT_MENU || h->kind == HIT_GROUP) {
            ui_press(&ui, &c, h); // flash the target so the tap feels registered
            blit(&c, h->x, h->y, h->w, h->h, 0);
        }
        int prev_mode = ui.mode, prev_theme = ui_theme_now(&ui);
        int r = ui_apply(&ui, h);
        if (ui.light_req) { set_light(ui.light_req - 1); ui.light_req = 0; }
        if (ui.dirty_settings) { save_settings(&ui); ui.dirty_settings = 0; }
        if (ui.dirty_favs) { save_favs(&ui); ui.dirty_favs = 0; }     // Pin / Unpin in the app menu
        if (ui.dirty_hidden) { save_hidden(&ui); ui.dirty_hidden = 0; } // Hide / Unhide
        if (ui.dirty_groups) { save_groups(&ui); ui.dirty_groups = 0; } // Groups sheet, New group
        if (r == UI_KEY) { // search typing: redraw only the query and results
            int y0, y1;
            ui_render(&ui, &c);
            ui_search_rect(&ui, &c, &y0, &y1);
            blit(&c, 0, y0, W, y1 - y0, 0);
            blit(&c, h->x, h->y, h->w, h->h, 0); // un-press the key
        } else if (r == UI_REDRAW) {
            ui_render(&ui, &c);
            int flash = ++redraws % FLASH_EVERY == 0 || ui_theme_now(&ui) != prev_theme || (ui.mode != prev_mode && ui_theme_now(&ui) == THEME_NIGHT);
            blit(&c, 0, 0, W, H, flash);
            save_state(state, &ui);
        } else if (r == UI_EXIT) {
            break;
        } else if (r == UI_LAUNCH) {
            int ai = ui_launch_index(&ui, h);
            save_state(state, &ui);
            save_recent(ui.apps[ai].name);
            if (ui.apps[ai].isnew) note_opened(ui.apps[ai].name);
            {
                static char text[MAX_APPS * 56];
                ui.apps[ai].uses++;
                ui_uses_format(&ui, text, sizeof text);
                save_text("usage.txt", text);
            }
            printf("%s\n", ui.apps[ai].name);
            ret = 0;
            break;
        } else if (h->kind == HIT_APP || h->kind == HIT_EXIT || h->kind == HIT_KEY || h->kind == HIT_MONITOR || h->kind == HIT_MENU || h->kind == HIT_GROUP) {
            ui_render(&ui, &c); // ignored: undo the press highlight
            blit(&c, h->x, h->y, h->w, h->h, 0);
        }
    }
    for (int i = 0; i < ndevs; i++) { ioctl(devs[i].fd, EVIOCGRAB, 0); close(devs[i].fd); }
    fbink_close(fbfd);
    return ret;
}
