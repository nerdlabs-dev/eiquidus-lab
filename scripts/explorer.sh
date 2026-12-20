#!/bin/bash
# Runs this explorer by hand. Nothing here starts by itself or at boot, and it
# never starts or stops the coin's wallet: start the wallet (and MongoDB)
# yourself and let the wallet catch up first.
#
#   ./explorer.sh check    is the wallet running, caught up, and does the
#                          explorer's login to it work?
#   ./explorer.sh run      run the website in this terminal (see its output;
#                          Ctrl+C stops it)
#   ./explorer.sh start    run the website in the background (log: explorer.log)
#   ./explorer.sh stop     stop the website (and the updater)
#   ./explorer.sh sync     add new blocks to the explorer now, showing progress
#   ./explorer.sh updater  keep adding new blocks every minute in the
#                          background (log: sync.log); "stop" ends it too
#   ./explorer.sh status   what's running, and the last lines of its logs
#
# The coin's details (wallet program, data folder) are in coin.env, written by
# setup-explorer.sh; the website's are in settings.json.

cd "$(dirname "$(readlink -f "$0")")/.." 2>/dev/null || exit 1
[ -f settings.json ] || { echo "No settings.json here ($PWD)."; exit 1; }
[ -f coin.env ] && . ./coin.env
NODE=$(command -v node) || { echo "Node.js is not installed."; exit 1; }

# a few values from settings.json (comments and all)
setting() {   # $1 = section, $2 = key
    python3 - "$1" "$2" <<'PY'
import re, sys
s = open("settings.json").read()
m = re.search(r'"%s"\s*:\s*\{' % sys.argv[1], s)
if m:
    part = s[m.end():s.index("}", m.end())]
    k = re.search(r'"%s"\s*:\s*("([^"]*)"|(\d+))' % sys.argv[2], part)
    if k: print(k.group(2) if k.group(2) is not None else k.group(3))
PY
}
WEB_PORT=$(setting webserver port)
RPC_USER=$(setting wallet username)
RPC_PASS=$(setting wallet password)
RPC_HOST=$(setting wallet host); RPC_HOST=${RPC_HOST:-127.0.0.1}
RPC_PORT=$(setting wallet port)

running() { [ -f "$1" ] && kill -0 "$(cat "$1")" 2>/dev/null; }

rpc() {   # $1 = method; prints the result, or ERROR:<reason>
    local out code
    out=$(curl -s -m 10 -w '\n%{http_code}' --user "$RPC_USER:$RPC_PASS" \
          -H 'Content-Type: text/plain' --data-binary "{\"method\":\"$1\",\"params\":[]}" \
          "http://$RPC_HOST:$RPC_PORT/" 2>/dev/null)
    code=${out##*$'\n'}; out=${out%$'\n'*}
    case "$code" in
        200) python3 -c 'import json,sys; print(json.loads(sys.stdin.read())["result"])' <<<"$out" ;;
        401|403) echo "ERROR:login" ;;
        000) echo "ERROR:noanswer" ;;
        *)   echo "ERROR:http $code $(echo "$out" | head -c 200)" ;;
    esac
}

check() {
    if command -v systemctl >/dev/null && ! systemctl is-active -q mongod 2>/dev/null && ! pgrep -x mongod >/dev/null; then
        echo "MongoDB is NOT running. Start it first: sudo systemctl start mongod"
    fi
    echo "Wallet RPC: $RPC_HOST:$RPC_PORT, user '$RPC_USER' (from settings.json)"
    if [ -n "${DAEMON:-}" ]; then
        if pgrep -x "$DAEMON" >/dev/null; then
            echo "  $DAEMON is running (pid $(pgrep -x "$DAEMON" | tr '\n' ' '))"
        else
            echo "  $DAEMON is NOT running. Start your wallet first."
        fi
    fi
    local count; count=$(rpc getblockcount)
    case "$count" in
        ERROR:login)
            echo "  LOGIN FAILED: the wallet refused the user/password in settings.json."
            [ -n "${DATA_DIR:-}" ] && echo "  Compare them with rpcuser/rpcpassword in $DATA_DIR/$CONF_NAME (the wallet uses the first of each)."
            return 1 ;;
        ERROR:noanswer)
            echo "  NO ANSWER on port $RPC_PORT: the wallet isn't running, is still loading, or uses another rpcport."
            [ -n "${DATA_DIR:-}" ] && echo "  Last wallet log lines ($DATA_DIR/debug.log):" && tail -n 3 "$DATA_DIR/debug.log" 2>/dev/null | sed 's/^/    /'
            return 1 ;;
        ERROR:*)
            echo "  WALLET ERROR: ${count#ERROR:}"
            return 1 ;;
    esac
    local peers; peers=$(rpc getconnectioncount)
    echo "  login OK: the wallet has $count blocks and ${peers#ERROR:*} peers"
    local api
    api=$(curl -s -m 5 "http://127.0.0.1:$WEB_PORT/api/getblockcount" 2>/dev/null)
    if [ -n "$api" ]; then
        echo "  explorer website: up on port $WEB_PORT"
    else
        echo "  explorer website: not answering on port $WEB_PORT"
    fi
    return 0
}

