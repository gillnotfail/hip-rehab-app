import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:path_provider/path_provider.dart';
import 'package:open_file/open_file.dart';
import 'package:flutter/services.dart';
import 'delta_patch.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:timezone/timezone.dart' as tz;
import 'package:timezone/data/latest.dart' as tzdata;

const appVersion = '1.3.5';
const appBuild = 12;
const manifestUrls = [
  'https://gitee.com/jeo-xie/hip-rehab-app/raw/main/updates/latest.json',
  'https://gitee.com/api/v5/repos/jeo-xie/hip-rehab-app/contents/updates/latest.json?ref=main',
];

void main() => runApp(const HipApp());

class Step {
  final String name, detail;
  final int sec;
  const Step(this.name, this.detail, this.sec);
}

List<Step> buildSteps(DateTime now, {int sets = 2}) {
  final day = now.difference(DateTime(now.year)).inDays;
  T pick<T>(List<T> a, int off) => a[(day + off) % a.length];
  final glute = pick([
    ('侧卧蚌式', '12次，顶端保持3-5秒', 45),
    ('侧卧髋外展', '12次，脚尖朝前', 45),
    ('站立髋外展', '12次，扶墙骨盆不晃', 45),
  ], 0);
  final core = pick(['鸟狗式', '侧平板'], 1);
  final leg = pick([
    ('单腿平衡', '站稳30秒', 30),
    ('单腿臀桥', '8次，太难退双腿', 40),
  ], 2);
  final stretch2 = pick(['股四头肌拉伸', '腹股沟拉伸'], 3);
  final s = <Step>[];
  for (var r = 1; r <= sets; r++) {
    s.add(Step('${glute.$1} · 左侧', '第$r组 × ${glute.$2}', glute.$3));
    s.add(Step('${glute.$1} · 右侧', '第$r组 × ${glute.$2}', glute.$3));
  }
  if (core == '侧平板') {
    for (var r = 1; r <= sets; r++) {
      s.add(Step('侧平板 · 左侧', '第$r组，膝盖可落地', 25));
      s.add(Step('侧平板 · 右侧', '第$r组，膝盖可落地', 25));
    }
  } else {
    s.add(const Step('鸟狗式 · 左右交替', '第1组 × 每侧8次，骨盆不晃', 50));
    if (sets >= 2) s.add(const Step('鸟狗式 · 左右交替', '第2组 × 每侧8次', 50));
    if (sets >= 3) s.add(const Step('鸟狗式 · 左右交替', '第3组 × 每侧8次', 50));
  }
  for (var r = 1; r <= sets; r++) {
    s.add(Step('${leg.$1} · 左侧', '第$r组，${leg.$2}', leg.$3));
    s.add(Step('${leg.$1} · 右侧', '第$r组，${leg.$2}', leg.$3));
  }
  s.add(const Step('臀桥', '第1组 × 15次，顶端停2秒', 50));
  if (sets >= 2) s.add(const Step('臀桥', '第2组 × 15次，顶端停2秒', 50));
  if (sets >= 3) s.add(const Step('臀桥', '第3组 × 15次，顶端停2秒', 50));
  // 半跪弓箭步髂腰肌拉伸已移除：2026-12-28晚做时髋部卡住、隐约疼痛，用户要求别做，等康复师评估。
  s.add(const Step('呼吸放松', '仰卧或坐姿，慢呼吸，骨盆中立', 30));
  s.add(Step('$stretch2 · 左侧', '小幅度无痛', 30));
  s.add(Step('$stretch2 · 右侧', '小幅度无痛', 30));
  return s;
}

class HipApp extends StatelessWidget {
  const HipApp({super.key});
  @override
  Widget build(BuildContext context) => MaterialApp(
        title: '髋部康复打卡',
        theme: ThemeData(colorSchemeSeed: const Color(0xFF0F766E), useMaterial3: true),
        home: const HomePage(),
      );
}

