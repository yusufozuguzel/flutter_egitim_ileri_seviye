import 'dart:math' as math;

import '../models/sensor_models.dart';

/// Geliştirme ve sunum aşaması için gerçekçi sahte (mock) kuyu verileri üretir.
///
/// Hem uzun vadeli 18 saatlik geçmiş veriyi hem de uygulamanın açılır açılmaz
/// dolu başlaması için son 60 saniyelik başlangıç canlı penceresini hazırlar.
class MockSensorData {
  const MockSensorData._();

  /// Canlı grafikte tutulan kayan pencere uzunluğu (60 saniye).
  static const int liveWindowSeconds = 60;

  /// Başlangıç kuyu listesini döndürür.
  static List<WellDevice> getDevices({DateTime? referenceTime}) {
    final rawNow = referenceTime ?? DateTime.now();
    // Canlı veri saniye bazlı aktığı için milisaniyeyi sıfırlıyoruz.
    final now = DateTime(
      rawNow.year,
      rawNow.month,
      rawNow.day,
      rawNow.hour,
      rawNow.minute,
      rawNow.second,
    );

    return [
      _buildKuyu01(now),
      _buildKuyu02(now),
    ];
  }

  /// KUYU-01: Sulama yoğunluğuna göre Normal -> Uyarı -> Kritik geçişlerinin
  /// gözlemlenebildiği riskli kuyu senaryosu.
  ///
  /// - Su Seviyesi: Uyarı < 13.5 m, Kritik < 12.0 m
  /// - Pompa Akımı: Uyarı > 17.0 A, Kritik > 18.5 A
  static WellDevice _buildKuyu01(DateTime now) {
    const minutesAgo = <int>[
      1080, 1020, 960, 900, 840, 780,
      720, 685, 650, 615, 580, 545, 510, 475, 440, 405,
      360, 330, 305, 275, 245, 220, 190, 165, 140, 115,
      95, 75, 55, 40, 25, 12, 0,
    ];

    const waterValues = <double>[
      16.4, 16.3, 16.2, 16.1, 15.9, 15.8,
      15.6, 15.5, 15.3, 15.1, 14.8, 14.6, 14.3, 14.0, 13.8, 13.5,
      13.2, 12.9, 12.6, 12.3, 11.9, 11.6, 11.4, 11.7, 12.1, 11.8,
      11.5, 11.2, 10.9, 10.7, 10.6, 10.8, 11.1,
    ];

    const currentValues = <double>[
      13.8, 13.9, 14.0, 14.2, 14.4, 14.5,
      14.8, 15.0, 15.3, 15.6, 15.9, 16.2, 16.5, 16.8, 17.1, 17.4,
      17.7, 18.0, 18.4, 18.8, 19.3, 19.8, 20.1, 19.4, 18.6, 19.0,
      19.5, 19.9, 20.4, 20.2, 19.8, 19.4, 19.1,
    ];

    // Son 60 saniye için başlangıç canlı penceresi:
    // 14.4 m'den (Normal) başlayıp Uyarı (13.5 m) ve Kritik (12.0 m)
    // eşiklerinin altına inen gerçekçi bir başlangıç eğrisi üretir.
    final liveWater = <SensorPoint>[];
    final liveCurrent = <SensorPoint>[];

    for (var s = liveWindowSeconds; s >= 0; s--) {
      final ts = now.subtract(Duration(seconds: s));
      final progress = (liveWindowSeconds - s) / liveWindowSeconds; // 0.0 -> 1.0

      final water = 14.4 - 3.3 * progress + 0.14 * math.sin(progress * math.pi * 6);
      final current = 15.6 + 3.5 * progress + 0.18 * math.cos(progress * math.pi * 5);

      liveWater.add(SensorPoint(timestamp: ts, value: _roundToTwoDecimals(water)));
      liveCurrent.add(
        SensorPoint(timestamp: ts, value: _roundToTwoDecimals(current)),
      );
    }

    return WellDevice(
      id: 'KUYU-01',
      name: 'Kuzey Parsel Dalgıç Pompa',
      location: 'Karapınar / 14. Blok Tarım Alanı',
      waterWarningThreshold: 13.5,
      waterCriticalThreshold: 12.0,
      currentWarningThreshold: 17.0,
      currentCriticalThreshold: 18.5,
      waterLevelData: _buildSeries(now, minutesAgo, waterValues),
      currentData: _buildSeries(now, minutesAgo, currentValues),
      liveWaterLevelData: liveWater,
      liveCurrentData: liveCurrent,
    );
  }

