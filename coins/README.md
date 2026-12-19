# Coins

This explorer runs FlapX out of the box (`settings.json.template`,
`public/css/custom.scss`, the images in `public/img` and `public/favicon-*`).
Other coins are kept here so one copy of the code serves every explorer, and
several can run on the same server.

| Coin | Settings template | Look | Images | Port | Database | pm2 name |
|---|---|---|---|---|---|---|
| FlapX | `settings.json.template` | `public/css/custom.scss` | `public/img`, `public/favicon-*` | 3001 | `explorerdb` | `explorer` |
| LiteDoge | `coins/litedoge.settings.json.template` | `public/css/coins/litedoge.scss` | `public/img/coins/litedoge` | 3002 | `litedoge-explorerdb` | `litedoge-explorer` |

Each coin's setup script (`contrib/setup-explorer-vm.sh` in the coin's wallet
repo) copies its template to `settings.json` and fills in the passwords.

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
4. Copy a coin's `setup-explorer-vm.sh` into the new coin's wallet repo and
   change the names, ports and template at the top.
