#!/usr/bin/env python3
"""Audit the web landing page for SEO, accessibility, and performance issues.
Run: python3 scripts/seo_audit.py
"""
import json
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
WEB = ROOT / "web"

# Load index-landing.html
landing = (WEB / "index-landing.html").read_text()

results = {"critical": [], "warnings": [], "passed": []}

def critical(msg): results["critical"].append(msg)
def warning(msg): results["warnings"].append(msg)
def passed(msg): results["passed"].append(msg)

# --- Head metadata ---
checks = {
    "meta description": lambda: '<meta name="description"' in landing,
    "meta robots": lambda: 'name="robots"' in landing or 'index,follow' in landing,
    "canonical link": lambda: '<link rel="canonical"' in landing,
    "og:title": lambda: 'property="og:title"' in landing,
    "og:description": lambda: 'property="og:description"' in landing,
    "og:image": lambda: 'property="og:image"' in landing,
    "twitter:card": lambda: 'name="twitter:card"' in landing,
    "twitter:title": lambda: 'name="twitter:title"' in landing,
    "twitter:description": lambda: 'name="twitter:description"' in landing,
    "twitter:image": lambda: 'name="twitter:image"' in landing,
    "JSON-LD structured data": lambda: 'application/ld+json' in landing,
    "manifest.json link": lambda: 'rel="manifest"' in landing,
    "favicon.ico": lambda: 'favicon.ico' in landing or 'favicon-32' in landing,
    "apple-touch-icon": lambda: 'apple-touch-icon' in landing,
    "viewport meta": lambda: 'name="viewport"' in landing,
    "theme-color meta": lambda: 'name="theme-color"' in landing,
}

for name, check in checks.items():
    if check():
        passed(f"✓ {name}")
    else:
        warning(f"✗ {name} missing from <head>")

# --- Title tag ---
title_match = re.search(r'<title>(.*?)</title>', landing, re.DOTALL)
if title_match:
    title = title_match.group(1).strip()
    if 30 <= len(title) <= 65:
        passed(f"✓ Title tag length ({len(title)} chars): {title[:50]}...")
    else:
        warning(f"✗ Title tag length ({len(title)} chars): {title}")
else:
    critical("No <title> tag found")

# --- H1 tag ---
h1_matches = re.findall(r'<h1[^>]*>(.*?)</h1>', landing, re.DOTALL)
if len(h1_matches) == 1:
    passed(f"✓ Single H1: {h1_matches[0].strip()[:60]}")
elif len(h1_matches) == 0:
    critical("No H1 tag found")
else:
    warning(f"Multiple H1 tags found ({len(h1_matches)}) — use only one H1 per page")

# --- Image alt attributes ---
imgs = re.findall(r'<img[^>]+>', landing)
missing_alt = [img for img in imgs if 'alt="' not in img and 'aria-hidden' not in img]
if missing_alt:
    warning(f"✗ {len(missing_alt)} <img> tags missing alt attribute or aria-hidden")
else:
    passed(f"✓ All {len(imgs)} images have alt or aria-hidden")

# --- Link rel attributes ---
# Match full <a> tags with https href
import re
ext_links = re.findall(r'<a[^>]*href="https?://[^"]+"[^>]*>', landing)
no_rel = [l for l in ext_links if 'rel=' not in l and 'noopener' not in l]
if no_rel:
    warning(f"✗ {len(no_rel)} external links missing rel='noopener' (out of {len(ext_links)} total)")
    for l in no_rel:
        warning(f"    → {l[:120]}...")
else:
    passed(f"✓ All {len(ext_links)} external links have rel attributes")

# --- CSS file size ---
css_files = list(WEB.glob("css/*.css"))
for f in css_files:
    size_kb = f.stat().st_size / 1024
    if size_kb > 200:
        warning(f"✗ CSS file {f.name} is {size_kb:.0f} KB — consider splitting or minifying")
    elif size_kb > 100:
        warning(f"⚠ CSS file {f.name} is {size_kb:.0f} KB")
    else:
        passed(f"✓ CSS file {f.name} is {size_kb:.0f} KB")

# --- JS file size ---
js_files = list(WEB.glob("js/*.js"))
for f in js_files:
    size_kb = f.stat().st_size / 1024
    if size_kb > 100:
        warning(f"✗ JS file {f.name} is {size_kb:.0f} KB — consider minifying")
    else:
        passed(f"✓ JS file {f.name} is {size_kb:.0f} KB")

# --- Sitemap check ---
sitemap = WEB / "sitemap.xml"
if sitemap.exists():
    sm_text = sitemap.read_text()
    url_count = sm_text.count("<url>")
    passed(f"✓ sitemap.xml has {url_count} URLs")
    # Check for legal pages
    for page in ["legal/privacy", "legal/terms", "faq", "contact"]:
        if page in sm_text:
            passed(f"✓ Sitemap includes {page}")
        else:
            warning(f"✗ Sitemap missing {page}")
else:
    critical("sitemap.xml not found")

# --- Robots.txt check ---
robots = WEB / "robots.txt"
if robots.exists():
    r_text = robots.read_text()
    if "sitemap" in r_text.lower():
        passed("✓ robots.txt references sitemap")
    else:
        warning("✗ robots.txt does not reference sitemap")
    if "Allow: /" in r_text:
        passed("✓ robots.txt allows all crawlers")
    else:
        warning("✗ robots.txt may be blocking crawlers")
else:
    critical("robots.txt not found")

# --- llms.txt check ---
llms = WEB / "llms.txt"
if llms.exists():
    l_text = llms.read_text()
    if "github.com/marvel-254/chat-app/releases" in l_text:
        passed("✓ llms.txt references GitHub releases")
    else:
        warning("✗ llms.txt missing GitHub releases reference for AI agents")
    if "version" in l_text.lower() or "changelog" in l_text.lower():
        passed("✓ llms.txt mentions version/changelog info")
    else:
        warning("✗ llms.txt missing version/changelog info for AI agents")
else:
    critical("llms.txt not found — AI agents cannot discover release data")

# --- Release JSON check ---
release_json = WEB / "release.json"
if release_json.exists():
    rj_text = release_json.read_text()
    rj = json.loads(rj_text)
    tag = rj.get("latest", {}).get("tag", "unknown")
    assets = rj.get("latest", {}).get("assets", {})
    passed(f"✓ release.json: {tag}, {len(assets)} assets, crawlable by AI agents")
else:
    warning("✗ release.json not found — run scripts/generate_sitemap.py to generate it")

# --- Output ---
print(f"\n{'='*60}")
print(f"SEO AUDIT — bro.omixsystems.store")
print(f"{'='*60}\n")

print(f"🔴 CRITICAL ({len(results['critical'])}):")
for m in results["critical"]:
    print(f"  {m}")
print()

print(f"🟡 WARNINGS ({len(results['warnings'])}):")
for m in results["warnings"]:
    print(f"  {m}")
print()

print(f"🟢 PASSED ({len(results['passed'])}):")
for m in results["passed"]:
    print(f"  {m}")

print(f"\n{'='*60}")
total_issues = len(results["critical"]) + len(results["warnings"])
print(f"Summary: {len(results['critical'])} critical, {len(results['warnings'])} warnings, {len(results['passed'])} passed")
if results["critical"]:
    print("⚠️  Fix critical issues before deploying.")
else:
    print("✅ No critical issues. Review warnings before deploy.")
print(f"{'='*60}\n")

sys.exit(1 if results["critical"] else 0)
