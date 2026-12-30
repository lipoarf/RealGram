"""How many people use RealGram, from a terminal: python usage.py [days].

Reads the same counters the app writes (see «Счётчик установок» in README.md) and prints them as a table. Nothing is
sent: these are `get` requests, they do not add to any number.
"""
import json
import sys
import urllib.request
from datetime import date, timedelta

NAMESPACE = "realgram.lipoarf"
BASE = "https://abacus.jasoncameron.dev"


def value(path):
    """The number a counter holds, or None when it does not answer."""
    try:
        with urllib.request.urlopen(f"{BASE}/{path}", timeout=20) as answer:
            return json.load(answer)["value"]
    except Exception:
        return None


def main():
    days = int(sys.argv[1]) if len(sys.argv) > 1 else 7
    today = date.today()
    counters = [(day, value(f"get/{NAMESPACE}/active-{day.isoformat()}")) for day in (today - timedelta(days=index) for index in range(days))]
    installs = value(f"get/{NAMESPACE}/installs")
    numbers = [count for _, count in counters if count is not None]
    print("| Счётчик | Число |")
    print("| --- | --- |")
    print(f"| Установок всего | {'нет ответа' if installs is None else installs} |")
    if counters:
        print(f"| Открывали сегодня | {'нет ответа' if counters[0][1] is None else counters[0][1]} |")
    if len(counters) > 1:
        print(f"| Открывали вчера | {'нет ответа' if counters[1][1] is None else counters[1][1]} |")
    print(f"| Запусков за {days} дн. | {sum(numbers) if numbers else 'нет ответа'} |")
    print()
    for day, count in counters:
        if count is not None:
            print(f"- {day.isoformat()}: {count}")
    print()
    print(f"Счётчики: {BASE}/get/{NAMESPACE}/installs и {BASE}/get/{NAMESPACE}/active-<день>")
    return 0


sys.exit(main())
