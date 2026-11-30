#!/usr/bin/env python3
"""把已验证的 APK 发到私有仓库的 GitHub Release（照 作者Ledger 模板）。

- 登录从 git credential 取，只在内存；发布前断言仓库是私有。
- 先建草稿 → 上传 APK → 核对远端大小和 SHA256 与本地一致 → 再正式发布。
用法：python3 -I 小游戏LOVE/android/publish_release.py --apk X.apk --notes notes.md --tag chiikawa-android-1.0-1106 --commit <sha>
"""
import argparse, hashlib, json, pathlib, subprocess, urllib.request
from urllib.parse import quote

parser = argparse.ArgumentParser()
parser.add_argument('--apk', required=True)
parser.add_argument('--notes', required=True)
parser.add_argument('--tag', required=True)
parser.add_argument('--commit', required=True)
parser.add_argument('--name', default='Kawagotchiii · 安卓预览版')
args = parser.parse_args()
repo = 'LuDan592/Chiikawa-GBA'
apk = pathlib.Path(args.apk)
sha = hashlib.sha256(apk.read_bytes()).hexdigest()
credential = subprocess.run(['git', 'credential', 'fill'], input='protocol=https\nhost=github.com\n\n', text=True, capture_output=True, check=True)
values = dict(line.split('=', 1) for line in credential.stdout.splitlines() if '=' in line)
headers = {'Authorization': 'Bearer ' + values['password'], 'Accept': 'application/vnd.github+json', 'X-GitHub-Api-Version': '2022-11-28'}


def request(path, method='GET', body=None, binary=False):
    url = path if path.startswith('https://') else 'https://api.github.com/repos/' + repo + path
    data = body if binary else (json.dumps(body).encode() if body is not None else None)
    h = dict(headers)
    if body is not None:
        h['Content-Type'] = 'application/vnd.android.package-archive' if binary else 'application/json'
    with urllib.request.urlopen(urllib.request.Request(url, data=data, headers=h, method=method), timeout=900) as r:
        return json.load(r)


assert request('')['private'] is True, 'Refusing to publish to a non-private repository'
assert request('/commits/' + args.commit)['sha'].startswith(args.commit), 'Commit not on remote'
assert not any(r['tag_name'] == args.tag for r in request('/releases')), 'Release tag already exists; inspect it first'
notes = pathlib.Path(args.notes).read_text() + '\n\nSHA256: `' + sha + '`\n'
release = request('/releases', 'POST', {'tag_name': args.tag, 'target_commitish': args.commit, 'name': args.name,
                                        'body': notes, 'draft': True, 'prerelease': False})
upload = release['upload_url'].split('{', 1)[0]
asset = request(upload + '?name=' + quote(apk.name), 'POST', apk.read_bytes(), binary=True)
remote = request('/releases/assets/' + str(asset['id']))
assert remote['size'] == apk.stat().st_size, 'Uploaded size differs'
assert remote.get('digest') == 'sha256:' + sha, 'Uploaded digest differs or missing: ' + str(remote.get('digest'))
published = request('/releases/' + str(release['id']), 'PATCH', {'draft': False})
assert not published['draft']
print(json.dumps({'url': published['html_url'], 'sha256': sha, 'bytes': remote['size'],
                  'remote_digest': remote['digest'], 'commit': args.commit}, ensure_ascii=False))
