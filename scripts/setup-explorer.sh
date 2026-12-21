#!/usr/bin/env bash
# Sets up this explorer for one coin, asking before each step.
#
#   bash <(curl -fsSL https://raw.githubusercontent.com/nerdlabs-dev/eiquidus-lab/master/scripts/setup-explorer.sh) litedoge
#
# The coin's name is a file in coins/ (litedoge, flapx, ...). Run it as your
# normal user; it uses sudo only for steps you agree to.
#
# It looks at what's already on the machine first and uses it: the coin's
# wallet program and config, MongoDB, Node.js, an explorer folder, cron jobs.
# It never starts, stops or restarts the wallet, never touches cron jobs or
# explorers it didn't make, and sets up nothing that starts by itself (no
# pm2, forever or system services): you start the wallet and the explorer.
#
# YES=1 in front takes the suggested answer to every question (for testing).

set -euo pipefail
COIN="${1:-}"
EXPLORER_REPO="${EXPLORER_REPO:-https://github.com/nerdlabs-dev/eiquidus-lab}"
RAW="${EXPLORER_RAW:-https://raw.githubusercontent.com/nerdlabs-dev/eiquidus-lab/master}"

step() { printf '\n\033[1;36m==> %s\033[0m\n' "$*"; }
note() { printf '    %s\n' "$*"; }
warn() { printf '    \033[1;33m%s\033[0m\n' "$*"; }
die()  { printf '\n\033[1;31mERROR: %s\033[0m\n' "$*" >&2; exit 1; }

# ask "question" y|n  -> returns 0 for yes. The second argument is the
# suggested answer (taken on Enter, or always with YES=1).
ask() {
    local q="$1" def="$2" a
    if [ -n "${YES:-}" ] || [ ! -r /dev/tty ]; then
        printf '    %s [%s] %s\n' "$q" "$def" "$def"; [ "$def" = y ]; return
    fi
    while true; do
        if [ "$def" = y ]; then printf '    %s [Y/n] ' "$q"; else printf '    %s [y/N] ' "$q"; fi
        read -r a < /dev/tty || a=""
        a=${a:-$def}
        case "$a" in [Yy]*) return 0 ;; [Nn]*) return 1 ;; esac
    done
}
# ask_value "question" default -> echoes the answer (Enter keeps the default;
# a stray y/n, as if it were a yes/no question, also keeps it)
ask_value() {
    local q="$1" def="$2" a
    if [ -n "${YES:-}" ] || [ ! -r /dev/tty ]; then echo "$def"; return; fi
    printf '    %s (Enter = %s) ' "$q" "$def" > /dev/tty
    read -r a < /dev/tty || a=""
    case "$a" in [Yy]|[Yy][Ee][Ss]|[Nn]|[Nn][Oo]) a="" ;; esac
    echo "${a:-$def}"
}

# ---------------------------------------------------------------- the coin
[ "$(id -u)" -ne 0 ] || die "Run this as your normal user, not root (it uses sudo for the steps that need it)."
HERE=""
if [ -n "${BASH_SOURCE[0]:-}" ] && [ -f "$(dirname "${BASH_SOURCE[0]}")/../coins/README.md" ]; then
    HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
fi
list_coins() {
    if [ -n "$HERE" ]; then ls "$HERE/coins" | sed -n 's/\.env$//p' | tr '\n' ' '
    else echo "litedoge flapx"; fi
}
[ -n "$COIN" ] || die "Which coin? e.g.: ... setup-explorer.sh litedoge   (coins: $(list_coins))"
case "$COIN" in *[!a-z0-9-]*) die "coin names are lowercase letters, digits and dashes" ;; esac
PROFILE=$(mktemp)
trap 'rm -f "$PROFILE"' EXIT
if [ -n "$HERE" ] && [ -f "$HERE/coins/$COIN.env" ]; then
    cp "$HERE/coins/$COIN.env" "$PROFILE"
