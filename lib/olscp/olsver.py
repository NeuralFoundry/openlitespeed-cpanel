import re

from . import const, server, util

REPOS = 'olscp-litespeed,olscp-litespeed-update'


def available():
    rc, out = util.run(['/usr/bin/dnf', '-q', '--disablerepo=*', '--enablerepo=' + REPOS,
                        'list', '--available', '--showduplicates', 'openlitespeed'], timeout=180)
    versions = sorted({m.group(1) for m in re.finditer(r'^openlitespeed\.\S+\s+(\d+\.\d+\.\d+)', out, re.M)},
                      key=lambda v: [int(x) for x in v.split('.')])
    if not versions:
        raise RuntimeError(out.strip()[-600:] or 'no versions found')
    return versions


def info():
    out = {'current': server.version()}
    try:
        out['available'] = available()
        out['latest'] = out['available'][-1]
    except Exception as e:
        out['error'] = str(e)
    return out


def upgrade(version=None, rpm=None):
    from . import cloudlinux, olsbuild, sync
    args = [const.BASE + '/libexec/ols-install.sh']
    if rpm:
        args += ['--rpm', rpm]
    elif version:
        if not re.match(r'^\d+\.\d+\.\d+$', version):
            raise RuntimeError('bad version')
        args.append(version)
    before = server.version()
    was_live = olsbuild.live()
    rc, out = util.run(args, timeout=900)
    if rc != 0:
        raise RuntimeError(out.strip()[-1500:])
    olsbuild.after_upgrade()
    res = {'version': server.version(), 'live_htaccess': False}
    if was_live:
        try:
            res['live_htaccess'] = olsbuild.restore_live()
        except Exception as e:
            util.log('live .htaccess build not restored after the upgrade: %s' % e, 'WARN')
        if not res['live_htaccess']:
            res['note'] = 'no live .htaccess build for OpenLiteSpeed %s, running the official binary' % server.version()
    sync.sync(restart=False, reason='ols-upgrade')
    changed = server.version() != before
    ok = True
    if server.running():
        ok = server.full_restart(between=cloudlinux.stop_workers) if changed else server.graceful()
    util.log('openlitespeed upgraded %s -> %s' % (before, server.version()))
    res['restarted'] = ok
    return res