  /// KUYU-02: Dengeli akifer beslenmesi sayesinde güvenli (Normal) bölgede
  /// çalışan kuyu senaryosu.
  ///
  /// - Su Seviyesi: Uyarı < 15.5 m, Kritik < 14.0 m
  /// - Pompa Akımı: Uyarı > 16.0 A, Kritik > 17.5 A
  static WellDevice _buildKuyu02(DateTime now) {
    final waterPoints = <SensorPoint>[];
    final currentPoints = <SensorPoint>[];

    const totalHours = 18;
    const stepMinutes = 30;
    const totalSteps = (totalHours * 60) ~/ stepMinutes;

    for (var i = totalSteps; i >= 0; i--) {
      final minutesBack = i * stepMinutes;
      final timestamp = now.subtract(Duration(minutes: minutesBack));
      final progress = (totalSteps - i) / totalSteps;

      final waterValue = 19.3 +
          0.9 * math.sin(progress * math.pi * 2.4) -
          0.35 * math.cos(progress * math.pi * 5.0);

      final currentValue = 13.6 +
          0.8 * math.cos(progress * math.pi * 2.2) +
          0.3 * math.sin(progress * math.pi * 6.0);

      waterPoints.add(
        SensorPoint(timestamp: timestamp, value: _roundToOneDecimal(waterValue)),
      );
      currentPoints.add(
        SensorPoint(timestamp: timestamp, value: _roundToOneDecimal(currentValue)),
      );
    }

    final liveWater = <SensorPoint>[];
    final liveCurrent = <SensorPoint>[];

    for (var s = liveWindowSeconds; s >= 0; s--) {
      final ts = now.subtract(Duration(seconds: s));
      final progress = (liveWindowSeconds - s) / liveWindowSeconds;

      final water = 18.9 + 0.35 * math.sin(progress * math.pi * 4);
      final current = 13.8 + 0.28 * math.cos(progress * math.pi * 4);

      liveWater.add(SensorPoint(timestamp: ts, value: _roundToTwoDecimals(water)));
      liveCurrent.add(
        SensorPoint(timestamp: ts, value: _roundToTwoDecimals(current)),
      );
    }

    return WellDevice(
      id: 'KUYU-02',
      name: 'Güney Parsel Ana Kuyu',
      location: 'Çumra / 7. Blok Damla Sulama Hattı',
      waterWarningThreshold: 15.5,
      waterCriticalThreshold: 14.0,
      currentWarningThreshold: 16.0,
      currentCriticalThreshold: 17.5,
      waterLevelData: waterPoints,
      currentData: currentPoints,
      liveWaterLevelData: liveWater,
      liveCurrentData: liveCurrent,
    );
  }

  static List<SensorPoint> _buildSeries(
    DateTime now,
    List<int> minutesAgo,
    List<double> values,
  ) {
    assert(minutesAgo.length == values.length);
    return List<SensorPoint>.generate(
      minutesAgo.length,
      (index) => SensorPoint(
        timestamp: now.subtract(Duration(minutes: minutesAgo[index])),
        value: values[index],
      ),
    );
  }

  static double _roundToOneDecimal(double value) =>
      (value * 10).roundToDouble() / 10;

  static double _roundToTwoDecimals(double value) =>
      (value * 100).roundToDouble() / 100;
}
