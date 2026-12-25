"""Offline pass over CC0 Discogs master XML. Keep no video, image, note or profile data."""

import gzip
import hashlib
import html
import re
import sys

SHA256 = "4243b6d393133f3c0867c5cd74cbae950140d20c9c08bd9be5c465ab099e40fb"


def masters(path):
    with open(path, "rb") as binary:
        assert hashlib.file_digest(binary, "sha256").hexdigest() == SHA256
    # Dump is one master per line, except for free text inside videos and notes.
    header = re.compile(
        rb'<master id="(\d+)"><main_release>(\d+)</main_release><artists><artist><id>(\d+)</id><name>([^<]*)</name>[^\r\n]*?</artist></artists>(?:<genres>(.*?)</genres>)?(?:<styles>(.*?)</styles>)?<year>(\d+)</year><title>([^<]+)</title>'
    )

    def clean(raw):
        return " ".join(html.unescape(raw.decode()).split())

    with gzip.open(path) as f:
        for line in f:
            if not line.startswith(b"<master ") or not (m := header.match(line)):
                continue
            if line[: m.end()].count(b"<artist>") != 1 or m[3] in [b"194", b"355", b"118760"]:
                continue
            artist = re.sub(r" \(\d+\)$", "", clean(m[4]))
            artist = re.sub(r"^(.*), The$", r"The \1", artist)
            if artist.lower() in {
                "unknown artist",
                "various",
                "anonymous",
                "no artist",
                "unknown",
                "traditional",
                "",
            }:
                continue
            tags = [clean(x) for x in re.findall(b"<style>([^<]+)</style>", m[6] or b"")]
            genres = [clean(x) for x in re.findall(b"<genre>([^<]+)</genre>", m[5] or b"")]
            if tags or genres:
                yield (
                    m[1].decode(),
                    m[2].decode(),
                    m[3].decode(),
                    artist,
                    m[7].decode(),
                    clean(m[8]),
                    "|".join(genres),
                    "|".join(tags),
                )


if __name__ == "__main__":
    n = 0
    with open(sys.argv[2], "w") as f:
        for r in masters(sys.argv[1]):
            print(*r, sep="\t", file=f)
            n += 1
    print(n)