else
    curl -fsSL "$RAW/coins/$COIN.env" -o "$PROFILE" 2>/dev/null || die "no coin called '$COIN' (coins: $(list_coins))"
fi
. "$PROFILE"
CONF="$DATA_DIR/$CONF_NAME"

printf '\n\033[1m%s explorer setup\033[0m\n' "$COIN_NAME"

# ---------------------------------------------------------------- look around
step "What's on this machine"
FOUND_DAEMON=""
for p in "$(command -v "$DAEMON" 2>/dev/null || true)" "$HOME/$DAEMON" /usr/local/bin/"$DAEMON" "$WALLET_SRC/src/$DAEMON" $HOME/*/src/"$DAEMON" $HOME/*/"$DAEMON"; do
    if [ -n "$p" ] && [ -x "$p" ] && [ -f "$p" ]; then FOUND_DAEMON="$p"; break; fi
done
note "$DAEMON program:   ${FOUND_DAEMON:-not found}"
if pgrep -x "$DAEMON" >/dev/null; then
    note "$DAEMON running:   yes, pid $(pgrep -x "$DAEMON" | tr '\n' ' ')(user $(ps -o user= -p "$(pgrep -x "$DAEMON" | head -1)"))"
else
    note "$DAEMON running:   no"
fi
note "wallet config:      $( [ -f "$CONF" ] && echo "$CONF" || echo "none ($CONF)")"
note "MongoDB:            $(command -v mongod >/dev/null && mongod --version | head -1 || echo 'not installed')"
note "Node.js:            $(command -v node >/dev/null && node -v || echo 'not installed')"
for d in "$HOME"/*/; do
    [ -f "$d/settings.json" ] && [ -f "$d/scripts/sync.js" ] || continue
    name=$(python3 -c 'import re,sys; s=open(sys.argv[1]).read(); m=re.search(r"\"coin\"\s*:\s*\{[^}]*?\"name\"\s*:\s*\"([^\"]*)\"", s, re.S); print(m.group(1) if m else "?")' "$d/settings.json" 2>/dev/null || echo "?")
    port=$(python3 -c 'import re,sys; s=open(sys.argv[1]).read(); m=re.search(r"\"webserver\"\s*:\s*\{[^}]*?\"port\"\s*:\s*(\d+)", s, re.S); print(m.group(1) if m else "?")' "$d/settings.json" 2>/dev/null || echo "?")
    note "explorer:           ${d%/} ($name, port $port)"
done
CRON_LINES=$(crontab -l 2>/dev/null | grep -v '^\s*#' | grep -v '^\s*$' || true)
if [ -n "$CRON_LINES" ]; then
    note "cron jobs:"
    echo "$CRON_LINES" | sed 's/^/        /'
else
    note "cron jobs:          none"
fi
if command -v ss >/dev/null; then
    note "ports in use:       $(ss -ltnH 2>/dev/null | awk '{print $4}' | sed 's/.*://' | sort -un | tr '\n' ' ')"
fi
note "disk:               $(df -h / | awk 'NR==2 {print $4 " free of " $2 " (" $5 " used)"}')"
if command -v mongosh >/dev/null && systemctl is-active -q mongod 2>/dev/null; then
    DBS=$(mongosh --quiet --eval 'db.adminCommand({listDatabases:1}).databases.forEach(d => { if (!["admin","config","local"].includes(d.name)) print(d.name + " " + (d.sizeOnDisk/1e9).toFixed(2) + " GB") })' 2>/dev/null || true)
    if [ -n "$DBS" ]; then
        note "MongoDB databases:"
        echo "$DBS" | sed 's/^/        /'
    fi
fi
AVAIL_GB=$(df -BG --output=avail / | tail -1 | tr -dc 0-9)
if [ "${AVAIL_GB:-0}" -lt 8 ]; then
    warn "only ${AVAIL_GB} GB free: the chain and the explorer's database need room to grow (a very long chain can need 20 GB or more)"
fi
note "Nothing below happens without a yes."

# ---------------------------------------------------------------- wallet program
step "$COIN_NAME wallet program ($DAEMON)"
DAEMON_PATH=""
if [ -n "$FOUND_DAEMON" ] && ask "Use the $DAEMON at $FOUND_DAEMON?" y; then
    DAEMON_PATH="$FOUND_DAEMON"
elif ask "Build $DAEMON from source ($WALLET_REPO, branch $WALLET_BRANCH; 10-20 minutes)?" "$( [ -z "$FOUND_DAEMON" ] && echo y || echo n)"; then
    if ask "Install the packages needed to build it (apt)?" y; then
        sudo apt-get update -q
        sudo DEBIAN_FRONTEND=noninteractive apt-get install -y -q build-essential git libssl-dev libdb++-dev \
            zlib1g-dev libminiupnpc-dev libboost-system-dev libboost-filesystem-dev \
            libboost-program-options-dev libboost-thread-dev libboost-chrono-dev
    fi
    if [ -d "$WALLET_SRC/.git" ]; then
        git -C "$WALLET_SRC" fetch -q --depth 1 origin "$WALLET_BRANCH"
        git -C "$WALLET_SRC" checkout -q -B "$WALLET_BRANCH" FETCH_HEAD
    else
        git clone -q --depth 1 -b "$WALLET_BRANCH" "$WALLET_REPO" "$WALLET_SRC"
    fi
    if [ -z "${JOBS:-}" ]; then
        JOBS=$(( $(awk '/MemAvailable/ {print int($2/1024)}' /proc/meminfo) / 900 ))
        [ "$JOBS" -ge 1 ] || JOBS=1; [ "$JOBS" -le "$(nproc)" ] || JOBS=$(nproc)
    fi
    note "building $(git -C "$WALLET_SRC" log -1 --format='%h %s') with $JOBS job(s), output in /tmp/$DAEMON-build.log"
    make -C "$WALLET_SRC/src" -f makefile.unix -j"$JOBS" USE_UPNP=0 >"/tmp/$DAEMON-build.log" 2>&1 \
        || { tail -30 "/tmp/$DAEMON-build.log"; die "the build failed (full log: /tmp/$DAEMON-build.log)"; }
    strip "$WALLET_SRC/src/$DAEMON"
    DAEMON_PATH="$WALLET_SRC/src/$DAEMON"
    if ask "Copy it to /usr/local/bin, so '$DAEMON' works from any folder?" y; then
        sudo install -m 755 "$DAEMON_PATH" "/usr/local/bin/$DAEMON"
        DAEMON_PATH="/usr/local/bin/$DAEMON"
    fi
    note "built: $DAEMON_PATH"
    pgrep -x "$DAEMON" >/dev/null && warn "your running $DAEMON is the old program; restart it yourself when it suits you"
else
    note "skipped; the explorer only needs the wallet's RPC login"
fi

# ---------------------------------------------------------------- wallet config
step "Wallet config ($CONF)"
# read a value the way the wallet does: the first line for the key, spaces trimmed
conf_get() { [ -f "$CONF" ] && sed -n "s/^[[:space:]]*$1[[:space:]]*=[[:space:]]*\(.*[^[:space:]]\)[[:space:]]*$/\1/p" "$CONF" | head -n1 || true; }
CONF_CHANGED=""
if [ ! -f "$CONF" ]; then
    if ask "There's no $CONF_NAME. Create one with RPC on, a random password and RPC for this machine only?" y; then
        mkdir -p "$DATA_DIR"
        {
            echo "# Created by setup-explorer.sh"
            echo "server=1"
            echo "listen=1"
            echo "rpcuser=$RPC_USER_DEFAULT"
            echo "rpcpassword=$(openssl rand -hex 24)"
            echo "rpcport=$RPC_PORT"
            echo "rpcallowip=127.0.0.1"
            echo "logtimestamps=1"
        } > "$CONF"
        chmod 600 "$CONF"
        CONF_CHANGED=1
        note "created"
    fi
else
    ADD=""
    [ "$(conf_get server)" = 1 ] || ADD="$ADD server=1"
    [ -n "$(conf_get rpcuser)" ] || ADD="$ADD rpcuser=$RPC_USER_DEFAULT"
    [ -n "$(conf_get rpcpassword)" ] || ADD="$ADD rpcpassword=(random)"
    if [ -z "$ADD" ]; then
        note "has server=1, rpcuser and rpcpassword: nothing to change"
    elif ask "Add$ADD to it (the explorer needs these)?" y; then
        cp "$CONF" "$CONF.bak.$(date +%Y%m%d%H%M%S)"
        [ "$(conf_get server)" = 1 ] || echo "server=1" >> "$CONF"
        [ -n "$(conf_get rpcuser)" ] || echo "rpcuser=$RPC_USER_DEFAULT" >> "$CONF"
        [ -n "$(conf_get rpcpassword)" ] || echo "rpcpassword=$(openssl rand -hex 24)" >> "$CONF"
        CONF_CHANGED=1
        note "added (the old file was backed up next to it)"
    fi
fi
RPC_USER=$(conf_get rpcuser); RPC_PASS=$(conf_get rpcpassword)
CONF_RPC_PORT=$(conf_get rpcport); CONF_RPC_PORT=${CONF_RPC_PORT:-$RPC_PORT}
if [ -n "$CONF_CHANGED" ] && pgrep -x "$DAEMON" >/dev/null; then
    warn "$DAEMON is running with the old config: restart it yourself before starting the explorer"
fi

# ---------------------------------------------------------------- MongoDB
step "MongoDB (the explorer's database)"
if command -v mongod >/dev/null; then
    note "installed: $(mongod --version | head -1)"
else
    [ "$(uname -m)" != x86_64 ] || grep -qw avx /proc/cpuinfo \
        || warn "this CPU doesn't report AVX, which MongoDB needs; in VirtualBox: VBoxManage modifyvm \"<vm>\" --cpu-profile host"
    if ask "Install MongoDB 8.0 (apt, from mongodb.org)?" y; then
        . /etc/os-release
        sudo apt-get install -y -q curl gnupg ca-certificates >/dev/null
        curl -fsSL https://pgp.mongodb.com/server-8.0.asc | sudo gpg --dearmor --yes -o /usr/share/keyrings/mongodb-server-8.0.gpg
        echo "deb [ arch=amd64,arm64 signed-by=/usr/share/keyrings/mongodb-server-8.0.gpg ] https://repo.mongodb.org/apt/ubuntu $VERSION_CODENAME/mongodb-org/8.0 multiverse" \
            | sudo tee /etc/apt/sources.list.d/mongodb-org-8.0.list >/dev/null
        sudo apt-get update -q
        sudo DEBIAN_FRONTEND=noninteractive apt-get install -y -q mongodb-org
    fi
fi
if command -v mongod >/dev/null && ! systemctl is-active -q mongod; then
    if ask "MongoDB isn't running. Start it now (the explorer needs it)?" y; then
        sudo systemctl start mongod
    fi
fi
if command -v mongod >/dev/null && [ "$(systemctl is-enabled mongod 2>/dev/null)" != enabled ]; then
    note "MongoDB doesn't start at boot: after a reboot, start it with: sudo systemctl start mongod"
    if ask "Have MongoDB start at boot instead?" n; then
        sudo systemctl enable -q mongod
    fi
fi

# ---------------------------------------------------------------- Node.js
step "Node.js"
NODE_MAJOR=$(node -v 2>/dev/null | sed 's/^v\([0-9]*\).*/\1/' || true)
if [ -n "$NODE_MAJOR" ] && [ "$NODE_MAJOR" -ge 20 ]; then
    note "installed: $(node -v)"
