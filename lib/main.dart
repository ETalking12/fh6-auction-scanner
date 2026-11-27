import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:camera/camera.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:google_mlkit_text_recognition/google_mlkit_text_recognition.dart';
import 'widgets/season_sync_status.dart';

List<CameraDescription> cameras = [];

const String PLAYLIST_FEED_URL =
    "https://raw.githubusercontent.com/ETalking12/fh6-auction-scanner/main/playlist.json?v=2";

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  try {
    cameras = await availableCameras();
  } catch (e) {
    debugPrint("Камеры не найдены: $e");
  }
  runApp(const MaterialApp(
    debugShowCheckedModeBanner: false,
    home: Forza6SniperApp(),
  ));
}

class WatchlistItem {
  final String id;
  String name;
  int buyPrice;
  int targetPrice;
  int projectedPrice;
  String status;
  final String dateAdded;

  WatchlistItem({
    required this.id,
    required this.name,
    required this.buyPrice,
    required this.targetPrice,
    required this.projectedPrice,
    required this.status,
    required this.dateAdded,
  });

  Map<String, dynamic> toMap() => {
        "id": id,
        "name": name,
        "buyPrice": buyPrice,
        "targetPrice": targetPrice,
        "projectedPrice": projectedPrice,
        "status": status,
        "dateAdded": dateAdded,
      };

  factory WatchlistItem.fromMap(Map<String, dynamic> map) => WatchlistItem(
        id: map["id"]?.toString() ?? "",
        name: map["name"]?.toString() ?? "Неизвестно",
        buyPrice: (map["buyPrice"] as num?)?.toInt() ?? 0,
        targetPrice: (map["targetPrice"] as num?)?.toInt() ?? 20000000,
        projectedPrice: (map["projectedPrice"] as num?)?.toInt() ?? 20000000,
        status: map["status"]?.toString() ?? "HOLD",
        dateAdded: map["dateAdded"]?.toString() ?? "",
      );
}

class Forza6SniperApp extends StatefulWidget {
  const Forza6SniperApp({super.key});

  @override
  State<Forza6SniperApp> createState() => _Forza6SniperAppState();
}

class _Forza6SniperAppState extends State<Forza6SniperApp> {
  int _currentIndex = 0;
  List<WatchlistItem> _portfolio = [];
  List<String> _globalCarDatabase = [];

  @override
  void initState() {
    super.initState();
    _loadPortfolio();
    _preloadGlobalDatabase();
  }

  Future<void> _loadPortfolio() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString("user_portfolio_list");
    if (raw != null) {
      try {
        final List decoded = jsonDecode(raw);
        if (mounted) {
          setState(() {
            _portfolio = decoded.map((e) => WatchlistItem.fromMap(e)).toList();
          });
        }
      } catch (e) {
        debugPrint("Ошибка загрузки портфеля: $e");
      }
    }
  }

  Future<void> _savePortfolio() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = jsonEncode(_portfolio.map((e) => e.toMap()).toList());
    await prefs.setString("user_portfolio_list", raw);
  }

  Future<void> _preloadGlobalDatabase() async {
    try {
      final res = await http
          .get(Uri.parse(
              "https://docs.google.com/spreadsheets/d/1GvM6Q5PD9UH5QxWI2VSMxWiTFkR4RShc/export?format=csv"))
          .timeout(const Duration(seconds: 10));
      if (res.statusCode == 200) {
        final bodyString = utf8.decode(res.bodyBytes);
        List<String> lines = const LineSplitter().convert(bodyString);
        List<String> cars = [];
        String lastBrand = "";
        for (int i = 1; i < lines.length; i++) {
          List<String> rawParts =
              lines[i].split(RegExp(r',(?=(?:[^\"]*\"[^\"]*\")*[^\"]*$)'));
          List<String> parts = rawParts
              .map((e) => e.replaceAll('"', '').trim())
              .where((e) => e.isNotEmpty)
              .toList();
          if (parts.isEmpty) continue;
          if (parts.length > 1) {
            lastBrand = parts[0];
            cars.add(parts.sublist(0, 2).join(" "));
          } else if (lastBrand.isNotEmpty) {
            cars.add("$lastBrand ${parts[0]}");
          }
        }
        if (mounted) setState(() => _globalCarDatabase = cars);
      }
    } catch (_) {}
  }

  void _addQuickSnipeToPortfolio(
      String carName, int buyPrice, int currentMarket, int projectedValue) {
    final newItem = WatchlistItem(
      id: DateTime.now().millisecondsSinceEpoch.toString(),
      name: carName,
      buyPrice: buyPrice,
      targetPrice: currentMarket,
      projectedPrice: projectedValue,
      status: "HOLD",
      dateAdded: "${DateTime.now().day}.${DateTime.now().month}",
    );
    setState(() => _portfolio.insert(0, newItem));
    _savePortfolio();
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
          content: Text("✓ Активы обновлены: $carName"),
          backgroundColor: Colors.green[800],
          duration: const Duration(seconds: 2)),
    );
  }

  @override
  Widget build(BuildContext context) {
    final screens = [
      ScannerTab(
          onAddToPortfolio: _addQuickSnipeToPortfolio,
          referenceCars: _globalCarDatabase),
      const StrategyAdvisorTab(),
      PriceDatabaseTab(onAddToPortfolio: _addQuickSnipeToPortfolio),
      WatchlistTab(portfolio: _portfolio, onUpdate: _savePortfolio),
    ];

    return Scaffold(
      body: screens[_currentIndex],
      bottomNavigationBar: BottomNavigationBar(
        currentIndex: _currentIndex,
        onTap: (i) => setState(() => _currentIndex = i),
        backgroundColor: const Color(0xFF161616),
        selectedItemColor: Colors.greenAccent,
        unselectedItemColor: Colors.white54,
        type: BottomNavigationBarType.fixed,
        items: const [
          BottomNavigationBarItem(icon: Icon(Icons.camera_alt), label: "Сканер"),
          BottomNavigationBarItem(
              icon: Icon(Icons.auto_awesome), label: "Аналитика"),
          BottomNavigationBarItem(icon: Icon(Icons.search), label: "База Цен"),
          BottomNavigationBarItem(icon: Icon(Icons.inventory), label: "Радар"),
        ],
      ),
    );
  }
}

// =======================================================
// 1. АВТОМАТИЧЕСКИЙ СЕЗОННЫЙ СОВЕТНИК
// =======================================================
class StrategyAdvisorTab extends StatefulWidget {
  const StrategyAdvisorTab({super.key});
  @override
  State<StrategyAdvisorTab> createState() => _StrategyAdvisorTabState();
}

class _StrategyAdvisorTabState extends State<StrategyAdvisorTab> {
  Map<String, dynamic>? _playlistData;
  bool _isLoading = true;
  String _errorMsg = "";
  late Timer _timer;
  String _timeRemaining = "";

  @override
  void initState() {
    super.initState();
    _fetchPlaylistData();
    _startCountdownTimer();
  }

  @override
  void dispose() {
    _timer.cancel();
    super.dispose();
  }

  void _startCountdownTimer() {
    _updateTimer();
    _timer = Timer.periodic(const Duration(seconds: 1), (_) => _updateTimer());
  }

  void _updateTimer() {
    final now = DateTime.now().toUtc();
    int daysUntilThursday = (DateTime.thursday - now.weekday) % 7;
    if (daysUntilThursday == 0 &&
        (now.hour > 14 || (now.hour == 14 && now.minute >= 30))) {
      daysUntilThursday = 7;
    }
    DateTime nextThursday = DateTime.utc(now.year, now.month, now.day)
        .add(Duration(days: daysUntilThursday));
    nextThursday = DateTime.utc(
        nextThursday.year, nextThursday.month, nextThursday.day, 14, 30);
    Duration diff = nextThursday.difference(now);
    if (diff.isNegative) diff = const Duration(seconds: 0);

    int days = diff.inDays;
    int hours = diff.inHours % 24;
    int minutes = diff.inMinutes % 60;
    int seconds = diff.inSeconds % 60;

    if (mounted) {
      setState(() {
        _timeRemaining =
            "${days}д ${hours}ч ${minutes}м ${seconds}с до смены сезона";
      });
    }
  }

