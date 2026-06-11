#!/usr/bin/env python3
"""
Claude Code PostToolUse Hook
Records which tool was called and appends to tool-log.json.
"""
import json
import sys
import os
from datetime import datetime

TRACKER_DIR = os.path.expanduser('~/token-tracker')
TOOL_FILE = os.path.join(TRACKER_DIR, 'tool-log.json')


def main():
    try:
        data = json.load(sys.stdin)
    except Exception:
        sys.exit(0)

    tool_name = data.get('tool_name', 'Unknown')

    entry = {
        'time': datetime.now().strftime('%Y-%m-%d %H:%M:%S'),
        'tool': tool_name,
    }

    os.makedirs(TRACKER_DIR, exist_ok=True)

    try:
        with open(TOOL_FILE, 'r', encoding='utf-8') as f:
            log = json.load(f)
        if not isinstance(log, list):
            log = []
    except Exception:
        log = []

    log.append(entry)

    with open(TOOL_FILE, 'w', encoding='utf-8') as f:
        json.dump(log, f, indent=2, ensure_ascii=False)


if __name__ == '__main__':
    main()
