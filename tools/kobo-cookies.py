#!/usr/bin/env python3
"""kobo-cookies: copy your login cookies for one site from a desktop browser to the Kobo.

  python3 tools/kobo-cookies.py reddit                 # auto: newest login found in Firefox / Chromium-family
  python3 tools/kobo-cookies.py reddit --browser brave
  python3 tools/kobo-cookies.py reddit --paste         # paste reddit_session by hand (from devtools)
  python3 tools/kobo-cookies.py reddit --list          # show which browsers have a login (names only)
  python3 tools/kobo-cookies.py claude                 # claude.ai sign-in for the Claude app (claudeweb)

Writes <Kobo>/.kobotools/<app>/cookies.txt (Netscape format). The Kobo app imports it on its next
start and deletes the file. For claude it writes .kobotools/claudeweb/cookies.json instead, the file the
Claude app keeps its sign-in in (Google sign-in refuses the Kobo's Chromium as "not secure"). Only cookies of the chosen site are read; values are never printed.
Supported: Firefox (also snap/flatpak), Chrome, Chromium, Brave, Edge, Vivaldi, Opera (Linux).
"""
import argparse
import getpass
import glob
import hashlib
import os
import shutil
import sqlite3
import subprocess
import sys
import tempfile
import time

SITES = {
    # name: (cookie domain suffix, kobo app data dir, cookie that proves a login, sign-in page)
    "reddit": ("reddit.com", "oldreddit", "reddit_session", "old.reddit.com"),
    "claude": ("claude.ai", "claudeweb", "sessionKey", "claude.ai"),
}
HOME = os.path.expanduser("~")
FIREFOX = ["~/.mozilla/firefox", "~/snap/firefox/common/.mozilla/firefox",
           "~/.var/app/org.mozilla.firefox/.mozilla/firefox", "~/.librewolf"]
CHROMES = {
    "chrome": ("~/.config/google-chrome", "Chrome Safe Storage", "chrome"),
    "chromium": ("~/.config/chromium", "Chromium Safe Storage", "chromium"),
    "brave": ("~/.config/BraveSoftware/Brave-Browser", "Brave Safe Storage", "brave"),
    "edge": ("~/.config/microsoft-edge", "Microsoft Edge Safe Storage", "chromium"),
    "vivaldi": ("~/.config/vivaldi", "Chrome Safe Storage", "chrome"),
    "opera": ("~/.config/opera", "Chromium Safe Storage", "chromium"),
}


def copy_db(path):
    """Browsers lock their DB: read a copy (with -wal) in a private temp dir."""
    d = tempfile.mkdtemp(prefix="kobo-cookies-")
    os.chmod(d, 0o700)
    dst = os.path.join(d, "c.sqlite")
    shutil.copy2(path, dst)
    for ext in ("-wal", "-shm"):
        if os.path.exists(path + ext):
            shutil.copy2(path + ext, dst + ext)
    return d, dst


def firefox_cookies(domain):
    out = []
    for base in FIREFOX:
        for db in glob.glob(os.path.join(os.path.expanduser(base), "*", "cookies.sqlite")):
            d, c = copy_db(db)
            try:
                con = sqlite3.connect(c)
                rows = con.execute("SELECT host, path, isSecure, expiry, name, value, lastAccessed FROM moz_cookies "
                                   "WHERE host = ? OR host LIKE ?", (domain, "%." + domain)).fetchall()
                con.close()
            except sqlite3.Error:
                rows = []
            finally:
                shutil.rmtree(d, ignore_errors=True)
            if rows:
                last = max(r[6] for r in rows) / 1e6
                out.append(("firefox:" + os.path.basename(os.path.dirname(db)), last,
                            [(r[0], r[1], r[2], r[3], r[4], r[5]) for r in rows]))
    return out


