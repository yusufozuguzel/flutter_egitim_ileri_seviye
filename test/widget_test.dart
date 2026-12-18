import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:flutter_egitim_ileri_seviye/data/mock_sensor_data.dart';
import 'package:flutter_egitim_ileri_seviye/main.dart';
import 'package:flutter_egitim_ileri_seviye/models/sensor_models.dart';
import 'package:flutter_egitim_ileri_seviye/services/live_sensor_stream.dart';

void main() {
  test(
    'Canlı stream 60 saniyelik kayan pencereyi korur ve Normal/Uyarı/Kritik geçişlerini üretir',
    () {
      final baseTime = DateTime(2026, 12, 18, 12, 0, 0);
      final service = LiveSensorStreamService(
        initialDevices: MockSensorData.getDevices(referenceTime: baseTime),
        autoStart: false,
      );
      addTearDown(service.dispose);

      // 1) KUYU-01 başlangıçta kritik durumda, KUYU-02 normal durumda.
      final initialKuyu1 =
          service.currentDevices.firstWhere((d) => d.id == 'KUYU-01');
      final initialKuyu2 =
          service.currentDevices.firstWhere((d) => d.id == 'KUYU-02');
      expect(initialKuyu1.overallStatus, WellStatus.critical);
      expect(initialKuyu2.overallStatus, WellStatus.normal);

      // 2) Normal senaryoya geçip 15 saniye ilerletince durum Normal'e dönmelidir.
      service.setScenario('KUYU-01', SimulationScenario.normal);
      var currentTime = baseTime;
      for (var i = 0; i < 15; i++) {
        currentTime = currentTime.add(const Duration(seconds: 1));
        service.tickNow(timestamp: currentTime);
      }

      var kuyu1 = service.currentDevices.firstWhere((d) => d.id == 'KUYU-01');
      expect(kuyu1.overallStatus, WellStatus.normal);

      // 60 saniyelik kayan pencere sınırı korunmalıdır.
      final span = kuyu1.liveWaterLevelData.last.timestamp
          .difference(kuyu1.liveWaterLevelData.first.timestamp);
      expect(span.inSeconds, lessThanOrEqualTo(60));

      // 3) Uyarı senaryosuna geçince durum Uyarı olmalıdır.
      service.setScenario('KUYU-01', SimulationScenario.warning);
      for (var i = 0; i < 15; i++) {
        currentTime = currentTime.add(const Duration(seconds: 1));
        service.tickNow(timestamp: currentTime);
      }
      kuyu1 = service.currentDevices.firstWhere((d) => d.id == 'KUYU-01');
      expect(kuyu1.overallStatus, WellStatus.warning);

      // 4) Kritik senaryoya geçince durum Kritik olmalıdır.
      service.setScenario('KUYU-01', SimulationScenario.critical);
      for (var i = 0; i < 15; i++) {
        currentTime = currentTime.add(const Duration(seconds: 1));
        service.tickNow(timestamp: currentTime);
      }
      kuyu1 = service.currentDevices.firstWhere((d) => d.id == 'KUYU-01');
      expect(kuyu1.overallStatus, WellStatus.critical);
    },
  );

  testWidgets('Canlı ana panel ve 60 sn detay ekranı akışı hatasız çalışır', (
    WidgetTester tester,
  ) async {
    final baseTime = DateTime(2026, 12, 18, 12, 0, 0);
    final service = LiveSensorStreamService(
      initialDevices: MockSensorData.getDevices(referenceTime: baseTime),
      autoStart: false,
    );
    addTearDown(service.dispose);

    await tester.pumpWidget(SmartWellMonitorApp(liveService: service));
    await tester.pumpAndSettle();

    // Ana panelde her iki kuyu ve 3 durum sayacı görünmelidir.
    expect(find.text('KUYU-01'), findsOneWidget);
    expect(find.text('KUYU-02'), findsOneWidget);
    expect(find.text('Normal'), findsWidgets);
    expect(find.text('Uyarı'), findsWidgets);
    expect(find.text('Kritik'), findsWidgets);

    // KUYU-01 kartına dokunarak canlı detay ekranına geç.
    await tester.tap(find.text('KUYU-01'));
    await tester.pumpAndSettle();

    // Durum göstergesi, Canlı (60 sn) filtresi ve ilk grafik görünmelidir.
    expect(find.text('Canlı (60 sn)'), findsOneWidget);
    expect(find.text('6 Saat'), findsOneWidget);
    expect(find.text('12 Saat'), findsOneWidget);
    expect(find.text('Tümü'), findsOneWidget);
    expect(find.text('Canlı Simülasyon Senaryosu'), findsOneWidget);
    expect(find.text('Yeraltı Su Seviyesi'), findsOneWidget);

    // Canlı veri akışından yeni saniye paketi gönderildiğinde UI güncellenir.
    service.tickNow(timestamp: baseTime.add(const Duration(seconds: 1)));
    await tester.pumpAndSettle();

    // Geçmiş sekmeye geçişin ve aşağı kaydırmanın hatasız çalıştığını doğrula.
    await tester.tap(find.text('6 Saat'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Canlı (60 sn)'));
    await tester.pumpAndSettle();

    await tester.scrollUntilVisible(
      find.text('Pompa Motor Akımı'),
      300,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
    expect(find.text('Pompa Motor Akımı'), findsOneWidget);
  });
}
