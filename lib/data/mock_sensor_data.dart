import 'dart:math' as math;

import '../models/sensor_models.dart';

/// Geliştirme ve sunum aşaması için gerçekçi sahte (mock) kuyu verileri üretir.
///
/// İleride canlı veri akışı (WebSocket / MQTT / Stream) eklendiğinde yalnızca
/// bu katmanın yerine gerçek bir repository/service bağlanması yeterlidir;
/// UI bileşenleri [WellDevice] ve [SensorPoint] üzerinden değişmeden çalışır.
class MockSensorData {
  const MockSensorData._();

  /// Örnek kuyu listesini döndürür.
  ///
  /// Zaman damgaları mevcut saatten geriye doğru üretilir. `Son 6 Saat`,
  /// `Son 12 Saat` ve `Tümü` filtrelerinin tamamının farklı aralıkları
  /// gösterebilmesi için toplamda 18 saatlik geçmiş (son 12 saat yoğun olmak
  /// üzere) oluşturulmuştur.
  static List<WellDevice> getDevices({DateTime? referenceTime}) {
    // Zaman ekseninin temiz görünmesi için saniye ve milisaniyeyi sıfırlıyoruz.
    final rawNow = referenceTime ?? DateTime.now();
    final now = DateTime(
      rawNow.year,
      rawNow.month,
      rawNow.day,
      rawNow.hour,
      rawNow.minute,
    );

    return [
      _buildKuyu01(now),
      _buildKuyu02(now),
    ];
  }

  /// KUYU-01: Yoğun sulama nedeniyle su seviyesinin kritik eşik (12.0 m)
  /// altına düştüğü ve motor akımının kritik eşik (18.5 A) üstüne çıktığı
  /// riskli kuyu senaryosu.
  static WellDevice _buildKuyu01(DateTime now) {
    // Düzensiz aralıklı IoT paketlerini simüle etmek için sabit adım yerine
    // saat öncesine göre belirlenmiş (ör. 15-45 dk aralıklı) zaman ofsetleri.
    const minutesAgo = <int>[
      1080, 1020, 960, 900, 840, 780, // 18s - 13s önce (gece bekleme)
      720, 685, 650, 615, 580, 545, 510, 475, 440, 405, // 12s - 6.75s önce
      360, 330, 305, 275, 245, 220, 190, 165, 140, 115, // 6s - ~2s önce
      95, 75, 55, 40, 25, 12, 0, // Son 1.5 saat (sık örnekleme)
    ];

    // Yeraltı su seviyesi (m): 16.4 m'den başlayıp sulama arttıkça 12.0 m
    // eşiğinin altına (10.6 m) iniyor.
    const waterValues = <double>[
      16.4, 16.3, 16.2, 16.1, 15.9, 15.8,
      15.6, 15.5, 15.3, 15.1, 14.8, 14.6, 14.3, 14.0, 13.8, 13.5,
      13.2, 12.9, 12.6, 12.3, 11.9, 11.6, 11.4, 11.7, 12.1, 11.8,
      11.5, 11.2, 10.9, 10.7, 10.6, 10.8, 11.1,
    ];

    // Pompa motor akımı (A): Normalde 14-16 A bandında, su seviyesi düşüp
    // emiş zorlaştıkça 18.5 A eşiğinin üstüne (20.4 A) tırmanıyor.
    const currentValues = <double>[
      13.8, 13.9, 14.0, 14.2, 14.4, 14.5,
      14.8, 15.0, 15.3, 15.6, 15.9, 16.2, 16.5, 16.8, 17.1, 17.4,
      17.7, 18.0, 18.4, 18.8, 19.3, 19.8, 20.1, 19.4, 18.6, 19.0,
      19.5, 19.9, 20.4, 20.2, 19.8, 19.4, 19.1,
    ];

    return WellDevice(
      id: 'KUYU-01',
      name: 'Kuzey Parsel Dalgıç Pompa',
      location: 'Karapınar / 14. Blok Tarım Alanı',
      waterWarningThreshold: 12.0,
      currentWarningThreshold: 18.5,
      waterLevelData: _buildSeries(now, minutesAgo, waterValues),
      currentData: _buildSeries(now, minutesAgo, currentValues),
    );
  }

  /// KUYU-02: Dengeli akifer beslenmesi sayesinde tüm parametreleri güvenli
  /// sınırlar içinde kalan sağlıklı kuyu senaryosu.
  static WellDevice _buildKuyu02(DateTime now) {
    final waterPoints = <SensorPoint>[];
    final currentPoints = <SensorPoint>[];

    // Son 18 saat için 30 dakikalık periyotlarla (toplam 37 nokta) sinüzoidal +
    // hafif dalgalanmalı gerçekçi sensör verisi üretilir.
    const totalHours = 18;
    const stepMinutes = 30;
    const totalSteps = (totalHours * 60) ~/ stepMinutes;

    for (var i = totalSteps; i >= 0; i--) {
      final minutesBack = i * stepMinutes;
      final timestamp = now.subtract(Duration(minutes: minutesBack));
      final progress = (totalSteps - i) / totalSteps; // 0.0 -> 1.0

      // Su seviyesi 18.2 m - 20.4 m arasında güvenli bölgede salınır (eşik: 14.0 m)
      final waterValue = 19.3 +
          0.9 * math.sin(progress * math.pi * 2.4) -
          0.35 * math.cos(progress * math.pi * 5.0);

      // Pompa akımı 12.4 A - 14.9 A arasında stabil çalışır (eşik: 17.5 A)
      final currentValue = 13.6 +
          0.8 * math.cos(progress * math.pi * 2.2) +
          0.3 * math.sin(progress * math.pi * 6.0);

      waterPoints.add(
        SensorPoint(
          timestamp: timestamp,
          value: _roundToOneDecimal(waterValue),
        ),
      );
      currentPoints.add(
        SensorPoint(
          timestamp: timestamp,
          value: _roundToOneDecimal(currentValue),
        ),
      );
    }

    return WellDevice(
      id: 'KUYU-02',
      name: 'Güney Parsel Ana Kuyu',
      location: 'Çumra / 7. Blok Damla Sulama Hattı',
      waterWarningThreshold: 14.0,
      currentWarningThreshold: 17.5,
      waterLevelData: waterPoints,
      currentData: currentPoints,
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
}
