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
    required this.waterWarningThreshold,
    required this.currentWarningThreshold,
  });

  /// Benzersiz cihaz kodu (örn. `KUYU-01`).
  final String id;

  /// Ekranda gösterilecek açıklayıcı cihaz adı.
  final String name;

  /// Kuyunun bulunduğu tarla / bölge bilgisi.
  final String location;

  /// Yeraltı su seviyesi (metre) zaman serisi verileri.
  /// Değerler kronolojik sırada (eskiden yeniye) saklanır.
  final List<SensorPoint> waterLevelData;

  /// Pompa motor akımı (Amper) zaman serisi verileri.
  /// Değerler kronolojik sırada (eskiden yeniye) saklanır.
  final List<SensorPoint> currentData;

  /// Kritik alt su seviyesi eşiği (m).
  /// Su seviyesi bu değerin ALTINA düşerse kuru çalışma riski oluşur.
  final double waterWarningThreshold;

  /// Kritik üst pompa akımı eşiği (A).
  /// Motor akımı bu değerin ÜSTÜNE çıkarsa aşırı yüklenme riski oluşur.
  final double currentWarningThreshold;

  /// En güncel su seviyesi ölçüm noktası.
  SensorPoint? get latestWaterLevelPoint =>
      waterLevelData.isEmpty ? null : waterLevelData.last;

  /// En güncel pompa motor akımı ölçüm noktası.
  SensorPoint? get latestCurrentPoint =>
      currentData.isEmpty ? null : currentData.last;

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

  /// Anlık su seviyesi kritik eşiğin altında mı?
  bool get isWaterLevelCritical =>
      waterLevelData.isNotEmpty && latestWaterLevel < waterWarningThreshold;

  /// Anlık pompa akımı kritik eşiğin üstünde mi?
  bool get isCurrentCritical =>
      currentData.isNotEmpty && latestCurrent > currentWarningThreshold;

  /// Herhangi bir metrikte aktif alarm/uyarı durumu var mı?
  bool get hasWarning => isWaterLevelCritical || isCurrentCritical;
}
