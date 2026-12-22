import hashlib
import json
import re
import unittest
import xml.etree.ElementTree as ET
from html.parser import HTMLParser
from urllib.parse import urljoin, urlsplit

from www.build import ROOT, WWW, build_files


class ResourceLinks(HTMLParser):
    def __init__(self):
        super().__init__()
        self.urls = []

    def handle_starttag(self, tag, attrs):
        for name, value in attrs:
            if name in ("href", "src") and value:
                self.urls.append(value)


class SearchMetadataTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.files = build_files()
        # 404.html is served for any address, so it has no address of its own.
        cls.pages = {
            path: content for path, content in cls.files.items()
            if path.endswith(".html") and path != "404.html"
        }

    def test_html_pages_have_unique_search_metadata(self):
        titles = []
        descriptions = []
        for path, source in self.pages.items():
            title = re.search(r"<title>(.*?)</title>", source, re.S)
            description = re.search(
                r'<meta name="description" content="(.*?)">', source, re.S)
            self.assertIsNotNone(title, path)
            self.assertIsNotNone(description, path)
            titles.append(title.group(1))
            descriptions.append(description.group(1))
            self.assertLessEqual(len(title.group(1)), 70, path)
            self.assertGreaterEqual(len(description.group(1)), 50, path)
            self.assertLessEqual(len(description.group(1)), 160, path)
            self.assertNotRegex(description.group(1), r"(?:\.\.\.|\s[,.])$")

            canonical = re.search(
                r'<link rel="canonical" href="(.*?)">', source, re.S)
            self.assertIsNotNone(canonical, path)
            self.assertTrue(canonical.group(1).startswith(
                "https://zokor.dolphlabs.com/"), path)
            self.assertIn(
                '<meta property="og:url" content="%s">' % canonical.group(1),
                source, path)
            self.assertIn('<meta property="og:title" content="%s">' %
                          title.group(1), source, path)
            self.assertIn('<meta name="twitter:title" content="%s">' %
                          title.group(1), source, path)
            # The version makes X and others fetch a card that changed.
            card = self.files["assets/zokor-card-1200x630.jpg"]
            address = ("https://zokor.dolphlabs.com/assets/"
                       "zokor-card-1200x630.jpg?v=" +
                       hashlib.sha256(card).hexdigest()[:10])
            for tag in ('property="og:image"', 'name="twitter:image"'):
                self.assertIn('<meta %s content="%s">' % (tag, address),
                              source, path)

        self.assertEqual(len(titles), len(set(titles)))
        self.assertEqual(len(descriptions), len(set(descriptions)))

    def test_sitemap_contains_the_canonical_html_pages(self):
        sitemap = ET.fromstring(self.files["sitemap.xml"])
        namespace = {"s": "http://www.sitemaps.org/schemas/sitemap/0.9"}
        locations = {
            node.text for node in sitemap.findall("s:url/s:loc", namespace)
        }
        canonicals = {
            re.search(r'<link rel="canonical" href="(.*?)">', source).group(1)
            for source in self.pages.values()
        }
        self.assertEqual(locations, canonicals)
        self.assertIn("Sitemap: https://zokor.dolphlabs.com/sitemap.xml",
                      self.files["robots.txt"])

    def test_links_and_sitemap_use_cloudflare_extensionless_routes(self):
        homepage = self.pages["index.html"]
        examples = self.pages["examples/index.html"]
        self.assertIn('<a class="brand" href="./">', homepage)
        self.assertIn('href="guide/first-service"', homepage)
        self.assertIn('href="./api/"', homepage)
        self.assertIn('href="../examples/hello"', examples)
        sitemap = ET.fromstring(self.files["sitemap.xml"])
        namespace = {"s": "http://www.sitemaps.org/schemas/sitemap/0.9"}
        for location in sitemap.findall("s:url/s:loc", namespace):
            self.assertNotIn(".html", location.text)

    def test_internal_links_resolve_from_their_canonical_routes(self):
        for path, source in self.pages.items():
            canonical = re.search(
                r'<link rel="canonical" href="(.*?)">', source).group(1)
            parser = ResourceLinks()
            parser.feed(source)
            for target in parser.urls:
                resolved = urlsplit(urljoin(canonical, target))
                if resolved.netloc != "zokor.dolphlabs.com" or not resolved.path:
                    continue
                self.assertFalse(resolved.path.endswith(".html"),
                                 "%s links to a redirecting .html URL: %s" %
                                 (path, target))
                route = resolved.path.lstrip("/")
                if not route:
                    route = "index.html"
                elif route.endswith("/"):
                    route += "index.html"
                elif route not in self.files and route + ".html" in self.files:
                    route += ".html"
                exists = route in self.files or (ROOT / "docs" / route).is_file()
                self.assertTrue(exists, "%s -> %s (%s)" % (path, target, route))

    def test_section_links_land_on_a_section(self):
        ids = {path: set(re.findall(r'\sid="([^"]+)"', source))
               for path, source in self.pages.items()}
        checked = 0
        for path, source in self.pages.items():
            canonical = re.search(
                r'<link rel="canonical" href="(.*?)">', source).group(1)
            parser = ResourceLinks()
            parser.feed(source)
            for href in parser.urls:
                target = urlsplit(urljoin(canonical, href))
                if (target.netloc != "zokor.dolphlabs.com" or
                        not target.fragment):
                    continue
                route = target.path.lstrip("/")
                if not route or route.endswith("/"):
                    route += "index.html"
                elif route + ".html" in self.pages:
                    route += ".html"
                self.assertIn(target.fragment, ids.get(route, set()),
                              "%s -> %s" % (path, href))
                checked += 1
        self.assertGreater(checked, 500)

    def test_search_results_open_pages_and_sections_that_exist(self):
        ids = {path: set(re.findall(r'\sid="([^"]+)"', source))
               for path, source in self.pages.items()}
        entries = json.loads(self.files["search.json"])
        self.assertGreater(len(entries), 500)
        for entry in entries:
            page, _, fragment = entry["u"].partition("#")
            route = (page + "index.html" if not page or page.endswith("/")
                     else page + ".html")
            self.assertIn(route, self.pages, entry["u"])
            if fragment:
                self.assertIn(fragment, ids[route], entry["u"])

    def test_docs_name_only_symbols_the_framework_has(self):
        api = (ROOT / "docs" / "api.txt").read_text(encoding="utf-8")
        for page in sorted((WWW / "content").glob("*.md")):
            text = page.read_text(encoding="utf-8")
            for name in set(re.findall(r"\bzokor\.([a-zA-Z_]\w*)", text)):
                if name in ("dolphlabs", "project", "json"):
                    continue
                self.assertRegex(api, r"\b%s\b" % re.escape(name),
                                 "%s names zokor.%s" % (page.name, name))

    def test_code_uses_the_current_way_to_name_an_error(self):
        # `else |e| {` since slang 0.3.0, not `else let e = err_of(r) {`.
        sources = list((WWW / "content").glob("*.md"))
        sources += (WWW / "demo").rglob("*.sl")
        sources += (ROOT / "examples").rglob("*.sl")
        sources += (ROOT / "cmd/zokor/templates").rglob("*.sl")
        sources += [ROOT / "README.md", ROOT / "docs/llms-small.txt"]
        for path in sources:
            self.assertNotRegex(path.read_text(encoding="utf-8"),
                                r"else let \w+ = err_of", str(path))

    def test_old_guide_addresses_redirect_to_pages(self):
        rules = [line.split() for line in
                 self.files["_redirects"].splitlines()
                 if line and not line.startswith("#")]
        self.assertGreaterEqual(len(rules), 6)
        for source, target, status in rules:
            self.assertEqual(status, "301")
            old, new = [path.lstrip("/") if path.endswith(".md")
                        else path.lstrip("/") + ".html"
                        for path in (source, target)]
            self.assertNotIn(old, self.files, "%s still exists" % source)
            self.assertIn(new, self.files, target)

    def test_styles_scripts_and_icons_carry_the_version_of_their_content(self):
        for path, source in self.files.items():
            if not path.endswith(".html"):
                continue
            parser = ResourceLinks()
            parser.feed(source)
            found = set()
            for url in parser.urls:
                target = urlsplit(url)
                if target.netloc or not re.search(
                        r"\.(css|js|svg|png)$", target.path):
                    continue
                name = re.sub(r"^(\.{0,2}/)+", "", target.path)
                content = self.files[name]
                if isinstance(content, str):
                    content = content.encode("utf-8")
                self.assertEqual(
                    target.query,
                    "v=" + hashlib.sha256(content).hexdigest()[:10],
                    "%s -> %s" % (path, url))
                found.add(name)
            self.assertLessEqual({"style.css", "app.js"}, found, path)

    def test_the_readme_links_to_pages_that_exist(self):
        readme = (ROOT / "README.md").read_text(encoding="utf-8")
        links = re.findall(
            r"https://zokor\.dolphlabs\.com/([\w/-]+)", readme)
        self.assertGreater(len(links), 10)
        for link in links:
            route = link + ("index.html" if link.endswith("/") else ".html")
            self.assertIn(route, self.pages, link)

    def test_the_not_found_page_works_at_any_depth(self):
        page = self.files["404.html"]
        self.assertIn('<meta name="robots" content="noindex">', page)
        parser = ResourceLinks()
        parser.feed(page)
        for url in parser.urls:
            self.assertRegex(url, r"^(/|https://|#)", url)

    def test_machine_readable_alternates_are_available_but_not_indexed(self):
        headers = self.files["_headers"]
        for rule in ("/*.md", "/*.txt", "/*.json"):
            block = headers.split(rule, 1)[1].split("\n\n", 1)[0]
            self.assertIn("X-Robots-Tag: noindex", block)
        self.assertIn("Content-Type: text/plain; charset=utf-8", headers)
        self.assertIn("Access-Control-Allow-Origin: *", headers)

    def test_homepage_has_valid_source_code_structured_data(self):
        homepage = self.pages["index.html"]
        block = re.search(
            r'<script type="application/ld\+json">(.*?)</script>',
            homepage, re.S)
        self.assertIsNotNone(block)
        data = json.loads(block.group(1))
        entities = data["@graph"]
        source_code = next(item for item in entities
                           if item["@type"] == "SoftwareSourceCode")
        self.assertEqual(source_code["name"], "Zokor")
        self.assertEqual(source_code["url"], "https://zokor.dolphlabs.com/")
        self.assertEqual(source_code["codeRepository"],
                         "https://github.com/dolphlabs/zokor")


if __name__ == "__main__":
    unittest.main()