class HomePage extends StatefulWidget {
  const HomePage({super.key});
  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  late List<Step> steps;
  int idx = -1, left = 0;
  Timer? timer;
  bool running = false;
  List<Map<String, dynamic>> records = [];
  String type = '康复混合练习', hip = '无痛';
  int tab = 0;
  bool medMorning = false, medEvening = false, medSteroid = false;
  bool medNoon = false, medAfternoon = false;
  String morningTime = '07:20', eveningTime = '22:00', exerciseTime = '21:00';
  int restSec = 10, setsCount = 2;
  String latestInfo = '点检查更新获取最新版本';
  final minsCtrl = TextEditingController(text: '10');
  final detailCtrl = TextEditingController();
  final noteCtrl = TextEditingController();

  @override
  void initState() {
    super.initState();
    steps = buildSteps(DateTime.now());
    load().then((_) => scheduleReminders());
    WidgetsBinding.instance.addPostFrameCallback((_) => checkUpdate());
  }

  Future<void> load() async {
    final p = await SharedPreferences.getInstance();
    final raw = p.getStringList('checkins') ?? [];
    setState(() {
      records = raw.map((e) => jsonDecode(e) as Map<String, dynamic>).toList();
      final today = DateTime.now().toString().substring(0, 10);
      medMorning = p.getBool('med-$today-morning') ?? false;
      medEvening = p.getBool('med-$today-evening') ?? false;
      medSteroid = p.getBool('med-$today-steroid') ?? false;
      medNoon = p.getBool('med-$today-noon') ?? false;
      medAfternoon = p.getBool('med-$today-afternoon') ?? false;
      morningTime = p.getString('set-morning') ?? '07:20';
      eveningTime = p.getString('set-evening') ?? '22:00';
      exerciseTime = p.getString('set-exercise') ?? '21:00';
      restSec = p.getInt('set-rest') ?? 10;
      setsCount = p.getInt('set-sets') ?? 2;
      steps = buildSteps(DateTime.now(), sets: setsCount);
    });
  }

  String manifestError = '';
  Future<Map<String, dynamic>?> fetchManifest() async {
    final errors = <String>[];
    for (final rawUrl in manifestUrls) {
      final url = rawUrl.contains('?')
          ? '$rawUrl&t=${DateTime.now().millisecondsSinceEpoch}'
          : '$rawUrl?t=${DateTime.now().millisecondsSinceEpoch}';
      try {
        final client = HttpClient();
        final req = await client.getUrl(Uri.parse(url));
        req.headers.set('User-Agent',
            'Mozilla/5.0 (Linux; Android) HipRehab/$appVersion');
        final res = await req.close();
        if (res.statusCode != 200) {
          errors.add('${Uri.parse(rawUrl).host} 返回 ${res.statusCode}');
          continue;
        }
        var text = await res.transform(utf8.decoder).join();
        final decoded = jsonDecode(text);
        if (decoded is Map<String, dynamic> && decoded['content'] is String) {
          text = utf8.decode(base64Decode(
              (decoded['content'] as String).replaceAll('\n', '')));
          return jsonDecode(text) as Map<String, dynamic>;
        }
        return decoded as Map<String, dynamic>;
      } catch (e) {
        errors.add('${Uri.parse(rawUrl).host} $e');
      }
    }
    manifestError = errors.join('；');
    return null;
  }

