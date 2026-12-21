# Coins

This explorer runs FlapX out of the box (`settings.json.template`,
`public/css/custom.scss`, the images in `public/img` and `public/favicon-*`).
Other coins are kept here so one copy of the code serves every explorer, and
several can run on the same server.

| Coin | Settings template | Look | Images | Port | Database | Process name |
|---|---|---|---|---|---|---|
| FlapX | `settings.json.template` | `public/css/custom.scss` | `public/img`, `public/favicon-*` | 3001 | `explorerdb` | `explorer` |
| LiteDoge | `coins/litedoge.settings.json.template` | `public/css/coins/litedoge.scss` | `public/img/coins/litedoge` | 3002 | `litedoge-explorerdb` | `litedoge-explorer` |

## Setting up a coin's explorer

```
bash <(curl -fsSL https://raw.githubusercontent.com/nerdlabs-dev/eiquidus-lab/master/scripts/setup-explorer.sh) litedoge
```

It shows what's on the machine (wallet program, config, MongoDB, Node.js,
other explorers, ports in use, cron jobs), then asks before each step: use the
wallet you have or build one, fix the wallet login, install MongoDB/Node.js if
missing, download the explorer, cron jobs or not. It never starts, stops or
restarts the wallet, and leaves alone anything it didn't make.

Then, with the wallet running and caught up, `~/litedoge-explorer.sh`:

| | |
|---|---|
| `check` | is the wallet running, and does the explorer's login to it work? Says exactly what's wrong if not |
| `run` | run the website in the terminal and watch its output (Ctrl+C stops) |
| `start` / `stop` | run it in the background (log: `explorer.log`) / stop it |
| `sync` | add the new blocks now, with progress |
| `updater` | keep adding blocks every minute in the background (instead of cron) |
| `status` | what's running and the last log lines |

The per-coin details the script needs (wallet program, data folder, config
name, ports, wallet repo) are in `coins/<coin>.env`.

### A VM per coin

Set up one VM, clone it for the next coin, and on the clone run the setup
with the new coin's name. MongoDB and Node.js are already there, so it only
asks about the new coin's wallet and explorer. It also offers to delete the
old coin's explorer database that came along with the clone (it can be
several GB). Remove the old coin's chain, explorer folder and cron jobs
yourself if you don't want them. 25 GB is enough for most coins; a very
long chain (LiteDoge, 5.5M+ blocks) plus its explorer database needs more,
around 40 GB.

## Adding a coin

1. Copy a template to `coins/<coin>.settings.json.template` and change the
   coin name and symbol, wallet RPC port and user, `process_name`,
   `dbsettings.database`, `webserver.port`, genesis block and tx,
   difficulty mode (`POW`, `POS` or `Hybrid`), `show_hashrate`, the image
   paths and `shared_pages.custom_css`.
2. Add the look as `public/css/coins/<coin>.scss` (copy one and change the
   colours at the top).
3. Put the logo, header logo, page title image and favicons in
   `public/img/coins/<coin>/`.
4. Copy a `coins/<coin>.env` to `coins/<newcoin>.env` and change the
   wallet program, data folder, config name, ports and wallet repo.
