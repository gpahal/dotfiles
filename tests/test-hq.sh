#!/bin/bash
# os: ubuntu

# hq: only reviewed code merges, once, and nothing goes live without your yes. Killed at any moment, it
# starts and merges nothing twice. Deleting a manager deletes only what is its own, and a backup or
# restore never loses records. Names run only those tests: bash tests/test-hq.sh test_store.Backups

# shellcheck source=lib.sh
source "$(CDPATH='' cd -- "$(dirname "${BASH_SOURCE[0]}")" && pwd)/lib.sh"

export PYTHONDONTWRITEBYTECODE=1 PYTHONPATH="$REPO_DIR/ai_tools/hq/hq:$REPO_DIR/tests/hq"
if [ $# -eq 0 ]; then
    set -- discover -s "$REPO_DIR/tests/hq"
fi
assert_exit 0 /usr/bin/python3 -m unittest "$@"

test_done
