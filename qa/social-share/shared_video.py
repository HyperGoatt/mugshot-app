"""Admission for public videos explicitly shared during a paired development test."""
from __future__ import annotations

from dataclasses import dataclass
import http.client
import math
import re
from urllib.parse import urlsplit

IG = "https://www.instagram.com"
TT = "https://www.tiktok.com"
IG_NAME = r"[a-zA-Z0-9_][a-zA-Z0-9_.]{0,29}"
CODE = r"[a-zA-Z0-9_-]{1,128}"
ROUTES = {"accounts", "direct", "explore", "stories", "share", "login", "reel", "reels", "p", "tv"}


def redirect(source):
    """Inspect one standard platform redirect. Never follow an unchecked Location."""
    url = urlsplit(source)
    connection = http.client.HTTPSConnection(url.hostname, timeout=7)
    try:
        connection.request("HEAD", url.path)
        reply = connection.getresponse()
        if reply.status not in {301, 302, 303, 307, 308}:
            raise ValueError("No public video redirect")
        return reply.getheader("Location") or ""
    finally:
        connection.close()


def valid_creator(name):
    return (isinstance(name, str) and re.fullmatch(IG_NAME, name) and
            ".." not in name and not name.endswith(".") and name.lower() not in ROUTES)


@dataclass(frozen=True)
class Post:
    source: str
    platform: str
    post_id: str = ""
    creator: str = ""

    @classmethod
    def parse(cls, source):
        # The app has already removed tracking parameters, normalized hosts and
        # rejected mixed shares. Recheck the exact wire format independently.
        if isinstance(source, str) and 1 <= len(source) <= 512:
            ig = re.fullmatch(re.escape(IG) + rf"/reel/({CODE})", source)
            if ig:
                return cls(source, "Instagram", ig[1])
            if re.fullmatch(re.escape(IG) + rf"/share/(?:reel/)?{CODE}", source):
                return cls(source, "Instagram")
            tt = re.fullmatch(re.escape(TT) + r"/@([A-Za-z0-9_.-]{1,64})/video/([0-9]{1,32})", source)
            if tt:
                return cls(source, "TikTok", tt[2], tt[1])
            if re.fullmatch(rf"https://(?:www\.tiktok\.com/t|v[mt]\.tiktok\.com)/{CODE}", source):
                return cls(source, "TikTok")
        raise ValueError("Expected one normalized video link")

    def resolve(self):
        if self.post_id:
            return self
        location = redirect(self.source)
        if len(location) > 8192 or any(ord(c) < 32 for c in location):
            raise ValueError("Invalid redirect")
        dest = location.split("?", 1)[0].split("#", 1)[0].removesuffix("/")
        if self.platform == "Instagram":
            match = re.fullmatch(rf"https://(?:www\.|m\.)?instagram\.com/(?:({IG_NAME})/)?reels?/({CODE})", dest)
            if not match or (match[1] and not valid_creator(match[1])):
                raise ValueError("Expected a public Reel")
            dest = IG + "/reel/" + match[2]
        else:
            dest = re.sub(r"^https://(?:m\.)?tiktok\.com/", TT + "/", dest)
        target = Post.parse(dest)
        if not target.post_id or target.platform != self.platform:
            raise ValueError("Unexpected destination")
        return target

    def canonical(self, info):
        """Require a matching public video and creator before even an early result."""
        duration = info.get("duration")
        if (not self.post_id or info.get("extractor_key") != self.platform or
                str(info.get("id")) != self.post_id or info.get("_type", "video") != "video" or
                "entries" in info or info.get("availability") not in (None, "public") or
                info.get("is_live") or info.get("live_status") not in (None, "not_live") or
                (duration is not None and (type(duration) not in (int, float) or
                                          not math.isfinite(duration) or duration <= 0))):
            raise ValueError("Not a matching public video")
        if self.platform == "TikTok":
            if info.get("uploader") != self.creator:
                raise ValueError("Unexpected creator")
            return self.source
        name = info.get("channel")
        if not valid_creator(name):
            raise ValueError("Invalid creator")
        return f"{IG}/{name}/reel/{self.post_id}"
