"""Export single-tool demonstrations from former wording tests for a phone model.

Only an explicit label can supply the call. Omit ambiguous labels, conversations
and any listener line in the three comparison suites. No account data or music.
"""
from collections import defaultdict
import json
from pathlib import Path
import re
import unicodedata

HERE = Path(__file__).resolve().parent


def rows(path):
    for line in path.read_text().splitlines():
        if line.strip() and not line.startswith("#"):
            yield line.split("|")


def normalized(text):
    return "".join(c for c in unicodedata.normalize("NFKC", text).casefold() if c.isalnum())


def demonstrations():
    held_out = set()
    for path in (HERE / "unseen.txt", HERE.parent / "dj/requests/release.txt", HERE.parent / "dj/requests/queue.txt"):
        for _, seed, words, _ in rows(path):
            for line in [*words.split(" >> "), "play " + seed.replace(" / ", " by ")]:
                held_out.add(normalized(line))

    calls = defaultdict(set)
    for _, seed, words, label in rows(HERE / "wording.txt"):
        if ">>" in words or normalized(words) in held_out:
            continue
        if label in {"skip", "pause", "resume", "louder", "quieter", "likeSong", "unlikeSong",
                     "previous", "restart", "undo", "privateOn", "dislike", "mix", "surprise"}:
            action, value = label, ""
        elif match := re.fullmatch(r"(player|chat|about|app) ([\w. -]+)", label):
            action, value = match.groups()
            if action == "about":
                action = "songFacts"
                if value == "last line":
                    value = "line"
        else:
            continue
        calls[(bool(seed), words)].add((action, value))

    for (playing, words), options in calls.items():
        if len(options) != 1:
            continue
        action, value = options.pop()
        scene = "Music is playing." if playing else ""
        yield {"input": f"{scene}\nListener: {words}", "output": {"calls": [{"action": action, "value": value}]}}


if __name__ == "__main__":
    for sample in demonstrations():
        print(json.dumps(sample, ensure_ascii=False))
