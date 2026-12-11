import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:flutter_egitim_ileri_seviye/data/mock_sensor_data.dart';
import 'package:flutter_egitim_ileri_seviye/main.dart';
import 'package:flutter_egitim_ileri_seviye/models/sensor_models.dart';

void main() {
  test('Mock veriler KUYU-01 kritik eşik ihlallerini ve istatistikleri içerir', () {
    final devices = MockSensorData.getDevices(
      referenceTime: DateTime(2026, 12, 6, 18, 0),
    );

    expect(devices.length, greaterThanOrEqualTo(2));

    final kuyu01 = devices.firstWhere((d) => d.id == 'KUYU-01');
    final kuyu02 = devices.firstWhere((d) => d.id == 'KUYU-02');

    expect(kuyu01.isWaterLevelCritical, isTrue);
    expect(kuyu01.isCurrentCritical, isTrue);
    expect(kuyu01.hasWarning, isTrue);

    expect(kuyu02.hasWarning, isFalse);

    final stats = SeriesStats.fromPoints(kuyu01.waterLevelData);
    expect(stats, isNotNull);
    expect(stats!.min, lessThan(kuyu01.waterWarningThreshold));
    expect(stats.max, greaterThan(stats.average));
  });

  testWidgets('Ana panel ve detay ekranı akışı hatasız çalışır', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(const SmartWellMonitorApp());
    await tester.pumpAndSettle();

    // Ana panelde her iki kuyu kartı da görünmelidir.
    expect(find.text('KUYU-01'), findsOneWidget);
    expect(find.text('KUYU-02'), findsOneWidget);
    expect(find.text('Kritik Uyarı'), findsWidgets);

    // KUYU-01 kartına dokunarak detay ekranına geçiş yap.
    await tester.tap(find.text('KUYU-01'));
    await tester.pumpAndSettle();

    // Detay ekranında zaman filtresi ve ilk grafik kartı görünmelidir.
    expect(find.text('Son 6 Saat'), findsOneWidget);
    expect(find.text('Son 12 Saat'), findsOneWidget);
    expect(find.text('Tümü'), findsOneWidget);
    expect(find.text('Yeraltı Su Seviyesi'), findsOneWidget);
    expect(find.text('Min'), findsWidgets);
    expect(find.text('Ortalama'), findsWidgets);
    expect(find.text('Max'), findsWidgets);

    // Zaman filtresini değiştir ve grafiğin hatasız güncellendiğini doğrula.
    await tester.tap(find.text('Son 6 Saat'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Tümü'));
    await tester.pumpAndSettle();

    // Aşağı kaydırarak ikinci metrik kartını (Pompa Motor Akımı) doğrula.
    await tester.scrollUntilVisible(
      find.text('Pompa Motor Akımı'),
      300,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
    expect(find.text('Pompa Motor Akımı'), findsOneWidget);
  });
}
