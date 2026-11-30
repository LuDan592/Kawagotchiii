#!/usr/bin/env python3
"""Static LAN server for web_build: correct MIME types for .wasm/.data, no caching of the page itself.

Usage (from inside web_build/):  python3 -I serve.py [port]    # default 8765, binds 0.0.0.0
Only serves this directory; no uploads, no directory listing.
"""
import functools
import http.server
import os
import sys

ROOT = os.path.dirname(os.path.abspath(__file__))


class Handler(http.server.SimpleHTTPRequestHandler):
    extensions_map = {
        **http.server.SimpleHTTPRequestHandler.extensions_map,
        ".wasm": "application/wasm",
        ".data": "application/octet-stream",
        ".js": "text/javascript",
        ".html": "text/html; charset=utf-8",
        ".png": "image/png",
        ".json": "application/json",
    }

    def list_directory(self, path):
        self.send_error(404)
        return None

    def end_headers(self):
        # 页面和脚本每次都重新验证，更新后刷新即可拿到新版；game.data 由 love.js 自己按 UUID 缓存。
        self.send_header("Cache-Control", "no-cache")
        super().end_headers()


def main():
    port = int(sys.argv[1]) if len(sys.argv) > 1 else 8765
    server = http.server.ThreadingHTTPServer(("0.0.0.0", port), functools.partial(Handler, directory=ROOT))
    print(f"Serving {ROOT} on 0.0.0.0:{port}", flush=True)
    server.serve_forever()


if __name__ == "__main__":
    main()
