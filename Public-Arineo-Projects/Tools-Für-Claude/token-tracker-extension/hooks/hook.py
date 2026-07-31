#!/usr/bin/env python3
"""
Claude Code Stop/SubagentStop Hook
Reads token usage from the session transcript and appends to token-log.json.
"""
import json
import sys
import os
from datetime import datetime

TRACKER_DIR = os.path.expanduser('~/token-tracker')
LOG_FILE = os.path.join(TRACKER_DIR, 'token-log.json')


def get_last_usage(transcript_path):
    if not transcript_path or not os.path.exists(transcript_path):
        return None
    try:
        with open(transcript_path, 'r', encoding='utf-8') as f:
            lines = f.readlines()
        for line in reversed(lines):
            try:
                d = json.loads(line.strip())
                msg = d.get('message', {})
                if msg.get('role') == 'assistant' and msg.get('usage'):
                    return msg['usage']
            except Exception:
                continue
    except Exception:
        pass
    return None


def main():
    try:
        data = json.load(sys.stdin)
    except Exception:
        sys.exit(0)

    hook_event = data.get('hook_event_name', '')
    transcript_path = data.get('transcript_path', '')
    cwd = data.get('cwd', '')
    project = os.path.basename(cwd.rstrip('/\\')) if cwd else 'Unbekannt'
    source = 'subagent' if 'Subagent' in hook_event else 'main'

    usage = get_last_usage(transcript_path)
    if not usage:
        sys.exit(0)

    input_tokens = usage.get('input_tokens', 0)
    output_tokens = usage.get('output_tokens', 0)
    cache_read = usage.get('cache_read_input_tokens', 0)
    cache_create = usage.get('cache_creation_input_tokens', 0)
    total_input = input_tokens + cache_read + cache_create
    total = total_input + output_tokens

    entry = {
        'time': datetime.now().strftime('%Y-%m-%d %H:%M:%S'),
        'total': total,
        'total_input': total_input,
        'output': output_tokens,
        'cache_read': cache_read,
        'cache_create': cache_create,
        'source': source,
        'project': project,
        'engine': 'claude',
    }

    os.makedirs(TRACKER_DIR, exist_ok=True)

    try:
        with open(LOG_FILE, 'r', encoding='utf-8') as f:
            log = json.load(f)
        if not isinstance(log, list):
            log = []
    except Exception:
        log = []

    log.append(entry)

    with open(LOG_FILE, 'w', encoding='utf-8') as f:
        json.dump(log, f, indent=2, ensure_ascii=False)


if __name__ == '__main__':
    main()
