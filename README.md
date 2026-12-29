# 髋部康复离线打卡（Flutter）

## 两种装法
1. 你已有 Flutter 环境：在电脑上执行
   flutter create hip_rehab
   把本包的 lib/main.dart 和 pubspec.yaml 覆盖进新项目
   flutter pub get
   手机连电脑，flutter run；或 flutter build apk --release 生成安装包传到手机安装
2. 也可以把整个文件夹发给 Astro 说明要打包 APK

功能：每日混合随机练习+倒计时（响铃震动自动切换）、离线打卡存本机、
游泳/乒乓球备选填时长和内容、上线点同步复制打卡粘贴发给 Astro。
已去掉死虫式。数据存 SharedPreferences，卸载 App 会清掉记录。
