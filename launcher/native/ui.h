// Claude Apps native launcher (kt-home): platform-independent UI (renders into an RGB canvas).
// Screens: Home dashboard (clock, system gauges, favourites, games in progress, recent apps),
// app grid (tabs per category, three layouts), A-Z index, search with an on-screen keyboard,
// and Settings (theme, layout, start screen, clock, descriptions, idle time).
#pragma once
#include <stdint.h>
#include <time.h>

typedef struct {
    char name[48], label[64], desc[160], cat[32];
    int saved; // 1 = a game in progress is saved (<data>/<name>/game.lua): the tile says "Continue"
    char added[11]; // optional 5th field of apps.txt: the day the app was added, YYYY-MM-DD
    int isnew;      // 1 = added in the last NEW_DAYS days and not opened yet: the tile says "New"
    int fav;        // 0 = not pinned; else its place among the pinned apps (1 = pinned first)
    int uses;       // times opened from the launcher (usage.txt), for "Sort apps: Most used"
    int hidden;     // 1 = hidden (hidden.txt): only the Hidden view (Settings) lists it
} App;

typedef struct {
    int w, h;
    uint8_t *px; // w*h*3 RGB (CANVAS_BPP bytes per pixel)
} Canvas;

// What the platform knows about the device; -1 (or -1000 for temp) = unknown, not shown.
typedef struct {
    int batt, charging;            // battery %, 1 = charging
    int mem_total_mb, mem_avail_mb;
    int disk_total_mb, disk_free_mb;
    int temp_c;                    // SoC temperature, -1000 = unknown
    int cpu_pct;                   // CPU busy since the last sample, -1 = unknown
    int wifi;                      // -1 unknown, 0 off/disconnected, 1 connected
    int wifi_q;                    // signal 0..100 (when wifi == 1)
    int light, light_max;          // front light, -1 = none
    long uptime_s;
    struct tm now;
    int have_time;
} Status;

enum { THEME_CLAUDE, THEME_OCEAN, THEME_FOREST, THEME_INK, THEME_NIGHT, NTHEMES };
enum { LAYOUT_CARDS, LAYOUT_GRID, LAYOUT_LIST, LAYOUT_COMPACT, NLAYOUTS }; // Compact: 3 x 10 name tiles
enum { START_HOME, START_ALL, START_LAST, NSTARTS };
enum { SORT_AZ, SORT_USED, NSORTS };

typedef struct {
    int theme, layout, start;
    int clock24;  // 1 = 24-hour clock
    int descs;    // 1 = show app descriptions on cards / list rows
    int idle_min; // back to Nickel (which handles sleep) after this many idle minutes
    int home;     // HOME_* bits: which sections the Home screen shows
    int sort;     // SORT_*: order of apps in All and the category tabs
    int night_auto; // 1 = the Night theme from 8 PM to 7 AM, `theme` the rest of the day
    int try_today;  // 1 = Home shows "Try something new": apps you never opened, a new set each day
} Settings;

// Home screen sections (Settings.home bits), in the order Settings lists them
enum { HOME_GAUGES = 1, HOME_LIGHT = 2, HOME_PINNED = 4, HOME_CONT = 8, HOME_RECENT = 16, HOME_NEW = 32, HOME_ALL = 63, NHOMESECS = 6 };
#define LOW_BATT 15 // at or below this (and not charging) Home shows a low-battery banner

enum {
    HIT_NONE, HIT_EXIT, HIT_CAT, HIT_APP, HIT_PREV, HIT_NEXT, HIT_JUMP, HIT_INDEX, HIT_LETTER,
    HIT_HOME, HIT_SEARCH, HIT_SETTINGS, HIT_KEY, HIT_OPT, HIT_LIGHT, HIT_MONITOR, HIT_BACK, HIT_NOP,
    HIT_LIGHTSET, // arg = front light in % of its maximum
    HIT_MENU      // a button of the app menu (press and hold an app); arg = MENU_*
};
enum { MENU_OPEN, MENU_PIN, MENU_HIDE, MENU_CLOSE };
// HIT_KEY args: a character, or one of these
enum { KEY_BKSP = 1, KEY_CLEAR = 2, KEY_SPACE = ' ' };

typedef struct {
    int x, y, w, h, kind, arg;
} Hit;

enum { MODE_HOME, MODE_APPS, MODE_SEARCH, MODE_SETTINGS };

#define MAX_APPS 1024
#define CANVAS_BPP 3
#define MAX_CATS 16
#define MAX_HITS 160
#define MAX_RECENT 24
#define MAX_QUERY 32

