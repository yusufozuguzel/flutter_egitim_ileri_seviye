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

/// Tek bir sensör ölçümünü temsil eden değişmez (immutable) zaman serisi noktası.
///
/// İleride MQTT / WebSocket üzerinden gelen canlı paketler doğrudan
/// [SensorPoint] nesnelerine dönüştürülerek mevcut listelere eklenebilir.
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
  });

  /// Benzersiz cihaz kodu (örn. `KUYU-01`).
  final String id;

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

  /// Anlık su seviyesi kritik eşiğin altında mı?
  bool get isWaterLevelCritical => waterStatus == WellStatus.critical;

  /// Anlık pompa akımı kritik eşiğin üstünde mi?
  bool get isCurrentCritical => currentStatus == WellStatus.critical;

  /// Herhangi bir metrikte Uyarı veya Kritik durum var mı?
  bool get hasWarning => overallStatus != WellStatus.normal;

  /// Canlı akışta her saniye yeni anlık kopya (immutable snapshot) üretmek için.
  WellDevice copyWith({
    List<SensorPoint>? waterLevelData,
    List<SensorPoint>? currentData,
    List<SensorPoint>? liveWaterLevelData,
    List<SensorPoint>? liveCurrentData,
  }) {
    return WellDevice(
      id: id,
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
    );
  }
}
