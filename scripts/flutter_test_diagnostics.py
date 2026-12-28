import sys

path = sys.argv[1]
with open(path, encoding="utf-8", errors="replace") as stream:
    lines = stream.read().splitlines()

names = (
    "interaction_motion_test.dart",
    "suggest_friends_screen_test.dart",
    "status_screen_grid_test.dart",
)
indices = [
    i
    for i, line in enumerate(lines)
    if "[E]" in line and any(name in line for name in names)
]
for index in indices:
    start = max(0, index - 24)
    end = min(len(lines), index + 25)
    details = " || ".join(
        line.strip() for line in lines[start:end] if line.strip()
    )
    if len(details) > 1800:
        details = details[-1800:]
    details = details.replace("%", "%25").replace("\r", "")
    print("::error::" + details)