def chrome_key(label, app):
    """AES key for Chromium 'v11' cookies (GNOME keyring / KWallet), else None."""
    pw = None
    try:
        import secretstorage  # optional
        bus = secretstorage.dbus_init()
        for col in secretstorage.get_all_collections(bus):
            if col.is_locked():
                col.unlock()
            for item in col.get_all_items():
                if item.get_label() == label:
                    pw = item.get_secret()
                    break
            if pw:
                break
    except Exception:
        pass
    if pw is None and shutil.which("secret-tool"):
        r = subprocess.run(["secret-tool", "lookup", "application", app], capture_output=True)
        if r.returncode == 0 and r.stdout:
            pw = r.stdout.strip()
    if pw is None and shutil.which("kwallet-query"):
        r = subprocess.run(["kwallet-query", "-r", label.replace("Safe Storage", "Keys"), "kdewallet",
                            "-f", label.split(" Safe")[0] + " Keys"], capture_output=True)
        if r.returncode == 0 and r.stdout.strip():
            pw = r.stdout.strip()
    if pw is None:
        return None
    return hashlib.pbkdf2_hmac("sha1", pw, b"saltysalt", 1, 16)


def chrome_decrypt(blob, key11, host, db_version):
    from cryptography.hazmat.primitives.ciphers import Cipher, algorithms, modes
    if blob[:3] == b"v10":
        key = hashlib.pbkdf2_hmac("sha1", b"peanuts", b"saltysalt", 1, 16)
    elif blob[:3] == b"v11" and key11:
        key = key11
    else:
        return None
    dec = Cipher(algorithms.AES(key), modes.CBC(b" " * 16)).decryptor()
    raw = dec.update(blob[3:]) + dec.finalize()
    raw = raw[:-raw[-1]] if raw and raw[-1] <= 16 else raw
    if db_version >= 24 and raw[:32] == hashlib.sha256(host.encode()).digest():
        raw = raw[32:]  # newer Chromium prefixes the value with SHA256(host)
    try:
        return raw.decode("utf-8")
    except UnicodeDecodeError:
        return None


def chrome_cookies(domain, only=None):
    out = []
    for name, (base, label, app) in CHROMES.items():
        if only and name != only:
            continue
        dbs = glob.glob(os.path.join(os.path.expanduser(base), "*", "Cookies")) + \
            glob.glob(os.path.join(os.path.expanduser(base), "*", "Network", "Cookies"))
        key11 = None
        for db in dbs:
            d, c = copy_db(db)
            try:
                con = sqlite3.connect(c)
                try:
                    ver = int(con.execute("SELECT value FROM meta WHERE key='version'").fetchone()[0])
                except Exception:
                    ver = 0
                rows = con.execute("SELECT host_key, path, is_secure, expires_utc, name, value, encrypted_value, "
                                   "last_access_utc FROM cookies WHERE host_key = ? OR host_key LIKE ?",
                                   (domain, "%." + domain)).fetchall()
                con.close()
            except sqlite3.Error:
                rows, ver = [], 0
            finally:
                shutil.rmtree(d, ignore_errors=True)
            if not rows:
                continue
            if key11 is None and any(r[6][:3] == b"v11" for r in rows):
                key11 = chrome_key(label, app) or b""
            cookies, failed = [], 0
            for host, path, sec, exp, cname, val, enc, _ in rows:
                if not val and enc:
                    val = chrome_decrypt(enc, key11, host, ver)
                if val is None:
                    failed += 1
                    continue
                # Chromium time: microseconds since 1601 -> unix seconds
                unix = int(exp / 1e6 - 11644473600) if exp else 0
                cookies.append((host, path, sec, unix, cname, val))
            if failed and not cookies:
                print("  %s: %d cookies could not be decrypted (keyring locked or unsupported); "
                      "try --paste" % (name, failed), file=sys.stderr)
            last = max(r[7] for r in rows) / 1e6 - 11644473600
            if cookies:
                out.append(("%s:%s" % (name, os.path.basename(os.path.dirname(db))), last, cookies))
    return out


def find_kobo():
    user = getpass.getuser()
    for p in ["/run/media/%s/KOBOeReader" % user, "/media/%s/KOBOeReader" % user, "/media/KOBOeReader",
              "/mnt/KOBOeReader"]:
        if os.path.isdir(os.path.join(p, ".kobotools")) or os.path.isdir(os.path.join(p, ".kobo")):
            return p
    return None


def write_netscape(path, cookies):
    os.makedirs(os.path.dirname(path), exist_ok=True)
    with open(path, "w") as f:
        f.write("# Netscape HTTP Cookie File (kobotools)\n")
        for host, cpath, sec, exp, name, val in cookies:
            dom = host if host.startswith(".") else host
            f.write("\t".join([dom, "TRUE" if dom.startswith(".") else "FALSE", cpath or "/",
                               "TRUE" if sec else "FALSE", str(int(exp or 0)), name, val]) + "\n")