elif ask "Install Node.js 24 (apt, from nodesource.com)${NODE_MAJOR:+, replacing v$NODE_MAJOR}?" y; then
    curl -fsSL https://deb.nodesource.com/setup_24.x | sudo -E bash - >/dev/null
    sudo DEBIAN_FRONTEND=noninteractive apt-get install -y -q nodejs
    note "installed: $(node -v)"
fi

# ---------------------------------------------------------------- explorer
step "$COIN_NAME explorer ($EXPLORER_DIR)"
EXPLORER_DIR=$(ask_value "Explorer folder (type a path to use another)?" "$EXPLORER_DIR")
case "$EXPLORER_DIR" in /*) ;; *) EXPLORER_DIR="$HOME/$EXPLORER_DIR" ;; esac
if [ -d "$EXPLORER_DIR/.git" ]; then
    if ask "Update its code (git pull)?" y; then
        git -C "$EXPLORER_DIR" pull -q --ff-only || warn "git pull failed (local changes?); left as it is"
    fi
elif [ -e "$EXPLORER_DIR" ]; then
    die "$EXPLORER_DIR exists but isn't a git checkout of the explorer; move it or pick another folder"
elif ask "Download the explorer code into $EXPLORER_DIR?" y; then
    git clone -q --depth 1 "$EXPLORER_REPO" "$EXPLORER_DIR"
else
    die "nothing more to do without the explorer"
fi
cd "$EXPLORER_DIR"
note "code: $(git log -1 --format='%h %s')"
[ -f "$SETTINGS_TEMPLATE" ] || die "this explorer code has no $SETTINGS_TEMPLATE; update it (git pull)"

# the coin details for scripts/explorer.sh
cp "$PROFILE" coin.env
grep -q '^coin.env$' .git/info/exclude 2>/dev/null || echo "coin.env" >> .git/info/exclude

if [ -f settings.json ]; then
    note "settings.json: keeping yours"
elif ask "Create settings.json from the $COIN_NAME template?" y; then
    cp "$SETTINGS_TEMPLATE" settings.json
    chmod 600 settings.json
fi
[ -f settings.json ] || die "the explorer needs a settings.json"

setting() {   # $1 = section, $2 = key
    python3 - settings.json "$1" "$2" <<'PY'
import re, sys
s = open(sys.argv[1]).read()
m = re.search(r'"%s"\s*:\s*\{' % sys.argv[2], s)
if m:
    part = s[m.end():s.index("}", m.end())]
    k = re.search(r'"%s"\s*:\s*("([^"]*)"|(\d+))' % sys.argv[3], part)
    if k: print(k.group(2) if k.group(2) is not None else k.group(3))
PY
}
set_setting() {   # $1 = section, $2 = key, $3 = value, $4 = "num" for a number
    python3 - settings.json "$1" "$2" "$3" "${4:-}" <<'PY'
import re, sys
path, sec, key, val, num = sys.argv[1:]
s = open(path).read()
m = re.search(r'"%s"\s*:\s*\{' % sec, s)
a, b = m.end(), s.index("}", m.end())
v = val if num else '"%s"' % val.replace('\\', '\\\\').replace('"', '\\"')
part, n = re.subn(r'("%s"\s*:\s*)("[^"]*"|\d+)' % key, lambda x: x.group(1) + v, s[a:b], count=1)
if n != 1: sys.exit("settings.json: no %s.%s" % (sec, key))
open(path, "w").write(s[:a] + part + s[b:])
PY
}

# wallet login: must match the wallet's config
if [ -n "$RPC_USER" ] && [ -n "$RPC_PASS" ]; then
    S_USER=$(setting wallet username); S_PASS=$(setting wallet password); S_PORT=$(setting wallet port)
    if [ "$S_USER" = "$RPC_USER" ] && [ "$S_PASS" = "$RPC_PASS" ] && [ "$S_PORT" = "$CONF_RPC_PORT" ]; then
        note "wallet login in settings.json matches $CONF_NAME"
    else
        DIFF=""
        [ "$S_USER" = "$RPC_USER" ] || DIFF="$DIFF user"
        [ "$S_PASS" = "$RPC_PASS" ] || DIFF="$DIFF password"
        [ "$S_PORT" = "$CONF_RPC_PORT" ] || DIFF="$DIFF port($S_PORT vs $CONF_RPC_PORT)"
        warn "settings.json's wallet login differs from $CONF_NAME:$DIFF"
        if ask "Copy the user, password and port from $CONF_NAME into settings.json?" y; then
            set_setting wallet username "$RPC_USER"
            set_setting wallet password "$RPC_PASS"
            set_setting wallet port "$CONF_RPC_PORT" num
            note "copied"
        fi
    fi
else
    warn "no rpcuser/rpcpassword in $CONF_NAME: set the wallet login in settings.json yourself"
fi

# website port: not one another program already uses
CUR_PORT=$(setting webserver port); CUR_PORT=${CUR_PORT:-$WEB_PORT}
port_taken() { ss -ltnH 2>/dev/null | awk '{print $4}' | grep -q ":$1\$" && ! { [ -f explorer.pid ] && kill -0 "$(cat explorer.pid)" 2>/dev/null; }; }
NEW_PORT=$(ask_value "Website port (type a number to change it)?" "$CUR_PORT")
case "$NEW_PORT" in *[!0-9]*|"") NEW_PORT=$CUR_PORT ;; esac
while port_taken "$NEW_PORT"; do
    warn "port $NEW_PORT is already in use on this machine"
    [ -z "${YES:-}" ] || die "port $NEW_PORT is in use"
    NEW_PORT=$(ask_value "Website port (type a number)?" "$((NEW_PORT + 1))")
    case "$NEW_PORT" in *[!0-9]*|"") NEW_PORT=$((CUR_PORT + 1)) ;; esac
done
[ "$NEW_PORT" = "$(setting webserver port)" ] || { set_setting webserver port "$NEW_PORT" num; note "website port set to $NEW_PORT"; }

# database login
DB_NAME=$(setting dbsettings database); DB_USER=$(setting dbsettings user); DB_PASS=$(setting dbsettings password)

# other explorers' databases, e.g. left on a VM cloned from another coin's
if command -v mongosh >/dev/null && systemctl is-active -q mongod 2>/dev/null; then
    for other in $(mongosh --quiet --eval 'db.adminCommand({listDatabases:1}).databases.forEach(d => print(d.name))' 2>/dev/null); do
        case "$other" in admin|config|local|"$DB_NAME") continue ;; esac
        ocoin=$(mongosh "$other" --quiet --eval 'const s = db.coinstats.findOne(); print(s && s.coin ? s.coin : "")' 2>/dev/null || true)
        [ -n "$ocoin" ] || continue   # not an explorer database: leave it alone
        osize=$(mongosh --quiet --eval "print((db.getSiblingDB('$other').stats().storageSize/1e9).toFixed(2))" 2>/dev/null || echo "?")
        # is another explorer folder on this machine using it?
        used_by=""
        for d in "$HOME"/*/; do
            [ "${d%/}" = "$EXPLORER_DIR" ] && continue
            [ -f "$d/settings.json" ] && grep -q "\"database\"[[:space:]]*:[[:space:]]*\"$other\"" "$d/settings.json" && used_by="${d%/}"
        done
        if [ -n "$used_by" ]; then
            note "database '$other' ($ocoin, $osize GB) belongs to the explorer in $used_by: leaving it"
        elif ask "Database '$other' is the $ocoin explorer's ($osize GB) and no explorer here uses it (left from a cloned VM?). Delete it?" n; then
            mongosh "$other" --quiet --eval 'db.dropDatabase()' >/dev/null
            note "deleted '$other'"
        fi
    done
