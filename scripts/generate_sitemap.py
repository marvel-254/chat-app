#!/usr/bin/env python3
"""Generate sitemap.xml with current date, all public pages, and release-aware changelog data.

Run as: python3 scripts/generate_sitemap.py
Writes to web/sitemap.xml (repo source) — CI regenerates it into build/web/ as well.
"""
import json
import subprocess
import urllib.request
from datetime import date, datetime, timezone
from pathlib import Path

BASE = "https://bro.omixsystems.store"
REPO = "marvel-254/chat-app"
TODAY = date.today().isoformat()

PAGES = [
    ("", "weekly", "1.0"),
    ("app/", "monthly", "0.7"),
    ("beta.html", "monthly", "0.8"),
    ("faq.html", "monthly", "0.7"),
    ("contact.html", "monthly", "0.7"),
    ("legal/privacy.html", "yearly", "0.3"),
    ("legal/terms.html", "yearly", "0.3"),
    ("legal/cookie.html", "yearly", "0.3"),
    ("blog/", "weekly", "0.8"),
    ("blog/why-private-messaging-matters/", "monthly", "0.6"),
    ("blog/voice-notes-better-than-typing/", "monthly", "0.6"),
    ("blog/groups-for-your-circle/", "monthly", "0.6"),
    ("blog/dark-mode-design/", "monthly", "0.6"),
    ("blog/signal-vs-noise/", "monthly", "0.6"),
]


def escape(s: str) -> str:
    return s.replace("&", "&amp;").replace("<", "&lt;").replace(">", "&gt;").replace('"', "&quot;")


def fetch_latest_release() -> dict:
    """Fetch latest release from GitHub (no auth needed for public repos)."""
    url = f"https://api.github.com/repos/{REPO}/releases/latest"
    try:
        req = urllib.request.Request(url, headers={"Accept": "application/vnd.github+json", "User-Agent": "sitemap-gen"})
        with urllib.request.urlopen(req, timeout=15) as res:
            return json.loads(res.read())
    except Exception as e:
        print(f"warning: release fetch failed ({e}); using defaults", file=__import__("sys").stderr)
        return {}


def main() -> None:
    release = fetch_latest_release()
    tag = release.get("tag_name", "latest")
    published = (release.get("published_at") or TODAY)[:10]
    pages_today = PAGES
    pages_today.append(("", "daily", "0.9"))  # bump changelog visibility via landing page

    urls = []
    for path, freq, prio in pages_today:
        loc = f"{BASE}/" if path == "" else f"{BASE}/{path}"
        lastmod = TODAY if freq in ("daily", "weekly") else published
        urls.append(
            f"  <url><loc>{escape(loc)}</loc><lastmod>{lastmod}</lastmod>"
            f"<changefreq>{freq}</changefreq><priority>{prio}</priority></url>"
        )

    sitemap = (
        '<?xml version="1.0" encoding="UTF-8"?>\n'
        '<urlset xmlns="http://www.sitemaps.org/schemas/sitemap/0.9">\n'
        + "\n".join(urls)
        + "\n</urlset>\n"
    )

    out = Path(__file__).resolve().parent.parent / "web" / "sitemap.xml"
    out.write_text(sitemap)
    print(f"Wrote {out} ({len(pages_today)} URLs, lastmod={published})")

    # Also write release.json for crawlers / AI agents / llms consumers
    assets = {a["name"]: a.get("browser_download_url") for a in release.get("assets", [])}
    changelog_entry = {
        "repo": f"https://github.com/{REPO}",
        "releases_page": f"https://github.com/{REPO}/releases",
        "latest": {
            "tag": tag,
            "name": release.get("name", tag),
            "published_at": release.get("published_at"),
            "body": release.get("body", ""),
            "assets": assets,
        },
        "generated_at": datetime.now(timezone.utc).isoformat(),
    }
    rel_path = Path(__file__).resolve().parent.parent / "web" / "release.json"
    rel_path.write_text(json.dumps(changelog_entry, indent=2))
    print(f"Wrote {rel_path} (tag={tag}, {len(assets)} assets)")


if __name__ == "__main__":
    main()
