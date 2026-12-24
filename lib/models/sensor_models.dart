/// Cihaz ve sensörlerin 3 kademeli çalışma durumunu temsil eder.
///
/// - [WellStatus.normal]: Tüm değerler güvenli aralıkta (Yeşil).
/// - [WellStatus.warning]: Değer uyarı eşiğine ulaştı, yakından izlenmeli (Turuncu).
/// - [WellStatus.critical]: Kritik eşik aşıldı, kuru çalışma/aşırı yük riski (Kırmızı).
enum WellStatus {
  normal('Normal'),
  warning('Uyarı'),
  critical('Kritik');

  const WellStatus(this.label);

  /// Arayüzde gösterilecek Türkçe durum etiketi.
  final String label;
}

/// Dalgıç pompanın çalışma durumu (Onur'un MQTT `kuyu/1/pompa/durum`
/// payload sözleşmesiyle birebir uyumlu: `acik` / `kapali`).
enum PumpState {
  acik('Açık', 'acik'),
  kapali('Kapalı', 'kapali');

  const PumpState(this.label, this.wireValue);

  final String label;

  /// Sunucu ve MQTT payload'ında kullanılan ham değer (`acik` / `kapali`).
  final String wireValue;

  static PumpState fromWire(String? raw) {
    final normalized = (raw ?? '').trim().toLowerCase();
    return normalized == 'kapali' ? PumpState.kapali : PumpState.acik;
  }
}

/// Alarm ekranı ve olay günlüğü için tek bir alarm veya pompa komutu kaydı.
class AlarmEvent {
  const AlarmEvent({
    required this.id,
    required this.wellId,
    required this.wellName,
    required this.title,
    required this.description,
    required this.severity,
    required this.timestamp,
    this.isActionLog = false,
  });

  final String id;
  final String wellId;
  final String wellName;
  final String title;
  final String description;
  final WellStatus severity;
  final DateTime timestamp;

  /// `true` ise kullanıcı tarafından verilen "Pompa Durduruldu/Başlatıldı"
  /// gibi bir işlem kaydını gösterir.
  final bool isActionLog;
}

/// Tek bir sensör ölçümünü temsil eden değişmez (immutable) zaman serisi noktası.
class SensorPoint {
  const SensorPoint({
    required this.timestamp,
    required this.value,
  });

  /// Ölçümün alındığı gerçek zaman damgası.
  final DateTime timestamp;

  /// Sensörden okunan sayısal değer (örn. su seviyesi [m] veya motor akımı [A]).
  final double value;
}

/// Bir seriye ait özet istatistikleri (Min, Ortalama, Max) taşır.
class SeriesStats {
  const SeriesStats({
    required this.min,
    required this.average,
    required this.max,
  });

  final double min;
  final double average;
  final double max;

  /// Verilen [SensorPoint] listesinden Min, Ortalama ve Max değerlerini hesaplar.
  /// Liste boşsa `null` döner.
  static SeriesStats? fromPoints(List<SensorPoint> points) {
    if (points.isEmpty) return null;

    var minVal = points.first.value;
    var maxVal = points.first.value;
    var sum = 0.0;

    for (final point in points) {
      if (point.value < minVal) minVal = point.value;
      if (point.value > maxVal) maxVal = point.value;
      sum += point.value;
    }

    return SeriesStats(
      min: minVal,
      average: sum / points.length,
      max: maxVal,
    );
  }
}

/// Akıllı Yeraltı Suyu İzleme ve Pompa Koruma Sistemi kapsamındaki
/// her bir kuyu ve dalgıç pompa istasyonunun veri modeli.
class WellDevice {
  const WellDevice({
    required this.id,
    required this.deviceId,
    required this.name,
    required this.location,
    required this.waterLevelData,
    required this.currentData,
    required this.liveWaterLevelData,
    required this.liveCurrentData,
    required this.waterWarningThreshold,
    required this.waterCriticalThreshold,
    required this.currentWarningThreshold,
    required this.currentCriticalThreshold,
    this.latestFlowRate = 0.0,
    this.pumpState = PumpState.acik,
    this.waterUnit = 'm',
  });

  /// Benzersiz kuyu kodu (örn. `KUYU-01`).
  final String id;

  /// Donanım/ESP32 cihaz kimliği (örn. `esp32_kuyu_01`).
  final String deviceId;

  /// Ekranda gösterilecek açıklayıcı cihaz adı.
  final String name;

  /// Kuyunun bulunduğu tarla / bölge bilgisi.
  final String location;

  /// Uzun vadeli (saatlik) yeraltı su seviyesi (m) geçmiş verileri.
  final List<SensorPoint> waterLevelData;

