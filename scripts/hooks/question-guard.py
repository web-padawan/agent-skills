#!/usr/bin/env python3
# No-op. hooks.json no longer runs this hook. A session that started before 0ee1916 still
# runs it from its snapshot of the old hooks.json. A missing file exits 2, and exit 2
# blocks AskUserQuestion. Delete this file when no such session runs.
import sys

sys.exit(0)
