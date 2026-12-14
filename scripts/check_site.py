"""Check the pages of the built site for problems that the tests of the
sources cannot see.

Usage:
    python3 scripts/check_site.py _site

For every page (HTML files outside site_libs):

  - language, title, description (a warning above 160 characters, the length
    search engines usually show), canonical address, Open Graph tags;
  - one h1, headings without skipped levels;
  - images with an alt attribute (empty for decorative images);
  - no duplicate ids in the body (Quarto gives the light and dark
    stylesheets in the head the same id on purpose);
  - structured data (JSON-LD) that is valid JSON with a schema.org context;
  - no placeholder left in the text (TODO, FIXME, TBD, "DA COMPLETARE",
    "DA VERIFICARE", "lorem ipsum"): missing information is marked in the
    sources with these words, and must never be published;
  - scripts, stylesheets, images and frames only from the site itself, or
    from GoatCounter (the only authorized third party: the visit counter);
  - nothing loaded over http://.

The 404 page must not be indexed (robots noindex, no canonical address); the
sitemap must list the other pages, all existing, and not the 404 page.

Any failure makes the script exit with status 1; warnings do not. Uses only
the Python standard library.
"""
import html.parser
import json
import os
import re
import sys
import urllib.parse
import xml.etree.ElementTree as ET

SITE_URL = "https://lucafrigau.com/"
ALLOWED_HOSTS = {"gc.zgo.at", "lucafrigau.goatcounter.com"}
PLACEHOLDERS = re.compile(r"\b(TODO|FIXME|TBD)\b|DA COMPLETARE|DA VERIFICARE|lorem ipsum", re.I)
MAX_DESCRIPTION = 160
HIDDEN = {"script", "style", "template", "noscript"}


class Page(html.parser.HTMLParser):
    def __init__(self):
        super().__init__(convert_charrefs=True)
        self.lang = None
        self.title = ""
        self.meta = {}
        self.links = []
        self.headings = []
        self.images = []
        self.ids = []
        self.resources = []
        self.jsonld = []
        self.text = []
        self._in = []
        self._buf = None

    def handle_starttag(self, tag, attrs):
        a = dict(attrs)
        if tag == "html":
            self.lang = a.get("lang")
        if "id" in a and "body" in self._in:
            self.ids.append(a["id"])
        if tag == "meta":
            key = a.get("name") or a.get("property")
            if key:
                self.meta[key.lower()] = a.get("content") or ""
        if tag == "link":
            self.links.append(a)
            if "stylesheet" in (a.get("rel") or "").split():
                self.resources.append(("stylesheet", a.get("href") or ""))
        if tag in ("script", "img", "iframe", "source", "video", "audio", "embed") and a.get("src"):
            self.resources.append((tag, a["src"]))
        if re.fullmatch(r"h[1-6]", tag):
            self.headings.append(int(tag[1]))
        if tag == "img":
            self.images.append(a)
        if tag == "script" and a.get("type") == "application/ld+json":
            self._buf = []
        if tag not in ("meta", "link", "img", "br", "hr", "input", "source", "wbr", "area", "base", "col",
                       "embed", "track"):
            self._in.append(tag)

    def handle_endtag(self, tag):
        if tag == "script" and self._buf is not None:
            self.jsonld.append("".join(self._buf))
            self._buf = None
        for i in range(len(self._in) - 1, -1, -1):
            if self._in[i] == tag:
                del self._in[i:]
                break

    def handle_data(self, data):
        if self._buf is not None:
            self._buf.append(data)
        if "title" in self._in and "svg" not in self._in:
            self.title += data
        if not any(t in HIDDEN for t in self._in):
            self.text.append(data)


def pages(site):
    for folder, dirs, files in os.walk(site):
        dirs[:] = [d for d in dirs if d != "site_libs"]
        for f in files:
            if f.endswith(".html"):
                yield os.path.relpath(os.path.join(folder, f), site).replace(os.sep, "/")


