#!/usr/bin/env python3
"""Generate public sitemap and build-time release metadata for the landing page.

Run during Vercel/Pages builds or manually with `python3 scripts/generate_sitemap.py`.
The browser consumes the generated release.json rather than calling GitHub on every visit.
"""
import json
import os
import sys
import urllib.error
import urllib.parse
import urllib.request
from datetime import date, datetime, timezone
from pathlib import Path

BASE = "https://bro.omixsystems.store"
REPO = "marvel-254/chat-app"
TODAY = date.today().isoformat()
ROOT = Path(__file__).resolve().parent.parent
WEB = ROOT / "web"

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


def escape(value: str) -> str:
    return value.replace("&", "&amp;").replace("<", "&lt;").replace(">", "&gt;").replace('"', "&quot;")


def github_json(path: str):
    url = f"https://api.github.com/repos/{REPO}/{path}"
    request = urllib.request.Request(
        url,
        headers={"Accept": "application/vnd.github+json", "User-Agent": "bro-landing-build"},
    )
    with urllib.request.urlopen(request, timeout=15) as response:
        return json.loads(response.read())


def release_record(release: dict) -> dict:
    assets = release.get("assets", [])
    details = []
    legacy_assets = {}
    for asset in assets:
        name = asset.get("name")
        if not name:
            continue
        fallback_url = asset.get("browser_download_url")
        url = fallback_url
        digest = asset.get("digest") or ""
        if digest.startswith("sha256:"):
            digest = digest.removeprefix("sha256:")
        public_base = os.environ.get("PUBLIC_DOWNLOAD_BASE_URL", "").rstrip("/")
        public_names = {
            "app-arm64-v8a-release.apk": "arm64.apk",
            "app-armeabi-v7a-release.apk": "armv7.apk",
            "app-x86_64-release.apk": "x86_64.apk",
        }
        if public_base and name in public_names:
            url = f"{public_base}/{public_names[name]}"
        details.append({
            "name": name,
            "url": url,
            "fallback_url": fallback_url,
            "size": asset.get("size"),
            "sha256": digest or None,
        })
        legacy_assets[name] = fallback_url
    tag = release.get("tag_name", "latest")
    return {
        "tag": tag,
        "name": release.get("name") or tag,
        "published_at": release.get("published_at"),
        "body": release.get("body") or "",
        "url": f"https://github.com/{REPO}/releases/tag/{urllib.parse.quote(tag, safe='')}" if tag != "latest" else f"https://github.com/{REPO}/releases",
        "assets": legacy_assets,
        "asset_details": details,
    }


def load_cached_release_data() -> dict:
    """Use the checked-in metadata if the build cannot reach GitHub."""
    path = WEB / "release.json"
    try:
        return json.loads(path.read_text())
    except (OSError, json.JSONDecodeError):
        return {}


def fetch_release_data() -> tuple[dict, list[dict], list[dict]]:
    try:
        releases = github_json("releases?per_page=5")
        releases = [item for item in releases if not item.get("draft") and not item.get("prerelease")]
        if not releases:
            raise ValueError("GitHub returned no published releases")
        latest = release_record(releases[0])
        history = [release_record(item) for item in releases]
        changes = []
        if len(releases) >= 2:
            previous = urllib.parse.quote(releases[1]["tag_name"], safe="")
            current = urllib.parse.quote(releases[0]["tag_name"], safe="")
            try:
                comparison = github_json(f"compare/{previous}...{current}")
                changes = [
                    {"message": (commit.get("commit", {}).get("message") or "").splitlines()[0]}
                    for commit in comparison.get("commits", [])
                    if (commit.get("commit", {}).get("message") or "").splitlines()
                ]
            except (urllib.error.URLError, TimeoutError, ValueError, KeyError) as error:
                print(f"warning: changelog comparison failed ({error}); using release notes", file=sys.stderr)
        return latest, history, changes
    except (urllib.error.URLError, TimeoutError, ValueError, KeyError, TypeError) as error:
        print(f"warning: GitHub release metadata unavailable ({error}); using checked-in data", file=sys.stderr)
        cached = load_cached_release_data()
        latest = cached.get("latest") or {"tag": "latest", "assets": {}, "asset_details": []}
        return latest, cached.get("releases", [latest]), cached.get("changes", [])


def main() -> None:
    latest, history, changes = fetch_release_data()
    tag = latest.get("tag", "latest")
    published = (latest.get("published_at") or TODAY)[:10]

    urls = []
    for path, frequency, priority in PAGES:
        loc = f"{BASE}/" if path == "" else f"{BASE}/{path}"
        lastmod = TODAY if frequency in ("daily", "weekly") else published
        urls.append(
            f"  <url><loc>{escape(loc)}</loc><lastmod>{lastmod}</lastmod>"
            f"<changefreq>{frequency}</changefreq><priority>{priority}</priority></url>"
        )

    sitemap = (
        '<?xml version="1.0" encoding="UTF-8"?>\n'
        '<urlset xmlns="http://www.sitemaps.org/schemas/sitemap/0.9">\n'
        + "\n".join(urls)
        + "\n</urlset>\n"
    )
    sitemap_path = WEB / "sitemap.xml"
    sitemap_path.write_text(sitemap)
    print(f"Wrote {sitemap_path} ({len(PAGES)} URLs, release={tag})")

    data = {
        "public_downloads_enabled": bool(os.environ.get("PUBLIC_DOWNLOAD_BASE_URL", "").strip()),
        "repo": f"https://github.com/{REPO}",
        "releases_page": f"https://github.com/{REPO}/releases",
        "latest": latest,
        "releases": history,
        "changes": changes,
        "generated_at": datetime.now(timezone.utc).isoformat(),
    }
    release_path = WEB / "release.json"
    release_path.write_text(json.dumps(data, indent=2, ensure_ascii=False) + "\n")
    print(f"Wrote {release_path} (latest={tag}, {len(latest.get('asset_details', []))} assets)")


if __name__ == "__main__":
    main()