fi
if command -v mongosh >/dev/null && systemctl is-active -q mongod; then
    if [ "$DB_PASS" = "Nd^p2d77ceBX!L" ]; then
        DB_PASS=$(openssl rand -hex 24)
        set_setting dbsettings password "$DB_PASS"
        note "gave the database login its own password (the template's is public)"
    fi
    if ask "Create (or update) the explorer's database login '$DB_USER' on database '$DB_NAME'?" y; then
        mongosh --quiet "$DB_NAME" --eval "
          if (db.getUser('$DB_USER')) db.changeUserPassword('$DB_USER', '$DB_PASS');
          else db.createUser({ user: '$DB_USER', pwd: '$DB_PASS', roles: ['readWrite'] });
        " >/dev/null
        note "done"
    fi
else
    warn "MongoDB isn't running: database login not set up (run this again once it is)"
fi

if command -v npm >/dev/null; then
    if [ ! -d node_modules ] || ask "Install/refresh the explorer's packages (npm install, about a minute)?" n; then
        note "npm install... (log: /tmp/explorer-npm.log)"
        npm install --omit=dev --no-audit --no-fund --loglevel=error >/tmp/explorer-npm.log 2>&1 \
            || { tail -30 /tmp/explorer-npm.log; die "npm install failed (full log: /tmp/explorer-npm.log)"; }
    fi