def main():
    site = sys.argv[1] if len(sys.argv) > 1 else "_site"
    if not os.path.isdir(site):
        sys.exit(f"No built site in {site}: run quarto render first.")
    failures, warnings = [], []

    def fail(page, msg):
        failures.append(f"{page}: {msg}")

    def warn(page, msg):
        warnings.append(f"{page}: {msg}")

    found_text = {}
    for rel in sorted(pages(site)):
        with open(os.path.join(site, rel), encoding="utf-8") as f:
            found_text[rel] = f.read()
    found = list(found_text)
    for rel in found:
        p = Page()
        p.feed(found_text[rel])
        is_404 = rel == "404.html"
        url = SITE_URL + ("" if rel == "index.html" else rel)

        if p.lang != "en":
            fail(rel, f"language is {p.lang!r}, not 'en'")
        if not p.title.strip():
            fail(rel, "no title")
        desc = p.meta.get("description", "")
        if not desc:
            fail(rel, "no description")
        elif len(desc) > MAX_DESCRIPTION:
            warn(rel, f"description of {len(desc)} characters (search engines show about {MAX_DESCRIPTION})")
        canonical = [l.get("href") for l in p.links if "canonical" in (l.get("rel") or "").split()]
        robots = p.meta.get("robots", "")
        if is_404:
            if canonical:
                fail(rel, "the 404 page has a canonical address")
            if "noindex" not in robots:
                fail(rel, "the 404 page is not marked noindex")
        else:
            if canonical != [url]:
                fail(rel, f"canonical address {canonical} instead of {url}")
            if "noindex" in robots:
                fail(rel, "page marked noindex")
        for key in ("og:title", "og:description", "og:image"):
            if not p.meta.get(key):
                fail(rel, f"no {key}")
        if p.meta.get("og:image") and not p.meta["og:image"].startswith("https://"):
            fail(rel, f"og:image is not an absolute https address: {p.meta['og:image']}")

        if p.headings.count(1) != 1:
            fail(rel, f"{p.headings.count(1)} h1 headings")
        for prev, cur in zip(p.headings, p.headings[1:]):
            if cur > prev + 1:
                fail(rel, f"heading level skipped (h{prev} then h{cur})")
                break
        missing_alt = [i.get("src", "?") for i in p.images if "alt" not in i]
        if missing_alt:
            fail(rel, "images without alt: " + ", ".join(missing_alt[:5]))
        dup = sorted({i for i in p.ids if p.ids.count(i) > 1})
        if dup:
            fail(rel, "duplicate ids: " + ", ".join(dup[:8]))

        for block in p.jsonld:
            try:
                data = json.loads(block)
            except ValueError as e:
                fail(rel, f"structured data is not valid JSON ({e})")
                continue
            if data.get("@context") != "https://schema.org":
                fail(rel, "structured data without the schema.org context")

        text = " ".join(" ".join(p.text).split())
        m = PLACEHOLDERS.search(text)
        if m:
            fail(rel, f"placeholder in the text: ...{text[max(0, m.start() - 40):m.end() + 40]}...")

        for kind, src in p.resources:
            parts = urllib.parse.urlsplit(src)
            if parts.scheme == "http":
                fail(rel, f"{kind} loaded over http: {src}")
            elif parts.netloc and parts.netloc not in ALLOWED_HOSTS:
                fail(rel, f"{kind} from a third party: {src}")

    # Sitemap: every listed page exists; every page except 404 is listed.
    try:
        tree = ET.parse(os.path.join(site, "sitemap.xml"))
        ns = {"s": "http://www.sitemaps.org/schemas/sitemap/0.9"}
        listed = [e.text.strip() for e in tree.getroot().findall("s:url/s:loc", ns)]
    except (OSError, ET.ParseError) as e:
        failures.append(f"sitemap.xml: cannot read it ({e})")
        listed = []
    if listed:
        files = set()
        for loc in listed:
            if not loc.startswith(SITE_URL):
                failures.append(f"sitemap.xml: address outside the site: {loc}")
                continue
            rel = loc[len(SITE_URL):] or "index.html"
            files.add(rel)
            if not os.path.isfile(os.path.join(site, rel)):
                failures.append(f"sitemap.xml: {loc} does not exist")
        if "404.html" in files:
            failures.append("sitemap.xml: lists the 404 page")
        for rel in found:
            if rel != "404.html" and rel not in files:
                failures.append(f"sitemap.xml: {rel} is not listed")

    for w in warnings:
        print("  warning  " + w)
    for f in failures:
        print("  FAIL     " + f)
    print(f"{len(found)} pages checked: {len(failures)} failures, {len(warnings)} warnings.")
    sys.exit(1 if failures else 0)


if __name__ == "__main__":
    main()
