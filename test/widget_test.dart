import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:flutter_egitim_ileri_seviye/data/mock_sensor_data.dart';
import 'package:flutter_egitim_ileri_seviye/main.dart';
import 'package:flutter_egitim_ileri_seviye/models/sensor_models.dart';
import 'package:flutter_egitim_ileri_seviye/services/live_sensor_stream.dart';

void main() {
  test(
    'Onur MQTT JSON telemetri ve pompa/durum payload sözleşmesi doğru ayrıştırılır',
    () {
      final baseTime = DateTime(2026, 12, 25, 1, 0, 0);
      final service = LiveSensorStreamService(
        initialDevices: MockSensorData.getDevices(referenceTime: baseTime),
        initialMode: DataSourceMode.localMock,
        autoStart: false,
      );
      addTearDown(service.dispose);

      // Onur'un verdiği örnek JSON:
      service.applyMqttTelemetryPayload(
        '{"timestamp": "2026-12-25T01:00:05+00:00", "device_id": "esp32_kuyu_01", "akim": 3.45, "debi": 14.2, "seviye": 78}',
      );

      var kuyu1 = service.currentDevices.firstWhere((d) => d.id == 'KUYU-01');
      expect(kuyu1.latestCurrent, 3.45);
      expect(kuyu1.latestFlowRate, 14.2);
      expect(kuyu1.latestWaterLevel, 78.0);

      // Onur'un pompa durum payload'ı: "kapali" / "acik"
      service.applyMqttPumpStatusPayload('kapali');
      kuyu1 = service.currentDevices.firstWhere((d) => d.id == 'KUYU-01');
      expect(kuyu1.pumpState, PumpState.kapali);
      expect(kuyu1.isPumpRunning, isFalse);

      service.applyMqttPumpStatusPayload('acik');
      kuyu1 = service.currentDevices.firstWhere((d) => d.id == 'KUYU-01');
      expect(kuyu1.pumpState, PumpState.acik);
    },
  );

  test(
    'Canlı akış, alarm geçmişi ve pompa durdurma komutu tutarlı çalışır',
    () async {
      final baseTime = DateTime(2026, 12, 25, 1, 0, 0);
      final service = LiveSensorStreamService(
        initialDevices: MockSensorData.getDevices(referenceTime: baseTime),
        initialMode: DataSourceMode.localMock,
        autoStart: false,
      );
      addTearDown(service.dispose);

      expect(service.activeAlarmCount, 1);

      // Pompayı durdur -> akım ve debi sıfırlanmalı, olay günlüğüne işlenmeli
      final err = await service.sendPumpCommand('KUYU-01', stop: true);
      expect(err, isNull);

      final kuyu1 = service.currentDevices.firstWhere((d) => d.id == 'KUYU-01');
      expect(kuyu1.pumpState, PumpState.kapali);
      expect(kuyu1.latestCurrent, 0.0);
      expect(kuyu1.latestFlowRate, 0.0);
      expect(service.alarmHistory.first.isActionLog, isTrue);
    },
  );

  testWidgets('Ana panel, Alarm Ekranı ve Pompayı Durdur onay akışı çalışır', (
    WidgetTester tester,
  ) async {
    final baseTime = DateTime(2026, 12, 25, 1, 0, 0);
    final service = LiveSensorStreamService(
      initialDevices: MockSensorData.getDevices(referenceTime: baseTime),
      initialMode: DataSourceMode.localMock,
      autoStart: false,
    );
    addTearDown(service.dispose);

    await tester.pumpWidget(SmartWellMonitorApp(liveService: service));
    await tester.pumpAndSettle();

    // Ana panelde aktif alarm uyarı kartı ve Pompayı Durdur butonu görünmeli.
    expect(find.text('KUYU-01'), findsOneWidget);
    expect(find.text('Pompayı Durdur'), findsOneWidget);

    // Alarmlar ekranına geç.
    await tester.tap(find.text('Alarmlar'));
    await tester.pumpAndSettle();
    expect(find.text('Alarmlar & Pompa Koruma'), findsOneWidget);
    expect(find.text('Pompayı Durdur'), findsOneWidget);

    // Pompayı Durdur onay ekranını aç.
    await tester.tap(find.text('Pompayı Durdur'));
    await tester.pumpAndSettle();
    expect(find.text('Pompayı Durdurma Onayı'), findsOneWidget);

    // Onay kutusunu işaretle ve Pompayı Acil Durdur butonuna bas.
    await tester.tap(find.byType(Checkbox));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Pompayı Acil Durdur'));
    await tester.pumpAndSettle();

    // Pompa kapalı duruma geçmeli.
    final kuyu1 = service.currentDevices.firstWhere((d) => d.id == 'KUYU-01');
    expect(kuyu1.pumpState, PumpState.kapali);
  });
}
