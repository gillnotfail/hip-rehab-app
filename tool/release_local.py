#!/usr/bin/env python3
"""本地发布（学 schedule_plan）：一条命令打包 + diff 补丁 + 上传 Gitee。

用法：
  1. 仓库根目录建 .secrets 文件，写一行 GITEE_TOKEN=<令牌>（已 gitignore）
  2. python tool/release_local.py
需要本机装好 Flutter。
"""
import os, re, shutil, subprocess, sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
os.chdir(ROOT)


def run(cmd, **kw):
    print("+", " ".join(cmd))
    subprocess.run(cmd, check=True, **kw)


def load_token():
    if os.environ.get("GITEE_TOKEN"):
        return os.environ["GITEE_TOKEN"]
    path = os.path.join(ROOT, ".secrets")
    if os.path.exists(path):
        for line in open(path, encoding="utf-8"):
            if line.strip().startswith("GITEE_TOKEN="):
                return line.strip().split("=", 1)[1].strip()
    sys.exit("缺少 GITEE_TOKEN：仓库根目录建 .secrets，写一行 GITEE_TOKEN=<令牌>")


def main():
    token = load_token()
    main_dart = open("lib/main.dart", encoding="utf-8").read()
    version = re.search(r"appVersion = '([^']+)'", main_dart).group(1)
    build = re.search(r"appBuild = (\d+)", main_dart).group(1)
    print(f"发布 v{version} build {build}")

    if not os.path.isdir("scaffold"):
        run(["flutter", "create", "--org", "com.xie",
             "--project-name", "hip_rehab", "scaffold"])
    shutil.copytree("lib", "scaffold/lib", dirs_exist_ok=True)
    shutil.copy("pubspec.yaml", "scaffold/pubspec.yaml")
    kt_dir = "scaffold/android/app/src/main/kotlin/com/xie/hip_rehab"
    os.makedirs(kt_dir, exist_ok=True)
    shutil.copy("android/app/src/main/kotlin/com/xie/hip_rehab/MainActivity.kt",
                kt_dir + "/MainActivity.kt")
    shutil.copy("android/app/src/main/AndroidManifest.xml",
                "scaffold/android/app/src/main/AndroidManifest.xml")

    # core library desugaring（本地通知插件要求）
    gradle = "scaffold/android/app/build.gradle.kts"
    text = open(gradle, encoding="utf-8").read()
    if "isCoreLibraryDesugaringEnabled" not in text:
        text = text.replace(
            "compileOptions {",
            "compileOptions {\n        isCoreLibraryDesugaringEnabled = true", 1)
        text += ("\ndependencies {\n"
                 "    coreLibraryDesugaring(\"com.android.tools:desugar_jdk_libs:2.1.4\")\n}\n")
        open(gradle, "w", encoding="utf-8").write(text)

    run(["flutter", "pub", "get"], cwd="scaffold")
    run(["flutter", "build", "apk", "--release"], cwd="scaffold")
    apk = "scaffold/build/app/outputs/flutter-apk/app-release.apk"
    shutil.copy(apk, "app-release.apk")

    env = dict(os.environ, GITEE_TOKEN=token, APP_VERSION=version,
               APP_BUILD=build, APK_PATH="app-release.apk",
               NOTES=f"v{version} 更新")
    run([sys.executable, "tool/publish.py"], env=env)
    print(f"发布完成：v{version}，App 检查更新即可升级")


if __name__ == "__main__":
    main()
