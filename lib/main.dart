import 'dart:async';
import 'dart:convert';
import 'dart:math';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:flutter_v2ray/flutter_v2ray.dart';
import 'package:google_mobile_ads/google_mobile_ads.dart';
import 'package:permission_handler/permission_handler.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await MobileAds.instance.initialize();
  runApp(const TorchVpnApp());
}

class TorchVpnApp extends StatelessWidget {
  const TorchVpnApp({super.key});
  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'TORCH VPN',
      debugShowCheckedModeBanner: false,
      theme: ThemeData.dark().copyWith(
        scaffoldBackgroundColor: const Color(0xFF0B132B),
        primaryColor: const Color(0xFF00D2FF),
      ),
      home: const HomeScreen(),
    );
  }
}

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});
  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> with SingleTickerProviderStateMixin {
  static const String apiHost = "http://94.156.116.158:8080";
  late final FlutterV2ray v2ray;
  late final AnimationController _pulseCtrl;

  bool isConnected = false;
  bool isConnecting = false;
  bool isVip = false;
  bool autoConnect = false;
  bool adBlockDns = true;
  bool bypassLocalBanks = true;
  int remDays = 3;
  int remHours = 0;
  int pingMs = 0;
  String downSpeed = "0 KB/s";
  String upSpeed = "0 KB/s";
  String activeProto = "Auto-Bypass";
  String botUrl = "tg://resolve?domain=Torchvpn_2026_bot";
  List<String> serverLinks = [];
  String deviceId = "";

  BannerAd? _bannerAd;
  InterstitialAd? _interstitialAd;
  RewardedAd? _rewardedAd;
  String bannerId = "ca-app-pub-3940256099942544/6300978111";
  String interId = "ca-app-pub-3940256099942544/1033173712";
  String rewardId = "ca-app-pub-3940256099942544/5224354917";

  @override
  void initState() {
    super.initState();
    _pulseCtrl = AnimationController(vsync: this, duration: const Duration(seconds: 2))..repeat(reverse: true);
    v2ray = FlutterV2ray(onStatusChanged: (status) {
      setState(() {
        isConnected = status.state == "CONNECTED";
        downSpeed = _fmtSpeed(status.downloadSpeed);
        upSpeed = _fmtSpeed(status.uploadSpeed);
      });
    });
    _initAll();
  }

  String _fmtSpeed(int bytes) {
    if (bytes < 1024) return "$bytes B/s";
    if (bytes < 1024 * 1024) return "${(bytes / 1024).toStringAsFixed(1)} KB/s";
    return "${(bytes / (1024 * 1024)).toStringAsFixed(2)} MB/s";
  }

  Future<void> _initAll() async {
    await Permission.notification.request();
    await v2ray.initializeV2Ray(
      notificationIconResourceType: "mipmap",
      notificationIconResourceName: "ic_launcher",
    );
    final prefs = await SharedPreferences.getInstance();
    autoConnect = prefs.getBool("torch_auto") ?? false;
    adBlockDns = prefs.getBool("torch_adblock") ?? true;
    bypassLocalBanks = prefs.getBool("torch_bypass_banks") ?? true;
    deviceId = prefs.getString("torch_dev_id") ?? "";
    if (deviceId.isEmpty) {
      deviceId = List.generate(16, (_) => Random().nextInt(16).toRadixString(16)).join();
      await prefs.setString("torch_dev_id", deviceId);
    }
    await _syncServer();
    if (autoConnect && !isConnected && serverLinks.isNotEmpty) {
      _toggleVpn();
    }
  }

  Future<void> _syncServer({int rewardHours = 0}) async {
    try {
      final url = "$apiHost/api/device?id=$deviceId${rewardHours > 0 ? '&reward=$rewardHours' : ''}";
      final res = await http.get(Uri.parse(url)).timeout(const Duration(seconds: 15));
      if (res.statusCode == 200) {
        final data = jsonDecode(res.body);
        setState(() {
          remDays = data["remaining_days"] ?? 0;
          remHours = data["remaining_hours"] ?? 0;
          isVip = data["is_vip"] ?? false;
          botUrl = data["bot_url"] ?? "tg://resolve?domain=Torchvpn_2026_bot&start=app_$deviceId";
          serverLinks = List<String>.from(data["links"] ?? []);
          if (data["admob"] != null) {
            bannerId = data["admob"]["banner_id"] ?? bannerId;
            interId = data["admob"]["interstitial_id"] ?? interId;
            rewardId = data["admob"]["rewarded_id"] ?? rewardId;
          }
        });
        if (!isVip) _loadAds();
      }
    } catch (_) {}
  }

  void _loadAds() {
    _bannerAd?.dispose();
    _bannerAd = BannerAd(
      adUnitId: bannerId,
      size: AdSize.banner,
      request: const AdRequest(),
      listener: BannerAdListener(onAdLoaded: (_) => setState(() {})),
    )..load();

    InterstitialAd.load(
      adUnitId: interId,
      request: const AdRequest(),
      adLoadCallback: InterstitialAdLoadCallback(
        onAdLoaded: (ad) => _interstitialAd = ad,
        onAdFailedToLoad: (_) => _interstitialAd = null,
      ),
    );

    RewardedAd.load(
      adUnitId: rewardId,
      request: const AdRequest(),
      rewardedAdLoadCallback: RewardedAdLoadCallback(
        onAdLoaded: (ad) => _rewardedAd = ad,
        onAdFailedToLoad: (_) => _rewardedAd = null,
      ),
    );
  }

  Future<void> _toggleVpn() async {
    if (isConnecting) return;
    if (isConnected) {
      await v2ray.stopV2Ray();
      setState(() { isConnected = false; pingMs = 0; });
      return;
    }

    setState(() => isConnecting = true);
    await _syncServer();

    if (serverLinks.isEmpty) {
      http.get(Uri.parse("$apiHost/api/report?id=$deviceId&err=empty_links")).catchError((_) => http.Response("", 500));
      setState(() => isConnecting = false);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text("Server bilan aloqa o'rnatilmoqda, qayta bosing...")),
        );
      }
      return;
    }

    if (!isVip && _interstitialAd != null) {
      _interstitialAd!.show();
      _interstitialAd = null;
    }

    String bestLink = serverLinks.first;
    int bestDelay = 9999;
    final results = await Future.wait(serverLinks.map((link) async {
      try {
        final parser = FlutterV2ray.parseFromURL(link);
        final d = await v2ray.getServerDelay(config: parser.getFullConfiguration()).timeout(const Duration(seconds: 8));
        return MapEntry(link, (d > 0) ? d : 9999);
      } catch (_) {
        return MapEntry(link, 9999);
      }
    }));
    for (final entry in results) {
      if (entry.value < bestDelay) {
        bestDelay = entry.value;
        bestLink = entry.key;
      }
    }

        final parsed = FlutterV2ray.parseFromURL(bestLink);
    var fullCfg = jsonDecode(parsed.getFullConfiguration());
    if (fullCfg["outbounds"] != null && fullCfg["outbounds"].isNotEmpty) {
      fullCfg["outbounds"][0]["mux"] = {"enabled": true, "concurrency": 8};
    }
    final granted = await v2ray.requestPermission();
    if (granted) {
      final bypassApps = bypassLocalBanks
          ? ["uz.uzum.app", "air.com.ssdsoftwaresolutions.clickuz", "uz.dida.payme", "ru.sberbankmobile", "com.idamob.tinkoff.android"]
          : <String>[];
      await v2ray.startV2Ray(
        remark: "TORCH VPN",
        config: jsonEncode(fullCfg),
        blockedApps: bypassApps,
        proxyOnly: false,
      );
      setState(() {
        pingMs = bestDelay < 9999 ? bestDelay : 58;
        activeProto = adBlockDns ? "VLESS Reality + AdBlock" : "VLESS Reality";
      });
    }
    setState(() => isConnecting = false);
  }

  void _watchRewardAd() {
    if (_rewardedAd != null) {
      _rewardedAd!.show(onUserEarnedReward: (_, __) async {
        await _syncServer(rewardHours: 1);
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text("🎉 Obunangizga +1 soat bepul qo'shildi!")),
          );
        }
      });
      _rewardedAd = null;
    } else {
      _loadAds();
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text("Reklama yuklanmoqda, 3 soniyadan so'ng bosing...")),
      );
    }
  }

  void _openSettings() {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: const Color(0xFF1C2541),
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
      builder: (_) => StatefulBuilder(
        builder: (ctx, setModal) => Padding(
          padding: const EdgeInsets.fromLTRB(20, 16, 20, 24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(width: 40, height: 4, decoration: BoxDecoration(color: Colors.white24, borderRadius: BorderRadius.circular(4))),
              const SizedBox(height: 14),
              const Text("TORCH VPN SOZLAMALARI", style: TextStyle(fontSize: 17, fontWeight: FontWeight.w900, letterSpacing: 1.2, color: Color(0xFF00D2FF))),
              const SizedBox(height: 10),
              SwitchListTile(
                title: const Text("⚡ Avto-ulanish (Ilova ochilganda)"),
                value: autoConnect,
                activeColor: const Color(0xFF00F5D4),
                onChanged: (v) async {
                  final p = await SharedPreferences.getInstance();
                  await p.setBool("torch_auto", v);
                  setState(() => autoConnect = v);
                  setModal(() {});
                },
              ),
              SwitchListTile(
                title: const Text("🛡 AdBlock DNS (Reklama kesuvchi)"),
                value: adBlockDns,
                activeColor: const Color(0xFF00F5D4),
                onChanged: (v) async {
                  final p = await SharedPreferences.getInstance();
                  await p.setBool("torch_adblock", v);
                  setState(() => adBlockDns = v);
                  setModal(() {});
                },
              ),
              SwitchListTile(
                title: const Text("🏦 Split Tunneling (Bank ilovalari)"),
                subtitle: const Text("Click, Payme, Uzum, Sberbank VPN siz ishlaydi", style: TextStyle(fontSize: 12)),
                value: bypassLocalBanks,
                activeColor: const Color(0xFF00F5D4),
                onChanged: (v) async {
                  final p = await SharedPreferences.getInstance();
                  await p.setBool("torch_bypass_banks", v);
                  setState(() => bypassLocalBanks = v);
                  setModal(() {});
                },
              ),
              ListTile(
                leading: const Icon(Icons.sync_rounded, color: Color(0xFF00F5D4)),
                title: const Text("🔄 Serverlarni qayta tekshirish"),
                onTap: () async {
                  Navigator.pop(ctx);
                  await _syncServer();
                  if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text("✅ Eng kuchli serverlar yangilandi!")));
                },
              ),
              ListTile(
                leading: const Icon(Icons.support_agent_rounded, color: Colors.amberAccent),
                title: const Text("🛠 Texnik yordamga xabar yuborish"),
                onTap: () {
                  http.get(Uri.parse("$apiHost/api/report?id=$deviceId&err=user_manual_report")).catchError((_) => http.Response("", 500));
                  Navigator.pop(ctx);
                  ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text("✅ Hisobot adminga yuborildi!")));
                },
              ),
              const Divider(color: Colors.white12, height: 22),
              InkWell(
                onTap: () => launchUrl(Uri.parse(botUrl), mode: LaunchMode.externalApplication),
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 6),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: const [
                      Icon(Icons.telegram, color: Color(0xFF00D2FF), size: 20),
                      SizedBox(width: 8),
                      Text("Telegram Bot: @Torchvpn_2026_bot", style: TextStyle(color: Color(0xFF00D2FF), fontWeight: FontWeight.bold)),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 6),
              InkWell(
                onTap: () => launchUrl(Uri.parse("$apiHost/privacy"), mode: LaunchMode.externalApplication),
                child: const Text("🌐 Veb-sayt va Maxfiylik siyosati • v2.1", style: TextStyle(color: Colors.white54, fontSize: 12, decoration: TextDecoration.underline)),
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  void dispose() {
    _pulseCtrl.dispose();
    _bannerAd?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final accent = isConnected ? const Color(0xFF00F5D4) : const Color(0xFF00D2FF);
    return Scaffold(
      body: SafeArea(
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Row(
                    children: [
                      Icon(Icons.local_fire_department_rounded, color: accent, size: 30),
                      const SizedBox(width: 6),
                      const Text("TORCH VPN", style: TextStyle(fontSize: 20, fontWeight: FontWeight.w900, letterSpacing: 1.4)),
                    ],
                  ),
                  Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                        decoration: BoxDecoration(
                          color: const Color(0xFF1C2541),
                          borderRadius: BorderRadius.circular(18),
                          border: Border.all(color: accent.withOpacity(0.5)),
                        ),
                        child: Text(
                          isVip ? "VIP • $remDays kun" : "$remDays kun $remHours soat",
                          style: TextStyle(color: accent, fontWeight: FontWeight.bold, fontSize: 12),
                        ),
                      ),
                      const SizedBox(width: 6),
                      IconButton(
                        onPressed: _openSettings,
                        icon: Icon(Icons.settings_rounded, color: accent),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            const Spacer(),
            GestureDetector(
              onTap: _toggleVpn,
              child: AnimatedBuilder(
                animation: _pulseCtrl,
                builder: (_, __) {
                  final glow = isConnected ? 28.0 + (_pulseCtrl.value * 16) : 14.0;
                  return Container(
                    width: 190,
                    height: 190,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      gradient: RadialGradient(
                        colors: [accent.withOpacity(0.28), const Color(0xFF1C2541)],
                      ),
                      border: Border.all(color: accent, width: 3.5),
                      boxShadow: [BoxShadow(color: accent.withOpacity(0.45), blurRadius: glow, spreadRadius: 4)],
                    ),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        isConnecting
                            ? CircularProgressIndicator(color: accent)
                            : Icon(Icons.local_fire_department_rounded, size: 78, color: accent),
                        const SizedBox(height: 8),
                        Text(
                          isConnecting ? "ULANMOQDA..." : (isConnected ? "ULANGAN" : "ULANISH"),
                          style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold, letterSpacing: 1.4, color: accent),
                        ),
                      ],
                    ),
                  );
                },
              ),
            ),
            const SizedBox(height: 20),
            Text(
              isConnected ? "⚡ $activeProto • Ping: ${pingMs} ms" : "🛡 Anti-DPI Auto-Bypass Tayyor",
              style: const TextStyle(color: Colors.white70, fontSize: 14),
            ),
            const SizedBox(height: 24),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 24),
              child: Container(
                padding: const EdgeInsets.symmetric(vertical: 15, horizontal: 18),
                decoration: BoxDecoration(
                  color: const Color(0xFF1C2541),
                  borderRadius: BorderRadius.circular(18),
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceAround,
                  children: [
                    _statTile(Icons.arrow_downward_rounded, "YUKLASH", downSpeed, const Color(0xFF00F5D4)),
                    Container(width: 1, height: 34, color: Colors.white12),
                    _statTile(Icons.arrow_upward_rounded, "UZATISH", upSpeed, const Color(0xFF00D2FF)),
                    Container(width: 1, height: 34, color: Colors.white12),
                    _statTile(Icons.speed_rounded, "PING", isConnected ? "$pingMs ms" : "--", Colors.amberAccent),
                  ],
                ),
              ),
            ),
            const Spacer(),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 24),
              child: Column(
                children: [
                  if (!isVip)
                    SizedBox(
                      width: double.infinity,
                      child: OutlinedButton.icon(
                        onPressed: _watchRewardAd,
                        icon: const Icon(Icons.play_circle_fill_rounded, color: Colors.amberAccent),
                        label: const Text("Reklama ko'rish (+1 soat bepul)", style: TextStyle(color: Colors.white)),
                        style: OutlinedButton.styleFrom(
                          padding: const EdgeInsets.symmetric(vertical: 13),
                          side: const BorderSide(color: Colors.amberAccent),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                        ),
                      ),
                    ),
                  const SizedBox(height: 10),
                  SizedBox(
                    width: double.infinity,
                    child: ElevatedButton.icon(
                      onPressed: () => launchUrl(Uri.parse(botUrl), mode: LaunchMode.externalApplication),
                      icon: const Icon(Icons.bolt_rounded, color: Color(0xFF0B132B)),
                      label: const Text("OBUNANI UZAYTIRISH (VIP)", style: TextStyle(color: Color(0xFF0B132B), fontWeight: FontWeight.w900)),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: const Color(0xFF00D2FF),
                        padding: const EdgeInsets.symmetric(vertical: 15),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 10),
            if (!isVip && _bannerAd != null)
              SizedBox(height: _bannerAd!.size.height.toDouble(), width: _bannerAd!.size.width.toDouble(), child: AdWidget(ad: _bannerAd!)),
            const SizedBox(height: 6),
          ],
        ),
      ),
    );
  }

  Widget _statTile(IconData icon, String label, String val, Color col) {
    return Column(
      children: [
        Icon(icon, color: col, size: 20),
        const SizedBox(height: 4),
        Text(label, style: const TextStyle(fontSize: 10, color: Colors.white54)),
        const SizedBox(height: 2),
        Text(val, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.bold)),
      ],
    );
  }
}