  Future<void> checkUpdate({bool silent = true}) async {
    final m = await fetchManifest();
    if (m == null) {
      if (!silent) setState(() => latestInfo = '检查更新失败：$manifestError');
      return;
    }
    final releases = (m['releases'] as List?) ?? [];
    if (releases.isEmpty) {
      setState(() => latestInfo = '已是最新版本 $appVersion');
      return;
    }
    final latest = releases.first as Map<String, dynamic>;
    final code = (latest['versionCode'] as num?)?.toInt() ?? 0;
    final notes = ((latest['notes'] as List?) ?? []).join('\n');
    if (code <= appBuild) {
      setState(() => latestInfo = '已是最新版本 $appVersion');
      return;
    }
    setState(() => latestInfo =
        '最新版本 ${latest['versionName']}（build $code）\n更新说明：$notes');
    if (code > appBuild && mounted) {
      final deltas = ((latest['deltas'] as List?) ?? [])
          .where((d) => (d as Map)['fromVersionCode'] == appBuild)
          .toList();
      showDialog(
          context: context,
          builder: (_) => AlertDialog(
                title: Text('确认更新到 ${latest['versionName']}？'),
                content: Text(
                    '$notes\n\n${deltas.isNotEmpty ? 'diff 补丁升级，只下载差异部分，国内直连。' : '整包升级，从 Gitee 下载。'}本地记录不丢。'),
                actions: [
                  TextButton(
                      onPressed: () => Navigator.pop(context),
                      child: const Text('取消')),
                  FilledButton(
                      onPressed: () {
                        Navigator.pop(context);
                        downloadAndInstall(m, latest);
                      },
                      child: const Text('确认更新')),
                ],
              ));
    }
  }

  Future<void> fetchLatest() => checkUpdate(silent: false);

  Future<File?> downloadTo(String url, String name) async {
    final client = HttpClient();
    final req = await client.getUrl(Uri.parse(url));
    final res = await req.close();
    if (res.statusCode != 200) return null;
    final dir = await getTemporaryDirectory();
    final file = File('${dir.path}/$name');
    await res.pipe(file.openWrite());
    return file;
  }

  Future<void> downloadAndInstall(
      Map<String, dynamic> manifest, Map<String, dynamic> latest) async {
    final base = manifest['assetsBase'] as String;
    final tag = latest['tag'] as String;
    try {
      final deltas = ((latest['deltas'] as List?) ?? [])
          .where((d) => (d as Map)['fromVersionCode'] == appBuild)
          .toList();
      if (deltas.isNotEmpty) {
        final delta = deltas.first as Map<String, dynamic>;
        setState(() => latestInfo = '正在下载 diff 补丁…');
        final patchFile =
            await downloadTo('$base/$tag/${delta['file']}', 'patch.spdp');
        final installed = await const MethodChannel('hip_rehab/installer')
            .invokeMethod<String>('installedApkPath');
        if (patchFile != null && installed != null) {
          final patch = DeltaPatch.parseGzipped(await patchFile.readAsBytes());
          final dir = await getTemporaryDirectory();
          final out = '${dir.path}/hip-rehab-update.apk';
          await patch.apply(basePath: installed, outputPath: out);
          setState(() => latestInfo = '补丁合成完成，正在打开安装…');
          await OpenFile.open(out);
          return;
        }
      }
      final assets = (latest['assets'] as List?) ?? [];
      if (assets.isEmpty) throw Exception('no asset');
      final asset = assets.first as Map<String, dynamic>;
      setState(() => latestInfo = '正在从 Gitee 下载整包…');
      final apk = await downloadTo(
          '$base/$tag/${asset['file']}', 'hip-rehab-update.apk');
      if (apk == null) throw Exception('download failed');
      setState(() => latestInfo = '下载完成，正在打开安装…');
      await OpenFile.open(apk.path);
    } catch (e) {
      setState(() => latestInfo = '升级失败：$e');
    }
  }


  final _notifications = FlutterLocalNotificationsPlugin();

