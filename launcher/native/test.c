#define _GNU_SOURCE // strcasestr
// Unit tests for the launcher UI (no screen needed). Build and run:
//   launcher/native/test.sh   (gcc with AddressSanitizer + UBSan, renders every screen)
#include "ui.h"
#define OPT_SORT_TEST 2 // row of "Sort apps" on the Settings screen
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

static int fails, checks;
#define CHECK(cond, ...) do { checks++; if (!(cond)) { fails++; printf("FAIL %s:%d: ", __FILE__, __LINE__); printf(__VA_ARGS__); puts(""); } } while (0)

static const Hit *find_hit(const UI *ui, int kind, int arg)
{
    for (int i = 0; i < ui->nhits; i++)
        if (ui->hits[i].kind == kind && (arg == -999 || ui->hits[i].arg == arg)) return &ui->hits[i];
    return NULL;
}

static void check_hits(const UI *ui, const Canvas *c, const char *what)
{
    for (int i = 0; i < ui->nhits; i++) {
        const Hit *h = &ui->hits[i];
        CHECK(h->w > 0 && h->h > 0, "%s: empty hit %d kind %d", what, i, h->kind);
        CHECK(h->x + h->w > 0 && h->y + h->h > 0 && h->x < c->w && h->y < c->h, "%s: hit %d kind %d off screen (%d,%d %dx%d)", what, i, h->kind, h->x, h->y, h->w, h->h);
        // a tap in the middle of a target must reach that target (no target hidden under an earlier one)
        const Hit *g = ui_hit(ui, h->x + h->w / 2, h->y + h->h / 2);
        CHECK(g == h || (g && g->kind == h->kind && g->arg == h->arg), "%s: centre of hit %d (kind %d arg %d) lands on kind %d arg %d", what, i, h->kind, h->arg, g ? g->kind : -1, g ? g->arg : -1);
    }
    CHECK(ui->nhits < MAX_HITS, "%s: hit table full (%d)", what, ui->nhits);
}

// press and hold an app, then tap a button of its menu; returns what that tap did
static int menu_do(UI *ui, Canvas *c, int app, int action)
{
    Hit lh = { 0, 0, 1, 1, HIT_APP, app };
    if (ui_longpress(ui, &lh) != UI_REDRAW || ui->menu != app + 1) return -1;
    ui_render(ui, c);
    const Hit *b = find_hit(ui, HIT_MENU, action);
    if (!b) return -2;
    int r = ui_apply(ui, b);
    ui_render(ui, c);
    return r;
}

