import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'package:flutter/material.dart';
import 'package:flutter_v2ray/flutter_v2ray.dart';
import 'package:google_mobile_ads/google_mobile_ads.dart';
import 'package:http/http.dart' as http;
import 'package:permission_handler/permission_handler.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await MobileAds.instance.initialize();
  runApp(MaterialApp(title: 'TORCH VPN', debugShowCheckedModeBanner: false, theme: ThemeData.dark().copyWith(scaffoldBackgroundColor: const Color(0xFF0A0E17)), home: const HomeScreen()));
}

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});
  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> with SingleTickerProviderStateMixin {
  final String serverIp = '94.156.' + '116.158';
  late final String apiHost = 'http://$serverIp:8080';
  late final FlutterV2ray _v2;
  String deviceId = '', botUrl = 'tg://resolve?domain=Torchvpn_2026_bot', activeName = 'Reality Auto', stepText = '1. BOSHLANMOQDA...';
  bool isConnected = false, isConnecting = false, isVip = false, autoConnect = false, adBlockDns = true, bypassLocalBanks = true;
  int remDays = 3, remHours = 0, livePing = 0, selectedIdx = 0;
  Timer? _pingTimer;
  List<String> serverLinks = [];
  String bannerId = 'ca-app-pub-3940256099942544/6300978111', interId = 'ca-app-pub-3940256099942544/1033173712', rewardId = 'ca-app-pub-3940256099942544/5224354917';
  BannerAd? _bannerAd; InterstitialAd? _interstitialAd; RewardedAd? _rewardedAd;
  late AnimationController _pulseCtrl;

  @override
  void initState() {
    super.initState();
    _pulseCtrl = AnimationController(vsync: this, duration: const Duration(seconds: 2))..repeat(reverse: true);
    _v2 = FlutterV2ray(onStatusChanged: (st) {
      if (!mounted) return;
      final on = st.state == 'CONNECTED';
      setState(() { isConnected = on; if (on) isConnecting = false; });
      if (on) _startLivePing(); else { _pingTimer?.cancel(); setState(() => livePing = 0); }
    });
    _initAll();
  }

  void _startLivePing() {
    _pingTimer?.cancel();
    _pingTimer = Timer.periodic(const Duration(seconds: 1), (_) async {
      if (!mounted) return;
      final sw = Stopwatch()..start();
      try {
        final s = await Socket.connect('1.1.1.1', 443, timeout: const Duration(milliseconds: 900));
        sw.stop(); s.destroy();
        if (mounted) setState(() => livePing = sw.elapsedMilliseconds);
      } catch (_) {
        if (mounted) setState(() => livePing = 999);
        if (serverLinks.length > 1 && !isConnecting) {
          selectedIdx = (selectedIdx + 1) % serverLinks.length;
          _toggleVpn().then((_) => _toggleVpn());
        }
      }
    });
  }

  Future<void> _initAll() async {
    await Permission.notification.request();
    await _v2.initializeV2Ray();
    final p = await SharedPreferences.getInstance();
    deviceId = p.getString('torch_dev_id') ?? 'u${Random().nextInt(899999)+100000}${DateTime.now().millisecondsSinceEpoch%10000}';
    await p.setString('torch_dev_id', deviceId);
    autoConnect = p.getBool('torch_auto') ?? false;
    adBlockDns = p.getBool('torch_adblock') ?? true;
    bypassLocalBanks = p.getBool('torch_bypass_banks') ?? true;
    await _syncServer();
    _loadAds();
    if (autoConnect && serverLinks.isNotEmpty) _toggleVpn();
  }

  Future<void> _syncServer({bool reward = false}) async {
    try {
      final res = await http.get(Uri.parse('$apiHost/api/device?id=$deviceId${reward ? "&reward=1" : ""}')).timeout(const Duration(seconds: 12));
      if (res.statusCode == 200) {
        final d = jsonDecode(res.body);
        setState(() {
          isVip = d['is_vip'] ?? false; remDays = d['remaining_days'] ?? 0; remHours = d['remaining_hours'] ?? 0; botUrl = d['bot_url'] ?? botUrl;
          serverLinks = List<String>.from(d['links'] ?? []);
          if (d['admob'] != null) { bannerId = d['admob']['banner_id'] ?? bannerId; interId = d['admob']['interstitial_id'] ?? interId; rewardId = d['admob']['rewarded_id'] ?? rewardId; }
        });
      }
    } catch (_) {}
  }

  void _loadAds() {
    if (isVip) return;
    _bannerAd = BannerAd(adUnitId: bannerId, size: AdSize.banner, request: const AdRequest(), listener: BannerAdListener(onAdLoaded: (_) => setState(() {})))..load();
    InterstitialAd.load(adUnitId: interId, request: const AdRequest(), adLoadCallback: InterstitialAdLoadCallback(onAdLoaded: (ad) => _interstitialAd = ad, onAdFailedToLoad: (_) {}));
    RewardedAd.load(adUnitId: rewardId, request: const AdRequest(), rewardedAdLoadCallback: RewardedAdLoadCallback(onAdLoaded: (ad) => _rewardedAd = ad, onAdFailedToLoad: (_) {}));
  }
  String _nodeLabel(String l) {
    if (l.contains('#JP_Tokyo')) return '🇯🇵 Yaponiya • Tokyo Edge';
    if (l.contains('#KR_Seoul')) return '🇰🇷 Janubiy Koreya • Seoul';
    if (l.contains('#CN_HongKong')) return '🇭🇰 Xitoy / Gonkong • Asia';
    if (l.contains('#US_Alaska')) return '🇺🇸 Alyaska • North Edge';
    if (l.contains('trycloudflare')) return '🚀 Cloudflare CDN Turbo';
    if (l.startsWith('trojan://')) return '🛡 Trojan Reality (2087)';
    if (l.startsWith('vmess://')) return '⚡ VMess WS CDN (2095)';
    if (l.contains(':8443')) return '🇷🇺 RU Yandex Reality (8443)';
    return '🌍 Global Reality (443)';
  }

  Future<void> _toggleVpn() async {
    try {
      if (isConnected) {
        await _v2.stopV2Ray();
        _pingTimer?.cancel();
        setState(() { isConnected = false; livePing = 0; });
        return;
      }
      setState(() { isConnecting = true; stepText = '1. KALIT OLINMOQDA...'; });
      await _syncServer().timeout(const Duration(seconds: 8));
      if (serverLinks.isEmpty) {
        setState(() => isConnecting = false);
        if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Server havolasi kelmadi!')));
        return;
      }
      String best = (selectedIdx < serverLinks.length) ? serverLinks[selectedIdx] : serverLinks.first;
      final parsed = FlutterV2ray.parseFromURL(best);
      final cfg = jsonDecode(parsed.getFullConfiguration());
      cfg['dns'] = {'servers': ['1.1.1.1', '8.8.8.8']};
      if (cfg['outbounds'] != null && cfg['outbounds'].isNotEmpty) {
        cfg['outbounds'][0].remove('mux');
      }
      setState(() => stepText = '2. RUXSAT TEKSHIRUVI...');
      final ok = await _v2.requestPermission().timeout(const Duration(seconds: 8), onTimeout: () => true);
      if (!ok) {
        setState(() => isConnecting = false);
        if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('VPN ruxsati rad etildi!')));
        return;
      }
      setState(() {
        stepText = '3. YADRO YONMOQDA...';
        activeName = best.contains('trycloudflare') ? 'Cloudflare CDN Turbo' : (best.contains(':8443') ? 'RU Yandex Reality' : 'Global Reality');
      });
      await _v2.startV2Ray(
        remark: 'TORCH VPN',
        config: jsonEncode(cfg),
      ).timeout(const Duration(seconds: 8));
      setState(() { isConnected = true; isConnecting = false; });
      _startLivePing();
    } catch (e) {
      setState(() => isConnecting = false);
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(duration: const Duration(seconds: 8), content: Text('Sabab: $e')));
    }
  }

  void _openSettings() {
    showModalBottomSheet(context: context, isScrollControlled: true, backgroundColor: const Color(0xFF1C2541), shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(24))), builder: (_) => StatefulBuilder(builder: (ctx, setM) => Padding(
      padding: const EdgeInsets.fromLTRB(20, 16, 20, 24),
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        const Text('TORCH VPN SOZLAMALARI', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w900, color: Color(0xFF00D2FF))),
        SwitchListTile(title: const Text('⚡ Avto-ulanish'), value: autoConnect, activeColor: const Color(0xFF00F5D4), onChanged: (v) async { (await SharedPreferences.getInstance()).setBool('torch_auto', v); setState(() => autoConnect = v); setM(() {}); }),
        SwitchListTile(title: const Text('🛡 AdBlock DNS'), value: adBlockDns, activeColor: const Color(0xFF00F5D4), onChanged: (v) async { (await SharedPreferences.getInstance()).setBool('torch_adblock', v); setState(() => adBlockDns = v); setM(() {}); }),
        SwitchListTile(title: const Text('🏦 Split Tunneling (Bank ilovalari)'), value: bypassLocalBanks, activeColor: const Color(0xFF00F5D4), onChanged: (v) async { (await SharedPreferences.getInstance()).setBool('torch_bypass_banks', v); setState(() => bypassLocalBanks = v); setM(() {}); }),
        ListTile(leading: const Icon(Icons.sync_rounded, color: Color(0xFF00F5D4)), title: const Text('🔄 Serverlarni yangilash'), onTap: () async { Navigator.pop(ctx); await _syncServer(); }),
        const Divider(color: Colors.white12),
        InkWell(onTap: () => launchUrl(Uri.parse(botUrl), mode: LaunchMode.externalApplication), child: const Padding(padding: EdgeInsets.all(6), child: Text('🤖 Telegram Bot: @Torchvpn_2026_bot', style: TextStyle(color: Color(0xFF00D2FF), fontWeight: FontWeight.bold)))),
        InkWell(onTap: () => launchUrl(Uri.parse('$apiHost/privacy'), mode: LaunchMode.externalApplication), child: const Text('🌐 Veb-sayt va Maxfiylik siyosati • v3.0', style: TextStyle(color: Colors.white54, fontSize: 12))),
      ]),
    )));
  }

  @override
  void dispose() { _pingTimer?.cancel(); _pulseCtrl.dispose(); _bannerAd?.dispose(); super.dispose(); }

  @override
  Widget build(BuildContext context) {
    final ac = isConnected ? const Color(0xFF00F5D4) : const Color(0xFF00D2FF);
    final pc = livePing == 0 ? Colors.white54 : (livePing < 120 ? const Color(0xFF00F5D4) : (livePing < 250 ? Colors.amber : Colors.redAccent));
    return Scaffold(
      appBar: AppBar(backgroundColor: Colors.transparent, elevation: 0, title: Row(children: [Icon(Icons.local_fire_department_rounded, color: ac), const SizedBox(width: 8), const Text('TORCH VPN 3.0', style: TextStyle(fontWeight: FontWeight.w900))]), actions: [IconButton(icon: const Icon(Icons.settings_rounded), onPressed: _openSettings)]),
      body: Column(children: [
        Container(margin: const EdgeInsets.symmetric(horizontal: 20, vertical: 8), padding: const EdgeInsets.all(14), decoration: BoxDecoration(color: const Color(0xFF141B2D), borderRadius: BorderRadius.circular(18)), child: Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
          Column(crossAxisAlignment: CrossAxisAlignment.start, children: [const Text('Qolgan obuna:', style: TextStyle(color: Colors.white54, fontSize: 12)), Text('$remDays kun $remHours soat', style: const TextStyle(fontSize: 17, fontWeight: FontWeight.bold))]),
          ElevatedButton(onPressed: () => launchUrl(Uri.parse(botUrl), mode: LaunchMode.externalApplication), style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFF00D2FF), foregroundColor: Colors.black), child: const Text('VIP OLISH')),
        ])),
        const Spacer(),
        GestureDetector(onTap: _toggleVpn, child: AnimatedBuilder(animation: _pulseCtrl, builder: (_, __) => Container(
          width: 195 + (_pulseCtrl.value * 12), height: 195 + (_pulseCtrl.value * 12),
          decoration: BoxDecoration(shape: BoxShape.circle, gradient: RadialGradient(colors: [ac.withOpacity(0.32), Colors.transparent]), border: Border.all(color: ac, width: 3.5), boxShadow: [BoxShadow(color: ac.withOpacity(0.38), blurRadius: 32)]),
          child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [Icon(isConnecting ? Icons.sync : Icons.power_settings_new_rounded, size: 66, color: ac), const SizedBox(height: 8), Text(isConnecting ? stepText : (isConnected ? 'ULANGAN' : 'ULANISH'), style: TextStyle(fontSize: 17, fontWeight: FontWeight.w900, color: ac))]),
        ))),
        const SizedBox(height: 20),
        GestureDetector(
          onTap: () {
            if (serverLinks.isEmpty) return;
            showModalBottomSheet(context: context, backgroundColor: const Color(0xFF1C2541), shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(20))), builder: (ctx) => Column(mainAxisSize: MainAxisSize.min, children: [
              const Padding(padding: EdgeInsets.all(14), child: Text('SERVERNI TANLANG', style: TextStyle(fontWeight: FontWeight.bold, color: Color(0xFF00D2FF)))),
              ...List.generate(serverLinks.length, (i) {
                final l = serverLinks[i];
                final title = _nodeLabel(l);
                return ListTile(leading: Icon(selectedIdx == i ? Icons.radio_button_checked : Icons.radio_button_off, color: const Color(0xFF00F5D4)), title: Text(title), onTap: () { setState(() => selectedIdx = i); Navigator.pop(ctx); if (isConnected) { _toggleVpn().then((_) => _toggleVpn()); } });
              }),
              const SizedBox(height: 12),
            ]));
          },
          child: Container(padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10), decoration: BoxDecoration(color: const Color(0xFF141B2D), borderRadius: BorderRadius.circular(20), border: Border.all(color: Colors.white12)), child: Row(mainAxisSize: MainAxisSize.min, children: [
            Text(isConnected ? '🛡 $activeName ▾' : '⚡ Server tanlash (${serverLinks.length} ta) ▾', style: const TextStyle(color: Colors.white70, fontSize: 13)),
            const SizedBox(width: 10), Icon(Icons.speed_rounded, size: 16, color: pc), const SizedBox(width: 4), Text(livePing > 0 ? '$livePing ms' : '...', style: TextStyle(color: pc, fontWeight: FontWeight.bold)),
          ])),
        ),
        const Spacer(),
        if (!isVip) Padding(padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 6), child: SizedBox(width: double.infinity, height: 46, child: OutlinedButton.icon(onPressed: () { if (_rewardedAd != null) { _rewardedAd!.show(onUserEarnedReward: (_, __) => _syncServer(reward: true)); _rewardedAd = null; _loadAds(); } else { _loadAds(); } }, icon: const Icon(Icons.play_circle_fill_rounded, color: Colors.amber), label: const Text("Reklama ko'rish (+1 soat)", style: TextStyle(color: Colors.white))))),
        Padding(padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 6), child: SizedBox(width: double.infinity, height: 46, child: ElevatedButton.icon(onPressed: () => launchUrl(Uri.parse(botUrl), mode: LaunchMode.externalApplication), icon: const Icon(Icons.telegram), label: const Text('OBUNANI UZAYTIRISH (BOT)'), style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFF1C2541), foregroundColor: const Color(0xFF00D2FF))))),
        if (!isVip && _bannerAd != null) SizedBox(width: _bannerAd!.size.width.toDouble(), height: _bannerAd!.size.height.toDouble(), child: AdWidget(ad: _bannerAd!)) else const SizedBox(height: 12),
      ]),
    );
  }
}