  Future<void> scheduleReminders() async {
    tzdata.initializeTimeZones();
    tz.setLocalLocation(tz.getLocation('Asia/Shanghai'));
    await _notifications.initialize(const InitializationSettings(
        android: AndroidInitializationSettings('@mipmap/ic_launcher')));
    await _notifications
        .resolvePlatformSpecificImplementation<
            AndroidFlutterLocalNotificationsPlugin>()
        ?.requestNotificationsPermission();
    await _notifications.cancelAll();
    final items = <(int, String, String, String)>[
      (1, morningTime, '保湿时间', '涂无激素保湿，患处封凡士林'),
      (2, '12:30', '保湿时间', '中午补涂一次保湿'),
      (3, '16:30', '保湿时间', '下午补涂一次保湿'),
      (4, eveningTime, '用药打卡', steroidTonight ? '保湿后薄涂索咪新' : '今晚只保湿，不用索咪新'),
      (5, exerciseTime, '运动打卡', '今日混合练习约10分钟'),
    ];
    for (final (id, time, title, body) in items) {
      final parts = time.split(':');
      var when = tz.TZDateTime(tz.local, DateTime.now().year,
          DateTime.now().month, DateTime.now().day, int.parse(parts[0]),
          int.parse(parts[1]));
      if (when.isBefore(tz.TZDateTime.now(tz.local))) {
        when = when.add(const Duration(days: 1));
      }
      await _notifications.zonedSchedule(
        id,
        title,
        body,
        when,
        const NotificationDetails(
            android: AndroidNotificationDetails('reminders', '打卡提醒',
                importance: Importance.high, priority: Priority.high)),
        androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
        matchDateTimeComponents: DateTimeComponents.time,
        uiLocalNotificationDateInterpretation:
            UILocalNotificationDateInterpretation.absoluteTime,
      );
    }
  }

  Future<void> save() async {
    final p = await SharedPreferences.getInstance();
    await p.setStringList('checkins', records.map(jsonEncode).toList());
  }

  String fmt(int s) => '${s ~/ 60}:${(s % 60).toString().padLeft(2, '0')}';
  int get total => steps.fold(0, (a, s) => a + s.sec);

  void beep() {
    SystemSound.play(SystemSoundType.alert);
    HapticFeedback.heavyImpact();
  }

  bool resting = false;
  void next() {
    if (!resting && idx >= 0 && idx < steps.length - 1 && restSec > 0) {
      resting = true;
      left = restSec;
      setState(() {});
      return;
    }
    resting = false;
    setState(() => idx++);
    if (idx >= steps.length) {
      timer?.cancel();
      running = false;
      beep();
      detailCtrl.text = steps.map((s) => s.name.split(' ·')[0]).toSet().join('、');
      return;
    }
    left = steps[idx].sec;
    beep();
  }

  void toggle() {
    if (running) {
      timer?.cancel();
      setState(() => running = false);
    } else {
      if (idx < 0 || idx >= steps.length) {
        idx = -1;
        next();
      }
      timer = Timer.periodic(const Duration(seconds: 1), (_) {
        setState(() => left--);
        if (left <= 0) next();
      });
      setState(() => running = true);
    }
  }

  void reset() {
    timer?.cancel();
    setState(() {
      running = false;
      idx = -1;
      steps = buildSteps(DateTime.now(), sets: setsCount);
    });
  }

