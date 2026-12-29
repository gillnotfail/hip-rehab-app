#!/usr/bin/env python3
"""CI 发布：生成 diff 补丁，上传 Gitee 发行版，更新 updates/latest.json。
环境变量：GITEE_TOKEN（GitHub Secrets）、APK_PATH、APP_VERSION、APP_BUILD、NOTES
"""
import hashlib, json, os, sys, urllib.request, urllib.parse
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import delta_patch

TOKEN = os.environ["GITEE_TOKEN"]
OWNER, REPO = "jeo-xie", "hip-rehab-app"
API = f"https://gitee.com/api/v5/repos/{OWNER}/{REPO}"
VERSION = os.environ["APP_VERSION"]
BUILD = int(os.environ["APP_BUILD"])
TAG = f"v{VERSION}"
APK = os.environ.get("APK_PATH", "app-release.apk")
NOTES = os.environ.get("NOTES", f"v{VERSION} 更新")


def api(method, url, payload=None):
    payload = dict(payload or {})
    payload["access_token"] = TOKEN
    if method == "GET":
        url = f"{url}?access_token={TOKEN}"
        data = None
    else:
        data = json.dumps(payload).encode()
    req = urllib.request.Request(
        url, data=data, method=method,
        headers={"Content-Type": "application/json"})
    try:
        with urllib.request.urlopen(req, timeout=120) as r:
            return r.status, json.loads(r.read() or b"{}")
    except urllib.error.HTTPError as e:
        return e.code, e.read().decode(errors="replace")[:500]


def download(url, dest):
    req = urllib.request.Request(url, headers={"User-Agent": "Mozilla/5.0"})
    with urllib.request.urlopen(req, timeout=300) as r, open(dest, "wb") as f:
        f.write(r.read())


def sha256(path):
    return hashlib.sha256(open(path, "rb").read()).hexdigest()


def upload(release_id, path):
    boundary = "----hiprehab"
    name = os.path.basename(path)
    body = (f"--{boundary}\r\nContent-Disposition: form-data; "
            f"name=\"file\"; filename=\"{name}\"\r\n"
            "Content-Type: application/octet-stream\r\n\r\n").encode() \
        + open(path, "rb").read() + f"\r\n--{boundary}--\r\n".encode()
    req = urllib.request.Request(
        f"{API}/releases/{release_id}/attach_files?access_token={TOKEN}",
        data=body, method="POST",
        headers={"Content-Type": f"multipart/form-data; boundary={boundary}"})
    with urllib.request.urlopen(req, timeout=300) as r:
        print("upload", name, r.status)


def main():
    # 旧清单与上一版
    manifest = {"schemaVersion": 1,
                "assetsBase": f"https://gitee.com/{OWNER}/{REPO}/releases/download",
                "releases": []}
    try:
        download(f"https://gitee.com/{OWNER}/{REPO}/raw/main/updates/latest.json",
                 "/tmp/old-latest.json")
        manifest = json.load(open("/tmp/old-latest.json"))
    except Exception as e:
        print("no old manifest", e)
    prev = next((r for r in manifest.get("releases", [])
                 if r["versionCode"] < BUILD), None)

    deltas, uploads = [], [APK]
    if prev:
        prev_apk = "/tmp/prev.apk"
        try:
            download(f"{manifest['assetsBase']}/{prev['tag']}/"
                     f"{prev['assets'][0]['file']}", prev_apk)
            base, target = open(prev_apk, "rb").read(), open(APK, "rb").read()
            packed, stats = delta_patch.build_patch(base, target)
            assert delta_patch.apply_patch(base, packed) == target
            if stats["downloadRatio"] < 0.6:
                name = f"patch-{prev['versionCode']}-{BUILD}.spdp"
                open(name, "wb").write(packed)
                deltas.append({"fromVersionCode": prev["versionCode"],
                               "file": name, "size": len(packed),
                               "sha256": hashlib.sha256(packed).hexdigest()})
                uploads.append(name)
                print("patch", name, len(packed))
        except Exception as e:
            print("delta skipped", e)

    entry = {"versionCode": BUILD, "versionName": VERSION, "tag": TAG,
             "notes": [NOTES],
             "assets": [{"file": os.path.basename(APK),
                         "size": os.path.getsize(APK), "sha256": sha256(APK)}],
             "deltas": deltas}
    manifest["releases"] = [entry] + [r for r in manifest.get("releases", [])
                                      if r["versionCode"] != BUILD][:4]

    # 打包发布前先验令牌（学 schedule_plan 的 verify_gitee_token）
    status, user = api("GET", "https://gitee.com/api/v5/user")
    if status != 200:
        raise SystemExit(f"Gitee 令牌无效（{status}）：{user}。"
                         "确认 GitHub Secret GITEE_TOKEN 是当前有效的令牌且勾了 projects 权限")
    print("gitee user", user.get("login"))
    status, rel = api("GET", f"{API}/releases/tags/{TAG}")
    if not (isinstance(rel, dict) and rel.get("id")):
        status, rel = api("POST", f"{API}/releases",
                          {"tag_name": TAG, "name": TAG, "body": NOTES,
                           "target_commitish": "main"})
    if status not in (200, 201) or not isinstance(rel, dict) or not rel.get("id"):
        raise SystemExit(f"创建发行版失败 {status}: {rel}")
    print("release", status, rel["id"])
    for f in uploads:
        upload(rel["id"], f)

    # 更新清单文件
    content = json.dumps(manifest, ensure_ascii=False, indent=2)
    import base64
    status, existing = api("GET", f"{API}/contents/updates/latest.json")
    payload = {"content": base64.b64encode(content.encode()).decode(),
               "message": f"发布 {TAG} 更新清单", "branch": "main"}
    if status == 200 and isinstance(existing, dict) and existing.get("sha"):
        payload["sha"] = existing["sha"]
        print("manifest", api("PUT", f"{API}/contents/updates/latest.json", payload)[0])
    else:
        print("manifest", api("POST", f"{API}/contents/updates/latest.json", payload)[0])


if __name__ == "__main__":
    main()
