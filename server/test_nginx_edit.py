import unittest

from nginx_edit import NginxEditError, add_include, move_port80, server_blocks

# Same shape as the VPS's site: a Certbot-managed HTTPS block and its port 80 redirect.
SITE = """server {
    server_name nkcvpn.nkc-vpn.online;   # panel
    location = / { return 301 /panel/; }
    location /panel/ {
        proxy_pass https://127.0.0.1:2053/panel/;
        proxy_set_header Connection "upgrade";
    }
    location /a-path { if ($http_upgrade != "websocket") { return 404; } proxy_pass http://127.0.0.1:10081; }

    listen 443 ssl; # managed by Certbot
    ssl_certificate /etc/letsencrypt/live/nkcvpn.nkc-vpn.online/fullchain.pem; # managed by Certbot
}
server {
    if ($host = nkcvpn.nkc-vpn.online) {
        return 301 https://$host$request_uri;
    } # managed by Certbot

    listen 80;
    server_name nkcvpn.nkc-vpn.online;
    return 404; # managed by Certbot
}
"""

INCLUDE = "/etc/nginx/snippets/nkc-ws.conf"


class ServerBlocksTests(unittest.TestCase):
    def test_reads_both_blocks_with_their_own_directives_only(self):
        tls, plain = server_blocks(SITE)
        self.assertTrue(tls.tls)
        self.assertFalse(plain.tls)
        self.assertEqual(tls.names, {"nkcvpn.nkc-vpn.online"})
        self.assertEqual(tls.values("listen"), [["443", "ssl"]])
        # A location's proxy_pass is not a directive of the server block.
        self.assertEqual(tls.values("proxy_pass"), [])
        self.assertEqual(plain.values("listen"), [["80"]])

    def test_braces_in_comments_and_quotes_do_not_count(self):
        text = 'server { # } {\n listen 80; set $x "a{b}"; server_name a; }\n'
        (block,) = server_blocks(text)
        self.assertEqual(block.values("listen"), [["80"]])

    def test_unbalanced_file_is_refused(self):
        with self.assertRaises(NginxEditError):
            server_blocks("server { listen 80;")


class AddIncludeTests(unittest.TestCase):
    def test_include_goes_once_into_the_https_block(self):
        text, changed = add_include(SITE, "nkcvpn.nkc-vpn.online", INCLUDE)
        self.assertTrue(changed)
        tls, plain = server_blocks(text)
        self.assertEqual(tls.values("include"), [[INCLUDE]])
        self.assertEqual(plain.values("include"), [])
        self.assertIn("    server_name nkcvpn.nkc-vpn.online;   # panel\n    include ", text)
        again, changed = add_include(text, "nkcvpn.nkc-vpn.online", INCLUDE)
        self.assertFalse(changed)
        self.assertEqual(again, text)

    def test_unknown_domain_is_refused(self):
        with self.assertRaises(NginxEditError):
            add_include(SITE, "other.example", INCLUDE)


class MovePort80Tests(unittest.TestCase):
    def test_port80_moves_to_the_internal_address_and_nothing_else_changes(self):
        text, count = move_port80(SITE)
        self.assertEqual(count, 1)
        self.assertEqual(text, SITE.replace("    listen 80;\n", "    listen 8080;\n"))
        self.assertEqual(move_port80(text), (text, 0))

    def test_options_and_ipv6_are_handled(self):
        text, count = move_port80("server { listen 80 default_server; listen [::]:80 default_server; }")
        self.assertEqual(count, 2)
        self.assertIn("listen 8080 default_server;", text)
        self.assertNotIn("[::]:80 default_server;", text.replace("# listen [::]:80", ""))

    def test_specific_address_on_port80_is_refused(self):
        with self.assertRaises(NginxEditError):
            move_port80("server { listen 192.0.2.1:80; }")
        with self.assertRaises(NginxEditError):
            move_port80("server { listen 80 ssl; }")


if __name__ == "__main__":
    unittest.main()