  Future<void> checkin() async {
    records.add({
      'date': DateTime.now().toString().substring(0, 16),
      'type': type,
      'mins': int.tryParse(minsCtrl.text) ?? 10,
      'detail': detailCtrl.text.trim(),
      'hip': hip,
      'note': noteCtrl.text.trim(),
      'synced': false,
    });
    await save();
    setState(() {});
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('打卡已存到本机，上线后点同步发给 Astro')));
    }
  }

  Future<void> sync() async {
    final pending = records.where((r) => r['synced'] != true).toList();
    if (pending.isEmpty) {
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('没有未同步的打卡')));
      return;
    }
    final text = '【髋部打卡同步】\n${pending.map((r) => '${r['date']}｜${r['type']}｜${r['mins']}分钟｜${r['detail']}｜髋部:${r['hip']}${(r['note'] as String).isEmpty ? '' : '｜${r['note']}'}').join('\n')}';
    await Clipboard.setData(ClipboardData(text: text));
    for (final r in records) {
      r['synced'] = true;
    }
    await save();
    setState(() {});
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('已复制，打开 Muse 粘贴发给 Astro 完成同步')));
    }
  }

  int get taperDay =>
      DateTime.now().difference(DateTime(2026, 12, 29)).inDays + 1;
  bool get steroidTonight {
    final d = taperDay;
    if (d <= 7) return true;
    if (d <= 14) return d.isOdd;
    if (d <= 21) return (d - 16) % 3 == 0;
    return false;
  }

  String get taperPhase {
    final d = taperDay;
    if (d <= 7) return '第1周 控制期：索咪新每晚薄涂';
    if (d <= 14) return '第2周 减量期：索咪新隔晚涂';
    if (d <= 21) return '第3周 减量期：索咪新每3晚涂';
    if (d <= 28) return '第4周 停激素观察：只保湿';
    return '维持期：保湿早晚，复发先冷敷+保湿';
  }

  Future<void> setMed(String key, bool v) async {
    final p = await SharedPreferences.getInstance();
    final today = DateTime.now().toString().substring(0, 10);
    await p.setBool('med-$today-$key', v);
    setState(() {
      if (key == 'morning') medMorning = v;
      if (key == 'evening') medEvening = v;
      if (key == 'steroid') medSteroid = v;
      if (key == 'noon') medNoon = v;
      if (key == 'afternoon') medAfternoon = v;
    });
  }

  Future<void> emailToAstro() async {
    final pending = records.where((r) => r['synced'] != true).toList();
    final lines = pending.isEmpty
        ? '暂无未同步运动打卡'
        : pending
            .map((r) =>
                '${r['date']}｜${r['type']}｜${r['mins']}分钟｜${r['detail']}｜髋部:${r['hip']}')
            .join('\n');
    final body = '【打卡同步】\n$lines\n用药：退激素第$taperDay天，$taperPhase；今早保湿${medMorning ? '已涂' : '未涂'}，今晚保湿${medEvening ? '已涂' : '未涂'}，今晚索咪新${steroidTonight ? (medSteroid ? '已涂' : '待涂') : '不用涂'}';
    final uri = Uri.parse(
        'mailto:astro-jeo@muse.ai?subject=${Uri.encodeComponent('髋部打卡同步')}&body=${Uri.encodeComponent(body)}');
    await launchUrl(uri);
  }

  Future<void> saveSetting(String k, Object v) async {
    final p = await SharedPreferences.getInstance();
    if (v is String) await p.setString(k, v);
    if (v is int) await p.setInt(k, v);
  }

  Future<void> pickTime(String key, String current, void Function(String) apply) async {
    final parts = current.split(':');
    final t = await showTimePicker(
        context: context,
        initialTime: TimeOfDay(hour: int.parse(parts[0]), minute: int.parse(parts[1])));
    if (t == null) return;
    final v =
        '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';
    await saveSetting(key, v);
    setState(() => apply(v));
  }

  @override
  Widget build(BuildContext context) {
    final pending = records.where((r) => r['synced'] != true).length;
    final cur = (idx >= 0 && idx < steps.length) ? steps[idx] : null;
    final exercisePage = ListView(padding: const EdgeInsets.all(16), children: [
        Card(
            child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(resting ? '休息' : (cur?.name ?? (idx >= steps.length ? '练完了，去下面打卡' : '今日混合练习')),
                      style: Theme.of(context).textTheme.headlineSmall),
                  Text(cur == null ? '共${steps.length}段，约${(total / 60).ceil()}分钟' : '${cur.detail} · 第${idx + 1}/${steps.length}段'),
                  Center(
                      child: Text(fmt(cur == null ? total : left),
                          style: const TextStyle(fontSize: 64, fontWeight: FontWeight.bold))),
                  LinearProgressIndicator(value: cur == null ? 1 : left / cur.sec),
                  const SizedBox(height: 14),
                  FilledButton(
                      onPressed: () async {
                        final done = await Navigator.push<bool>(
                            context,
                            MaterialPageRoute(
                                builder: (_) => WorkoutPage(
                                    steps: steps, restSec: restSec)));
                        if (done == true && mounted) {
                          setState(() {
                            idx = steps.length;
                            type = '康复混合练习';
                            detailCtrl.text =
                                steps.map((e) => e.name).toSet().join('+');
                          });
                        }
                      },
                      child: const Text('确认内容，开始练习')),
                  const SizedBox(height: 10),
                  ...steps.asMap().entries.map((e) => Padding(
                        padding: const EdgeInsets.symmetric(vertical: 3),
                        child: Text(
                            '${e.key < idx ? '✓' : e.key == idx ? '▶' : '·'} ${e.value.name}  ${e.value.detail} · ${e.value.sec}秒',
                            style: TextStyle(
                                color: e.key < idx ? Colors.teal : null,
                                fontWeight: e.key == idx ? FontWeight.bold : null)),
                      )),
                  const Text('无痛范围。腹股沟锐痛、卡住、打软腿或次日加重：停下咨询康复师。不盘腿、不跷二郎腿、少坐低沙发、深蹲不蹲到底。',
                      style: TextStyle(color: Colors.grey, fontSize: 12)),
                ]))),
        Card(
            child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('完成打卡', style: Theme.of(context).textTheme.titleMedium),
                  DropdownButtonFormField<String>(
                      value: type,
                      decoration: const InputDecoration(labelText: '今天做了什么'),
                      items: ['康复混合练习', '游泳', '乒乓球', '只做拉伸恢复', '其他运动']
                          .map((e) => DropdownMenuItem(value: e, child: Text(e)))
                          .toList(),
                      onChanged: (v) => setState(() => type = v!)),
                  TextField(
                      controller: minsCtrl,
                      keyboardType: TextInputType.number,
                      decoration: const InputDecoration(labelText: '时长（分钟）')),
                  TextField(
                      controller: detailCtrl,
                      decoration: const InputDecoration(
                          labelText: '具体内容', hintText: '例：自由泳800米 / 乒乓球对练 / 蚌式+鸟狗+臀桥')),
                  DropdownButtonFormField<String>(
                      value: hip,
                      decoration: const InputDecoration(labelText: '髋部感觉'),
                      items: ['无痛', '轻微酸胀', '轻微不适', '疼痛']
                          .map((e) => DropdownMenuItem(value: e, child: Text(e)))
                          .toList(),
                      onChanged: (v) => setState(() => hip = v!)),
                  TextField(controller: noteCtrl, decoration: const InputDecoration(labelText: '备注')),
                  const SizedBox(height: 14),
                  FilledButton(onPressed: checkin, child: const Text('保存打卡（离线也可以）')),
                  const SizedBox(height: 8),
                  OutlinedButton(
                      onPressed: sync, child: Text('上线后同步给 Astro（待同步 $pending 条）')),
                  const SizedBox(height: 8),
                  OutlinedButton(
                      onPressed: () => checkUpdate(silent: false),
                      child: const Text('检查升级（当前 $appVersion）')),
                ]))),

        Card(
            child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('打卡历史', style: Theme.of(context).textTheme.titleMedium),
                  if (records.isEmpty) const Text('还没有记录'),
                  ...records.reversed.map((r) => ListTile(
                        dense: true,
                        title: Text('${r['date']}  ${r['type']} ${r['mins']}分钟'),
                        subtitle: Text('${r['detail']} · 髋部:${r['hip']} · ${r['synced'] == true ? '已同步' : '未同步'}'),
                      )),
                ]))),
      ]);
    final medPage = ListView(padding: const EdgeInsets.all(16), children: [
      Card(
          child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('用药打卡', style: Theme.of(context).textTheme.titleLarge),
                Text('退激素第 $taperDay 天 · $taperPhase'),
                const SizedBox(height: 8),
                CheckboxListTile(
                    value: medMorning,
                    onChanged: (v) => setMed('morning', v ?? false),
                    title: const Text('早上 7:20 保湿（无激素）')),
                CheckboxListTile(
                    value: medNoon,
                    onChanged: (v) => setMed('noon', v ?? false),
                    title: const Text('中午 12:30 保湿（无激素）')),
                CheckboxListTile(
                    value: medAfternoon,
                    onChanged: (v) => setMed('afternoon', v ?? false),
                    title: const Text('下午 16:30 保湿（无激素）')),
                CheckboxListTile(
                    value: medEvening,
                    onChanged: (v) => setMed('evening', v ?? false),
                    title: const Text('晚上 22:00 保湿（无激素）')),
                if (steroidTonight)
                  CheckboxListTile(
                      value: medSteroid,
                      onChanged: (v) => setMed('steroid', v ?? false),
                      title: const Text('晚上 22:00 索咪新薄涂患处（保湿吸收15分钟后）'))
                else
                  const ListTile(title: Text('今晚不用涂索咪新')),
              ]))),
      Card(
          child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('退激素指南', style: Theme.of(context).textTheme.titleMedium),
                const Text('第1周每晚涂，第2周隔晚，第3周每3晚，第4周停激素只保湿，第5周起维持。\n'
                    '保湿每天7:20和22:00两次，洗澡/游泳后3分钟内涂，患处封凡士林。\n'
                    '减量期明显反跳退回上一阶段一周并咨询华山皮肤科。\n'
                    '不穿高领/羊毛贴脖子，棉质打底；痒时冷敷不抓，指甲剪短；游泳后冲洗氯+保湿。\n'
                    '他克莫司/吡美莫司仅医生开才用。本计划需医生确认，不是处方。'),
                const SizedBox(height: 12),
                FilledButton(onPressed: emailToAstro, child: const Text('发邮件给 Astro 同步打卡')),
              ]))),
    ]);
    final settingsPage = ListView(padding: const EdgeInsets.all(16), children: [
      Card(
          child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('更新', style: Theme.of(context).textTheme.titleLarge),
                const Text('当前版本 $appVersion（build $appBuild）'),
                Text(latestInfo),
                const SizedBox(height: 12),
                FilledButton(onPressed: fetchLatest, child: const Text('检查更新并确认升级')),
              ]))),
      Card(
          child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('打卡时间', style: Theme.of(context).textTheme.titleLarge),
                ListTile(
                    title: const Text('早上用药保湿'),
                    trailing: Text(morningTime),
                    onTap: () => pickTime('set-morning', morningTime, (v) => morningTime = v)),
                ListTile(
                    title: const Text('晚上用药'),
                    trailing: Text(eveningTime),
                    onTap: () => pickTime('set-evening', eveningTime, (v) => eveningTime = v)),
                ListTile(
                    title: const Text('运动打卡'),
                    trailing: Text(exerciseTime),
                    onTap: () => pickTime('set-exercise', exerciseTime, (v) => exerciseTime = v)),
              ]))),
      Card(
          child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('练习设置', style: Theme.of(context).textTheme.titleLarge),
                ListTile(
                    title: const Text('动作间隔休息（秒）'),
                    trailing: DropdownButton<int>(
                        value: restSec,
                        items: [0, 5, 10, 15, 20, 30]
                            .map((e) => DropdownMenuItem(value: e, child: Text('$e')))
                            .toList(),
                        onChanged: (v) {
                          if (v == null) return;
                          saveSetting('set-rest', v);
                          setState(() => restSec = v);
                        })),
                ListTile(
                    title: const Text('每动作组数'),
                    trailing: DropdownButton<int>(
                        value: setsCount,
                        items: [1, 2, 3]
                            .map((e) => DropdownMenuItem(value: e, child: Text('$e组')))
                            .toList(),
                        onChanged: (v) {
                          if (v == null) return;
                          saveSetting('set-sets', v);
                          setState(() => setsCount = v);
                        })),
                const Text('组数和间隔保存后立即生效，重置练习即可按新设置练。',
                    style: TextStyle(color: Colors.grey, fontSize: 12)),
              ]))),
      Card(
          child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('同步', style: Theme.of(context).textTheme.titleLarge),
                const SizedBox(height: 8),
                OutlinedButton(
                    onPressed: emailToAstro, child: const Text('发邮件给 Astro 同步打卡')),
              ]))),
    ]);
    return Scaffold(
      appBar: AppBar(
          title: Text(['运动打卡', '用药打卡', '设置'][tab])),
      body: IndexedStack(index: tab, children: [exercisePage, medPage, settingsPage]),
      bottomNavigationBar: NavigationBar(
        selectedIndex: tab,
        onDestinationSelected: (i) => setState(() => tab = i),
        destinations: const [
          NavigationDestination(icon: Icon(Icons.fitness_center), label: '运动'),
          NavigationDestination(icon: Icon(Icons.medication), label: '用药'),
          NavigationDestination(icon: Icon(Icons.settings), label: '设置'),
        ],
      ),
    );
  }
}

