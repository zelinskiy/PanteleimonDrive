#!/usr/bin/env bash
# Starts the VM stand in tmux session "rover": window "renode" (bay firmware), window "cc" (cc_commands.py).
# Attach: tmux attach -t rover    Stop: tmux kill-session -t rover
set -euo pipefail

REPO="$(cd "$(dirname "$0")/.." && pwd)"
SESSION=rover

if tmux has-session -t "$SESSION" 2>/dev/null; then
    echo "session $SESSION already runs: tmux attach -t $SESSION"
    exit 0
fi

ip link show vcan0 >/dev/null 2>&1 || { echo "vcan0 missing (sudo systemctl start panteleimon-vcan)" >&2; exit 1; }
make -C "$REPO/firmware/bay" clean all

PY=python3
[ -x "$REPO/cc_py/.venv/bin/python3" ] && PY="$REPO/cc_py/.venv/bin/python3"

tmux new-session -d -s "$SESSION" -n renode -c "$REPO/firmware/bay" \
    "renode --disable-gui --console sim/bay_vm.resc; read -r -p 'renode exited, Enter to close'"
tmux new-window -t "$SESSION" -n cc -c "$REPO/cc_py" \
    "$PY cc_commands.py --mavlink-in udpin:0.0.0.0:14580 --can vcan0; read -r -p 'cc exited, Enter to close'"
echo "started: tmux attach -t $SESSION"
