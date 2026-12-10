# Changelog

## 0.8.0

- OpenLiteSpeed 1.9.5. The live `.htaccess` patch is ported to it, and the release has prebuilt binaries for EL8, EL9 and EL10 built from 1.9.5 with zstd compression
- Ready for OpenLiteSpeed 1.9.6: the patch is rebased onto the 1.9.6 sources and the release also has the prebuilt 1.9.6 binaries, so `olscp ols upgrade` moves to 1.9.6 with live `.htaccess` once the LiteSpeed repository has the 1.9.6 package
- `install.sh` and `olscp ols upgrade` install the newest OpenLiteSpeed version that the live `.htaccess` binary supports (1.9.6, else 1.9.5). When the LiteSpeed repository has neither, they install the newest version and say so
- `olscp ols build` compiles the patch for the installed OpenLiteSpeed version
- `RewriteFile` in `.htaccess` loads at most 64 rule files with 4 MB in total, nested at most 8 levels deep. Before, an `.htaccess` that includes itself could stop or tie up a server process
- A content type set with the `T=` flag of a rewrite rule is kept per request. Before, the live `.htaccess` build kept these types in one table shared by all sites, so a site with many types could stop `T=` from working on other sites
- `olscp ols build` stops at the first failed step, including a checksum mismatch of a downloaded library source or a patch that does not apply
- `olscp ols upgrade` switches back to the live `.htaccess` binary after the upgrade and downloads the prebuilt one for the new version when needed. When the version changes it does a full restart and stops the PHP and application processes of the old version
- With OpenLiteSpeed 1.9.5 and newer, directory listing uses the built-in listing of OpenLiteSpeed, so it also works for sites on PHP-FPM, and the LSAPI PHP sockets are in the `extapp-sock` directory of the server instead of `/tmp/lshttpd`
- New ModSecurity setting **On, also for cached pages** (`olscp settings modsecurity=always --apply`) that also checks requests answered from LSCache, with OpenLiteSpeed 1.9.5 and newer
- The installer sets up what OpenLiteSpeed 1.9.6 expects: the `lswrkr` account, the root-only `admin/cgid/conf/root_exec_allow.conf` and an `admin/cgid` directory that only the server group can enter. Server workers keep running as `nobody`
- The worker count on the dashboard no longer includes the new cleanup process of OpenLiteSpeed 1.9.6
- Note: OpenLiteSpeed 1.9.5 and newer refuse plain-text passwords and bcrypt hashes with a cost above 12 in password files. Passwords set in cPanel Directory Privacy are not affected

## 0.7.3

- The patched OpenLiteSpeed build (`olscp ols build` and the **Build** button) compiles on EL10. Before, GCC 14 rejected the old configure tests of the bundled udns library and the build stopped
- The prebuilt live `.htaccess` binary is now also available for EL10, so `olscp ols fetch` works there without compiling

## 0.7.2

- Installation works on EL10 (AlmaLinux 10 and compatible). Before, `install.sh` stopped at the OpenLiteSpeed step because the crypto policy of EL10 rejects the legacy LiteSpeed signing key
- The system libraries that the OpenLiteSpeed package needs (`libxcrypt-compat`, `libnsl`) are installed when they are missing. Before, OpenLiteSpeed and WebAdmin could not start on a minimal EL9 or EL10 system
- On EL10 OpenLiteSpeed runs with the official binary; the prebuilt live `.htaccess` binary is available for EL8 and EL9

## 0.7.1

- PHP settings changed in the cPanel MultiPHP INI Editor now take effect. Before, WordPress and other sites could keep showing the default 2 MB upload limit
- PHP restarts by itself within a few seconds when `php.ini`, a file in `php.d` or the `lsphp` binary of an EA4 PHP version changes, when the PHP settings of olscp change, and when OpenLiteSpeed is restarted from WHM or with `olscp restart`. Before, a busy PHP process kept the settings it had read at start, even after a sync or restart
- `.user.ini` files are read by PHP
- `php_value` and `php_flag` inside `<IfModule lsapi_module>` in `.htaccess`, as written by the MultiPHP INI Editor, are applied
- `php_value` and `php_flag` in the `.htaccess` of a subdirectory are applied there, together with the values of the parent directories like Apache does

## 0.7.0