class WorkoutPage extends StatefulWidget {
  const WorkoutPage({super.key, required this.steps, required this.restSec});
  final List<Step> steps;
  final int restSec;
  @override
  State<WorkoutPage> createState() => _WorkoutPageState();
}

class _WorkoutPageState extends State<WorkoutPage> {
  int idx = 0;
  int left = 0;
  bool running = false;
  bool resting = false;
  Timer? timer;

  Step? get cur => idx < widget.steps.length ? widget.steps[idx] : null;
  int get phaseTotal => resting ? widget.restSec : (cur?.sec ?? 1);

  @override
  void initState() {
    super.initState();
    left = cur?.sec ?? 0;
    start();
  }

  @override
  void dispose() {
    timer?.cancel();
    super.dispose();
  }

  void start() {
    timer?.cancel();
    setState(() => running = true);
    timer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!running) return;
      setState(() {
        left--;
        if (left <= 0) advance();
      });
    });
  }

  void advance() {
    if (resting) {
      resting = false;
      idx++;
      left = cur?.sec ?? 0;
    } else if (idx < widget.steps.length - 1 && widget.restSec > 0) {
      resting = true;
      left = widget.restSec;
    } else {
      idx++;
      left = cur?.sec ?? 0;
    }
    if (cur == null && !resting) {
      timer?.cancel();
      running = false;
    }
  }

  String fmt(int sec) =>
      '${(sec ~/ 60).toString().padLeft(2, '0')}:${(sec % 60).toString().padLeft(2, '0')}';

  @override
  Widget build(BuildContext context) {
    final done = cur == null && !resting;
    return Scaffold(
      appBar: AppBar(title: const Text('练习中')),
      body: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            SizedBox(
              width: 280,
              height: 280,
              child: Stack(
                alignment: Alignment.center,
                children: [
                  SizedBox.expand(
                    child: CircularProgressIndicator(
                      value: phaseTotal == 0 ? 0 : left / phaseTotal,
                      strokeWidth: 14,
                      color: resting ? Colors.orange : Colors.teal,
                    ),
                  ),
                  Text(fmt(left < 0 ? 0 : left),
                      style: const TextStyle(
                          fontSize: 72, fontWeight: FontWeight.bold)),
                ],
              ),
            ),
            const SizedBox(height: 32),
            Text(
              done
                  ? '练完了'
                  : resting
                      ? '间歇休息'
                      : cur!.name,
              style: Theme.of(context).textTheme.headlineMedium,
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 8),
            Text(
              done
                  ? '回到打卡页保存记录'
                  : resting
                      ? '下一个：${widget.steps[idx + 1].name}'
                      : '${cur!.detail} · 第${idx + 1}/${widget.steps.length}段',
              style: Theme.of(context).textTheme.titleMedium,
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 40),
            if (done)
              FilledButton(
                  onPressed: () => Navigator.pop(context, true),
                  child: const Text('完成，去打卡'))
            else
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  FilledButton(
                      onPressed: () => setState(() => running = !running),
                      child: Text(running ? '暂停' : '继续')),
                  const SizedBox(width: 12),
                  OutlinedButton(
                      onPressed: () => setState(advance),
                      child: const Text('跳过')),
                ],
              ),
          ],
        ),
      ),
    );
  }
}
