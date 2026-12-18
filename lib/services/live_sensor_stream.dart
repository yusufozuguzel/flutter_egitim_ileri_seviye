import 'dart:async';
import 'dart:math' as math;

import '../data/mock_sensor_data.dart';
import '../models/sensor_models.dart';

/// Canlı simülasyon sırasında bir kuyunun davranış modunu belirler.
///
/// Ekran kaydı veya ekip sunumu sırasında `Normal -> Uyarı -> Kritik`
/// geçişlerini beklemeden gösterebilmek için kullanılır.
enum SimulationScenario {
  auto('Otomatik'),
  normal('Normal'),
  warning('Uyarı'),
  critical('Kritik');

  const SimulationScenario(this.label);

  final String label;
}

/// Her saniye yeni sensör verisi üreten ve [Stream] üzerinden yayınlayan
/// canlı telemetri simülasyon servisi.
///
/// İleride gerçek ESP32 / MQTT / WebSocket bağlantısı kurulduğunda bu servisin
/// içi ağ dinleyicisi ile değiştirilecek; `StreamBuilder` kullanan ekranlar
/// hiçbir değişiklik gerektirmeden canlı veriyi göstermeye devam edecektir.
class LiveSensorStreamService {
  LiveSensorStreamService({
    List<WellDevice>? initialDevices,
    this.tickInterval = const Duration(seconds: 1),
    this.windowDuration = const Duration(seconds: 60),
    bool autoStart = true,
  }) : _devices = List<WellDevice>.of(
          initialDevices ?? MockSensorData.getDevices(),
        ) {
    for (final device in _devices) {
      _scenarios[device.id] = SimulationScenario.auto;
    }
    if (autoStart) {
      start();
    }
  }

  /// Yeni ölçüm paketinin üretilme periyodu (varsayılan: 1 saniye).
  final Duration tickInterval;

  /// Canlı grafikte tutulan kayan zaman penceresi (varsayılan: son 60 saniye).
  final Duration windowDuration;

  final _controller = StreamController<List<WellDevice>>.broadcast();
  final _random = math.Random(42);
  final Map<String, SimulationScenario> _scenarios = {};

  List<WellDevice> _devices;
  Timer? _timer;
  int _tickCount = 0;

  /// Ekranların `StreamBuilder` ile dinlediği canlı veri akışı.
  Stream<List<WellDevice>> get stream => _controller.stream;

  /// İlk çizimde bekleme (loading) yaşanmaması için anlık son veri anlık görüntüsü.
  List<WellDevice> get currentDevices => List<WellDevice>.unmodifiable(_devices);

  /// Canlı zamanlayıcı şu an aktif mi?
  bool get isRunning => _timer?.isActive ?? false;

  /// Verilen cihazın seçili simülasyon senaryosunu döndürür.
  SimulationScenario scenarioFor(String deviceId) =>
      _scenarios[deviceId] ?? SimulationScenario.auto;

  /// Verilen cihaz için simülasyon senaryosunu değiştirir (Otomatik / Normal / Uyarı / Kritik).
  void setScenario(String deviceId, SimulationScenario scenario) {
    _scenarios[deviceId] = scenario;
    if (!_controller.isClosed) {
      _controller.add(currentDevices);
    }
  }

  /// Saniyelik veri akışını başlatır.
  void start() {
    if (isRunning || _controller.isClosed) return;
    _timer = Timer.periodic(tickInterval, (_) => tickNow());
    _controller.add(currentDevices);
  }

  /// Saniyelik veri akışını duraklatır.
  void pause() {
    _timer?.cancel();
    _timer = null;
    if (!_controller.isClosed) {
      _controller.add(currentDevices);
    }
  }

  /// Akışı duraklatır veya devam ettirir.
  void toggleRunning() {
    if (isRunning) {
      pause();
    } else {
      start();
    }
  }

  /// Bir sonraki saniyelik sensör ölçümünü üretir, 60 saniyeden eski noktaları
  /// pencereden çıkarır ve yeni listeyi [stream] üzerinden yayınlar.
  void tickNow({DateTime? timestamp}) {
    if (_controller.isClosed) return;

    _tickCount++;
    final rawNow = timestamp ?? DateTime.now();
    final now = DateTime(
      rawNow.year,
      rawNow.month,
      rawNow.day,
      rawNow.hour,
      rawNow.minute,
      rawNow.second,
    );
    final cutoff = now.subtract(windowDuration);

    _devices = _devices
        .map((device) => _advanceDevice(device, now: now, cutoff: cutoff))
        .toList(growable: false);

    _controller.add(currentDevices);
  }

