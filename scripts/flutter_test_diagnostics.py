"""Temporary CI helper: turn Flutter's JSON test events into annotations."""

import json
import sys

path = sys.argv[1]
names = {}
errors = {}
prints = {}
failures = set()

with open(path, encoding="utf-8", errors="replace") as stream:
    for line in stream:
        try:
            event = json.loads(line)
        except json.JSONDecodeError:
            continue
        event_type = event.get("type")
        test_id = event.get("testID")
        if event_type == "testStart":
            test = event.get("test") or {}
            names[test.get("id")] = test.get("name", str(test.get("id")))
        elif event_type == "start":
            names[test_id] = event.get("name", str(test_id))
        elif event_type == "error":
            errors.setdefault(test_id, []).append(
                str(event.get("error") or "Test error")
            )
            if event.get("stackTrace"):
                errors[test_id].append(str(event["stackTrace"]))
            failures.add(test_id)
        elif event_type == "print":
            prints.setdefault(test_id, []).append(str(event.get("message") or ""))
        elif event_type == "testDone" or event_type == "done":
            if event.get("result") == "failure":
                failures.add(test_id)

for test_id in sorted(failures, key=lambda value: str(value)):
    name = names.get(test_id, str(test_id))
    details = "\n".join(
        errors.get(test_id, []) + prints.get(test_id, [])
    ) or "No error event was emitted"
    if len(details) > 12000:
        details = details[:6000] + "\n... truncated ...\n" + details[-6000:]
    details = " | ".join(details.splitlines())
    details = details.replace("%", "%25").replace("\r", "")
    if len(details) > 12000:
        details = details[-12000:]
    print("::error::" + name + ": " + details)