def claude_json(cookies):
    """The Claude app's own cookies.json (CDP Storage.setCookies shape).
    Skipped: __Host- cookies (Storage.setCookies can't set them with a domain, and one bad cookie can fail
    the whole batch) and Cloudflare's, which are bound to this PC's browser. claude.ai is HTTPS only."""
    return [{"name": name, "value": val, "domain": host, "path": cpath or "/", "secure": True,
             "httpOnly": name == "sessionKey", "expires": int(exp or 0) or -1}
            for host, cpath, sec, exp, name, val in cookies
            if not name.startswith("__Host-") and name not in ("cf_clearance", "__cf_bm", "_cfuvid")]


def write_json(path, cookies):
    import json
    os.makedirs(os.path.dirname(path), exist_ok=True)
    tmp = path + ".tmp"
    with open(tmp, "w") as f:
        json.dump(claude_json(cookies), f)
    os.replace(tmp, path)


def find_all(domain, browser=None):
    found = []
    if not browser or browser == "firefox":
        found += firefox_cookies(domain)
    if not browser or browser in CHROMES:
        try:
            found += chrome_cookies(domain, browser if browser in CHROMES else None)
        except ImportError:
            print("(python3-cryptography missing: Chromium-family browsers skipped)", file=sys.stderr)
    return found


def newest_login(site, browser=None):
    """(source, cookies) of the most recently used browser profile signed in to site, or None."""
    domain, _, login_cookie, _ = SITES[site]
    logged = [f for f in find_all(domain, browser) if any(c[4] == login_cookie for c in f[2])]
    if not logged:
        return None
    src, _, cookies = max(logged, key=lambda f: f[1])
    return src, cookies


def main():
    ap = argparse.ArgumentParser(description="Copy a site's login cookies from your browser to the Kobo.")
    ap.add_argument("site", choices=sorted(SITES))
    ap.add_argument("--browser", help="firefox or one of: " + ", ".join(CHROMES))
    ap.add_argument("--kobo", help="Kobo mount point (default: auto-detect)")
    ap.add_argument("--out", help="write cookies.txt here instead of the Kobo")
    ap.add_argument("--paste", action="store_true", help="type/paste the login cookie value by hand")
    ap.add_argument("--list", action="store_true", help="only list browsers with a login (no values)")
    a = ap.parse_args()
    domain, app, login_cookie, signin = SITES[a.site]
    as_json = a.site == "claude"

    if a.paste:
        v = getpass.getpass("%s value (from the browser's devtools, Storage/Application → Cookies): " % login_cookie)
        v = v.strip()
        if not v:
            sys.exit("nothing entered")
        cookies = [("." + domain, "/", True, int(time.time()) + 180 * 86400, login_cookie, v)]
        src = "pasted"
    else:
        found = find_all(domain, a.browser)
        logged = [f for f in found if any(c[4] == login_cookie for c in f[2])]
        if a.list:
            for src, last, cs in found:
                print("%-40s %3d cookies  login=%s  last used %s" % (
                    src, len(cs), "yes" if any(c[4] == login_cookie for c in cs) else "no",
                    time.strftime("%Y-%m-%d %H:%M", time.localtime(last))))
            if not found:
                print("no %s cookies in any browser" % domain)
            return
        if not logged:
            sys.exit("No browser has a %s login (%s cookie). Sign in at %s first, "
                     "or use --paste." % (domain, login_cookie, signin))
        src, _, cookies = max(logged, key=lambda f: f[1])
    if a.out:
        path = a.out
    else:
        kobo = a.kobo or find_kobo()
        if not kobo:
            sys.exit("Kobo not found: plug it in (USB), or pass --kobo MOUNT or --out FILE")
        path = os.path.join(kobo, ".kobotools", app, "cookies.json" if as_json else "cookies.txt")
    (write_json if as_json else write_netscape)(path, cookies)
    names = sorted({c[4] for c in cookies})
    print("%d %s cookies from %s -> %s" % (len(cookies), domain, src, path))
    print("  (%s)" % ", ".join(names))
    if as_json:
        print("Eject the Kobo safely, then open Claude: it starts signed in.")
    else:
        print("Open the app on the Kobo: it imports and deletes the file. Eject the Kobo safely first.")


if __name__ == "__main__":
    main()
