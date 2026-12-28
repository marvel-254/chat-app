"""Temporary CI helper: turn Flutter's JSON test events into annotations."""

import json
import sys

path = sys.argv[1]
names = {}
errors = {}
failures = []

with open(path, encoding="utf-8", errors="replace") as stream:
    for line in stream:
        try:
            event = json.loads(line)
        except json.JSONDecodeError:
            continue
        test_id = event.get("testID")
        if event.get("type") == "start":
            names[test_id] = event.get("name", str(test_id))
        elif event.get("type") == "error":
            errors.setdefault(test_id, []).append(
                str(event.get("error") or "Test error")
            )
            if event.get("stackTrace"):
                errors[test_id].append(str(event["stackTrace"]))
        elif event.get("type") == "done" and event.get("result") == "failure":
            failures.append(test_id)

for test_id in failures:
    name = names.get(test_id, str(test_id))
    details = "\n".join(errors.get(test_id, [])) or "No error event was emitted"
    details = " | ".join(details.splitlines())
    details = details.replace("%", "%25").replace("\r", "")
    if len(details) > 12000:
        details = details[-12000:]
    print("::error::" + name + ": " + details)