typedef struct {
    App apps[MAX_APPS];
    int napps;
    char cats[MAX_CATS][32]; // cats[0] = "All"; pseudo views (Favorites, Recent, Continue, New) too
    int ncats;
    int cat, page;
    int view[MAX_APPS]; // indices into apps for the current category / search
    int recent[MAX_RECENT]; // most recently launched apps (indices into apps), newest first
    int nrecent;
    int nview;
    int index_mode; // 1 = showing the A-Z jump grid instead of tiles
    int mode;       // MODE_*
    char query[MAX_QUERY];
    Settings set;
    Status st;
    // set by ui_apply / ui_longpress for the platform layer to act on, then cleared by it
    int dirty_settings, dirty_favs, dirty_hidden, light_req; // light_req: new front-light level + 1 (0 = none)
    int menu;       // app menu open for apps[menu - 1] (0 = closed): Open, Pin, Hide, Cancel
    char toast[96]; // one-line message drawn at the bottom of the next render, then cleared
    Hit hits[MAX_HITS];
    int nhits;
    int tries[5], ntries; // today's "Try something new" picks (filled by ui_pick_tries)
    int status_h;   // height of the status bar drawn by the last render (for minute refreshes)
    int clock_y0, clock_y1; // Home clock card rows drawn by the last render (0,0 = none)
} UI;

// Fonts are TTF/OTF files (regular, bold). Returns 0 on success.
int ui_fonts(const char *regular, const char *bold);
// Load "name|Label|desc|Category[|added]" lines; skip names for which keep(name) returns 0.
int ui_load(UI *ui, const char *apps_txt, int (*keep)(const char *name));
void ui_defaults(Settings *s);
// key=value lines (theme, layout, start, clock24, descs, idle). Unknown keys are ignored.
void ui_settings_parse(Settings *s, const char *text);
int ui_settings_format(const Settings *s, char *out, int n);
void ui_set_cat(UI *ui, int cat);
void ui_set_mode(UI *ui, int mode);
// Recently launched app names (newest first).
void ui_set_recent(UI *ui, char names[][48], int n);
// Pinned app names; ui_fav_names writes the pinned ones back (returns the count).
void ui_set_favs(UI *ui, char names[][48], int n);
// usage.txt: one "name count" per line. ui_uses_format writes the apps opened at least once.
void ui_set_uses(UI *ui, const char *text);
int ui_uses_format(const UI *ui, char *out, int n);
int ui_fav_names(const UI *ui, char names[][48], int max);
// Hidden app names (hidden.txt); ui_hidden_names writes them back (returns the count).
void ui_set_hidden(UI *ui, char names[][48], int n);
int ui_hidden_names(const UI *ui, char names[][48], int max);
// Mark apps that have <datadir>/<name>/game.lua (a saved game in progress).
void ui_mark_saved(UI *ui, const char *datadir);
int ui_find_cat(const UI *ui, const char *name); // index of a category / view, or -1
int ui_find_app(const UI *ui, const char *name); // index into apps, or -1
// Mark apps added in the last NEW_DAYS days (today = "YYYY-MM-DD") that opened(name) says were never opened.
#define NEW_DAYS 30
void ui_mark_new(UI *ui, const char *today, int (*opened)(const char *name));
int ui_pages(const UI *ui);
int ui_per_page(const UI *ui);
void ui_search(UI *ui); // refilter ui->view from ui->query
void ui_render(UI *ui, Canvas *c);
const Hit *ui_hit(const UI *ui, int x, int y);
// Draw the pressed state of a hit target (inverted), for tap feedback.
void ui_press(const UI *ui, Canvas *c, const Hit *h);
// Apply a tap on hit target h (may be NULL). On UI_LAUNCH, ui_launch_index() is the app.
enum { UI_IGNORED, UI_REDRAW, UI_EXIT, UI_LAUNCH, UI_KEY };
int ui_apply(UI *ui, const Hit *h);
int ui_launch_index(const UI *ui, const Hit *h);
// Long press on a tile: open its menu (Open, Pin / Unpin, Hide / Unhide, Cancel). Returns UI_REDRAW or UI_IGNORED.
int ui_longpress(UI *ui, const Hit *h);
// UI_KEY: a key on the search keyboard changed only the query and results: the platform can
// redraw just the rows y0..y1 instead of the whole screen.
void ui_search_rect(const UI *ui, const Canvas *c, int *y0, int *y1);
const char *ui_theme_name(int t);
int ui_theme_now(const UI *ui); // the theme drawn now (night_auto and the clock decide)
// pick up to 5 apps never opened (no launches, not recent, not pinned, no saved game) for the day
void ui_pick_tries(UI *ui, int daynum);
const char *ui_layout_name(int l);