stop_pidfile() {   # $1 = pid file, $2 = name
    if running "$1"; then
        local pid; pid=$(cat "$1")
        kill -INT -- -"$pid" 2>/dev/null || kill -INT "$pid"
        for i in $(seq 1 30); do kill -0 "$pid" 2>/dev/null || break; sleep 1; done
        kill -0 "$pid" 2>/dev/null && kill -9 -- -"$pid" 2>/dev/null
        echo "$2: stopped"
    else
        echo "$2: not running"
    fi
    rm -f "$1"
}

clear_stale_locks() {   # a lock left by an update that was cut off blocks every later one
    for f in tmp/index.pid tmp/peers.pid; do
        if [ -f "$f" ] && ! kill -0 "$(cat "$f")" 2>/dev/null; then
            rm -f "$f"; echo "(removed a stale $f)"
        fi
    done
    return 0
}

case "${1:-status}" in
    check)
        check ;;
    run)
        running explorer.pid && { echo "It is already running in the background; ./explorer.sh stop first."; exit 1; }
        check || echo "(starting anyway)"
        "$NODE" scripts/prestart.js || exit 1
        echo "Website on port $WEB_PORT. Ctrl+C stops it."
        exec "$NODE" --stack-size=10000 ./bin/cluster ;;
    start)
        if running explorer.pid; then echo "website: already running"; exit 0; fi
        check || echo "(starting anyway)"
        [ -f explorer.log ] && mv -f explorer.log explorer.log.old
        "$NODE" scripts/prestart.js >> explorer.log 2>&1
        setsid nohup "$NODE" --stack-size=10000 ./bin/cluster >> explorer.log 2>&1 < /dev/null &
        echo $! > explorer.pid
        echo "website: started on port $WEB_PORT (log: $PWD/explorer.log)" ;;
    stop)
        stop_pidfile updater.pid "updater"
        stop_pidfile explorer.pid "website"
        clear_stale_locks ;;
    sync)
        check || exit 1
        clear_stale_locks
        "$NODE" scripts/sync.js update ;;
    updater)
        if running updater.pid; then echo "updater: already running"; exit 0; fi
        clear_stale_locks
        [ -f sync.log ] && mv -f sync.log sync.log.old
        setsid nohup bash -c '
            n=0
            while true; do
                "$0" scripts/sync.js update
                [ $((n % 5)) = 0 ] && "$0" scripts/sync.js peers
                n=$((n + 1))
                sleep 60
            done' "$NODE" >> sync.log 2>&1 < /dev/null &
        echo $! > updater.pid
        echo "updater: started, new blocks every minute and peers every 5 (log: $PWD/sync.log)" ;;
    status)
        echo "website: $(running explorer.pid && echo running || echo 'not running (or started another way)'), port $WEB_PORT"
        echo "updater: $(running updater.pid && echo running || echo 'not running (or run from cron)')"
        check
        if [ -f explorer.log ]; then echo "--- explorer.log"; tail -n 5 explorer.log; fi
        if [ -f sync.log ]; then echo "--- sync.log"; grep -v '^$' sync.log | tail -n 5; fi ;;
    *)
        sed -n '2,18p' "$0" | sed 's/^# \{0,1\}//' ;;
esac