  Future<void> _fetchPlaylistData() async {
    setState(() {
      _isLoading = true;
      _errorMsg = "";
    });
    try {
      final timestamp = DateTime.now().millisecondsSinceEpoch;
      final uncashedUrl = "$PLAYLIST_FEED_URL&t=$timestamp";

      final res = await http
          .get(Uri.parse(uncashedUrl))
          .timeout(const Duration(seconds: 10));
      if (!mounted) return;

      if (res.statusCode == 200) {
        final decoded = jsonDecode(utf8.decode(res.bodyBytes));
        setState(() {
          _playlistData = decoded;
          _isLoading = false;
        });
      } else {
        setState(() {
          _errorMsg = "Сервер недоступен (Код: ${res.statusCode})";
          _isLoading = false;
        });
      }
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _errorMsg = "Ошибка сети: проверьте подключение";
        _isLoading = false;
      });
    }
  }

  void _showCarDetails(
      BuildContext context, String carName, String estValue, String season) {
    const String imageUrl =
        "https://images.unsplash.com/photo-1503376780353-7e6692767b70?auto=format&fit=crop&w=800&q=80";

    showDialog(
      context: context,
      builder: (ctx) => Dialog(
        backgroundColor: Colors.transparent,
        child: Container(
          decoration: BoxDecoration(
            color: const Color(0xFF1E1E1E),
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: Colors.greenAccent, width: 1),
          ),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(16),
            child: Stack(
              children: [
                Positioned.fill(
                  child: ShaderMask(
                    shaderCallback: (rect) {
                      return LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [
                          Colors.black.withOpacity(0.3),
                          Colors.black.withOpacity(0.95)
                        ],
                      ).createShader(rect);
                    },
                    blendMode: BlendMode.darken,
                    child: Image.network(
                      imageUrl,
                      fit: BoxFit.cover,
                      errorBuilder: (context, error, stackTrace) =>
                          Container(color: const Color(0xFF1E1E1E)),
                    ),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.all(16.0),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          const Icon(Icons.directions_car,
                              color: Colors.greenAccent),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Text(carName,
                                style: const TextStyle(
                                    color: Colors.white,
                                    fontSize: 16,
                                    fontWeight: FontWeight.bold)),
                          ),
                        ],
                      ),
                      const Divider(color: Colors.white24, height: 20),
                      _buildSpecRow("Сезон награды:", season),
                      _buildSpecRow("Рыночный потолок:", estValue),
                      _buildSpecRow("Рекомендуемый класс:", "S1 900 / S2 998"),
                      _buildSpecRow("Тип привода:", "Полный (AWD) / Задний"),
                      _buildSpecRow("Ликвидность:", "🔥 Дефицит (Топ)"),
                      const SizedBox(height: 12),
                      const Text(
                        "💡 Совет по снайпингу: Модель пользуется повышенным спросом в текущей серии. Скупайте сезонные лоты по выгодным ценам мгновенного выкупа.",
                        style: TextStyle(
                            color: Colors.white70, fontSize: 12, height: 1.4),
                      ),
                      const SizedBox(height: 16),
                      Align(
                        alignment: Alignment.centerRight,
                        child: TextButton(
                          onPressed: () => Navigator.pop(ctx),
                          child: const Text("ЗАКРЫТЬ",
                              style: TextStyle(
                                  color: Colors.greenAccent,
                                  fontWeight: FontWeight.bold)),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildSpecRow(String label, String value) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(label, style: const TextStyle(color: Colors.grey, fontSize: 12)),
          const SizedBox(width: 8),
          Flexible(
            child: Text(
              value,
              textAlign: TextAlign.end,
              style: const TextStyle(
                  color: Colors.white,
                  fontWeight: FontWeight.bold,
                  fontSize: 12),
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFF121212),
      appBar: AppBar(
        title: const Text("Forza6Sniper | Сезон & Советы",
            style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
        backgroundColor: const Color(0xFF1E1E1E),
        elevation: 0,
        actions: [
          IconButton(
            icon: const Icon(Icons.refresh, color: Colors.greenAccent),
            onPressed: _isLoading ? null : _fetchPlaylistData,
          )
        ],
      ),
      body: _isLoading
          ? const Center(
              child: CircularProgressIndicator(color: Colors.greenAccent))
          : _errorMsg.isNotEmpty
              ? Center(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Text(_errorMsg,
                          style: const TextStyle(color: Colors.redAccent)),
                      const SizedBox(height: 12),
                      ElevatedButton(
                        style: ElevatedButton.styleFrom(
                            backgroundColor: Colors.greenAccent),
                        onPressed: _fetchPlaylistData,
                        child: const Text("Повторить",
                            style: TextStyle(color: Colors.black)),
                      )
                    ],
                  ),
                )
              : _buildStructuredView(_playlistData!),
    );
  }

  Widget _buildStructuredView(Map<String, dynamic> data) {
    final season = data['current_season']?.toString() ?? "WINTER";
    final series = data['series_number']?.toString() ?? "Series";
    final seriesRewards = data['series_rewards']?.toString() ?? "";
    final advice = data['trading_advice']?.toString() ?? "";
    final lastUpdated = data['last_updated']?.toString();
    final List cars20 = (data['cars_20pts'] is List) ? data['cars_20pts'] : [];
    final List cars40 = (data['cars_40pts'] is List) ? data['cars_40pts'] : [];

    return ListView(
      padding: const EdgeInsets.all(14),
      physics: const BouncingScrollPhysics(),
      children: [
        Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            gradient: LinearGradient(colors: [
              Colors.green.shade900.withOpacity(0.5),
              const Color(0xFF1E1E1E)
            ]),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: Colors.greenAccent.withOpacity(0.3)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Icon(Icons.calendar_today,
                      color: Colors.greenAccent, size: 26),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(season.toUpperCase(),
                            style: const TextStyle(
                                color: Colors.white,
                                fontWeight: FontWeight.bold,
                                fontSize: 16)),
                        Text(series,
                            style: const TextStyle(
                                color: Colors.greenAccent, fontSize: 12)),
                      ],
                    ),
                  ),
                  SeasonSyncStatus(
                    lastUpdated: lastUpdated,
                    isSynced: true,
                  ),
                ],
              ),
              const Divider(color: Colors.white24, height: 20),
              Row(
                children: [
                  const Icon(Icons.timer, color: Colors.amberAccent, size: 16),
                  const SizedBox(width: 8),
                  Text(_timeRemaining,
                      style: const TextStyle(
                          color: Colors.white70,
                          fontSize: 11,
                          fontWeight: FontWeight.w500)),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 14),
        if (seriesRewards.isNotEmpty) ...[
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: const Color(0xFF1E1E1E),
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: Colors.amberAccent.withOpacity(0.3)),
            ),
            child: Row(
              children: [
                const Icon(Icons.stars, color: Colors.amberAccent, size: 20),
                const SizedBox(width: 10),
                Expanded(
                    child: Text(seriesRewards,
                        style: const TextStyle(
                            color: Colors.white70,
                            fontSize: 12,
                            fontWeight: FontWeight.w500))),
              ],
            ),
          ),
          const SizedBox(height: 14),
        ],
        if (cars20.isNotEmpty) ...[
          const Text("🏆 НАГРАДЫ 20 PTS",
              style: TextStyle(
                  color: Colors.white70,
                  fontSize: 12,
                  fontWeight: FontWeight.bold)),
          const SizedBox(height: 6),
          ...cars20
              .map((c) => _buildCarCard(context, c, Colors.amberAccent, season)),
          const SizedBox(height: 12),
        ],
        if (cars40.isNotEmpty) ...[
          const Text("⭐ НАГРАДЫ 40 PTS",
              style: TextStyle(
                  color: Colors.white70,
                  fontSize: 12,
                  fontWeight: FontWeight.bold)),
          const SizedBox(height: 6),
          ...cars40
              .map((c) => _buildCarCard(context, c, Colors.cyanAccent, season)),
          const SizedBox(height: 12),
        ],
        if (advice.isNotEmpty) ...[
          const Text("💡 СТРАТЕГИЯ СНАЙПИНГА",
              style: TextStyle(
                  color: Colors.white70,
                  fontSize: 12,
                  fontWeight: FontWeight.bold)),
          const SizedBox(height: 6),
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
                color: const Color(0xFF1E1E1E),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: Colors.white12)),
            child: Text(advice,
                style: const TextStyle(
                    color: Colors.white, fontSize: 13, height: 1.45)),
          ),
        ],
        const SizedBox(height: 20),
      ],
    );
  }

  Widget _buildCarCard(BuildContext context, dynamic carData,
      Color accentColor, String activeSeason) {
    String name = "Автомобиль";
    String val = "";
    if (carData is Map) {
      name = carData['name']?.toString() ?? "Автомобиль";
      val = carData['est_value']?.toString() ?? "";
    }

    return Card(
      color: const Color(0xFF1E1E1E),
      margin: const EdgeInsets.only(bottom: 8),
      shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(10),
          side: const BorderSide(color: Colors.white10)),
      child: ListTile(
        onTap: () => _showCarDetails(context, name, val, activeSeason),
        contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 2),
        leading: Icon(Icons.directions_car, color: accentColor),
        title: Text(name,
            style: const TextStyle(
                color: Colors.white,
                fontWeight: FontWeight.bold,
                fontSize: 13)),
        subtitle: const Text("Тапните для просмотра характеристик",
            style: TextStyle(color: Colors.white38, fontSize: 10)),
        trailing: val.isNotEmpty
            ? Text(val,
                style: TextStyle(
                    color: accentColor,
                    fontWeight: FontWeight.bold,
                    fontSize: 12))
            : null,
      ),
    );
  }
}