  WellDevice _advanceDevice(
    WellDevice device, {
    required DateTime now,
    required DateTime cutoff,
  }) {
    final scenario = scenarioFor(device.id);
    final prevWater = device.latestWaterLevel;
    final prevCurrent = device.latestCurrent;

    final (targetWater, targetCurrent) = _targetsFor(device, scenario);

    // Fiziksel sensör tepkisini taklit etmek için ani sıçrama yerine hedefe
    // yumuşak yaklaşma (exponential smoothing) + hafif ölçüm gürültüsü uygulanır.
    final waterNoise = (_random.nextDouble() - 0.5) * 0.14;
    final currentNoise = (_random.nextDouble() - 0.5) * 0.18;

    final nextWater = _roundToTwoDecimals(
      math.max(0.5, prevWater + (targetWater - prevWater) * 0.30 + waterNoise),
    );
    final nextCurrent = _roundToTwoDecimals(
      math.max(1.0, prevCurrent + (targetCurrent - prevCurrent) * 0.30 + currentNoise),
    );

    // KAYAN PENCERE (SLIDING WINDOW - 60 sn):
    // Yeni noktayı sona ekle, 60 saniyeden eski noktaları listeden çıkar.
    final updatedLiveWater = [
      ...device.liveWaterLevelData.where((p) => !p.timestamp.isBefore(cutoff)),
      SensorPoint(timestamp: now, value: nextWater),
    ];
    final updatedLiveCurrent = [
      ...device.liveCurrentData.where((p) => !p.timestamp.isBefore(cutoff)),
      SensorPoint(timestamp: now, value: nextCurrent),
    ];

    return device.copyWith(
      liveWaterLevelData: updatedLiveWater,
      liveCurrentData: updatedLiveCurrent,
    );
  }

  /// Seçili senaryoya göre su seviyesi ve pompa akımı hedef değerlerini belirler.
  (double, double) _targetsFor(WellDevice device, SimulationScenario scenario) {
    final waterBand = device.waterWarningThreshold - device.waterCriticalThreshold;
    final currentBand =
        device.currentCriticalThreshold - device.currentWarningThreshold;

    switch (scenario) {
      case SimulationScenario.normal:
        return (
          device.waterWarningThreshold + waterBand * 1.15,
          device.currentWarningThreshold - currentBand * 1.2,
        );
      case SimulationScenario.warning:
        return (
          device.waterCriticalThreshold + waterBand * 0.45,
          device.currentWarningThreshold + currentBand * 0.50,
        );
      case SimulationScenario.critical:
        return (
          device.waterCriticalThreshold - waterBand * 0.85,
          device.currentCriticalThreshold + currentBand * 0.95,
        );
      case SimulationScenario.auto:
        // KUYU-01 otomatik modda 28 saniyelik bir döngüyle Normal -> Uyarı ->
        // Kritik -> Normal arasında akıcı biçimde salınır.
        if (device.id == 'KUYU-01') {
          final wave = math.sin(_tickCount * 2 * math.pi / 28); // -1 .. +1
          final waterCenter =
              (device.waterWarningThreshold + device.waterCriticalThreshold) / 2;
          final currentCenter =
              (device.currentWarningThreshold + device.currentCriticalThreshold) /
                  2;

          return (
            waterCenter - wave * (waterBand * 1.45),
            currentCenter + wave * (currentBand * 1.45),
          );
        }

        // KUYU-02 otomatik modda güvenli (Normal) aralıkta hafifçe salınır.
        final gentleWave = math.sin(_tickCount * 2 * math.pi / 20);
        return (
          device.waterWarningThreshold + 3.4 + gentleWave * 0.45,
          device.currentWarningThreshold - 2.2 - gentleWave * 0.35,
        );
    }
  }

  /// Ekran kapatıldığında zamanlayıcı ve stream bellek sızıntısını önlemek için serbest bırakılır.
  void dispose() {
    _timer?.cancel();
    _timer = null;
    if (!_controller.isClosed) {
      _controller.close();
    }
  }

  static double _roundToTwoDecimals(double value) =>
      (value * 100).roundToDouble() / 100;
}