fi

# ---------------------------------------------------------------- running it
step "Running it"
LINK="$HOME/$COIN-explorer.sh"
if [ -L "$LINK" ] || [ ! -e "$LINK" ]; then
    if ask "Add a shortcut $LINK (check / run / start / stop / sync / updater / status)?" y; then
        ln -sfn "$EXPLORER_DIR/scripts/explorer.sh" "$LINK"
    fi
fi
CMD=$( [ -L "$LINK" ] && echo "~/$COIN-explorer.sh" || echo "$EXPLORER_DIR/scripts/explorer.sh")

TAG="# $COIN-explorer"
if crontab -l 2>/dev/null | grep -q "$TAG"; then
    note "cron: these jobs from an earlier setup are there:"
    crontab -l | grep "$TAG" | sed 's/^/        /'
    if ask "Remove them (use '$CMD updater' or your own cron jobs instead)?" n; then
        crontab -l | grep -v "$TAG" | crontab -
        note "removed"
    fi
elif ask "Add cron jobs that add new blocks every minute and peers every 5 minutes? (Or run '$CMD updater' after starting the explorer.)" n; then
    NODE_BIN=$(command -v node)
    ( crontab -l 2>/dev/null || true
      echo "*/1 * * * * cd $EXPLORER_DIR && $NODE_BIN scripts/sync.js update > /dev/null 2>&1 $TAG"
      echo "*/5 * * * * cd $EXPLORER_DIR && $NODE_BIN scripts/sync.js peers > /dev/null 2>&1 $TAG"
    ) | crontab -
    note "added (your other cron jobs are unchanged)"
fi

if command -v ufw >/dev/null && sudo -n true 2>/dev/null && sudo ufw status | grep -q "Status: active"; then
    if ask "The ufw firewall is on. Open the website port $NEW_PORT and the wallet's port $P2P_PORT?" y; then
        sudo ufw allow "$NEW_PORT/tcp" >/dev/null; sudo ufw allow "$P2P_PORT/tcp" >/dev/null
    fi
fi

# ---------------------------------------------------------------- done
IP=$(hostname -I 2>/dev/null | awk '{print $1}')
step "Done"
cat <<EOF
    Nothing was started. When your $COIN_NAME wallet is running and caught up:

      $CMD check      is the wallet up, and does the explorer's login work?
      $CMD run        run the website here and watch its output (Ctrl+C stops)
      $CMD start      ...or in the background (log: $EXPLORER_DIR/explorer.log)
      $CMD sync       add the new blocks now, showing progress
      $CMD updater    keep adding blocks every minute in the background
      $CMD status     what's running, last log lines
      $CMD stop       stop the website and the updater

    Website:   http://${IP:-this-server}:$NEW_PORT
    Settings:  $EXPLORER_DIR/settings.json
    Wallet:    ${DAEMON_PATH:-$DAEMON}, config $CONF
EOF