// ==========================================
// 2. СКАНЕР АУКЦИОНА (УЛУЧШЕННЫЙ)
// ==========================================
class ScannerTab extends StatefulWidget {
  final Function(
      String name, int price, int marketPrice, int projectedPrice) onAddToPortfolio;
  final List<String> referenceCars;
  const ScannerTab(
      {super.key,
      required this.onAddToPortfolio,
      required this.referenceCars});
  @override
  State<ScannerTab> createState() => _ScannerTabState();
}

class _ScannerLotCandidate {
  final String carName;
  final int currentBid;
  final int buyoutPrice;
  final double top;

  const _ScannerLotCandidate({
    required this.carName,
    required this.currentBid,
    required this.buyoutPrice,
    required this.top,
  });
}

class _ScannerTabState extends State<ScannerTab> {
  CameraController? _controller;
  final TextRecognizer _textRecognizer = TextRecognizer();
  bool _isProcessing = false;
  bool _isScanning = false;
  bool _isPaused = false;
  bool _isTorchOn = false;

  int _targetMarketValue = 20000000;
  double _desiredDiscount = 0.30;

  int _detectedPrice = 0;
  int _detectedBidPrice = 0;
  String _detectedCarName = "";
  bool _isSnipeAlert = false;
  int _snipeConfirmStreak = 0;
  String _lastRawText = "Готов к сканированию...";
  String _statusBanner = "Наведите камеру на карточки лотов аукциона";

  final List<int> _sessionScannedPrices = [];
  int _sessionAveragePrice = 0;

  static final RegExp _noiseLinePattern = RegExp(
    r'^(аукционный дом|ставка перебита|вы лидируете|завершается|истекает|осталось|меню выкупа|выбрать|назад|настройки аукциона|описание аукциона|auction house|outbid|winning|ending soon|time remaining)$',
    caseSensitive: false,
  );

  @override
  void initState() {
    super.initState();
    _loadCalibration();
    _initCamera();
  }

  Future<void> _loadCalibration() async {
    final prefs = await SharedPreferences.getInstance();
    if (!mounted) return;
    setState(() {
      _targetMarketValue = prefs.getInt("snipe_market_value") ?? 20000000;
      _desiredDiscount = prefs.getDouble("snipe_discount") ?? 0.30;

      final List<String>? savedPrices =
          prefs.getStringList("session_sold_prices");
      if (savedPrices != null) {
        _sessionScannedPrices.clear();
        for (final s in savedPrices) {
          final parsed = int.tryParse(s) ?? 0;
          if (_isPlausibleAuctionPrice(parsed)) {
            _sessionScannedPrices.add(parsed);
          }
        }
        _recalculateMedianMarket();
      }
    });
  }

  void _recalculateMedianMarket() {
    if (_sessionScannedPrices.isEmpty) {
      _sessionAveragePrice = 0;
      return;
    }
    final sorted = List<int>.from(_sessionScannedPrices)..sort();
    final mid = sorted.length ~/ 2;
    if (sorted.length.isOdd) {
      _sessionAveragePrice = sorted[mid];
    } else {
      _sessionAveragePrice = ((sorted[mid - 1] + sorted[mid]) / 2).round();
    }
  }

  bool _isPlausibleAuctionPrice(int val) {
    // Отсекаем мелкие обрывки вроде 20000, годы и нереалистичные значения
    return val >= 50000 && val <= 40000000;
  }