  /// Uzun vadeli (saatlik) pompa motor akımı (A) geçmiş verileri.
  final List<SensorPoint> currentData;

  /// Saniye bazlı canlı akan son 60 saniyelik yeraltı su seviyesi (m) penceresi.
  final List<SensorPoint> liveWaterLevelData;

  /// Saniye bazlı canlı akan son 60 saniyelik pompa motor akımı (A) penceresi.
  final List<SensorPoint> liveCurrentData;

  /// Uyarı su seviyesi eşiği (m) — bu değerin altı [WellStatus.warning].
  final double waterWarningThreshold;

  /// Kritik alt su seviyesi eşiği (m) — bu değerin altı [WellStatus.critical].
  final double waterCriticalThreshold;

  /// Uyarı pompa akımı eşiği (A) — bu değerin üstü [WellStatus.warning].
  final double currentWarningThreshold;

  /// Kritik üst pompa akımı eşiği (A) — bu değerin üstü [WellStatus.critical].
  final double currentCriticalThreshold;

  /// Anlık su debisi (L/dk — Onur'un JSON'undaki `debi` alanı).
  final double latestFlowRate;

  /// Pompanın güncel çalışma durumu (`acik` / `kapali`).
  final PumpState pumpState;

  /// Su seviyesi birimi (`m` veya Onur'un FastAPI sensörü için `%`).
  final String waterUnit;

  bool get isPumpRunning => pumpState == PumpState.acik;

  /// En güncel su seviyesi ölçüm noktası (canlı akış öncelikli).
  SensorPoint? get latestWaterLevelPoint {
    if (liveWaterLevelData.isNotEmpty) return liveWaterLevelData.last;
    return waterLevelData.isEmpty ? null : waterLevelData.last;
  }

  /// En güncel pompa motor akımı ölçüm noktası (canlı akış öncelikli).
  SensorPoint? get latestCurrentPoint {
    if (liveCurrentData.isNotEmpty) return liveCurrentData.last;
    return currentData.isEmpty ? null : currentData.last;
  }

  /// En güncel su seviyesi değeri (m). Veri yoksa `0.0` döner.
  double get latestWaterLevel => latestWaterLevelPoint?.value ?? 0.0;

  /// En güncel pompa motor akımı değeri (A). Veri yoksa `0.0` döner.
  double get latestCurrent => latestCurrentPoint?.value ?? 0.0;

  /// Cihazdan alınan son ölçüm zamanı.
  DateTime? get lastUpdated {
    final waterTime = latestWaterLevelPoint?.timestamp;
    final currentTime = latestCurrentPoint?.timestamp;
    if (waterTime == null) return currentTime;
    if (currentTime == null) return waterTime;
    return waterTime.isAfter(currentTime) ? waterTime : currentTime;
  }

  /// Su seviyesi için 3 kademeli durum hesabı (düşük değer daha risklidir).
  WellStatus get waterStatus {
    if (latestWaterLevelPoint == null) return WellStatus.normal;
    if (latestWaterLevel < waterCriticalThreshold) return WellStatus.critical;
    if (latestWaterLevel < waterWarningThreshold) return WellStatus.warning;
    return WellStatus.normal;
  }

  /// Pompa motor akımı için 3 kademeli durum hesabı (yüksek değer daha risklidir).
  WellStatus get currentStatus {
    if (latestCurrentPoint == null) return WellStatus.normal;
    if (latestCurrent > currentCriticalThreshold) return WellStatus.critical;
    if (latestCurrent > currentWarningThreshold) return WellStatus.warning;
    return WellStatus.normal;
  }

  /// Kuyunun genel durumu: su seviyesi ve akım durumlarından en kritik olanı seçer.
  WellStatus get overallStatus {
    final worstIndex = waterStatus.index >= currentStatus.index
        ? waterStatus.index
        : currentStatus.index;
    return WellStatus.values[worstIndex];
  }