- Safe switch to OpenLiteSpeed: `olscp enable` checks every site over HTTP and HTTPS after the switch and, if a site that worked on Apache fails on OpenLiteSpeed, restores Apache automatically. Pass `olscp enable --no-rollback` to keep OpenLiteSpeed anyway, `--no-verify` to skip the check
- Dry run: `olscp dry-run` and the **Dry run** button start OpenLiteSpeed on the preview ports and check every site while Apache keeps serving, so you see which sites would break before switching. `olscp healthcheck` checks the sites on the live ports
- The site checks connect only to the loopback address, send a `HEAD` request with the site as the `Host` header and read only the status line, with a per-site timeout and an overall time budget
- HTTP/3 (QUIC) can be turned off for named domains while it stays on for the rest, with the new **HTTP/3 off (domains)** setting
- Statistics show the cache hit ratio per server and per domain, and the in-use size of the PHP and application pools
- MultiPHP: a domain whose PHP version is set to one that is not installed is reported in the warnings and falls back to the server default, instead of silently serving the default

## 0.6.0

- Ruby (Rack) applications from cPanel Application Manager run through the new Rack server `libexec/lsrack.rb`, with Bundler support
- cPanel plugin: new Application Status page where customers see their applications, restart them and read their log
- CloudLinux: PHP and applications can start inside the LVE and CageFS of the account, olscp files are added to CageFS. Off by default
- Directory names with control characters are ignored, and generated configuration values cannot span lines. Before, a customer could add OpenLiteSpeed configuration with a directory name that contained a line break
- `.htaccess` files are read without following symlinks, only as regular files owned by the account or root and at most 4 MB. Before, a customer could make root copy another account's `.htaccess` (for example `SetEnv` passwords) into their own site, or stall the configuration sync with a FIFO
- The live `.htaccess` notification accepts only real `.htaccess` files. Before, a customer could replace another account's `.htaccess` in the configuration and lift its password or IP protection
- The WebAdmin password reaches the hashing process on stdin instead of the command line, where local users could read it
- Commands that run as an account are detached from the root terminal, and the WordPress version file is read like `.htaccess`
- The access log parser no longer slows down on very long lines, so the WordPress and bot protection keeps up under attack
- The `.htaccess` scan limit applies per site and keeps the known files of a site it could not finish. `.htaccess` files directly inside skipped directories such as `.git` and `node_modules` are applied
- `php_admin_value` and `php_admin_flag` in `.htaccess` are refused like Apache does
- A change under `~/.htpasswds` rescans only that account's sites, at most once every 30 seconds
- The cPanel Application Status and LiteSpeed Cache actions check the account's feature flag before running
- Prebuilt live `.htaccess` binaries for EL8 and EL9 on each release, downloaded and checked against pinned SHA-256 sums with `olscp ols fetch` or from the WHM plugin
- One-click updates from the Version page of the WHM plugin, `olscp update`
- `<FilesMatch>` blocks that only set headers or expiry times, as written by WP Rocket and W3 Total Cache, are applied. Overlapping blocks are merged like Apache does
- `AddHandler application/x-httpd-ea-phpXX` in a subdirectory selects that PHP version for the directory with LSAPI
- WHM Apps page shows the log file of each application
- The build script installs `libcap-devel`, needed on clean build hosts

## 0.5.0

- Node.js and Python applications from cPanel Application Manager and the CloudLinux Node.js and Python selectors run on OpenLiteSpeed
- New WSGI server for Python applications, `libexec/lswsgi.py`
- Applications restart when their settings change, and the LSCache storage of a site is purged when an application is added or removed
- WHM plugin: Apps page with application state and restart, tested with cPanel Application Manager on cPanel 138
- New command `olscp apps`
- `SSLRequireSSL` in `.htaccess` is translated
- Unit tests in `tests/`
- The OpenLiteSpeed build workflow runs only when started by hand

## 0.4.0

- Live `.htaccess` reload with the optional patched OpenLiteSpeed build
- Apache configuration import: includes, aliases, proxies, denied files, headers and extra virtual hosts
- More `.htaccess` directives: `AddType`, `ForceType`, `AddDefaultCharset`, `SetEnv`, `SetEnvIf`, `BrowserMatch`
- Graceful restarts keep PHP processes and OPcache