  Future<void> _saveCalibration(int value, double discount) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setInt("snipe_market_value", value);
    await prefs.setDouble("snipe_discount", discount);
    if (!mounted) return;
    setState(() {
      _targetMarketValue = value;
      _desiredDiscount = discount;
      _snipeConfirmStreak = 0;
    });
  }

  Future<void> _saveSessionPrices() async {
    final prefs = await SharedPreferences.getInstance();
    final stringPrices =
        _sessionScannedPrices.map((e) => e.toString()).toList();
    await prefs.setStringList("session_sold_prices", stringPrices);
  }

  Future<void> _resetSessionStats() async {
    _sessionScannedPrices.clear();
    _sessionAveragePrice = 0;
    _snipeConfirmStreak = 0;
    await _saveSessionPrices();
    if (!mounted) return;
    setState(() {
      _statusBanner = "Статистика сессии сброшена";
    });
  }

  Future<void> _initCamera() async {
    if (cameras.isEmpty) return;
    _controller =
        CameraController(cameras[0], ResolutionPreset.medium, enableAudio: false);
    try {
      await _controller!.initialize();
      await _controller!.setFlashMode(FlashMode.off);
      if (!mounted) return;
      setState(() {});
      _isScanning = true;
      _startScanLoop();
    } catch (e) {
      if (mounted) setState(() => _statusBanner = "Ошибка камеры: $e");
    }
  }

  Future<void> _toggleTorch() async {
    if (_controller == null || !_controller!.value.isInitialized) return;
    setState(() => _isTorchOn = !_isTorchOn);
    await _controller!
        .setFlashMode(_isTorchOn ? FlashMode.torch : FlashMode.off);
  }

  void _togglePause() {
    setState(() {
      _isPaused = !_isPaused;
      _snipeConfirmStreak = 0;
      _statusBanner = _isPaused
          ? "Сканирование на паузе"
          : "Возобновлено сканирование лотов";
    });
  }

  /// Извлекает суммы кредитов из строки (включая числа с пробелами/запятыми: "8 181 000", "20 000 000")
  List<int> _extractPricesFromLine(String rawLine) {
    final matches =
        RegExp(r'\d[\d\s,.\u00A0]{2,}\d|\d{5,8}').allMatches(rawLine);
    final prices = <int>[];
    for (final m in matches) {
      final token = m.group(0) ?? "";
      // Игнорируем строки с датами или чисто 4-значные годы без разделителей тысяч
      final hasThousandsSep =
          token.contains(' ') || token.contains(',') || token.contains('\u00A0');
      final digitsOnly = token.replaceAll(RegExp(r'[^0-9]'), '');
      if (digitsOnly.isEmpty) continue;
      if (!hasThousandsSep && digitsOnly.length == 4) {
        final year = int.tryParse(digitsOnly) ?? 0;
        if (year >= 1950 && year <= 2030) continue;
      }
      final val = int.tryParse(digitsOnly);
      if (val != null && _isPlausibleAuctionPrice(val)) {
        prices.add(val);
      }
    }
    return prices;
  }

  String _matchCarName(String rawText) {
    final cleaned = rawText
        .replaceAll(RegExp(r'[^A-Za-zА-Яа-я0-9\s\-]'), ' ')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    if (cleaned.isEmpty) return "";
    if (widget.referenceCars.isEmpty) return cleaned;

    final tokens = cleaned
        .toUpperCase()
        .split(' ')
        .where((w) => w.length >= 2)
        .toSet();
    if (tokens.isEmpty) return cleaned;

    String bestCar = "";
    int bestScore = 0;

    for (final car in widget.referenceCars) {
      final upperCar = car.toUpperCase();
      int score = 0;
      for (final t in tokens) {
        if (upperCar.contains(t)) {
          score += (t.length >= 4) ? 2 : 1;
        }
      }
      if (score > bestScore) {
        bestScore = score;
        bestCar = car;
      }
    }

    return bestScore >= 2 ? bestCar : cleaned;
  }

  void _startScanLoop() async {
    while (_isScanning && mounted) {
      if (!_isPaused &&
          _controller != null &&
          _controller!.value.isInitialized &&
          !_isProcessing) {
        _isProcessing = true;
        XFile? image;
        try {
          image = await _controller!.takePicture();
          if (!mounted) break;
          final inputImage = InputImage.fromFilePath(image.path);
          final recognizedText = await _textRecognizer.processImage(inputImage);
          if (!mounted) break;

          final allLines = >[];
          for (final block in recognizedText.blocks) {
            for (final line in block.lines) {
              final text = line.text.trim();
              if (text.isEmpty) continue;
              allLines.add({
                'text': text,
                'top': line.boundingBox.top.toDouble(),
                'bottom': line.boundingBox.bottom.toDouble(),
                'left': line.boundingBox.left.toDouble(),
                'right': line.boundingBox.right.toDouble(),
              });
            }
          }

          if (allLines.isEmpty) {
            if (mounted) {
              setState(() {
                _lastRawText = "Текст в кадре не обнаружен";
              });
            }
            _isProcessing = false;
            continue;
          }

          allLines.sort(
              (a, b) => (a['top'] as double).compareTo(b['top'] as double));

          // Группируем строки в карточки лотов по вертикальному зазору между строками
          final cards = <List>>[];
          var currentCard = >[];
          double? lastBottom;

          for (final line in allLines) {
            final top = line['top'] as double;
            final bottom = line['bottom'] as double;
            if (lastBottom == null || (top - lastBottom) < 38) {
              currentCard.add(line);
            } else {
              if (currentCard.isNotEmpty) cards.add(currentCard);
              currentCard = [line];
            }
            lastBottom = lastBottom == null
                ? bottom
                : (bottom > lastBottom ? bottom : lastBottom);
          }
          if (currentCard.isNotEmpty) cards.add(currentCard);

          final candidates = <_ScannerLotCandidate>[];

          for (final card in cards) {
            final nameParts = <String>[];
            final priceEntries = >[];
            double cardTop = card.first['top'] as double;

            for (final line in card) {
              final text = (line['text'] as String).trim();
              final left = line['left'] as double;

              if (_noiseLinePattern.hasMatch(text)) {
                continue;
              }

              final linePrices = _extractPricesFromLine(text);
              if (linePrices.isNotEmpty) {
                for (final p in linePrices) {
                  priceEntries.add({'value': p, 'left': left});
                }
                // Убираем из текста названия явные числа-цены, оставляя марку/модель/год
                final withoutPrices = text
                    .replaceAll(RegExp(r'\d[\d\s,.\u00A0]{2,}\d|\d{5,8}'), '')
                    .replaceAll(RegExp(r'\bCR\b', caseSensitive: false), '')
                    .trim();
                if (withoutPrices.isNotEmpty &&
                    !RegExp(r'^[RSEDCBAX]\s*\d{2,3}$', caseSensitive: false)
                        .hasMatch(withoutPrices)) {
                  nameParts.add(withoutPrices);
                }
              } else {
                // Отсекаем класс авто вроде "R 927" и одиночные цифры
                if (!RegExp(r'^[RSEDCBAX]\s*\d{2,3}$', caseSensitive: false)
                        .hasMatch(text) &&
                    !RegExp(r'^\d{1,3}$').hasMatch(text)) {
                  nameParts.add(text);
                }
              }
            }

            if (priceEntries.isEmpty) continue;

            // В карточке лота левая цена — текущая ставка, самая правая — мгновенный выкуп
            priceEntries.sort(
                (a, b) => (a['left'] as double).compareTo(b['left'] as double));

            final int buyoutPrice = priceEntries.last['value'] as int;
            final int currentBid = priceEntries.length > 1
                ? (priceEntries.first['value'] as int)
                : buyoutPrice;

            final rawName = nameParts.join(' ');
            final matchedName = _matchCarName(rawName);

            candidates.add(_ScannerLotCandidate(
              carName: matchedName.isNotEmpty ? matchedName : "Лот аукциона",
              currentBid: currentBid,
              buyoutPrice: buyoutPrice,
              top: cardTop,
            ));
          }

          if (candidates.isEmpty) {
            _snipeConfirmStreak = 0;
            if (mounted) {
              setState(() {
                _detectedPrice = 0;
                _detectedBidPrice = 0;
                _isSnipeAlert = false;
                _lastRawText = "Цены лотов не распознаны";
                _statusBanner = "Приблизьте экран с ценами ставок и выкупа";
              });
            }
            _isProcessing = false;
            continue;
          }

          // Обновляем статистику сессии только по валидным ценам выкупа
          bool addedToStats = false;
          for (final c in candidates) {
            if (_isPlausibleAuctionPrice(c.buyoutPrice) &&
                !_sessionScannedPrices.contains(c.buyoutPrice)) {
              _sessionScannedPrices.add(c.buyoutPrice);
              addedToStats = true;
            }
          }
          if (addedToStats) {
            if (_sessionScannedPrices.length > 40) {
              _sessionScannedPrices.removeRange(
                  0, _sessionScannedPrices.length - 40);
            }
            _recalculateMedianMarket();
            await _saveSessionPrices();
          }

          final int baselineMarket = _sessionAveragePrice > 0
              ? _sessionAveragePrice
              : _targetMarketValue;
          final int alertThreshold =
              (baselineMarket * (1 - _desiredDiscount)).round();

          // Выбираем лучший лот: приоритет у лота со снайп-ценой и названием, иначе первый верхний лот
          _ScannerLotCandidate chosen = candidates.first;
          for (final c in candidates) {
            if (c.buyoutPrice <= alertThreshold &&
                c.carName != "Лот аукциона") {
              chosen = c;
              break;
            }
          }

          final bool isCandidateSnipe = chosen.buyoutPrice <= alertThreshold;
          if (isCandidateSnipe) {
            _snipeConfirmStreak++;
          } else {
            _snipeConfirmStreak = 0;
          }

          // Подтверждаем сигнал снайпа минимум на 2 кадрах подряд для защиты от ложных срабатываний
          final bool confirmedSnipe = isCandidateSnipe && _snipeConfirmStreak >= 2;

          if (mounted) {
            setState(() {
              _detectedPrice = chosen.buyoutPrice;
              _detectedBidPrice = chosen.currentBid;
              _detectedCarName = chosen.carName;
              _lastRawText =
                  "${chosen.carName} • Ставка: ${chosen.currentBid} • Выкуп: ${chosen.buyoutPrice}";

              if (confirmedSnipe) {
                _isSnipeAlert = true;
                final diff = baselineMarket - chosen.buyoutPrice;
                final percent = (diff / baselineMarket) * 100;
                _statusBanner =
                    "🔥 СНАЙП! Выкуп ${chosen.buyoutPrice} CR (ниже ориентира на ${percent.toStringAsFixed(1)}%)";
                HapticFeedback.heavyImpact();
              } else if (isCandidateSnipe) {
                _isSnipeAlert = false;
                _statusBanner =
                    "Проверка выгодного выкупа ${chosen.buyoutPrice} CR...";
              } else {
                _isSnipeAlert = false;
                _statusBanner =
                    "Выкуп: ${chosen.buyoutPrice} CR | Ориентир: $baselineMarket CR";
              }
            });
          }
        } catch (e) {
          if (mounted) {
            setState(() => _lastRawText = "Ошибка распознавания кадра");
          }
        } finally {
          if (image != null) {
            try {
              final f = File(image.path);
              if (await f.exists()) {
                await f.delete();
              }
            } catch (_) {}
          }
          _isProcessing = false;
        }
      }
      await Future.delayed(const Duration(milliseconds: 900));
    }
  }

  void _showCalibrationDialog() {
    final valController =
        TextEditingController(text: _targetMarketValue.toString());
    double tempDiscount = _desiredDiscount;

    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(builder: (context, setStateBuilder) {
        return AlertDialog(
          backgroundColor: const Color(0xFF1E1E1E),
          title: const Text("Параметры закупки",
              style: TextStyle(color: Colors.white)),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text("Медиана сессии: $_sessionAveragePrice CR",
                  style: const TextStyle(
                      color: Colors.greenAccent,
                      fontSize: 13,
                      fontWeight: FontWeight.bold)),
              const SizedBox(height: 10),
              const Text("Базовый ориентир цены (если мало данных в сессии):",
                  style: TextStyle(color: Colors.white70, fontSize: 12)),
              const SizedBox(height: 10),
              TextField(
                controller: valController,
                style: const TextStyle(color: Colors.white),
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(
                    labelText: "Ориентир рынка (CR)",
                    labelStyle: TextStyle(color: Colors.white54)),
              ),
              const SizedBox(height: 20),
              Text(
                  "Желаемая скидка от ориентира: ${(tempDiscount * 100).toInt()}%",
                  style: const TextStyle(
                      color: Colors.greenAccent, fontWeight: FontWeight.bold)),
              Slider(
                value: tempDiscount,
                min: 0.05,
                max: 0.90,
                divisions: 17,
                activeColor: Colors.greenAccent,
                inactiveColor: Colors.white24,
                onChanged: (val) => setStateBuilder(() => tempDiscount = val),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () async {
                Navigator.pop(ctx);
                await _resetSessionStats();
              },
              child: const Text("СБРОС СЕССИИ",
                  style: TextStyle(color: Colors.amberAccent)),
            ),
            TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text("ОТМЕНА",
                    style: TextStyle(color: Colors.white54))),
            TextButton(
              onPressed: () {
                int newVal = int.tryParse(valController.text) ?? 20000000;
                _saveCalibration(newVal, tempDiscount);
                Navigator.pop(ctx);
              },
              child: const Text("ПРИМЕНИТЬ",
                  style: TextStyle(
                      color: Colors.greenAccent, fontWeight: FontWeight.bold)),
            ),
          ],
        );
      }),
    ).whenComplete(() => valController.dispose());
  }

  void _showSaveDialog(int currentPrice, String guessedName) {
    int initialMarket =
        _sessionAveragePrice > 0 ? _sessionAveragePrice : _targetMarketValue;

    int priceDifference = currentPrice - initialMarket;
    double percentDifference =
        initialMarket > 0 ? (priceDifference / initialMarket) * 100 : 0.0;

    String diffText = priceDifference <= 0
        ? "Ниже ориентира на ${priceDifference.abs()} CR (${percentDifference.abs().toStringAsFixed(1)}%) 🔥"
        : "Выше ориентира на $priceDifference CR (+${percentDifference.toStringAsFixed(1)}%) ⚠️";

    final nameController = TextEditingController(text: guessedName);
    final priceController = TextEditingController(text: currentPrice.toString());
    final marketPriceController =
        TextEditingController(text: initialMarket.toString());
    final projectedController = TextEditingController(text: "20000000");

    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFF1E1E1E),
        title: const Text("Принять на баланс",
            style: TextStyle(color: Colors.white)),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: priceDifference <= 0
                      ? Colors.green.withOpacity(0.2)
                      : Colors.red.withOpacity(0.2),
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(
                      color: priceDifference <= 0
                          ? Colors.greenAccent
                          : Colors.redAccent,
                      width: 1),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text("Сравнение с ориентиром сессии:",
                        style: TextStyle(color: Colors.white70, fontSize: 11)),
                    const SizedBox(height: 4),
                    Text(diffText,
                        style: TextStyle(
                            color: priceDifference <= 0
                                ? Colors.greenAccent
                                : Colors.redAccent,
                            fontWeight: FontWeight.bold,
                            fontSize: 12)),
                  ],
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: nameController,
                style: const TextStyle(color: Colors.white),
                decoration: const InputDecoration(
                    labelText: "Наименование лота",
                    labelStyle: TextStyle(color: Colors.white54)),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: priceController,
                style: const TextStyle(color: Colors.white),
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(
                    labelText: "Фактическая цена покупки (CR)",
                    labelStyle: TextStyle(color: Colors.white54)),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: marketPriceController,
                style: const TextStyle(color: Colors.white),
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(
                    labelText: "Ориентир цены (CR)",
                    labelStyle: TextStyle(color: Colors.white54)),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: projectedController,
                style: const TextStyle(color: Colors.amberAccent),
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(
                    labelText: "Прогноз стоимости (МАКСИМУМ)",
                    labelStyle: TextStyle(color: Colors.amberAccent)),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text("ОТМЕНА",
                  style: TextStyle(color: Colors.white54))),
          TextButton(
            onPressed: () {
              String name = nameController.text.trim();
              if (name.isEmpty) name = "Неизвестная машина";
              int price = int.tryParse(priceController.text) ?? currentPrice;
              int market =
                  int.tryParse(marketPriceController.text) ?? initialMarket;
              int projected = int.tryParse(projectedController.text) ?? 20000000;

              widget.onAddToPortfolio(name, price, market, projected);
              Navigator.pop(ctx);
            },
            child: const Text("В РАДАР",
                style: TextStyle(
                    color: Colors.greenAccent, fontWeight: FontWeight.bold)),
          ),
        ],
      ),
    ).whenComplete(() {
      nameController.dispose();
      priceController.dispose();
      marketPriceController.dispose();
      projectedController.dispose();
    });
  }

  @override
  void dispose() {
    _isScanning = false;
    _textRecognizer.close();
    _controller?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_controller == null || !_controller!.value.isInitialized) {
      return Scaffold(
          backgroundColor: Colors.black,
          body: Center(
              child: Text(_statusBanner,
                  style: const TextStyle(color: Colors.redAccent))));
    }

    final int baselineMarket =
        _sessionAveragePrice > 0 ? _sessionAveragePrice : _targetMarketValue;
    final int alertThreshold =
        (baselineMarket * (1 - _desiredDiscount)).round();

    return Scaffold(
      backgroundColor: Colors.black,
      body: Stack(
        children: [
          Positioned.fill(child: CameraPreview(_controller!)),
          Positioned(
            top: 45,
            right: 16,
            child: Row(
              children: [
                FloatingActionButton.small(
                  heroTag: "btn_pause",
                  backgroundColor:
                      _isPaused ? Colors.amberAccent : Colors.black54,
                  onPressed: _togglePause,
                  child: Icon(_isPaused ? Icons.play_arrow : Icons.pause,
                      color: _isPaused ? Colors.black : Colors.white),
                ),
                const SizedBox(width: 8),
                FloatingActionButton.small(
                  heroTag: "btn1",
                  backgroundColor:
                      _isTorchOn ? Colors.amberAccent : Colors.black54,
                  onPressed: _toggleTorch,
                  child: Icon(_isTorchOn ? Icons.flash_on : Icons.flash_off,
                      color: _isTorchOn ? Colors.black : Colors.white),
                ),
              ],
            ),
          ),
          Positioned(
            top: 45,
            left: 16,
            child: FloatingActionButton.extended(
              heroTag: "btn2",
              backgroundColor: Colors.black54,
              onPressed: _showCalibrationDialog,
              icon: const Icon(Icons.tune, color: Colors.greenAccent, size: 18),
              label: Text("Сигнал < $alertThreshold",
                  style: const TextStyle(
                      color: Colors.white,
                      fontSize: 12,
                      fontWeight: FontWeight.bold)),
            ),
          ),
          Center(
            child: Container(
              width: MediaQuery.of(context).size.width * 0.95,
              height: MediaQuery.of(context).size.height * 0.55,
              decoration: BoxDecoration(
                  border: Border.all(
                      color: _isSnipeAlert ? Colors.greenAccent : Colors.white38,
                      width: 2.0),
                  boxShadow: _isSnipeAlert
                      ? [
                          BoxShadow(
                              color: Colors.greenAccent.withOpacity(0.6),
                              blurRadius: 12,
                              spreadRadius: 3)
                        ]
                      : [],
                  borderRadius: BorderRadius.circular(8)),
              child: Row(
                children: [
                  Expanded(
                      flex: 65,
                      child: Container(
                          color: Colors.blueAccent.withOpacity(0.05),
                          child: Align(
                              alignment: Alignment.bottomCenter,
                              child: Padding(
                                  padding: const EdgeInsets.all(8),
                                  child: Text("ЛОТЫ / ТЕКУЩАЯ СТАВКА",
                                      style: TextStyle(
                                          color: Colors.white38,
                                          fontSize: 10,
                                          fontWeight: FontWeight.bold)))))),
                  Container(
                      width: 2,
                      color:
                          _isSnipeAlert ? Colors.greenAccent : Colors.white24),
                  Expanded(
                      flex: 35,
                      child: Container(
                          color: Colors.greenAccent.withOpacity(0.15),
                          child: Align(
                              alignment: Alignment.bottomCenter,
                              child: Padding(
                                  padding: const EdgeInsets.all(8),
                                  child: Text("МГН. ВЫКУП",
                                      style: TextStyle(
                                          color: Colors.greenAccent,
                                          fontSize: 11,
                                          fontWeight: FontWeight.bold)))))),
                ],
              ),
            ),
          ),
          Positioned(
            bottom: 20,
            left: 16,
            right: 16,
            child: Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                  color: Colors.black.withOpacity(0.9),
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(
                      color: _isSnipeAlert ? Colors.greenAccent : Colors.white24,
                      width: 1.5)),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(_lastRawText,
                      style:
                          const TextStyle(color: Colors.white60, fontSize: 11),
                      overflow: TextOverflow.ellipsis),
                  if (_detectedBidPrice > 0 && _detectedPrice > 0) ...[
                    const SizedBox(height: 4),
                    Text(
                        "Ставка: $_detectedBidPrice | Выкуп: $_detectedPrice | Медиана: $_sessionAveragePrice",
                        style: const TextStyle(
                            color: Colors.white54, fontSize: 10),
                        overflow: TextOverflow.ellipsis),
                  ],
                  const Divider(color: Colors.white24, height: 14),
                  Text(_statusBanner,
                      style: TextStyle(
                          color:
                              _isSnipeAlert ? Colors.greenAccent : Colors.white,
                          fontWeight: FontWeight.bold,
                          fontSize: 13)),
                  if (_detectedPrice > 0) ...[
                    const SizedBox(height: 10),
                    ElevatedButton(
                      style: ElevatedButton.styleFrom(
                          backgroundColor: Colors.greenAccent),
                      onPressed: () =>
                          _showSaveDialog(_detectedPrice, _detectedCarName),
                      child: const Text("СОХРАНИТЬ В РАДАР",
                          style: TextStyle(
                              color: Colors.black, fontWeight: FontWeight.bold)),
                    )
                  ]
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

// ==========================================
// 3. БАЗА ЦЕН
// ==========================================
class PriceDatabaseTab extends StatefulWidget {
  final Function(
      String name, int price, int marketPrice, int projectedPrice) onAddToPortfolio;

  const PriceDatabaseTab({super.key, required this.onAddToPortfolio});

  @override
  State<PriceDatabaseTab> createState() => _PriceDatabaseTabState();
}

class _PriceDatabaseTabState extends State<PriceDatabaseTab> {
  final String _publicDataSourceUrl =
      "https://docs.google.com/spreadsheets/d/1GvM6Q5PD9UH5QxWI2VSMxWiTFkR4RShc/export?format=csv";

  List<dynamic> _allCars = [];
  List<dynamic> _filteredCars = [];
  bool _isLoading = true;
  String _errorMsg = "";
  final TextEditingController _searchController = TextEditingController();

  @override
  void initState() {
    super.initState();
    _fetchMarketData();
    _searchController.addListener(_filterCars);
  }

  Future<void> _fetchMarketData() async {
    setState(() {
      _isLoading = true;
      _errorMsg = "";
    });

    try {
      final res = await http
          .get(Uri.parse(_publicDataSourceUrl))
          .timeout(const Duration(seconds: 15));
      if (!mounted) return;

      if (res.statusCode == 200) {
        final bodyString = utf8.decode(res.bodyBytes);
        List<dynamic> parsedData = [];

        List<String> lines = const LineSplitter().convert(bodyString);
        String lastKnownBrand = "Unknown";

        for (int i = 1; i < lines.length; i++) {
          List<String> rawParts =
              lines[i].split(RegExp(r',(?=(?:[^\"]*\"[^\"]*\")*[^\"]*$)'));
          List<String> parts = rawParts
              .map((e) => e.replaceAll('"', '').trim())
              .where((e) => e.isNotEmpty)
              .toList();

          if (parts.length < 3) continue;

          int classIndex = -1;
          for (int j = 0; j < parts.length; j++) {
            if (RegExp(r'^(E|D|C|B|A|S|S1|S2|R|P|X)\s*\d{3}$',
                    caseSensitive: false)
                .hasMatch(parts[j])) {
              classIndex = j;
              break;
            }
          }

          if (classIndex != -1) {
            List<String> preClass = parts.sublist(0, classIndex);
            preClass.removeWhere((p) => RegExp(r'^\d{1,2}$').hasMatch(p));

            if (preClass.isEmpty) continue;

            String brand = "";
            String model = "";
            if (preClass.length == 1) {
              brand = lastKnownBrand;
              model = preClass[0];
            } else {
              brand = preClass[0];
              lastKnownBrand = brand;
              model = preClass.sublist(1).join(' ');
            }

            String carClass = parts[classIndex];

            List<String> postClass = parts.sublist(classIndex + 1);
            String price = "0";

            for (int k = postClass.length - 1; k >= 0; k--) {
              String cleanDigits = postClass[k].replaceAll(' ', '');
              if (RegExp(r'^\d+$').hasMatch(cleanDigits)) {
                int? val = int.tryParse(cleanDigits);
                if (val != null && val >= 1000) {
                  price = cleanDigits;
                  postClass.removeAt(k);
                  break;
                }
              }
            }

            postClass.removeWhere((p) {
              String upper = p.toUpperCase();
              return upper == 'TRUE' ||
                  upper == 'FALSE' ||
                  RegExp(r'^\d{4}-\d{2}-\d{2}').hasMatch(upper) ||
                  RegExp(r'^\d+$').hasMatch(p);
            });

            String source = postClass.join(', ');

            parsedData.add({
              "name": "$brand $model".trim(),
              "price": price.isEmpty ? "0" : price,
              "status":
                  "$carClass${source.isNotEmpty ? ' • $source' : ''}".trim(),
            });
          }
        }

        setState(() {
          _allCars = parsedData;
          _filteredCars = parsedData;
          _isLoading = false;
        });
      } else {
        setState(() {
          _errorMsg = "Не удалось загрузить базу (Код: ${res.statusCode})";
          _isLoading = false;
        });
      }
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _errorMsg = "Нет связи с источником данных";
        _isLoading = false;
      });
    }
  }

  void _filterCars() {
    final query = _searchController.text.toLowerCase();
    setState(() {
      if (query.isEmpty) {
        _filteredCars = _allCars;
      } else {
        _filteredCars = _allCars.where((car) {
          final name = car['name']?.toString().toLowerCase() ?? "";
          return name.contains(query);
        }).toList();
      }
    });
  }

  void _showSaveDialog(String carName, String dbPriceString) {
    int dbPrice = 20000000;
    String cleanPrice = dbPriceString.replaceAll(RegExp(r'[^0-9]'), '');
    if (cleanPrice.isNotEmpty && cleanPrice != "0") {
      dbPrice = int.tryParse(cleanPrice) ?? 20000000;
    }

    final nameController = TextEditingController(text: carName);
    final priceController = TextEditingController(text: "0");
    final marketPriceController =
        TextEditingController(text: dbPrice.toString());
    final projectedController = TextEditingController(text: "20000000");

    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFF1E1E1E),
        title: const Text("Принять на баланс",
            style: TextStyle(color: Colors.white)),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: nameController,
                style: const TextStyle(color: Colors.white),
                decoration: const InputDecoration(
                    labelText: "Наименование лота",
                    labelStyle: TextStyle(color: Colors.white54)),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: priceController,
                style: const TextStyle(color: Colors.white),
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(
                    labelText: "Фактическая цена покупки (CR)",
                    labelStyle: TextStyle(color: Colors.white54)),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: marketPriceController,
                style: const TextStyle(color: Colors.white),
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(
                    labelText: "Рыночная цена СЕЙЧАС (CR)",
                    labelStyle: TextStyle(color: Colors.white54)),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: projectedController,
                style: const TextStyle(color: Colors.amberAccent),
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(
                    labelText: "Прогноз стоимости (МАКСИМУМ)",
                    labelStyle: TextStyle(color: Colors.amberAccent)),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text("ОТМЕНА",
                  style: TextStyle(color: Colors.white54))),
          TextButton(
            onPressed: () {
              String name = nameController.text.trim();
              if (name.isEmpty) name = "Неизвестная машина";
              int price = int.tryParse(priceController.text) ?? 0;
              int market = int.tryParse(marketPriceController.text) ?? 20000000;
              int projected = int.tryParse(projectedController.text) ?? 20000000;

              widget.onAddToPortfolio(name, price, market, projected);
              Navigator.pop(ctx);
            },
            child: const Text("В РАДАР",
                style: TextStyle(
                    color: Colors.greenAccent, fontWeight: FontWeight.bold)),
          ),
        ],
      ),
    ).whenComplete(() {
      nameController.dispose();
      priceController.dispose();
      marketPriceController.dispose();
      projectedController.dispose();
    });
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  Widget _buildTrendIndicator(String status) {
    Color color = Colors.greenAccent;
    IconData icon = Icons.info_outline;
    String lowerStatus = status.toLowerCase();

    if (lowerStatus.contains("seasonal") || lowerStatus.contains("сезон")) {
      color = Colors.amberAccent;
      icon = Icons.star;
    } else if (lowerStatus.contains("wheelspin") ||
        lowerStatus.contains("рулетка")) {
      color = Colors.purpleAccent;
      icon = Icons.casino;
    } else if (lowerStatus.contains("autoshow") ||
        lowerStatus.contains("автосалон")) {
      color = Colors.white54;
      icon = Icons.storefront;
    } else if (lowerStatus.contains("dlc") ||
        lowerStatus.contains("car pass") ||
        lowerStatus.contains("包")) {
      color = Colors.lightBlueAccent;
      icon = Icons.card_giftcard;
    } else if (lowerStatus.contains("collection") ||
        lowerStatus.contains("коллекци")) {
      color = Colors.pinkAccent;
      icon = Icons.collections;
    }

    return Row(
      children: [
        Icon(icon, color: color, size: 14),
        const SizedBox(width: 4),
        Expanded(
          child: Text(status,
              style: TextStyle(
                  color: color, fontSize: 11, fontWeight: FontWeight.w500),
              overflow: TextOverflow.ellipsis),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFF121212),
      appBar: AppBar(
        title: const Text("База Цен Аукциона",
            style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
        backgroundColor: const Color(0xFF1E1E1E),
        elevation: 0,
        actions: [
          IconButton(
              icon: const Icon(Icons.refresh, color: Colors.greenAccent),
              onPressed: _isLoading ? null : _fetchMarketData)
        ],
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.all(12.0),
            child: TextField(
              controller: _searchController,
              style: const TextStyle(color: Colors.white),
              decoration: InputDecoration(
                hintText: "Поиск автомобиля по названию...",
                hintStyle: const TextStyle(color: Colors.white54),
                prefixIcon: const Icon(Icons.search, color: Colors.greenAccent),
                filled: true,
                fillColor: const Color(0xFF1E1E1E),
                border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                    borderSide: BorderSide.none),
              ),
            ),
          ),
          Expanded(
            child: _isLoading
                ? const Center(
                    child: CircularProgressIndicator(color: Colors.greenAccent))
                : _errorMsg.isNotEmpty
                    ? Center(
                        child: Text(_errorMsg,
                            style: const TextStyle(color: Colors.redAccent)))
                    : ListView.builder(
                        padding: const EdgeInsets.symmetric(horizontal: 12),
                        itemCount: _filteredCars.length,
                        itemBuilder: (ctx, i) {
                          final car = _filteredCars[i];
                          final name = car['name']?.toString() ?? "Неизвестно";
                          final price = car['price']?.toString() ?? "0";
                          final status =
                              car['status']?.toString() ?? "Неизвестно";

                          String priceDisplay = price == "0"
                              ? "цены нет"
                              : "${price.replaceAllMapped(RegExp(r'(\d{1,3})(?=(\d{3})+(?!\d))'), (Match m) => '${m[1]} ')} CR";

                          return Card(
                            color: const Color(0xFF1E1E1E),
                            margin: const EdgeInsets.only(bottom: 10),
                            shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(10)),
                            child: InkWell(
                              borderRadius: BorderRadius.circular(10),
                              onTap: () => _showSaveDialog(name, price),
                              child: Padding(
                                padding: const EdgeInsets.all(14.0),
                                child: Row(
                                  mainAxisAlignment:
                                      MainAxisAlignment.spaceBetween,
                                  children: [
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          Text(name,
                                              style: const TextStyle(
                                                  color: Colors.white,
                                                  fontWeight: FontWeight.bold,
                                                  fontSize: 14)),
                                          const SizedBox(height: 6),
                                          _buildTrendIndicator(status),
                                        ],
                                      ),
                                    ),
                                    const SizedBox(width: 10),
                                    Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.end,
                                      children: [
                                        Text(priceDisplay,
                                            style: const TextStyle(
                                                color: Colors.amberAccent,
                                                fontWeight: FontWeight.bold,
                                                fontSize: 14)),
                                        const SizedBox(height: 4),
                                        const Row(
                                          children: [
                                            Text("В РАДАР ",
                                                style: TextStyle(
                                                    color: Colors.greenAccent,
                                                    fontSize: 10,
                                                    fontWeight:
                                                        FontWeight.bold)),
                                            Icon(Icons.add_circle_outline,
                                                color: Colors.greenAccent,
                                                size: 14),
                                          ],
                                        )
                                      ],
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          );
                        },
                      ),
          ),
        ],
      ),
    );
  }
}