  /// Alarm ekranı için insan tarafından okunabilir kısa alarm nedeni.
  String get alarmReasonSummary {
    final reasons = <String>[];
    if (waterStatus == WellStatus.critical) {
      reasons.add(
        'Su seviyesi (${latestWaterLevel.toStringAsFixed(2)} $waterUnit) kritik eşiğin '
        '(${waterCriticalThreshold.toStringAsFixed(1)} $waterUnit) altında',
      );
    } else if (waterStatus == WellStatus.warning) {
      reasons.add(
        'Su seviyesi (${latestWaterLevel.toStringAsFixed(2)} $waterUnit) uyarı eşiğinin '
        '(${waterWarningThreshold.toStringAsFixed(1)} $waterUnit) altında',
      );
    }

    if (currentStatus == WellStatus.critical) {
      reasons.add(
        'Pompa akımı (${latestCurrent.toStringAsFixed(2)} A) kritik eşiğin '
        '(${currentCriticalThreshold.toStringAsFixed(1)} A) üstünde',
      );
    } else if (currentStatus == WellStatus.warning) {
      reasons.add(
        'Pompa akımı (${latestCurrent.toStringAsFixed(2)} A) uyarı eşiğinin '
        '(${currentWarningThreshold.toStringAsFixed(1)} A) üstünde',
      );
    }

    if (reasons.isEmpty) {
      return 'Tüm sensör değerleri güvenli sınırlar içinde.';
    }
    return reasons.join(' • ');
  }

  bool get isWaterLevelCritical => waterStatus == WellStatus.critical;
  bool get isCurrentCritical => currentStatus == WellStatus.critical;
  bool get hasWarning => overallStatus != WellStatus.normal;

  /// REST API (`GET /api/wells`) JSON çıktısından [WellDevice] oluşturur.
  factory WellDevice.fromApiJson(Map<String, dynamic> json) {
    final historyRaw = (json['history'] as List<dynamic>? ?? const []);
    final liveRaw = (json['live'] as List<dynamic>? ?? const []);

    final historyWater = <SensorPoint>[];
    final historyCurrent = <SensorPoint>[];
    for (final item in historyRaw) {
      final map = item as Map<String, dynamic>;
      final ts = DateTime.parse(map['timestamp'] as String).toLocal();
      historyWater.add(
        SensorPoint(timestamp: ts, value: (map['seviye'] as num).toDouble()),
      );
      historyCurrent.add(
        SensorPoint(timestamp: ts, value: (map['akim'] as num).toDouble()),
      );
    }

    final liveWater = <SensorPoint>[];
    final liveCurrent = <SensorPoint>[];
    var lastDebi = 0.0;
    for (final item in liveRaw) {
      final map = item as Map<String, dynamic>;
      final ts = DateTime.parse(map['timestamp'] as String).toLocal();
      liveWater.add(
        SensorPoint(timestamp: ts, value: (map['seviye'] as num).toDouble()),
      );
      liveCurrent.add(
        SensorPoint(timestamp: ts, value: (map['akim'] as num).toDouble()),
      );
      if (map['debi'] is num) {
        lastDebi = (map['debi'] as num).toDouble();
      }
    }

    return WellDevice(
      id: json['well_id'] as String,
      deviceId: (json['device_id'] as String?) ?? 'esp32_unknown',
      name: json['name'] as String,
      location: json['location'] as String,
      waterLevelData: historyWater,
      currentData: historyCurrent,
      liveWaterLevelData: liveWater,
      liveCurrentData: liveCurrent,
      waterWarningThreshold:
          (json['water_warning_threshold'] as num).toDouble(),
      waterCriticalThreshold:
          (json['water_critical_threshold'] as num).toDouble(),
      currentWarningThreshold:
          (json['current_warning_threshold'] as num).toDouble(),
      currentCriticalThreshold:
          (json['current_critical_threshold'] as num).toDouble(),
      latestFlowRate: lastDebi,
      pumpState: PumpState.fromWire(json['pompa_durum'] as String?),
    );
  }

  WellDevice copyWith({
    String? deviceId,
    List<SensorPoint>? waterLevelData,
    List<SensorPoint>? currentData,
    List<SensorPoint>? liveWaterLevelData,
    List<SensorPoint>? liveCurrentData,
    double? latestFlowRate,
    PumpState? pumpState,
    String? waterUnit,
  }) {
    return WellDevice(
      id: id,
      deviceId: deviceId ?? this.deviceId,
      name: name,
      location: location,
      waterLevelData: waterLevelData ?? this.waterLevelData,
      currentData: currentData ?? this.currentData,
      liveWaterLevelData: liveWaterLevelData ?? this.liveWaterLevelData,
      liveCurrentData: liveCurrentData ?? this.liveCurrentData,
      waterWarningThreshold: waterWarningThreshold,
      waterCriticalThreshold: waterCriticalThreshold,
      currentWarningThreshold: currentWarningThreshold,
      currentCriticalThreshold: currentCriticalThreshold,
      latestFlowRate: latestFlowRate ?? this.latestFlowRate,
      pumpState: pumpState ?? this.pumpState,
      waterUnit: waterUnit ?? this.waterUnit,
    );
  }
}
