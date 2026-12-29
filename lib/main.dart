import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';

const appVersion = '1.1.0';
const appBuild = 2;
const versionUrl = 'https://raw.githubusercontent.com/gillnotfail/hip-rehab-app/main/version.json';

void main() => runApp(const HipApp());

class Step {
  final String name, detail;
  final int sec;
  const Step(this.name, this.detail, this.sec);
}

List<Step> buildSteps(DateTime now) {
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
  for (var r = 1; r <= 2; r++) {
    s.add(Step('${glute.$1} · 左侧', '第$r组 × ${glute.$2}', glute.$3));
    s.add(Step('${glute.$1} · 右侧', '第$r组 × ${glute.$2}', glute.$3));
  }
  if (core == '侧平板') {
    for (var r = 1; r <= 2; r++) {
      s.add(Step('侧平板 · 左侧', '第$r组，膝盖可落地', 25));
      s.add(Step('侧平板 · 右侧', '第$r组，膝盖可落地', 25));
    }
  } else {
    s.add(const Step('鸟狗式 · 左右交替', '第1组 × 每侧8次，骨盆不晃', 50));
    s.add(const Step('鸟狗式 · 左右交替', '第2组 × 每侧8次', 50));
  }
  for (var r = 1; r <= 2; r++) {
    s.add(Step('${leg.$1} · 左侧', '第$r组，${leg.$2}', leg.$3));
    s.add(Step('${leg.$1} · 右侧', '第$r组，${leg.$2}', leg.$3));
  }
  s.add(const Step('臀桥', '第1组 × 15次，顶端停2秒', 50));
  s.add(const Step('臀桥', '第2组 × 15次，顶端停2秒', 50));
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
  final minsCtrl = TextEditingController(text: '10');
  final detailCtrl = TextEditingController();
  final noteCtrl = TextEditingController();

  @override
  void initState() {
    super.initState();
    steps = buildSteps(DateTime.now());
    load();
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
    });
  }

  Future<void> checkUpdate({bool silent = true}) async {
    try {
      final client = HttpClient();
      final req = await client.getUrl(Uri.parse(versionUrl));
      final res = await req.close();
      final body = await res.transform(utf8.decoder).join();
      final v = jsonDecode(body) as Map<String, dynamic>;
      final build = (v['build'] as num?)?.toInt() ?? 0;
      if (!mounted) return;
      if (build > appBuild) {
        showDialog(
          context: context,
          builder: (_) => AlertDialog(
            title: Text('发现新版本 ${v['version']}'),
            content: Text('${v['notes'] ?? ''}\n\n点下载后安装新版 APK 覆盖即可，本地打卡记录不会丢。'),
            actions: [
              TextButton(onPressed: () => Navigator.pop(context), child: const Text('以后再说')),
              FilledButton(
                  onPressed: () async {
                    Navigator.pop(context);
                    final url = Uri.parse(v['apk_url'] as String);
                    await launchUrl(url, mode: LaunchMode.externalApplication);
                  },
                  child: const Text('下载升级')),
            ],
          ),
        );
      } else if (!silent) {
        ScaffoldMessenger.of(context)
            .showSnackBar(const SnackBar(content: Text('已经是最新版本')));
      }
    } catch (_) {
      if (!silent && mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(const SnackBar(content: Text('检查升级失败，可能没网')));
      }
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

  void next() {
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
      steps = buildSteps(DateTime.now());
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

  @override
  Widget build(BuildContext context) {
    final pending = records.where((r) => r['synced'] != true).length;
    final cur = (idx >= 0 && idx < steps.length) ? steps[idx] : null;
    final exercisePage = ListView(padding: const EdgeInsets.all(16), children: [
        Card(
            child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(cur?.name ?? (idx >= steps.length ? '练完了，去下面打卡' : '今日混合练习'),
                      style: Theme.of(context).textTheme.headlineSmall),
                  Text(cur == null ? '共${steps.length}段，约${(total / 60).ceil()}分钟' : '${cur.detail} · 第${idx + 1}/${steps.length}段'),
                  Center(
                      child: Text(fmt(cur == null ? total : left),
                          style: const TextStyle(fontSize: 64, fontWeight: FontWeight.bold))),
                  LinearProgressIndicator(value: cur == null ? 1 : left / cur.sec),
                  const SizedBox(height: 14),
                  Row(children: [
                    Expanded(
                        child: FilledButton(
                            onPressed: toggle, child: Text(running ? '暂停' : '开始倒计时'))),
                    const SizedBox(width: 8),
                    OutlinedButton(onPressed: () => setState(next), child: const Text('跳过')),
                    const SizedBox(width: 8),
                    OutlinedButton(onPressed: reset, child: const Text('重置')),
                  ]),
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
                Text('设置', style: Theme.of(context).textTheme.titleLarge),
                const Text('当前版本 $appVersion'),
                const SizedBox(height: 12),
                OutlinedButton(
                    onPressed: () => checkUpdate(silent: false),
                    child: const Text('检查升级')),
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