// ==========================================
// 4. РАДАР
// ==========================================
class WatchlistTab extends StatefulWidget {
  final List<WatchlistItem> portfolio;
  final VoidCallback onUpdate;
  const WatchlistTab(
      {super.key, required this.portfolio, required this.onUpdate});

  @override
  State<WatchlistTab> createState() => _WatchlistTabState();
}

class _WatchlistTabState extends State<WatchlistTab> {
  final List<String> _popularCars = [
    "2016 BENTLEY BENTAYGA",
    "ASTON MARTIN",
    "AUDI RS6",
    "BMW M3",
    "BMW M4",
    "BUGATTI DIVO",
    "CHEVROLET CORVETTE",
    "FERRARI 599XX",
    "FERRARI F40",
    "FORD MUSTANG",
    "HONDA CIVIC",
    "KOENIGSEGG JESKO",
    "LAMBORGHINI HURACAN",
    "LAMBORGHINI SESTO",
    "MCLAREN F1",
    "MERCEDES-AMG",
    "NISSAN GT-R",
    "PORSCHE 911 GT3",
    "PORSCHE TAYCAN",
    "TOYOTA SUPRA"
  ];

  List<String> _getSuggestions(String query) {
    Set<String> allCars =
        widget.portfolio.map((e) => e.name.toUpperCase()).toSet();
    allCars.addAll(_popularCars);
    if (query.isEmpty) return const [];
    return allCars
        .where((car) => car.contains(query.toUpperCase()))
        .toList()
      ..sort();
  }

