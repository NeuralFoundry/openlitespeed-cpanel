import os
import re
import unittest

from helpers import Tree, render, state, vhost

from olscp import server

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))


def read(*parts):
    with open(os.path.join(ROOT, *parts)) as f:
        return f.read()


class VersionTest(unittest.TestCase):
    def test_compare(self):
        self.assertEqual(server.version_tuple('1.9.6\n'), (1, 9, 6))
        self.assertEqual(server.version_tuple('nope'), ())
        self.assertTrue(server.at_least('1.9.5', '1.9.6'))
        self.assertTrue(server.at_least('1.9.5', '1.10.0'))
        self.assertFalse(server.at_least('1.9.5', '1.9.4'))
        self.assertTrue(server.at_least('1.9.5', ''))


class RenderByVersionTest(unittest.TestCase):
    def setUp(self):
        self.t = Tree()
        self.saved = render.OLS['version']

    def tearDown(self):
        render.OLS['version'] = self.saved
        self.t.close()

    def vhost_conf(self, version, settings=None, vh=None):
        render.OLS['version'] = version
        vh = vh or vhost(self.t)
        vht = render.htaccess.build(self.t.docroot, self.t.files(), {}, None, [], vh.php)
        st = state()
        st.apache_indexes = True
        return render.render_vhost(vh, st, settings or {'cache_module': False, 'autoindex': 'auto'}, vht)

    def test_native_autoindex(self):
        self.t.htaccess('pub', 'Options +Indexes\n')
        old = self.vhost_conf('1.9.4')
        self.assertIn('autoIndexURI', old)
        new = self.vhost_conf('1.9.6')
        self.assertNotIn('autoIndexURI', new)
        self.assertRegex(new, r'autoIndex\s+1')

    def test_listing_follows_indexes_option(self):
        self.t.htaccess('', 'Options -Indexes\n')
        conf = self.vhost_conf('1.9.6')
        root = re.search(r'\ncontext / \{\n(.*?)\n\}', conf, re.S).group(1)
        self.assertRegex(root, r'autoIndex\s+0')
        self.assertNotRegex(conf, r'autoIndexURI')

    def test_listing_for_fpm_sites(self):
        vh = vhost(self.t)
        vh.fpm_socket = '/opt/cpanel/ea-php83/root/usr/var/run/php-fpm/x.sock'
        settings = {'cache_module': False, 'autoindex': 'auto', 'php_mode': 'auto'}
        self.assertRegex(self.vhost_conf('1.9.4', settings, vh), r'autoIndex\s+0')
        self.assertRegex(self.vhost_conf('1.9.6', settings, vh), r'autoIndex\s+1')

    def test_lsphp_socket(self):
        render.OLS['version'] = '1.9.4'
        self.assertEqual(render.lsphp_socket('lsphp-alice-83'), 'uds://tmp/lshttpd/olscp-lsphp-alice-83.sock')
        render.OLS['version'] = '1.9.6'
        sock = render.lsphp_socket('lsphp-alice-83')
        self.assertEqual(sock, 'uds://usr/local/olscp/ws/extapp-sock/olscp-lsphp-alice-83.sock')
        self.assertLess(len(render.lsphp_socket('lsphp-%s-83' % ('a' * 16))) - 5, 108)

    def test_modsecurity_mode(self):
        render.OLS['version'] = '1.9.6'
        self.assertEqual(render.modsec_mode({'modsecurity': 'always'}), 'always')
        self.assertEqual(render.modsec_mode({'modsecurity': 'auto'}), 'on')
        render.OLS['version'] = '1.9.4'
        self.assertEqual(render.modsec_mode({'modsecurity': 'always'}), 'on')


class BuildPinTest(unittest.TestCase):
    def test_prebuilt_matches_build_pin(self):
        tag = re.search(r'^OLS_TAG=v(\S+)$', read('build', 'build-ols.sh'), re.M).group(1)
        self.assertRegex(re.search(r'^OLS_COMMIT=(\S+)$', read('build', 'build-ols.sh'), re.M).group(1), r'^[0-9a-f]{40}$')
        lines = [l.split() for l in read('build', 'prebuilt.txt').splitlines() if l.strip()]
        self.assertEqual(sorted(l[0] for l in lines if l[2] == tag), ['el10', 'el8', 'el9'])
        self.assertEqual(len(lines), len(set((l[0], l[1], l[2]) for l in lines)))
        for platform, arch, version, digest, url in lines:
            self.assertRegex(digest, r'^[0-9a-f]{64}$')
            self.assertTrue(url.startswith('https://github.com/NeuralFoundry/openlitespeed-cpanel/releases/download/v'), url)
            self.assertTrue(url.endswith('/openlitespeed-%s-olscp-%s-%s.gz' % (version, platform, arch)), url)

    def test_installer_reads_the_pin(self):
        text = read('libexec', 'ols-install.sh')
        expr = re.search(r"sed -n '(s/[^']+)'", text).group(1)
        m = re.match(r'^s/(.*)/\\1/p$', expr)
        pattern = m.group(1).replace('\\(', '(').replace('\\)', ')')
        want = re.search(r'^OLS_TAG=v(\S+)$', read('build', 'build-ols.sh'), re.M).group(1)
        self.assertEqual(re.search(pattern, read('build', 'build-ols.sh'), re.M).group(1), want)

    def test_patch_keeps_the_marker(self):
        patch = read('build', 'patches', '0001-htaccess-live-reload.patch')
        self.assertIn('OLSCP_HT_NOTIFY', patch)
        self.assertIn('OLSCP_HT_MODULES', patch)
        for f in ('httpcontext.cpp', 'httpcontext.h', 'httpsession.cpp', 'httpvhost.cpp', 'httpvhost.h', 'rewriteengine.cpp'):
            self.assertIn('+++ b/src/http/' + f, patch)


if __name__ == '__main__':
    unittest.main()
