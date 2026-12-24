import 'package:dio/dio.dart';

import '../models/sensor_models.dart';

/// Bilgisayarda çalışan sahte REST API sunucusu (`mock_server/server.js`)
/// ile haberleşen `Dio` tabanlı HTTP istemcisi.
class TelemetryApiClient {
  TelemetryApiClient({
    required String baseUrl,
    Dio? dio,
  }) : _dio = dio ??
            Dio(
              BaseOptions(
                baseUrl: baseUrl,
                connectTimeout: const Duration(seconds: 4),
                receiveTimeout: const Duration(seconds: 5),
                sendTimeout: const Duration(seconds: 4),
                headers: const {'Content-Type': 'application/json'},
              ),
            );

  final Dio _dio;

  /// `GET /api/wells` — Tüm kuyuların başlangıç geçmişini, eşiklerini ve son
  /// 60 saniyelik canlı penceresini çeker.
  Future<List<WellDevice>> fetchWells() async {
    final response = await _dio.get<Map<String, dynamic>>('/api/wells');
    final data = response.data;
    if (data == null || data['wells'] is! List) {
      throw const FormatException('Beklenmeyen /api/wells yanıt biçimi');
    }

    final rawList = data['wells'] as List<dynamic>;
    return rawList
        .map((item) => WellDevice.fromApiJson(item as Map<String, dynamic>))
        .toList(growable: false);
  }

  /// `POST /api/wells/:id/pompa/komut` — Pompaya `durdur` veya `baslat` komutu yollar.
  Future<PumpState> sendPumpCommand({
    required String wellId,
    required bool stop,
  }) async {
    final komut = stop ? 'durdur' : 'baslat';
    final response = await _dio.post<Map<String, dynamic>>(
      '/api/wells/$wellId/pompa/komut',
      data: {'komut': komut},
    );
    final rawStatus = response.data?['pompa_durum'] as String?;
    return PumpState.fromWire(rawStatus);
  }

  /// `POST /api/wells/:id/scenario` — Sunucudaki canlı simülasyon senaryosunu değiştirir.
  Future<void> setScenario({
    required String wellId,
    required String scenario,
  }) async {
    await _dio.post<Map<String, dynamic>>(
      '/api/wells/$wellId/scenario',
      data: {'scenario': scenario},
    );
  }

  void close() {
    _dio.close(force: false);
  }
}

/// Onur'un **KUYU-AKIL FastAPI** sunucusu (`:8000`) ile haberleşen `Dio` istemcisi.
///
/// Desteklenen uç noktalar:
/// - `GET /`
/// - `GET /devices`
/// - `GET /measurements?limit=60&device_id=...`
/// - `GET /measurements/latest?device_id=...`
class KuyuAkilFastApiClient {
  KuyuAkilFastApiClient({
    required String baseUrl,
    Dio? dio,
  }) : _dio = dio ??
            Dio(
              BaseOptions(
                baseUrl: baseUrl,
                connectTimeout: const Duration(seconds: 4),
                receiveTimeout: const Duration(seconds: 5),
                headers: const {'Accept': 'application/json'},
              ),
            );

  final Dio _dio;

  /// `GET /devices` + her cihaz için `GET /measurements?limit=60` çağrılarını
  /// birleştirerek uygulamanın ortak [WellDevice] modeline dönüştürür.
  Future<List<WellDevice>> fetchAllDevices({
    int limit = 60,
    Map<String, PumpState> existingPumpStates = const {},
  }) async {
    final devicesRes = await _dio.get<Map<String, dynamic>>('/devices');
    final rawDevices = devicesRes.data?['devices'] as List<dynamic>? ?? const [];

    if (rawDevices.isEmpty) {
      // Cihaz listesi boşsa genel ölçümleri çekmeyi dene
      final measRes = await _dio.get<Map<String, dynamic>>(
        '/measurements',
        queryParameters: {'limit': limit},
      );
      final list = measRes.data?['measurements'] as List<dynamic>? ?? const [];
      if (list.isEmpty) return const [];
      final firstDev =
          (list.first as Map<String, dynamic>)['device_id'] as String? ??
              'esp32_wokwi_01';
      return [
        _buildWellFromMeasurements(
          index: 1,
          deviceId: firstDev,
          rawMeasurements: list,
          pumpState: existingPumpStates[firstDev] ?? PumpState.acik,
        ),
      ];
    }

    final result = <WellDevice>[];
    for (var i = 0; i < rawDevices.length; i++) {
      final devMap = rawDevices[i] as Map<String, dynamic>;
      final deviceId = devMap['device_id'] as String;

      final measRes = await _dio.get<Map<String, dynamic>>(
        '/measurements',
        queryParameters: {'limit': limit, 'device_id': deviceId},
      );
      final list = measRes.data?['measurements'] as List<dynamic>? ?? const [];
      if (list.isEmpty) continue;

      result.add(
        _buildWellFromMeasurements(
          index: i + 1,
          deviceId: deviceId,
          rawMeasurements: list,
          pumpState: existingPumpStates[deviceId] ?? PumpState.acik,
        ),
      );
    }

    return result;
  }

  WellDevice _buildWellFromMeasurements({
    required int index,
    required String deviceId,
    required List<dynamic> rawMeasurements,
    required PumpState pumpState,
  }) {
    // FastAPI ölçümleri yeniden eskiye döner; grafik için kronolojik (eskiden yeniye) sıralıyoruz.
    final sorted = rawMeasurements
        .map((e) => e as Map<String, dynamic>)
        .toList(growable: false)
      ..sort((a, b) {
        final ta = DateTime.tryParse(a['timestamp'] as String? ?? '') ??
            DateTime.fromMillisecondsSinceEpoch(0);
        final tb = DateTime.tryParse(b['timestamp'] as String? ?? '') ??
            DateTime.fromMillisecondsSinceEpoch(0);
        return ta.compareTo(tb);
      });

    final waterPoints = <SensorPoint>[];
    final currentPoints = <SensorPoint>[];
    var latestDebi = 0.0;

    for (final m in sorted) {
      final ts = DateTime.tryParse(m['timestamp'] as String? ?? '')?.toLocal() ??
          DateTime.now();
      waterPoints.add(
        SensorPoint(timestamp: ts, value: (m['seviye'] as num).toDouble()),
      );
      currentPoints.add(
        SensorPoint(timestamp: ts, value: (m['akim'] as num).toDouble()),
      );
      if (m['debi'] is num) {
        latestDebi = (m['debi'] as num).toDouble();
      }
    }

    final wellCode = 'KUYU-${index.toString().padLeft(2, '0')}';

    return WellDevice(
      id: wellCode,
      deviceId: deviceId,
      name: 'KUYU-AKIL İstasyon #$index',
      location: 'FastAPI Canlı Sensör ($deviceId)',
      waterLevelData: waterPoints,
      currentData: currentPoints,
      liveWaterLevelData: waterPoints,
      liveCurrentData: currentPoints,
      // Onur'un Wokwi ESP32 ölçeği: seviye 0-100%, akım ~2-4 A
      waterWarningThreshold: 40.0,
      waterCriticalThreshold: 25.0,
      currentWarningThreshold: 4.0,
      currentCriticalThreshold: 5.0,
      latestFlowRate: latestDebi,
      pumpState: pumpState,
      waterUnit: '%',
    );
  }

  void close() {
    _dio.close(force: false);
  }
}