int main(int argc, char **argv)
{
    if (argc < 4) { fprintf(stderr, "usage: %s apps.txt regular.ttf bold.ttf\n", argv[0]); return 2; }
    static UI ui;
    Canvas c = { 1072, 1448, malloc(1072 * 1448 * CANVAS_BPP) };
    CHECK(ui_fonts(argv[2], argv[3]) == 0, "fonts");
    int n = ui_load(&ui, argv[1], NULL);
    CHECK(n > 100, "apps loaded: %d", n);
    CHECK(ui.mode == MODE_HOME, "starts on Home");
    CHECK(ui_find_cat(&ui, "All") == 0, "All is the first tab");

    // settings round trip
    Settings s, t;
    ui_defaults(&s);
    s.theme = THEME_NIGHT; s.layout = LAYOUT_LIST; s.start = START_LAST; s.clock24 = 0; s.descs = 0; s.idle_min = 30;
    s.home = HOME_GAUGES | HOME_RECENT | HOME_NEW; s.sort = SORT_USED; s.night_auto = 1; s.try_today = 0; s.large = 1;
    char buf[512];
    ui_settings_format(&s, buf, sizeof buf);
    ui_defaults(&t);
    ui_settings_parse(&t, buf);
    CHECK(!memcmp(&s, &t, sizeof s), "settings round trip: %s", buf);
    ui_defaults(&t);
    ui_settings_parse(&t, "theme=Bogus\nidle=7\nlayout=grid\nnonsense\n=\n");
    CHECK(t.theme == THEME_CLAUDE && t.idle_min == 10 && t.layout == LAYOUT_GRID, "bad settings are ignored");
    CHECK(t.home == HOME_ALL, "Home shows every section by default");
    { // every section on, saved and read back: the longest home= line
        Settings all, rd;
        ui_defaults(&all);
        char tx[512];
        ui_settings_format(&all, tx, sizeof tx);
        ui_defaults(&rd); rd.home = 0;
        ui_settings_parse(&rd, tx);
        CHECK(rd.home == HOME_ALL, "all Home sections survive a save and load (%d)", rd.home);
    }
    ui_defaults(&t);
    ui_settings_parse(&t, "home=none\n");
    CHECK(t.home == 0, "home=none hides every section");
    ui_defaults(&t);
    ui_settings_parse(&t, "home=recent, new,gaugesx,pinnedcontinue\n");
    CHECK(t.home == (HOME_RECENT | HOME_NEW), "home list: only whole names count (%d)", t.home);
    s.home = 0;
    ui_settings_format(&s, buf, sizeof buf);
    ui_defaults(&t);
    ui_settings_parse(&t, buf);
    CHECK(t.home == 0 && strstr(buf, "home=none"), "empty Home round trip: %s", buf);

    // recent, favourites, saved games
    static char names[8][48] = { "chess", "sudoku", "nope", "weather" };
    ui_set_recent(&ui, names, 4);
    CHECK(ui.nrecent == 3, "unknown recent names are skipped (%d)", ui.nrecent);
    static char favs[2][48] = { "chess", "calc" };
    ui_set_favs(&ui, favs, 2);
    char out[MAX_APPS][48];
    int nf = ui_fav_names(&ui, out, MAX_APPS);
    CHECK(nf == 2, "two favourites (%d)", nf);
    int fc = ui_find_cat(&ui, "Favorites");
    CHECK(fc > 0, "Favorites view exists");
    ui_set_cat(&ui, fc);
    CHECK(ui.nview == 2, "Favorites view has 2 apps (%d)", ui.nview);

    // press and hold: the app menu; Pin to Home pins, Unpin unpins
    int isd = ui_find_app(&ui, "sudoku");
    CHECK(menu_do(&ui, &c, isd, MENU_PIN) == UI_REDRAW && ui.apps[isd].fav && ui.dirty_favs && !ui.menu, "menu: Pin to Home");
    CHECK(strstr(ui.toast, "Pinned") != NULL || !ui.toast[0], "pin toast");
    CHECK(menu_do(&ui, &c, isd, MENU_PIN) == UI_REDRAW && !ui.apps[isd].fav, "menu: Unpin");
    ui.dirty_favs = 0;
    // pins keep their order: favorites.txt order, new pins last
    {
        static char order[3][48] = { "sudoku", "chess", "calc" };
        ui_set_favs(&ui, order, 3);
        menu_do(&ui, &c, ui_find_app(&ui, "weather"), MENU_PIN);
        char po[8][48];
        int np = ui_fav_names(&ui, po, 8);
        CHECK(np == 4 && !strcmp(po[0], "sudoku") && !strcmp(po[1], "chess") && !strcmp(po[2], "calc") && !strcmp(po[3], "weather"),
              "pin order kept, new pin last (%s %s %s %s)", po[0], po[1], po[2], po[3]);
        ui_set_cat(&ui, ui_find_cat(&ui, "Favorites"));
        CHECK(ui.nview == 4 && ui.view[0] == ui_find_app(&ui, "sudoku") && ui.view[3] == ui_find_app(&ui, "weather"), "Favorites view in pin order");
        menu_do(&ui, &c, ui_find_app(&ui, "chess"), MENU_PIN); // unpin, pin again: now last
        menu_do(&ui, &c, ui_find_app(&ui, "chess"), MENU_PIN);
        np = ui_fav_names(&ui, po, 8);
        CHECK(np == 4 && !strcmp(po[3], "chess"), "re-pinned goes last (%s)", po[3]);
        ui_set_favs(&ui, favs, 2);
    }
    Hit notapp = { 0, 0, 1, 1, HIT_EXIT, 0 };
    CHECK(ui_longpress(&ui, &notapp) == UI_IGNORED, "long press on a button is ignored");
    CHECK(ui_longpress(&ui, NULL) == UI_IGNORED, "long press on nothing is ignored");

    // the app menu: Open launches, a tap above it or a swipe only closes it, its screen is inert
    {
        int ich = ui_find_app(&ui, "chess");
        ui.mode = MODE_APPS;
        ui_set_cat(&ui, 0);
        ui.page = 2;
        Hit lp = { 0, 0, 1, 1, HIT_APP, ich };
        ui_longpress(&ui, &lp);
        ui_render(&ui, &c);
        int other = 0, nmenu = 0;
        for (int i = 0; i < ui.nhits; i++) { other += ui.hits[i].kind != HIT_MENU; nmenu += ui.hits[i].kind == HIT_MENU; }
        CHECK(!other && nmenu == 6, "menu: only its own 6 targets (%d menu, %d other)", nmenu, other);
        check_hits(&ui, &c, "app menu");
        const Hit *op = find_hit(&ui, HIT_MENU, MENU_OPEN);
        CHECK(op && ui_apply(&ui, op) == UI_LAUNCH && ui_launch_index(&ui, op) == ich, "menu: Open launches chess");
        const Hit *above = ui_hit(&ui, c.w / 2, 300);
        CHECK(above && above->kind == HIT_MENU && above->arg == MENU_CLOSE, "menu: the screen above closes it");
        CHECK(above && ui_apply(&ui, above) == UI_REDRAW && !ui.menu && ui.page == 2, "menu: closed, page kept");
        ui_longpress(&ui, &lp);
        CHECK(ui_apply(&ui, &(Hit){ 0, 0, 0, 0, HIT_NEXT, 0 }) == UI_REDRAW && !ui.menu && ui.page == 2, "menu: a swipe only closes it");
        ui_longpress(&ui, &lp);
        ui_set_mode(&ui, MODE_HOME);
        CHECK(!ui.menu, "menu: changing screens closes it");
        // every screen and theme with a menu up (a long description, an app with none)
        for (int th = 0; th < NTHEMES; th++)
            for (int m = MODE_HOME; m <= MODE_NAME; m++) {
                ui.set.theme = th;
                ui_set_mode(&ui, m);
                Hit lq = { 0, 0, 1, 1, HIT_APP, (th * 37 + m * 101) % ui.napps };
                ui_longpress(&ui, &lq);
                if (th == 1) ui.apps[lq.arg].desc[0] = 0;
                ui_render(&ui, &c);
                char what[64];
                snprintf(what, sizeof what, "menu %s mode %d", ui_theme_name(th), m);
                check_hits(&ui, &c, what);
                ui.menu = 0;
            }
        ui.set.theme = THEME_CLAUDE;
        ui_set_mode(&ui, MODE_HOME);
    }

    // Hide: out of All, the tabs, search, Recent, Home and today's picks; listed in Hidden; Unhide brings it back
    {
        int iw = ui_find_app(&ui, "weather"), ich = ui_find_app(&ui, "chess");
        ui.apps[ich].fav = 3; // pinned: hiding unpins it
        ui.mode = MODE_APPS;
        ui_set_cat(&ui, 0);
        ui.dirty_favs = ui.dirty_hidden = 0;
        CHECK(menu_do(&ui, &c, iw, MENU_HIDE) == UI_REDRAW && ui.apps[iw].hidden && ui.dirty_hidden, "menu: Hide");
        CHECK(menu_do(&ui, &c, ich, MENU_HIDE) == UI_REDRAW && ui.apps[ich].hidden && !ui.apps[ich].fav && ui.dirty_favs, "Hide unpins");
        int inall = 0;
        for (int i = 0; i < ui.nview; i++) inall += ui.view[i] == iw || ui.view[i] == ich;
        CHECK(!inall && ui.nview == ui.napps - 2, "hidden apps leave All (%d of %d)", ui.nview, ui.napps);
        ui_set_cat(&ui, ui_find_cat(&ui, ui.apps[iw].cat));
        inall = 0;
        for (int i = 0; i < ui.nview; i++) inall += ui.view[i] == iw;
        CHECK(!inall, "and their category tab");
        ui_set_cat(&ui, ui_find_cat(&ui, "Recent"));
        inall = 0;
        for (int i = 0; i < ui.nview; i++) inall += ui.view[i] == iw || ui.view[i] == ich;
        CHECK(!inall && ui.nview > 0, "and Recent (%d left)", ui.nview);
        snprintf(ui.query, sizeof ui.query, "weather");
        ui_search(&ui);
        inall = 0;
        for (int i = 0; i < ui.nview; i++) inall += ui.view[i] == iw;
        CHECK(!inall, "search skips a hidden app");
        ui.query[0] = 0;
        ui_set_mode(&ui, MODE_HOME);
        ui.set.home = HOME_ALL;
        ui_render(&ui, &c);
        CHECK(!find_hit(&ui, HIT_APP, iw) && !find_hit(&ui, HIT_APP, ich), "Home shows neither");
        for (int d = 0; d < 300; d++) {
            ui_pick_tries(&ui, d);
            for (int k = 0; k < ui.ntries; k++) inall += ui.tries[k] == iw || ui.tries[k] == ich;
        }
        CHECK(!inall, "never in Try something new");
        char hn[8][48];
        int nh = ui_hidden_names(&ui, hn, 8);
        CHECK(nh == 2, "two hidden names (%d)", nh);
        // hidden.txt round trip, unknown names skipped
        snprintf(hn[nh++], 48, "no-such-app");
        ui_set_hidden(&ui, hn, nh);
        char hb[8][48];
        CHECK(ui_hidden_names(&ui, hb, 8) == 2 && ui.apps[iw].hidden && ui.apps[ich].hidden, "hidden.txt read back");
        // Settings lists them; the button opens the Hidden view; Back from there returns to Settings
        ui_set_mode(&ui, MODE_SETTINGS);
        ui_render(&ui, &c);
        int hv = ui_find_cat(&ui, "Hidden");
        const Hit *sh = find_hit(&ui, HIT_CAT, hv);
        CHECK(hv > 0 && sh && ui_apply(&ui, sh) == UI_REDRAW && ui.mode == MODE_APPS && ui.nview == 2, "Settings: Show 2 hidden");
        ui_render(&ui, &c);
        CHECK(find_hit(&ui, HIT_APP, iw) != NULL, "Hidden view lists weather");
        CHECK(menu_do(&ui, &c, iw, MENU_HIDE) == UI_REDRAW && !ui.apps[iw].hidden && ui.nview == 1, "Unhide from the Hidden view");
        CHECK(menu_do(&ui, &c, ich, MENU_HIDE) == UI_REDRAW && !ui.apps[ich].hidden && ui.nview == 0, "Unhide the last one");
        ui_render(&ui, &c);
        const Hit *bk = find_hit(&ui, HIT_BACK, -999);
        CHECK(bk && ui_apply(&ui, bk) == UI_REDRAW && ui.mode == MODE_SETTINGS, "Back from Hidden: Settings");
        ui_set_cat(&ui, 0);
        CHECK(ui.nview == ui.napps, "all apps back in All (%d)", ui.nview);
        ui_set_favs(&ui, favs, 2);
        ui.dirty_favs = ui.dirty_hidden = 0;
        ui_set_mode(&ui, MODE_HOME);
    }

    // search: typos and several words
    {
        const char *typo[][2] = { { "sudoko", "sudoku" }, { "chsss", NULL }, { "wether", "weather" }, { "minesweper", "minesweeper" },
                                  { "battelship", "battleship" }, { "solitiare", NULL } };
        for (int t = 0; t < 6; t++) {
            snprintf(ui.query, sizeof ui.query, "%s", typo[t][0]);
            ui_search(&ui);
            if (typo[t][1]) {
                int at = -1, want = ui_find_app(&ui, typo[t][1]);
                for (int i = 0; i < ui.nview && i < 5; i++) if (ui.view[i] == want) at = i;
                CHECK(want < 0 || at >= 0, "typo '%s' finds %s in the top 5", typo[t][0], typo[t][1]);
            }
        }
        snprintf(ui.query, sizeof ui.query, "%s", "zzqx");
        ui_search(&ui);
        CHECK(ui.nview == 0, "nonsense finds nothing (%d)", ui.nview);
        snprintf(ui.query, sizeof ui.query, "%s", "sudoku");
        ui_search(&ui);
        int exact = ui.nview ? ui.view[0] : -1;
        CHECK(exact >= 0 && !strcasecmp(ui.apps[exact].label, "Sudoku"), "exact name comes first");
        snprintf(ui.query, sizeof ui.query, "%s", "card patience");
        ui_search(&ui);
        int both = 1;
        for (int i = 0; i < ui.nview; i++) {
            const App *ap = &ui.apps[ui.view[i]];
            int c1 = strcasestr(ap->label, "card") || strcasestr(ap->desc, "card") || strcasestr(ap->name, "card") || strcasestr(ap->cat, "card");
            int c2 = strcasestr(ap->label, "patience") || strcasestr(ap->desc, "patience") || strcasestr(ap->name, "patience") || strcasestr(ap->cat, "patience");
            both &= c1 && c2;
        }
        CHECK(ui.nview > 0 && both, "two words: every result has both (%d results)", ui.nview);
        ui.query[0] = 0;
    }

    // search ranking: initials, tie-breaks by use, spaces at the ends, word starts before inside words
    {
        const char *ini[][2] = { { "gol", "life" }, { "toh", "hanoi" }, { "potd", "potd" }, { "TOH", "hanoi" } };
        for (int t = 0; t < 4; t++) {
            snprintf(ui.query, sizeof ui.query, "%s", ini[t][0]);
            ui_search(&ui);
            int want = ui_find_app(&ui, ini[t][1]), at = -1;
            for (int i = 0; i < ui.nview && i < 5; i++) if (ui.view[i] == want) at = i;
            // only labels with a word that starts with the letters ("Mini Golf" for gol) come before the initials
            int ok = at >= 0;
            for (int i = 0; i < at; i++) {
                const char *lb = ui.apps[ui.view[i]].label, *f = strcasestr(lb, ini[t][0]);
                ok &= f && (f == lb || f[-1] == ' ' || f[-1] == '-');
            }
            CHECK(want >= 0 && ok, "initials '%s' find %s in the top 5 after label word starts only (at %d)", ini[t][0], ini[t][1], at);
        }
        // among equally good matches the app opened most comes first; with no uses, A to Z
        snprintf(ui.query, sizeof ui.query, "chess");
        ui_search(&ui);
        int ich2 = ui_find_app(&ui, "chess"), icd = ui_find_app(&ui, "chessdaily"), icc = ui_find_app(&ui, "chessclock");
        CHECK(ui.nview > 2 && ui.view[0] == ich2 && ui.view[1] == icc, "chess: Chess, then Chess Clock (A to Z)");
        ui.apps[icd].uses = 9;
        ui_search(&ui);
        CHECK(ui.nview > 2 && ui.view[0] == icd, "chess: the most used of the label matches first (%s)", ui.apps[ui.view[0]].name);
        int before = -1, after = -1;
        for (int i = 0; i < ui.nview; i++) { if (ui.view[i] == ich2) before = i; if (!strcasestr(ui.apps[ui.view[i]].label, "chess") && after < 0) after = i; }
        CHECK(before >= 0 && (after < 0 || before < after), "uses never lift a weaker match above a label match");
        ui.apps[icd].uses = 0;
        // spaces at the ends don't change the results
        snprintf(ui.query, sizeof ui.query, "sudoku");
        ui_search(&ui);
        int n1 = ui.nview, first1 = ui.nview ? ui.view[0] : -1;
        snprintf(ui.query, sizeof ui.query, "sudoku ");
        ui_search(&ui);
        CHECK(n1 > 0 && ui.nview == n1 && ui.view[0] == first1, "trailing space: same %d results (%d)", n1, ui.nview);
        snprintf(ui.query, sizeof ui.query, " ");
        ui_search(&ui);
        CHECK(ui.nview == 0, "a lone space finds nothing");
        // every result of a one-word query: label matches first, then word starts, then the rest
        snprintf(ui.query, sizeof ui.query, "time");
        ui_search(&ui);
        int last = -1, sorted = 1;
        for (int i = 0; i < ui.nview; i++) {
            const App *ap = &ui.apps[ui.view[i]];
            int r = strcasestr(ap->label, "time") ? 0 : 1;
            if (r < last) sorted = 0;
            last = r;
        }
        CHECK(ui.nview > 5 && sorted, "time: every label match before description matches (%d results)", ui.nview);
        // "chess clock": both words start label words: Chess Clock before apps that only mention them
        snprintf(ui.query, sizeof ui.query, "clock chess");
        ui_search(&ui);
        CHECK(ui.nview && ui.view[0] == icc, "clock chess: Chess Clock first (%s)", ui.nview ? ui.apps[ui.view[0]].name : "-");
        ui.query[0] = 0;
    }

    // search ranking
    snprintf(ui.query, sizeof ui.query, "chess");
    ui_search(&ui);
    CHECK(ui.nview > 3, "chess matches several apps (%d)", ui.nview);
    CHECK(ui.nview && !strncasecmp(ui.apps[ui.view[0]].label, "chess", 5), "best match first: %s", ui.nview ? ui.apps[ui.view[0]].label : "-");
    snprintf(ui.query, sizeof ui.query, "zzzzqqq");
    ui_search(&ui);
    CHECK(ui.nview == 0, "nonsense matches nothing");

    // search mode: type with the on-screen keyboard
    ui.st.batt = 55; ui.st.charging = 0; ui.st.mem_total_mb = 512; ui.st.mem_avail_mb = 200;
    ui.st.disk_total_mb = 7000; ui.st.disk_free_mb = 3000; ui.st.temp_c = 40; ui.st.cpu_pct = 20;
    ui.st.wifi = 1; ui.st.wifi_q = 80; ui.st.light = 5; ui.st.light_max = 100; ui.st.have_time = 1;
    ui.st.now.tm_hour = 9; ui.st.now.tm_min = 5; ui.st.now.tm_mday = 29; ui.st.now.tm_mon = 11; ui.st.now.tm_wday = 2;
    ui_set_mode(&ui, MODE_SEARCH);
    ui_render(&ui, &c);
    const char *word = "sudo";
    for (const char *p = word; *p; p++) {
        const Hit *k = find_hit(&ui, HIT_KEY, *p);
        CHECK(k != NULL, "key %c on the keyboard", *p);
        if (k) CHECK(ui_apply(&ui, k) == UI_KEY, "key %c types", *p);
        ui_render(&ui, &c);
    }
    CHECK(!strcmp(ui.query, "sudo"), "typed query: %s", ui.query);
    CHECK(ui.nview > 0, "sudo matches (%d)", ui.nview);
    const Hit *bk = find_hit(&ui, HIT_KEY, KEY_BKSP);
    CHECK(bk && ui_apply(&ui, bk) == UI_KEY && !strcmp(ui.query, "sud"), "backspace");
    ui_render(&ui, &c);
    const Hit *sp = find_hit(&ui, HIT_KEY, KEY_SPACE); // look hits up after the render that made them
    CHECK(sp && ui_apply(&ui, sp) == UI_KEY, "space");
    ui_render(&ui, &c);
    sp = find_hit(&ui, HIT_KEY, KEY_SPACE);
    CHECK(sp && ui_apply(&ui, sp) == UI_IGNORED, "no double space");
    ui_render(&ui, &c);
    const Hit *cl = find_hit(&ui, HIT_KEY, KEY_CLEAR);
    CHECK(cl && ui_apply(&ui, cl) == UI_KEY && !ui.query[0], "clear");
    snprintf(ui.query, sizeof ui.query, "a");
    ui_search(&ui);
    ui_render(&ui, &c);
    const Hit *more = find_hit(&ui, HIT_NEXT, -999);
    CHECK(more != NULL, "search has More for many results");
    for (int i = 0; more && i < 500; i++) { ui_apply(&ui, more); ui_render(&ui, &c); more = find_hit(&ui, HIT_NEXT, -999); }
    CHECK(ui.page * 1 < ui.nview, "search page stays in range (page %d, %d results)", ui.page, ui.nview);
    int y0, y1;
    ui_search_rect(&ui, &c, &y0, &y1);
    CHECK(y0 > 0 && y1 > y0 && y1 < c.h, "search redraw rect %d..%d", y0, y1);

    // settings screen: every option button applies
    ui_set_mode(&ui, MODE_SETTINGS);
    ui_render(&ui, &c);
    int nopt = 0;
    for (int i = 0; i < ui.nhits; i++) if (ui.hits[i].kind == HIT_OPT) nopt++;
    CHECK(nopt == 6 + NLAYOUTS + 2 + 3 + 2 + 2 + 4 + 7 + 2, "settings buttons: %d", nopt);
    const Hit *night = find_hit(&ui, HIT_OPT, 0 * 16 + THEME_NIGHT);
    CHECK(night && ui_apply(&ui, night) == UI_REDRAW && ui.set.theme == THEME_NIGHT && ui.dirty_settings, "theme -> Night");
    CHECK(night && ui_apply(&ui, night) == UI_IGNORED, "same theme again is ignored");
    ui.dirty_settings = 0;
    const Hit *idle = find_hit(&ui, HIT_OPT, 6 * 16 + 3);
    CHECK(idle && ui_apply(&ui, idle) == UI_REDRAW && ui.set.idle_min == 60, "idle -> 1 hour");
    const Hit *hg = find_hit(&ui, HIT_OPT, 7 * 16 + 0);
    CHECK(hg && ui_apply(&ui, hg) == UI_REDRAW && !(ui.set.home & HOME_GAUGES), "Home gauges off");
    ui_render(&ui, &c);
    hg = find_hit(&ui, HIT_OPT, 7 * 16 + 0);
    CHECK(hg && ui_apply(&ui, hg) == UI_REDRAW && (ui.set.home & HOME_GAUGES), "Home gauges back on");
    ui.set.theme = THEME_CLAUDE;

    // Auto theme: Night from 8 PM to 7 AM, the chosen theme otherwise
    {
        const Hit *au = find_hit(&ui, HIT_OPT, 0 * 16 + NTHEMES);
        CHECK(au && ui_apply(&ui, au) == UI_REDRAW && ui.set.night_auto && ui.set.theme != THEME_NIGHT, "theme -> Auto");
        struct tm keep = ui.st.now;
        int have = ui.st.have_time;
        ui.st.have_time = 1;
        ui.st.now.tm_hour = 21;
        CHECK(ui_theme_now(&ui) == THEME_NIGHT, "Auto at 9 PM: Night");
        ui.st.now.tm_hour = 6;
        CHECK(ui_theme_now(&ui) == THEME_NIGHT, "Auto at 6 AM: Night");
        ui.st.now.tm_hour = 7;
        CHECK(ui_theme_now(&ui) == ui.set.theme, "Auto at 7 AM: day theme");
        ui.st.have_time = 0;
        CHECK(ui_theme_now(&ui) == ui.set.theme, "Auto without a clock: day theme");
        ui.st.now.tm_hour = 22; ui.st.have_time = 1;
        ui_render(&ui, &c);
        ui_render(&ui, &c);
        const Hit *oc = find_hit(&ui, HIT_OPT, 0 * 16 + THEME_OCEAN);
        CHECK(oc && ui_apply(&ui, oc) == UI_REDRAW && !ui.set.night_auto && ui_theme_now(&ui) == THEME_OCEAN, "a theme turns Auto off");
        ui.st.now = keep; ui.st.have_time = have;
        ui.set.theme = THEME_CLAUDE;
        ui_render(&ui, &c);
    }

    // usage counts and "Most used first"
    ui_set_uses(&ui, "sudoku 7\nchess 3\nnope 9\nweather 0\n  chess 4\ngarbage\n");
    int isu = ui_find_app(&ui, "sudoku"), ich = ui_find_app(&ui, "chess");
    CHECK(isu >= 0 && ui.apps[isu].uses == 7 && ich >= 0 && ui.apps[ich].uses == 4, "usage.txt parsed (last line wins)");
    char ubuf[MAX_APPS * 56];
    ui_uses_format(&ui, ubuf, sizeof ubuf);
    CHECK(strstr(ubuf, "sudoku 7\n") && strstr(ubuf, "chess 4\n") && !strstr(ubuf, "weather") && !strstr(ubuf, "nope"), "usage saved: %s", ubuf);
    char tiny[12];
    ui_uses_format(&ui, tiny, sizeof tiny);
    CHECK(strlen(tiny) < sizeof tiny, "usage format never overflows");
    const Hit *su = find_hit(&ui, HIT_OPT, OPT_SORT_TEST * 16 + 1);
    CHECK(su && ui_apply(&ui, su) == UI_REDRAW && ui.set.sort == SORT_USED, "sort -> most used");
    ui_set_mode(&ui, MODE_APPS);
    ui_set_cat(&ui, 0);
    CHECK(ui.nview > 2 && ui.view[0] == isu && ui.view[1] == ich, "All: most used first");
    int ordered = 1;
    for (int i = 3; i < ui.nview; i++) if (ui.apps[ui.view[i]].uses == 0 && ui.apps[ui.view[i - 1]].uses == 0 &&
        strcasecmp(ui.apps[ui.view[i - 1]].label, ui.apps[ui.view[i]].label) > 0) ordered = 0;
    CHECK(ordered, "then A-Z");
    int gc = ui_find_cat(&ui, "Games");
    ui_set_cat(&ui, gc);
    CHECK(gc > 0 && ui.view[0] == isu, "category tabs too");
    ui.set.sort = SORT_AZ;
    ui_set_cat(&ui, 0);
    CHECK(ui.view[0] != isu || strcasecmp(ui.apps[isu].label, "B") < 0, "A-Z again");
    ui_set_uses(&ui, "");
    ui_set_mode(&ui, MODE_SETTINGS);
    ui_render(&ui, &c);

    // "Try something new": never-opened apps, the same set all day, another set the next day
    {
        ui_set_mode(&ui, MODE_HOME);
        ui_pick_tries(&ui, 1000);
        int a1[5], n1 = ui.ntries;
        memcpy(a1, ui.tries, sizeof a1);
        CHECK(n1 == 5, "five picks (%d)", n1);
        int dup = 0, bad = 0;
        for (int i = 0; i < n1; i++) {
            const App *ap = &ui.apps[a1[i]];
            bad += ap->uses || ap->fav || ap->saved;
            for (int k = 0; k < ui.nrecent; k++) bad += ui.recent[k] == a1[i];
            for (int j = 0; j < i; j++) dup += a1[i] == a1[j];
        }
        CHECK(!dup && !bad, "picks are distinct and never opened");
        ui_pick_tries(&ui, 1000);
        CHECK(!memcmp(a1, ui.tries, sizeof a1), "same day, same picks");
        ui_pick_tries(&ui, 1001);
        CHECK(memcmp(a1, ui.tries, sizeof a1) != 0, "next day, other picks");
        ui.set.try_today = 1; ui.set.home = HOME_ALL;
        ui_render(&ui, &c);
        int shown = 0;
        for (int i = 0; i < ui.nhits; i++) for (int k = 0; k < ui.ntries; k++) shown += ui.hits[i].kind == HIT_APP && ui.hits[i].arg == ui.tries[k];
        CHECK(shown >= 1 || ui.nrecent > 0, "Home shows today's picks when there is room (%d)", shown);
        ui.set.home = 0;
        ui_render(&ui, &c);
        shown = 0;
        for (int i = 0; i < ui.nhits; i++) for (int k = 0; k < ui.ntries; k++) shown += ui.hits[i].kind == HIT_APP && ui.hits[i].arg == ui.tries[k];
        CHECK(shown == ui.ntries, "with other sections hidden, all picks show (%d)", shown);
        ui.set.try_today = 0;
        ui_render(&ui, &c);
        shown = 0;
        for (int i = 0; i < ui.nhits; i++) for (int k = 0; k < ui.ntries; k++) shown += ui.hits[i].kind == HIT_APP && ui.hits[i].arg == ui.tries[k];
        CHECK(shown == 0, "Try turned off");
        ui.set.try_today = 1; ui.set.home = HOME_ALL;
        ui_set_mode(&ui, MODE_SETTINGS);
        ui_render(&ui, &c);
        const Hit *tb = find_hit(&ui, HIT_OPT, 7 * 16 + NHOMESECS);
        CHECK(tb && ui_apply(&ui, tb) == UI_REDRAW && !ui.set.try_today, "Settings: Try button turns it off");
        ui.set.try_today = 1;
        ui_render(&ui, &c);
    }

    // Home sections follow the setting; low battery banner never breaks the layout
    ui_set_mode(&ui, MODE_HOME);
    for (int m = 0; m <= HOME_ALL; m++) {
        ui.set.home = m;
        ui.st.batt = m & 1 ? 9 : 80; ui.st.charging = 0;
        ui_render(&ui, &c);
        int mon = 0, light = 0, bad = 0;
        for (int i = 0; i < ui.nhits; i++) {
            const Hit *h = &ui.hits[i];
            mon += h->kind == HIT_MONITOR; light += h->kind == HIT_LIGHT;
            bad += h->y < 0 || h->y + h->h > c.h + 2;
        }
        CHECK(!!mon == !!(m & HOME_GAUGES), "home=%d: gauges %s", m, mon ? "shown" : "hidden");
        CHECK(!light || (m & HOME_LIGHT), "home=%d: light only when asked", m);
        CHECK(!bad, "home=%d: every button on screen", m);
    }
    ui.set.home = HOME_ALL; ui.st.batt = 80;

    // Home: light buttons, gauges
    ui_set_mode(&ui, MODE_HOME);
    ui_render(&ui, &c);
    const Hit *up = find_hit(&ui, HIT_LIGHT, 1), *dn = find_hit(&ui, HIT_LIGHT, -1);
    CHECK(up && dn, "light buttons on Home");
    if (up) { CHECK(ui_apply(&ui, up) == UI_REDRAW && ui.st.light == 15 && ui.light_req == 16, "light up one step (%d)", ui.st.light); }
    for (int i = 0; dn && i < 20; i++) ui_apply(&ui, dn);
    CHECK(ui.st.light == 0, "light down to off (%d)", ui.st.light);
    ui_render(&ui, &c);
    const Hit *l75 = find_hit(&ui, HIT_LIGHTSET, 75), *l0 = find_hit(&ui, HIT_LIGHTSET, 0);
    CHECK(l75 && l0 && find_hit(&ui, HIT_LIGHTSET, 100), "light bar: tap zones");
    if (l75) { CHECK(ui_apply(&ui, l75) == UI_REDRAW && ui.st.light == 75 && ui.light_req == 76, "tap 3/4 along: 75%% (%d)", ui.st.light); }
    if (l0) { CHECK(ui_apply(&ui, l0) == UI_REDRAW && ui.st.light == 0, "tap the left end: off"); }
    if (l0) { CHECK(ui_apply(&ui, l0) == UI_IGNORED, "already off"); }
    ui.light_req = 0;
    CHECK(dn && ui_apply(&ui, dn) == UI_IGNORED, "no lower than off");
    CHECK(find_hit(&ui, HIT_MONITOR, -999) != NULL, "gauges are tappable");
    CHECK(find_hit(&ui, HIT_APP, ui_find_app(&ui, "chess")) != NULL, "pinned chess is on Home");
    ui.st.light = -1;
    ui_render(&ui, &c);
    CHECK(find_hit(&ui, HIT_LIGHT, -999) == NULL, "no light row without a front light");

    // tabs and paging in every layout
    for (int l = 0; l < NLAYOUTS; l++) {
        ui.set.layout = l;
        ui.mode = MODE_APPS;
        ui_set_cat(&ui, 0);
        ui_render(&ui, &c);
        int tiles = 0;
        for (int i = 0; i < ui.nhits; i++) tiles += ui.hits[i].kind == HIT_APP;
        CHECK(tiles == ui_per_page(&ui), "layout %s: %d tiles on a page (want %d)", ui_layout_name(l), tiles, ui_per_page(&ui));
        const Hit *nx = find_hit(&ui, HIT_NEXT, -999);
        int pages = ui_pages(&ui), steps = 0;
        while (nx && ui_apply(&ui, nx) == UI_REDRAW) { ui_render(&ui, &c); nx = find_hit(&ui, HIT_NEXT, -999); steps++; }
        CHECK(steps == pages - 1 && ui.page == pages - 1, "layout %s: Next walks all %d pages (%d steps)", ui_layout_name(l), pages, steps);
        const Hit *ix = find_hit(&ui, HIT_INDEX, -999);
        CHECK(ix && ui_apply(&ui, ix) == UI_REDRAW && ui.index_mode, "A-Z opens");
        ui_render(&ui, &c);
        const Hit *L = find_hit(&ui, HIT_LETTER, -999);
        CHECK(L && ui_apply(&ui, L) == UI_REDRAW && !ui.index_mode && ui.page == 0, "letter A jumps to page 1");
    }
    // Compact layout: 30 apps a page, saved and read back, every tile a big enough touch target
    {
        Settings sc, rc;
        ui_defaults(&sc);
        sc.layout = LAYOUT_COMPACT;
        char tx[512];
        ui_settings_format(&sc, tx, sizeof tx);
        ui_defaults(&rc);
        ui_settings_parse(&rc, tx);
        CHECK(rc.layout == LAYOUT_COMPACT && strstr(tx, "layout=Compact"), "Compact survives a save and load: %s", tx);
        ui.set.layout = LAYOUT_COMPACT;
        ui.mode = MODE_APPS;
        ui_set_cat(&ui, 0);
        ui_render(&ui, &c);
        int tiles = 0, small = 0, wide = 0;
        for (int i = 0; i < ui.nhits; i++)
            if (ui.hits[i].kind == HIT_APP) { tiles++; small += ui.hits[i].h < 80; wide += ui.hits[i].w < 250; }
        CHECK(tiles == 30 && ui_per_page(&ui) == 30, "Compact: 30 tiles (%d)", tiles);
        CHECK(!small && !wide, "Compact tiles are at least 80 px tall and 250 px wide (%d short, %d narrow)", small, wide);
        CHECK(ui_pages(&ui) == (ui.napps + 29) / 30, "Compact: %d pages for %d apps", ui_pages(&ui), ui.napps);
        ui_set_mode(&ui, MODE_SETTINGS);
        ui_render(&ui, &c);
        const Hit *cards = find_hit(&ui, HIT_OPT, 1 * 16 + LAYOUT_CARDS);
        CHECK(cards && ui_apply(&ui, cards) == UI_REDRAW && ui.set.layout == LAYOUT_CARDS, "Settings: back to Cards");
        ui_render(&ui, &c);
        const Hit *cm = find_hit(&ui, HIT_OPT, 1 * 16 + LAYOUT_COMPACT);
        CHECK(cm && ui_apply(&ui, cm) == UI_REDRAW && ui.set.layout == LAYOUT_COMPACT, "Settings: Compact button");
        ui.dirty_settings = 0;
    }
    // Large text: saved and read back, fewer and bigger tiles in every layout, 4 apps a Home row
    {
        Settings sl, rl;
        ui_defaults(&sl);
        CHECK(!sl.large, "Normal text by default");
        ui_defaults(&rl);
        ui_settings_parse(&rl, "theme=Ocean\nlayout=Grid\n"); // a home.conf from before Text size
        CHECK(!rl.large, "an older home.conf: Normal text");
        sl.large = 1;
        char tx[512];
        ui_settings_format(&sl, tx, sizeof tx);
        ui_defaults(&rl);
        ui_settings_parse(&rl, tx);
        CHECK(rl.large == 1 && strstr(tx, "text=large"), "Large survives a save and load: %s", tx);
        ui_settings_parse(&rl, "text=normal\n");
        CHECK(!rl.large, "text=normal");
        ui_settings_parse(&rl, "text=LARGE\n");
        CHECK(rl.large, "text=LARGE (any case)");
        for (int l = 0; l < NLAYOUTS; l++) {
            int hn = 0, hl = 0, pn, pl;
            ui.set.layout = l;
            ui.set.large = 0;
            ui.mode = MODE_APPS;
            ui_set_cat(&ui, 0);
            pn = ui_per_page(&ui);
            ui_render(&ui, &c);
            for (int i = 0; i < ui.nhits; i++) if (ui.hits[i].kind == HIT_APP) hn = ui.hits[i].h;
            ui.set.large = 1;
            pl = ui_per_page(&ui);
            ui_render(&ui, &c);
            int tiles = 0;
            for (int i = 0; i < ui.nhits; i++) if (ui.hits[i].kind == HIT_APP) { tiles++; hl = ui.hits[i].h; }
            CHECK(pl < pn && tiles == pl && hl > hn, "Large %s: %d tiles a page (normal %d), %d px tall (normal %d)", ui_layout_name(l), tiles, pn, hl, hn);
            const Hit *nx = find_hit(&ui, HIT_NEXT, -999);
            int steps = 0;
            while (nx && ui_apply(&ui, nx) == UI_REDRAW) { ui_render(&ui, &c); nx = find_hit(&ui, HIT_NEXT, -999); steps++; }
            CHECK(steps == ui_pages(&ui) - 1, "Large %s: Next walks all %d pages", ui_layout_name(l), ui_pages(&ui));
        }
        ui.set.layout = LAYOUT_CARDS;
        ui_set_mode(&ui, MODE_HOME);
        ui.set.home = HOME_PINNED; ui.set.try_today = 1;
        static char many[8][48] = { "chess", "sudoku", "calc", "weather", "hanoi", "life" };
        ui_set_favs(&ui, many, 6);
        ui_render(&ui, &c);
        int row = 0;
        for (int i = 0; i < ui.nhits; i++) row += ui.hits[i].kind == HIT_APP && ui.apps[ui.hits[i].arg].fav;
        CHECK(row == 4 && find_hit(&ui, HIT_CAT, ui_find_cat(&ui, "Favorites")), "Large: 4 pins a row, See all (%d)", row);
        int tries = 0;
        for (int i = 0; i < ui.nhits; i++) for (int k = 0; k < ui.ntries; k++) tries += ui.hits[i].kind == HIT_APP && ui.hits[i].arg == ui.tries[k];
        CHECK(ui.ntries < 5 || tries == 4, "Large: 4 of today's 5 picks (%d)", tries);
        ui.set.large = 0;
        ui_render(&ui, &c);
        row = 0;
        for (int i = 0; i < ui.nhits; i++) row += ui.hits[i].kind == HIT_APP && ui.apps[ui.hits[i].arg].fav;
        CHECK(row == 5, "Normal: 5 pins a row (%d)", row);
        ui_set_favs(&ui, favs, 2);
        ui.set.home = HOME_ALL;
        // the Settings buttons
        ui_set_mode(&ui, MODE_SETTINGS);
        ui_render(&ui, &c);
        const Hit *lg = find_hit(&ui, HIT_OPT, 8 * 16 + 1);
        CHECK(lg && ui_apply(&ui, lg) == UI_REDRAW && ui.set.large && ui.dirty_settings, "Settings: Text size Large");
        ui_render(&ui, &c);
        check_hits(&ui, &c, "settings with Large text");
        const Hit *nm = find_hit(&ui, HIT_OPT, 8 * 16 + 0);
        CHECK(nm && ui_apply(&ui, nm) == UI_REDRAW && !ui.set.large, "Settings: Text size Normal");
        ui.dirty_settings = 0;
        ui_set_mode(&ui, MODE_HOME);
    }

    // the tab row reaches every real category
    ui.set.layout = LAYOUT_CARDS;
    ui_set_mode(&ui, MODE_HOME);
    ui_render(&ui, &c);
    for (int i = 0; i < ui.ncats; i++) {
        const char *cn = ui.cats[i];
        int pseudo = cn[0] == '@' || !strcmp(cn, "Favorites") || !strcmp(cn, "Recent") || !strcmp(cn, "Continue") || !strcmp(cn, "New") || !strcmp(cn, "Hidden");
        CHECK(pseudo == (find_hit(&ui, HIT_CAT, i) == NULL) || !strcmp(cn, "Recent") || !strcmp(cn, "Favorites") || cn[0] == '@', "tab for %s", cn);
    }
    const Hit *ex = find_hit(&ui, HIT_EXIT, -999);
    CHECK(ex && ui_apply(&ui, ex) == UI_EXIT, "power button exits");
    const Hit *se = find_hit(&ui, HIT_SEARCH, -999);
    CHECK(se && ui_apply(&ui, se) == UI_REDRAW && ui.mode == MODE_SEARCH, "search opens");

    // Groups: groups.txt round trip, names cleaned, unknown apps skipped, empty groups dropped
    {
        ui_set_mode(&ui, MODE_HOME);
        ui_set_groups(&ui, "Puzzles|sudoku,chess,nope\nempty|nope,also-nope\n  bad\x01  name!|weather\nno bar line\npuzzles|hanoi\n|chess\n"
                           "a very very long group name that goes on|life\n");
        CHECK(ui.ngroups == 3, "groups parsed: %d (Puzzles, bad name, long)", ui.ngroups);
        CHECK(!strcmp(ui.groups[0], "Puzzles") && !strcmp(ui.groups[1], "Bad name!") && strlen(ui.groups[2]) == GROUP_NAME - 1,
              "names cleaned: '%s' '%s' '%s'", ui.groups[0], ui.groups[1], ui.ngroups > 2 ? ui.groups[2] : "");
        int isd = ui_find_app(&ui, "sudoku"), ich = ui_find_app(&ui, "chess"), iha = ui_find_app(&ui, "hanoi"), iwe = ui_find_app(&ui, "weather");
        CHECK(ui.apps[isd].grp == 1 && ui.apps[ich].grp == 1 && ui.apps[iha].grp == 1 && ui.apps[iwe].grp == 2, "same name twice: one group (%u %u %u %u)",
              ui.apps[isd].grp, ui.apps[ich].grp, ui.apps[iha].grp, ui.apps[iwe].grp);
        CHECK(ui_find_cat(&ui, "@Puzzles") > 0 && ui_find_cat(&ui, "@Empty") < 0, "a view per group");
        static char gt[65536], gt2[65536];
        ui_groups_format(&ui, gt, sizeof gt);
        unsigned before[MAX_APPS];
        for (int i = 0; i < ui.napps; i++) before[i] = ui.apps[i].grp;
        ui_set_groups(&ui, gt);
        ui_groups_format(&ui, gt2, sizeof gt2);
        int same = !strcmp(gt, gt2);
        for (int i = 0; i < ui.napps; i++) same &= before[i] == ui.apps[i].grp;
        CHECK(same && strstr(gt, "Puzzles|"), "groups.txt round trip: %s", gt);
        char small[20];
        int sl = ui_groups_format(&ui, small, sizeof small);
        CHECK(sl < (int)sizeof small && (int)strlen(small) == sl && (!sl || small[sl - 1] == '\n'), "a full buffer keeps whole lines only (%d)", sl);
        { // at most 8 groups
            char many[2048] = "";
            for (int g = 0; g < 12; g++) { char l[64]; snprintf(l, sizeof l, "G%d|chess\n", g); strcat(many, l); }
            ui_set_groups(&ui, many);
            CHECK(ui.ngroups == MAX_GROUPS && ui.apps[ich].grp == 0xFF, "12 groups in the file: the first 8 (%d)", ui.ngroups);
        }
        ui_set_groups(&ui, "Puzzles|sudoku,chess,hanoi\nDaily|weather\n");

        // Home: a row per group, "See all" when it has more than 5
        ui.set.home = HOME_ALL & ~HOME_GAUGES & ~HOME_LIGHT;
        ui_render(&ui, &c);
        CHECK(find_hit(&ui, HIT_APP, iha) && find_hit(&ui, HIT_APP, iwe), "Home: group rows show their apps");
        ui_set_groups(&ui, "Puzzles|sudoku,chess,hanoi,life,mines,reversi,golf\nDaily|weather\n");
        ui_render(&ui, &c);
        const Hit *sa = find_hit(&ui, HIT_CAT, ui_find_cat(&ui, "@Puzzles"));
        CHECK(sa && ui_apply(&ui, sa) == UI_REDRAW && ui.mode == MODE_APPS, "Home: See all opens the group");
        int members = 0;
        for (int i = 0; i < ui.napps; i++) members += ui.apps[i].grp & 1;
        CHECK(ui.nview == members && members >= 6, "group view: its %d apps (%d)", members, ui.nview);
        ui_render(&ui, &c);
        check_hits(&ui, &c, "group view");
        const Hit *bk2 = find_hit(&ui, HIT_BACK, -999);
        CHECK(bk2 && ui_apply(&ui, bk2) == UI_REDRAW && ui.mode == MODE_HOME, "Back from a group: Home");
        ui.apps[iha].hidden = 1;
        CHECK(ui_group_count(&ui, 0) == members - 1, "hidden apps don't count in a group");
        ui.apps[iha].hidden = 0;

        // the app menu: Groups… opens the sheet; a tap adds or takes out; Done closes
        ui_set_mode(&ui, MODE_APPS);
        ui_set_cat(&ui, 0);
        ui.page = 1;
        ui.dirty_groups = 0;
        Hit lp = { 0, 0, 1, 1, HIT_APP, iwe };
        ui_longpress(&ui, &lp);
        ui_render(&ui, &c);
        const Hit *gb = find_hit(&ui, HIT_MENU, MENU_GROUPS);
        CHECK(gb && ui_apply(&ui, gb) == UI_REDRAW && ui.menu == iwe + 1 && ui.menu_groups, "menu: Groups… opens the sheet");
        ui_render(&ui, &c);
        check_hits(&ui, &c, "group sheet");
        const Hit *g0 = find_hit(&ui, HIT_GROUP, 0);
        CHECK(g0 && find_hit(&ui, HIT_GROUP, 1) && find_hit(&ui, HIT_GROUP, GROUP_NEW) && find_hit(&ui, HIT_MENU, MENU_CLOSE), "sheet: two groups, New, Done");
        CHECK(g0 && ui_apply(&ui, g0) == UI_REDRAW && (ui.apps[iwe].grp & 1) && ui.dirty_groups && ui.menu_groups, "sheet: weather joins Puzzles, sheet stays");
        ui_render(&ui, &c);
        g0 = find_hit(&ui, HIT_GROUP, 0);
        CHECK(g0 && ui_apply(&ui, g0) == UI_REDRAW && !(ui.apps[iwe].grp & 1), "sheet: and leaves it");
        ui_render(&ui, &c);
        const Hit *g1 = find_hit(&ui, HIT_GROUP, 1); // weather is Daily's only app: taking it out ends the group
        CHECK(g1 && ui_apply(&ui, g1) == UI_REDRAW && ui.ngroups == 1 && ui_find_cat(&ui, "@Daily") < 0 && ui.apps[iwe].grp == 0 && strstr(ui.toast, "gone"),
              "the last app out: Daily is gone (%d groups)", ui.ngroups);
        CHECK(ui.mode == MODE_APPS && ui.cat == 0 && ui.page == 1, "the view stays where it was (cat %d page %d)", ui.cat, ui.page);
        ui_render(&ui, &c);
        const Hit *done = find_hit(&ui, HIT_MENU, MENU_CLOSE);
        CHECK(done && ui_apply(&ui, done) == UI_REDRAW && !ui.menu && !ui.menu_groups, "Done closes the menu");

        // New group: name it on the keyboard, Make, back where it started with the app in the new group
        ui_longpress(&ui, &lp);
        ui_render(&ui, &c);
        ui_apply(&ui, find_hit(&ui, HIT_MENU, MENU_GROUPS));
        ui_render(&ui, &c);
        const Hit *ng = find_hit(&ui, HIT_GROUP, GROUP_NEW);
        CHECK(ng && ui_apply(&ui, ng) == UI_REDRAW && ui.mode == MODE_NAME && !ui.menu && ui.gname_app == iwe, "New group: the name screen");
        ui_render(&ui, &c);
        check_hits(&ui, &c, "name screen");
        const Hit *mk = find_hit(&ui, HIT_GROUP, GROUP_CREATE);
        CHECK(mk && ui_apply(&ui, mk) == UI_REDRAW && ui.mode == MODE_NAME && ui.ngroups == 1 && strstr(ui.toast, "name"), "Make with no name: asks for one");
        const char *typed = "my day";
        for (const char *p = typed; *p; p++) {
            ui_render(&ui, &c);
            const Hit *k = find_hit(&ui, HIT_KEY, *p);
            CHECK(k && ui_apply(&ui, k) == UI_KEY, "name key %c", *p);
        }
        CHECK(!strcmp(ui.gname, "my day") && !ui.query[0], "typed the name, not a search (%s)", ui.gname);
        ui_render(&ui, &c);
        mk = find_hit(&ui, HIT_GROUP, GROUP_CREATE);
        CHECK(mk && ui_apply(&ui, mk) == UI_REDRAW && ui.ngroups == 2 && !strcmp(ui.groups[1], "My day") && (ui.apps[iwe].grp & 2) && ui.dirty_groups,
              "Make: group 'My day' with weather (%d groups)", ui.ngroups);
        CHECK(ui.mode == MODE_APPS && ui.cat == 0 && ui.page == 1 && strstr(ui.toast, "My day"), "back on All page 2 (mode %d page %d): %s", ui.mode, ui.page, ui.toast);
        // the same name again (any case): the app joins that group
        int ihn = ui_find_app(&ui, "hanoi");
        Hit lh = { 0, 0, 1, 1, HIT_APP, ihn };
        ui_longpress(&ui, &lh);
        ui_render(&ui, &c);
        ui_apply(&ui, find_hit(&ui, HIT_MENU, MENU_GROUPS));
        ui_render(&ui, &c);
        ui_apply(&ui, find_hit(&ui, HIT_GROUP, GROUP_NEW));
        snprintf(ui.gname, sizeof ui.gname, "MY DAY ");
        ui_render(&ui, &c);
        CHECK(ui_apply(&ui, find_hit(&ui, HIT_GROUP, GROUP_CREATE)) == UI_REDRAW && ui.ngroups == 2 && (ui.apps[ihn].grp & 2), "same name: joins My day");
        // Back on the name screen cancels; search keeps its query
        ui_set_mode(&ui, MODE_SEARCH);
        snprintf(ui.query, sizeof ui.query, "chess");
        ui_search(&ui);
        int nres = ui.nview;
        ui_longpress(&ui, &lp);
        ui_render(&ui, &c);
        ui_apply(&ui, find_hit(&ui, HIT_MENU, MENU_GROUPS));
        ui_render(&ui, &c);
        ui_apply(&ui, find_hit(&ui, HIT_GROUP, GROUP_NEW));
        ui_render(&ui, &c);
        const Hit *bn = find_hit(&ui, HIT_BACK, -999);
        CHECK(bn && ui_apply(&ui, bn) == UI_REDRAW && ui.mode == MODE_SEARCH && !strcmp(ui.query, "chess") && ui.nview == nres && ui.ngroups == 2,
              "Back from the name screen: the search again, nothing made");
        // a group's last app leaving while you look at it: back to Home
        ui_set_mode(&ui, MODE_APPS);
        ui_set_cat(&ui, ui_find_cat(&ui, "@My day"));
        CHECK(ui.nview == 2, "My day has 2 (%d)", ui.nview);
        for (int k = 0; k < 2; k++) {
            int ai = ui.view[0];
            Hit la = { 0, 0, 1, 1, HIT_APP, ai };
            ui_longpress(&ui, &la);
            ui_render(&ui, &c);
            ui_apply(&ui, find_hit(&ui, HIT_MENU, MENU_GROUPS));
            ui_render(&ui, &c);
            ui_apply(&ui, find_hit(&ui, HIT_GROUP, 1));
            if (k == 0) CHECK(ui.mode == MODE_APPS && ui.nview == 1, "one left in the view (%d)", ui.nview);
            ui.menu = ui.menu_groups = 0;
        }
        CHECK(ui.mode == MODE_HOME && ui.ngroups == 1, "the last one out: the group is gone, Home shows");
        // the sheet with every group taken: no New group button
        {
            char many[2048] = "";
            for (int g = 0; g < 8; g++) { char l[64]; snprintf(l, sizeof l, "Group %d|chess\n", g + 1); strcat(many, l); }
            ui_set_groups(&ui, many);
            Hit lc = { 0, 0, 1, 1, HIT_APP, ich };
            for (int z = 0; z < 2; z++) {
                Canvas cz = { z ? 758 : 1072, z ? 1024 : 1448, malloc((size_t)1072 * 1448 * CANVAS_BPP) };
                ui_longpress(&ui, &lc);
                ui.menu_groups = 1;
                ui_render(&ui, &cz);
                check_hits(&ui, &cz, "sheet with 8 groups");
                CHECK(!find_hit(&ui, HIT_GROUP, GROUP_NEW) && find_hit(&ui, HIT_GROUP, 7), "8 groups: no New group");
                ui_set_mode(&ui, MODE_HOME);
                ui_render(&ui, &cz);
                check_hits(&ui, &cz, "Home with 8 groups");
                free(cz.px);
            }
        }
        ui_set_groups(&ui, "Puzzles|sudoku,chess,hanoi\nDaily|weather\n");
        ui.set.home = HOME_ALL;
        ui.dirty_groups = 0;
        ui.toast[0] = 0;
        ui_set_mode(&ui, MODE_HOME);
    }

    // every screen, theme, layout and two screen sizes: render, hits on screen and reachable
    int sizes[2][2] = { { 1072, 1448 }, { 758, 1024 } };
    for (int z = 0; z < 2; z++) {
        Canvas cz = { sizes[z][0], sizes[z][1], malloc((size_t)sizes[z][0] * sizes[z][1] * CANVAS_BPP) };
        for (int th = 0; th < NTHEMES; th++)
            for (int l = 0; l < NLAYOUTS; l++)
                for (int m = MODE_HOME; m <= MODE_NAME; m++) {
                    ui.set.theme = th; ui.set.layout = l; ui.set.clock24 = th & 1; ui.set.descs = l != 1; ui.set.large = (th + l + z) & 1;
                    ui.st.light = th & 1 ? 40 : -1;
                    ui_set_mode(&ui, m);
                    if (m == MODE_APPS) ui_set_cat(&ui, th % ui.ncats);
                    if (m == MODE_SEARCH) { snprintf(ui.query, sizeof ui.query, "%s", th & 1 ? "e" : "chess"); ui_search(&ui); }
                    if (th == 2) snprintf(ui.toast, sizeof ui.toast, "A toast that is fairly long to test fitting the pill");
                    if ((th + l + m) % 3 == 0) ui.menu = (th * 131 + l * 17 + m * 5) % ui.napps + 1; // with the app menu up
                    ui_render(&ui, &cz);
                    char what[96];
                    snprintf(what, sizeof what, "%dx%d %s %s mode %d", cz.w, cz.h, ui_theme_name(th), ui_layout_name(l), m);
                    check_hits(&ui, &cz, what);
                    ui.menu = 0;
                }
        free(cz.px);
    }
    // fuzz the file readers: home.conf and usage.txt full of junk must never crash or leave
    // settings out of range (a half-written file after a power cut, a hand edit gone wrong)
    {
        unsigned r = 88172645u;
        static char junk[4096];
        int bad = 0;
        static const char *frags[] = { "theme=", "layout=", "home=", "sort=", "idle=", "start=", "clock24=", "night_auto=",
                                       "try=", "descs=", "Night", "grid", "list", "used", "none", "recent,new", "99999999999", "-5",
                                       "\n", "=", " ", "\t", "gauges", ",,,", "chess 12\n", "sudoku -3\n", "x 9999999999\n" };
        for (int t = 0; t < 3000; t++) {
            int n = 0;
            while (n < (int)sizeof junk - 64) {
                r ^= r << 13; r ^= r >> 17; r ^= r << 5;
                if (r % 3 == 0) { junk[n++] = (char)(1 + r % 255); continue; } // any byte but 0
                const char *f = frags[(r >> 4) % (sizeof frags / sizeof frags[0])];
                size_t l = strlen(f);
                memcpy(junk + n, f, l); n += (int)l;
                if ((r >> 12) % 40 == 0) break;
            }
            junk[n] = 0;
            Settings sj;
            ui_defaults(&sj);
            ui_settings_parse(&sj, junk);
            bad += sj.theme < 0 || sj.theme >= NTHEMES || sj.layout < 0 || sj.layout >= NLAYOUTS || sj.start < 0 || sj.start >= NSTARTS ||
                   sj.sort < 0 || sj.sort >= NSORTS || sj.home < 0 || sj.home > HOME_ALL ||
                   (sj.idle_min != 5 && sj.idle_min != 10 && sj.idle_min != 30 && sj.idle_min != 60);
            char out[512];
            ui_settings_format(&sj, out, sizeof out);
            Settings back;
            ui_defaults(&back);
            ui_settings_parse(&back, out);
            bad += memcmp(&sj, &back, sizeof sj) != 0;
            ui_set_uses(&ui, junk);
            for (int i = 0; i < ui.napps; i++) bad += ui.apps[i].uses < 0;
            for (char *q = junk; *q; q++) if (*q == '=' || *q == ' ') { *q = (r >> 3) & 1 ? '|' : ','; r = r * 1103515245u + 12345u; }
            ui_set_groups(&ui, junk);
            static char gt[65536];
            ui_groups_format(&ui, gt, sizeof gt);
            unsigned gkeep[MAX_APPS];
            int ngk = ui.ngroups;
            for (int i = 0; i < ui.napps; i++) gkeep[i] = ui.apps[i].grp;
            ui_set_groups(&ui, gt);
            bad += ngk > MAX_GROUPS || ui.ngroups != ngk;
            for (int i = 0; i < ui.napps; i++) bad += gkeep[i] != ui.apps[i].grp;
        }
        CHECK(!bad, "junk settings, usage and groups files: %d problems", bad);
        ui_set_uses(&ui, "");
        ui_set_groups(&ui, "Puzzles|sudoku,chess,hanoi\nDaily|weather\n");
        checks += 3000;
    }

    // fuzz: long random sessions of taps, long presses and swipes at random points, on both screen
    // sizes, every theme and layout; after each step the state must be sane and the next render clean
    // (AddressSanitizer catches any overrun). KT_FUZZ=n sets the number of steps (default 4,000;
    // KT_FUZZ=40000 for a long run, about 4 minutes).
    {
        int steps = getenv("KT_FUZZ") ? atoi(getenv("KT_FUZZ")) : 4000;
        unsigned r = 2463534242u;
        int launches = 0, exits = 0, insane = 0, kinds[HIT_GROUP + 1] = { 0 };
        for (int z = 0; z < 2; z++) {
            Canvas cz = { sizes[z][0], sizes[z][1], malloc((size_t)sizes[z][0] * sizes[z][1] * CANVAS_BPP) };
            ui_set_mode(&ui, MODE_HOME);
            for (int i = 0; i < steps / 2; i++) {
                r ^= r << 13; r ^= r >> 17; r ^= r << 5;
                if (i % 997 == 0) { // now and then: other settings, battery, clock, light
                    ui.set.theme = r % NTHEMES; ui.set.layout = (r >> 4) % NLAYOUTS; ui.set.night_auto = (r >> 8) & 1;
                    ui.set.home = (r >> 9) & HOME_ALL; ui.set.sort = (r >> 15) & 1; ui.set.try_today = (r >> 16) & 1; ui.set.large = (r >> 25) & 1;
                    ui.st.batt = (int)((r >> 17) % 101); ui.st.charging = (r >> 24) & 1;
                    ui.st.now.tm_hour = (int)((r >> 3) % 24); ui.st.light = (r >> 20) & 1 ? (int)((r >> 11) % 101) : -1;
                    ui_pick_tries(&ui, (int)(r % 5000));
                }
                ui_render(&ui, &cz);
                int x = (int)(r % (unsigned)cz.w), y = (int)((r >> 11) % (unsigned)cz.h);
                const Hit *h = ui_hit(&ui, x, y);
                if (h && h->kind <= HIT_GROUP) kinds[h->kind]++;
                int what = (r >> 27) & 7;
                int res = what == 0 ? ui_longpress(&ui, h) : ui_apply(&ui, h);
                if (res == UI_LAUNCH) { launches++; if (ui_launch_index(&ui, h) < 0) insane++; ui_set_mode(&ui, MODE_HOME); }
                if (res == UI_EXIT) { exits++; ui_set_mode(&ui, MODE_HOME); }
                ui.dirty_settings = ui.dirty_favs = ui.light_req = ui.dirty_groups = 0;
                if (ui.menu && !ui.menu_groups && (r >> 5) % 3 == 0) ui.menu_groups = 1; // as if Groups… was tapped
                if (what == 1) { ui_apply(&ui, &(Hit){ 0, 0, 0, 0, HIT_NEXT, 0 }); }
                if (what == 2) { ui_apply(&ui, &(Hit){ 0, 0, 0, 0, HIT_PREV, 0 }); }
                if (ui.mode < MODE_HOME || ui.mode > MODE_NAME || ui.cat < 0 || ui.cat >= ui.ncats || ui.page < 0 ||
                    (ui.mode == MODE_APPS && ui.page >= ui_pages(&ui) && ui.nview > 0) || ui.nhits > MAX_HITS ||
                    ui.nview < 0 || ui.nview > ui.napps || strlen(ui.query) >= sizeof ui.query || ui.menu < 0 || ui.menu > ui.napps ||
                    strlen(ui.gname) >= sizeof ui.gname || (ui.menu_groups && !ui.menu) || ui.ngroups < 0 || ui.ngroups > MAX_GROUPS) insane++;
            }
            free(cz.px);
        }
        int reached = 0;
        for (int k = 1; k <= HIT_GROUP; k++) reached += kinds[k] > 0;
        CHECK(!insane, "fuzz: state stays sane (%d bad states)", insane);
        CHECK(launches > 0 && exits > 0, "fuzz reached launches (%d) and the power button (%d)", launches, exits);
        CHECK(reached >= 15, "fuzz touched %d kinds of buttons", reached);
        CHECK(kinds[HIT_MENU] > 0, "fuzz used the app menu (%d taps)", kinds[HIT_MENU]);
        CHECK(kinds[HIT_GROUP] > 0, "fuzz used the group sheet (%d taps)", kinds[HIT_GROUP]);
        { // whatever the fuzz did to the groups: at most 8, each with an app, names clean, saved and read back the same
            static char gt[65536];
            int bad = ui.ngroups > MAX_GROUPS;
            for (int g = 0; g < ui.ngroups; g++) {
                int m = 0;
                for (int i = 0; i < ui.napps; i++) m += ui.apps[i].grp >> g & 1;
                bad += !m || !ui.groups[g][0] || strchr(ui.groups[g], '|') != NULL;
            }
            for (int i = 0; i < ui.napps; i++) bad += (ui.apps[i].grp >> ui.ngroups) != 0;
            ui_groups_format(&ui, gt, sizeof gt);
            unsigned keep[MAX_APPS];
            for (int i = 0; i < ui.napps; i++) keep[i] = ui.apps[i].grp;
            int ng = ui.ngroups;
            ui_set_groups(&ui, gt);
            bad += ui.ngroups != ng;
            for (int i = 0; i < ui.napps; i++) bad += keep[i] != ui.apps[i].grp;
            CHECK(!bad, "fuzz: %d groups sane and survive a save and load (%d problems)", ng, bad);
            printf("fuzz: %d group sheet taps, %d groups at the end\n", kinds[HIT_GROUP], ng);
        }
        { // whatever the fuzz hid: All lists exactly the apps that are not hidden
            int nh = 0;
            for (int i = 0; i < ui.napps; i++) nh += ui.apps[i].hidden;
            ui_set_mode(&ui, MODE_APPS);
            ui_set_cat(&ui, 0);
            CHECK(ui.nview + nh == ui.napps, "fuzz: All has %d apps, %d hidden, %d in all", ui.nview, nh, ui.napps);
            printf("fuzz: %d app menu taps, %d apps hidden at the end\n", kinds[HIT_MENU], nh);
        }
        checks += steps;
    }

    free(c.px);
    printf("%d checks, %d failed\n", checks, fails);
    return fails != 0;
}