  void _showManualAddDialog() {
    TextEditingController? fieldController;
    final priceController = TextEditingController();
    final marketPriceController = TextEditingController(text: "20000000");
    final projectedController = TextEditingController(text: "20000000");

    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFF1E1E1E),
        title: const Text("Добавить лот вручную",
            style: TextStyle(color: Colors.white)),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Autocomplete<String>(
                optionsBuilder: (TextEditingValue textEditingValue) {
                  return _getSuggestions(textEditingValue.text);
                },
                fieldViewBuilder:
                    (context, controller, focusNode, onEditingComplete) {
                  fieldController = controller;
                  return TextField(
                    controller: controller,
                    focusNode: focusNode,
                    style: const TextStyle(color: Colors.white),
                    decoration: const InputDecoration(
                      labelText: "Наименование лота",
                      labelStyle: TextStyle(color: Colors.white54),
                      enabledBorder: UnderlineInputBorder(
                          borderSide: BorderSide(color: Colors.white24)),
                      focusedBorder: UnderlineInputBorder(
                          borderSide: BorderSide(color: Colors.greenAccent)),
                    ),
                  );
                },
                optionsViewBuilder: (context, onSelected, options) {
                  return Align(
                    alignment: Alignment.topLeft,
                    child: Material(
                      color: const Color(0xFF2C2C2C),
                      elevation: 8.0,
                      borderRadius: BorderRadius.circular(8),
                      child: ConstrainedBox(
                        constraints:
                            const BoxConstraints(maxHeight: 200, maxWidth: 250),
                        child: ListView.builder(
                          padding: EdgeInsets.zero,
                          shrinkWrap: true,
                          itemCount: options.length,
                          itemBuilder: (BuildContext context, int index) {
                            final option = options.elementAt(index);
                            return InkWell(
                              onTap: () => onSelected(option),
                              child: Padding(
                                padding: const EdgeInsets.all(12.0),
                                child: Text(option,
                                    style:
                                        const TextStyle(color: Colors.white)),
                              ),
                            );
                          },
                        ),
                      ),
                    ),
                  );
                },
              ),
              const SizedBox(height: 10),
              TextField(
                controller: priceController,
                style: const TextStyle(color: Colors.white),
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(
                    labelText: "Цена закупки (CR)",
                    labelStyle: TextStyle(color: Colors.white54),
                    enabledBorder: UnderlineInputBorder(
                        borderSide: BorderSide(color: Colors.white24)),
                    focusedBorder: UnderlineInputBorder(
                        borderSide: BorderSide(color: Colors.greenAccent))),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: marketPriceController,
                style: const TextStyle(color: Colors.white),
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(
                    labelText: "Рынок СЕЙЧАС (CR)",
                    labelStyle: TextStyle(color: Colors.white54),
                    enabledBorder: UnderlineInputBorder(
                        borderSide: BorderSide(color: Colors.white24)),
                    focusedBorder: UnderlineInputBorder(
                        borderSide: BorderSide(color: Colors.greenAccent))),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: projectedController,
                style: const TextStyle(color: Colors.amberAccent),
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(
                    labelText: "Прогноз / Максимум (CR)",
                    labelStyle: TextStyle(color: Colors.amberAccent),
                    enabledBorder: UnderlineInputBorder(
                        borderSide: BorderSide(color: Colors.white24)),
                    focusedBorder: UnderlineInputBorder(
                        borderSide: BorderSide(color: Colors.greenAccent))),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text("ОТМЕНА",
                  style: TextStyle(color: Colors.white54))),
          TextButton(
            onPressed: () {
              String name = fieldController?.text.trim() ?? "";
              if (name.isEmpty) name = "Неизвестная машина";
              int price = int.tryParse(priceController.text) ?? 0;
              int market =
                  int.tryParse(marketPriceController.text) ?? 20000000;
              int projected = int.tryParse(projectedController.text) ?? 20000000;

              final newItem = WatchlistItem(
                id: DateTime.now().millisecondsSinceEpoch.toString(),
                name: name,
                buyPrice: price,
                targetPrice: market,
                projectedPrice: projected,
                status: "HOLD",
                dateAdded: "${DateTime.now().day}.${DateTime.now().month}",
              );

              setState(() => widget.portfolio.insert(0, newItem));
              widget.onUpdate();
              Navigator.pop(ctx);
            },
            child: const Text("ДОБАВИТЬ",
                style: TextStyle(color: Colors.greenAccent)),
          ),
        ],
      ),
    ).whenComplete(() {
      priceController.dispose();
      marketPriceController.dispose();
      projectedController.dispose();
    });
  }

  void _showEditDialog(BuildContext context, WatchlistItem item) {
    final nameController = TextEditingController(text: item.name);
    final priceController = TextEditingController(text: item.buyPrice.toString());
    final marketPriceController =
        TextEditingController(text: item.targetPrice.toString());
    final projectedController =
        TextEditingController(text: item.projectedPrice.toString());

    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFF1E1E1E),
        title: const Text("Редактировать лот",
            style: TextStyle(color: Colors.white)),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                  controller: nameController,
                  style: const TextStyle(color: Colors.white),
                  decoration: const InputDecoration(
                      labelText: "Наименование",
                      labelStyle: TextStyle(color: Colors.white54))),
              const SizedBox(height: 10),
              TextField(
                  controller: priceController,
                  style: const TextStyle(color: Colors.white),
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(
                      labelText: "Цена закупки (CR)",
                      labelStyle: TextStyle(color: Colors.white54))),
              const SizedBox(height: 10),
              TextField(
                  controller: marketPriceController,
                  style: const TextStyle(color: Colors.white),
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(
                      labelText: "Рынок СЕЙЧАС (CR)",
                      labelStyle: TextStyle(color: Colors.white54))),
              const SizedBox(height: 10),
              TextField(
                  controller: projectedController,
                  style: const TextStyle(color: Colors.amberAccent),
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(
                      labelText: "Прогноз / Максимум (CR)",
                      labelStyle: TextStyle(color: Colors.amberAccent))),
            ],
          ),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text("ОТМЕНА",
                  style: TextStyle(color: Colors.white54))),
          TextButton(
            onPressed: () {
              setState(() {
                item.name = nameController.text.trim();
                item.buyPrice =
                    int.tryParse(priceController.text) ?? item.buyPrice;
                item.targetPrice =
                    int.tryParse(marketPriceController.text) ?? item.targetPrice;
                item.projectedPrice = int.tryParse(projectedController.text) ??
                    item.projectedPrice;
              });
              widget.onUpdate();
              Navigator.pop(ctx);
            },
            child: const Text("ОБНОВИТЬ",
                style: TextStyle(color: Colors.greenAccent)),
          ),
        ],
      ),
    ).whenComplete(() {
      nameController.dispose();
      priceController.dispose();
      marketPriceController.dispose();
      projectedController.dispose();
    });
  }

  Widget _buildIndividualCard(WatchlistItem item) {
    final currentNetProfit = (item.targetPrice * 0.85).round() - item.buyPrice;
    final projectedNetProfit =
        (item.projectedPrice * 0.85).round() - item.buyPrice;
    final roiPercent = (item.buyPrice > 0)
        ? ((projectedNetProfit / item.buyPrice) * 100).round()
        : 0;

    return Dismissible(
      key: Key(item.id),
      direction: DismissDirection.endToStart,
      background: Container(
        alignment: Alignment.centerRight,
        padding: const EdgeInsets.only(right: 20),
        color: Colors.redAccent,
        child: const Icon(Icons.delete, color: Colors.white),
      ),
      onDismissed: (direction) {
        setState(() {
          widget.portfolio.remove(item);
        });
        widget.onUpdate();
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
            content: Text("Лот списан"), duration: Duration(seconds: 2)));
      },
      child: Container(
        margin: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
            color: const Color(0xFF1E1E1E),
            borderRadius: BorderRadius.circular(8),
            border: Border.all(color: Colors.white12)),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text("Куплено: ${item.buyPrice} CR",
                      style: const TextStyle(
                          color: Colors.white70,
                          fontSize: 13,
                          fontWeight: FontWeight.bold)),
                  const SizedBox(height: 6),
                  Row(
                    children: [
                      const Text("Тек. профит: ",
                          style:
                              TextStyle(color: Colors.white54, fontSize: 11)),
                      Text(
                          "${currentNetProfit > 0 ? '+' : ''}$currentNetProfit",
                          style: TextStyle(
                              color: currentNetProfit >= 0
                                  ? Colors.greenAccent
                                  : Colors.redAccent,
                              fontWeight: FontWeight.bold,
                              fontSize: 11)),
                    ],
                  ),
                  Row(
                    children: [
                      const Text("Прогноз: ",
                          style:
                              TextStyle(color: Colors.white54, fontSize: 11)),
                      Text("🚀 +$projectedNetProfit",
                          style: const TextStyle(
                              color: Colors.amberAccent,
                              fontWeight: FontWeight.bold,
                              fontSize: 11)),
                    ],
                  ),
                ],
              ),
            ),
            Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
                  decoration: BoxDecoration(
                      color: Colors.amber.withOpacity(0.2),
                      borderRadius: BorderRadius.circular(6)),
                  child: Text("ROI ~ $roiPercent%",
                      style: const TextStyle(
                          color: Colors.amberAccent,
                          fontSize: 10,
                          fontWeight: FontWeight.bold)),
                ),
                const SizedBox(height: 8),
                InkWell(
                  onTap: () {
                    setState(() {
                      item.status = item.status == "HOLD" ? "READY" : "HOLD";
                    });
                    widget.onUpdate();
                  },
                  child: Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                    decoration: BoxDecoration(
                        color: item.status == "READY"
                            ? Colors.green.shade800
                            : Colors.grey.shade800,
                        borderRadius: BorderRadius.circular(6)),
                    child: Text(
                        item.status == "READY" ? "🟢 ПРОДАТЬ" : "🟡 ОТЛЕЖКА",
                        style: const TextStyle(
                            color: Colors.white,
                            fontSize: 9,
                            fontWeight: FontWeight.bold)),
                  ),
                ),
                IconButton(
                  padding: EdgeInsets.zero,
                  constraints: const BoxConstraints(),
                  icon:
                      const Icon(Icons.edit, color: Colors.white54, size: 22),
                  onPressed: () => _showEditDialog(context, item),
                ),
              ],
            )
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    Map<String, List<WatchlistItem>> groupedPortfolio = {};
    for (var item in widget.portfolio) {
      String key = item.name.trim().toUpperCase();
      if (key.isEmpty) key = "НЕИЗВЕСТНАЯ МАШИНА";
      groupedPortfolio.putIfAbsent(key, () => []).add(item);
    }
    List<String> sortedKeys = groupedPortfolio.keys.toList()..sort();

    return Scaffold(
      backgroundColor: const Color(0xFF121212),
      appBar: AppBar(
          title: const Text("Forza6Sniper | Радар активов"),
          backgroundColor: const Color(0xFF1E1E1E)),
      floatingActionButton: FloatingActionButton(
        backgroundColor: Colors.greenAccent,
        onPressed: _showManualAddDialog,
        child: const Icon(Icons.add, color: Colors.black),
      ),
      body: widget.portfolio.isEmpty
          ? const Center(
              child: Text(
                  "Склад пуст. Сканируйте аукцион для пополнения запасов.",
                  style: TextStyle(color: Colors.white54)))
          : ListView.builder(
              padding: const EdgeInsets.only(top: 10, bottom: 80),
              itemCount: sortedKeys.length,
              itemBuilder: (ctx, index) {
                String carName = sortedKeys[index];
                List<WatchlistItem> cars = groupedPortfolio[carName]!;

                int totalBuy = cars.fold(0, (sum, item) => sum + item.buyPrice);
                int avgBuyPrice = (totalBuy / cars.length).round();

                int totalProjectedNet = cars.fold(0, (sum, item) {
                  return sum +
                      ((item.projectedPrice * 0.85).round() - item.buyPrice);
                });

                return Card(
                  color: const Color(0xFF161616),
                  margin:
                      const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                  shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                      side: const BorderSide(
                          color: Colors.greenAccent, width: 0.5)),
                  child: Theme(
                    data: Theme.of(context)
                        .copyWith(dividerColor: Colors.transparent),
                    child: ExpansionTile(
                      initiallyExpanded: true,
                      iconColor: Colors.greenAccent,
                      collapsedIconColor: Colors.white54,
                      title: Text("$carName (Шт: ${cars.length})",
                          style: const TextStyle(
                              color: Colors.white,
                              fontWeight: FontWeight.bold,
                              fontSize: 15)),
                      subtitle: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const SizedBox(height: 4),
                          Text("Средняя цена закупки: $avgBuyPrice CR",
                              style: const TextStyle(
                                  color: Colors.white70, fontSize: 12)),
                          Text("Потенциал группы: +$totalProjectedNet CR",
                              style: const TextStyle(
                                  color: Colors.amberAccent,
                                  fontSize: 12,
                                  fontWeight: FontWeight.bold)),
                        ],
                      ),
                      children:
                          cars.map((item) => _buildIndividualCard(item)).toList(),
                    ),
                  ),
                );
              },
            ),
    );
  }
}
