import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:mqtt_client/mqtt_client.dart';
import 'package:web_socket_channel/web_socket_channel.dart';

import '../data/mock_sensor_data.dart';
import '../models/sensor_models.dart';
import 'mqtt_client_factory.dart';
import 'telemetry_api_client.dart';

/// Canlı simülasyon sırasında bir kuyunun davranış modunu belirler.
enum SimulationScenario {
  auto('Otomatik'),
  normal('Normal'),
  warning('Uyarı'),
  critical('Kritik');

  const SimulationScenario(this.label);

  final String label;
}

/// Uygulamanın canlı telemetri verisini hangi kaynaktan çekeceğini belirler.
enum DataSourceMode {
  apiWebSocket('Sahte API + WS'),
  kuyuAkilFastApi('KUYU-AKIL FastAPI'),
  mqtt('MQTT Broker'),
  localMock('Yerel Demo');

  const DataSourceMode(this.label);

  final String label;
}

/// Aktif veri kaynağına olan bağlantı durumu.
enum ConnectionStateStatus {
  connecting('Bağlanıyor...'),
  connected('Bağlı'),
  disconnected('Bağlantı Yok'),
  error('Hata');

  const ConnectionStateStatus(this.label);

  final String label;
}

/// MQTT bağlantı yapılandırması (Onur'un belirlediği broker & topic sözleşmesi).
class MqttConnectionConfig {
  const MqttConnectionConfig({
    this.host = '127.0.0.1',
    this.tcpPort = 1883,
    this.wsPort = 9001,
    this.topicPrefix = '',
  });

  /// Yerel Mosquitto için `127.0.0.1`, ortak uzaktan test için `test.mosquitto.org`.
  final String host;

  /// Windows / Android / iOS için standart MQTT TCP portu (`1883`).
  final int tcpPort;

  /// Chrome Web için WebSocket portu (yerel Mosquitto: `9001`, test.mosquitto.org: `8080`).
  final int wsPort;

  /// Uzaktan ortak testte çakışmayı önlemek için opsiyonel ön ek (örn. `teknofest/`).
  final String topicPrefix;

  String get _normalizedPrefix {
    final trimmed = topicPrefix.trim();
    if (trimmed.isEmpty) return '';
    return trimmed.endsWith('/') ? trimmed : '$trimmed/';
  }

  /// Telemetri dinleme topic'i: `kuyu/1/telemetri` (veya `<prefix>/kuyu/1/telemetri`).
  String get telemetryTopic => '${_normalizedPrefix}kuyu/1/telemetri';

  /// Pompa komut gönderim topic'i: `kuyu/1/pompa/komut` (`durdur` / `baslat`).
  String get pumpCommandTopic => '${_normalizedPrefix}kuyu/1/pompa/komut';

  /// Pompa gerçek durum dinleme topic'i: `kuyu/1/pompa/durum` (`acik` / `kapali`).
  String get pumpStatusTopic => '${_normalizedPrefix}kuyu/1/pompa/durum';
}

/// Uygulamanın tüm telemetri akışını (`Dio` REST API + `WebSocket`,
/// `mqtt_client` veya yerel simülasyon), pompa kontrol komutlarını ve
/// otomatik alarm günlüğünü yöneten merkezi servis.
class LiveSensorStreamService {
  LiveSensorStreamService({
    List<WellDevice>? initialDevices,
    DataSourceMode initialMode = DataSourceMode.apiWebSocket,
    String apiBaseUrl = 'http://127.0.0.1:8085',
    String fastApiBaseUrl = 'http://127.0.0.1:8085/proxy/fastapi',
    MqttConnectionConfig mqttConfig = const MqttConnectionConfig(),
    this.tickInterval = const Duration(seconds: 1),
    this.windowDuration = const Duration(seconds: 60),
    bool autoStart = true,
  })  : _mode = initialMode,
        _apiBaseUrl = apiBaseUrl,
        _fastApiBaseUrl = fastApiBaseUrl,
        _mqttConfig = mqttConfig,
        _devices = List<WellDevice>.of(
          initialDevices ?? MockSensorData.getDevices(),
        ) {
    for (final device in _devices) {
      _scenarios[device.id] = SimulationScenario.auto;
      _lastRecordedStatus[device.id] = device.overallStatus;
      if (device.overallStatus != WellStatus.normal) {
        _addAlarmEvent(
          AlarmEvent(
            id: 'init-${device.id}',
            wellId: device.id,
            wellName: device.name,
            title: '${device.id} — ${device.overallStatus.label} Durum',
            description: device.alarmReasonSummary,
            severity: device.overallStatus,
            timestamp: device.lastUpdated ?? DateTime.now(),
          ),
        );
      }
    }

    if (autoStart) {
      start();
    }
  }

  final Duration tickInterval;
  final Duration windowDuration;

  final _controller = StreamController<List<WellDevice>>.broadcast();
  final _random = math.Random(42);
  final Map<String, SimulationScenario> _scenarios = {};
  final Map<String, WellStatus> _lastRecordedStatus = {};
  final List<AlarmEvent> _alarmHistory = [];

  List<WellDevice> _devices;
  DataSourceMode _mode;
  String _apiBaseUrl;
  String _fastApiBaseUrl;
  MqttConnectionConfig _mqttConfig;
  ConnectionStateStatus _connectionStatus = ConnectionStateStatus.disconnected;
  String _connectionMessage = 'Bağlantı bekleniyor';

  bool _isRunning = false;
  int _tickCount = 0;
  int _eventSequence = 0;

  // Yerel simülasyon zamanlayıcısı
  Timer? _localTimer;

  // API + WebSocket bağlantısı
  TelemetryApiClient? _apiClient;
  WebSocketChannel? _wsChannel;
  StreamSubscription<dynamic>? _wsSubscription;
  Timer? _reconnectTimer;

  // Onur'un KUYU-AKIL FastAPI (:8000) 2 sn polling bağlantısı
  KuyuAkilFastApiClient? _fastApiClient;
  Timer? _fastApiPollTimer;

  // MQTT bağlantısı
  MqttClient? _mqttClient;
  StreamSubscription<List<MqttReceivedMessage<MqttMessage>>>? _mqttSubscription;

  Stream<List<WellDevice>> get stream => _controller.stream;
  List<WellDevice> get currentDevices => List<WellDevice>.unmodifiable(_devices);
  List<AlarmEvent> get alarmHistory => List<AlarmEvent>.unmodifiable(_alarmHistory);

  /// Eşik ihlali yaşayan (Uyarı veya Kritik) aktif kuyular.
  List<WellDevice> get activeAlarmWells => _devices
      .where((d) => d.overallStatus != WellStatus.normal)
      .toList(growable: false);

  int get activeAlarmCount => activeAlarmWells.length;

  DataSourceMode get mode => _mode;
  String get apiBaseUrl => _apiBaseUrl;
  String get fastApiBaseUrl => _fastApiBaseUrl;
  MqttConnectionConfig get mqttConfig => _mqttConfig;
  ConnectionStateStatus get connectionStatus => _connectionStatus;
  String get connectionMessage => _connectionMessage;
  bool get isRunning => _isRunning;

  SimulationScenario scenarioFor(String deviceId) =>
      _scenarios[deviceId] ?? SimulationScenario.auto;

  /// Veri kaynağını değiştirir (`API + WebSocket`, `MQTT Broker` veya `Yerel Demo`).
  Future<void> configureSource({
    required DataSourceMode mode,
    String? apiBaseUrl,
    String? fastApiBaseUrl,
    MqttConnectionConfig? mqttConfig,
  }) async {
    _teardownActiveTransport();
    _mode = mode;
    if (apiBaseUrl != null && apiBaseUrl.trim().isNotEmpty) {
      _apiBaseUrl = apiBaseUrl.trim().replaceAll(RegExp(r'/$'), '');
    }
    if (fastApiBaseUrl != null && fastApiBaseUrl.trim().isNotEmpty) {
      _fastApiBaseUrl = fastApiBaseUrl.trim().replaceAll(RegExp(r'/$'), '');
    }
    if (mqttConfig != null) {
      _mqttConfig = mqttConfig;
    }
    _isRunning = true;
    _startActiveTransport();
  }

  /// Akışı / bağlantıyı başlatır.
  void start() {
    if (_isRunning || _controller.isClosed) return;
    _isRunning = true;
    _startActiveTransport();
  }

  /// Akışı / bağlantıyı duraklatır.
  void pause() {
    _isRunning = false;
    _teardownActiveTransport();
    _connectionStatus = ConnectionStateStatus.disconnected;
    _connectionMessage = 'Akış kullanıcı tarafından duraklatıldı';
    _emit();
  }

  void toggleRunning() {
    if (_isRunning) {
      pause();
    } else {
      start();
    }
  }

  void _startActiveTransport() {
    switch (_mode) {
      case DataSourceMode.apiWebSocket:
        unawaited(_connectApiAndWebSocket());
      case DataSourceMode.kuyuAkilFastApi:
        unawaited(_connectKuyuAkilFastApi());
      case DataSourceMode.mqtt:
        unawaited(_connectMqtt());
      case DataSourceMode.localMock:
        _connectionStatus = ConnectionStateStatus.connected;
        _connectionMessage = 'Yerel simülasyon (1 sn)';
        _localTimer = Timer.periodic(tickInterval, (_) => tickNow());
        _emit();
    }
  }

  void _teardownActiveTransport() {
    _localTimer?.cancel();
    _localTimer = null;

    _reconnectTimer?.cancel();
    _reconnectTimer = null;

    _wsSubscription?.cancel();
    _wsSubscription = null;
    _wsChannel?.sink.close();
    _wsChannel = null;
    _apiClient?.close();
    _apiClient = null;

    _fastApiPollTimer?.cancel();
    _fastApiPollTimer = null;
    _fastApiClient?.close();
    _fastApiClient = null;

    _mqttSubscription?.cancel();
    _mqttSubscription = null;
    _mqttClient?.disconnect();
    _mqttClient = null;
  }

  // -------------------------------------------------------------------------
  // 1B) Onur'un KUYU-AKIL FastAPI (:8000) Bağlantısı (Dio + 2 sn Polling)
  // -------------------------------------------------------------------------
  Future<void> _connectKuyuAkilFastApi() async {
    if (!_isRunning ||
        _mode != DataSourceMode.kuyuAkilFastApi ||
        _controller.isClosed) {
      return;
    }

    _connectionStatus = ConnectionStateStatus.connecting;
    _connectionMessage = 'KUYU-AKIL FastAPI bağlanılıyor ($_fastApiBaseUrl)...';
    _emit();

    _fastApiClient?.close();
    _fastApiClient = KuyuAkilFastApiClient(baseUrl: _fastApiBaseUrl);

    await _pollKuyuAkilFastApi();

    _fastApiPollTimer?.cancel();
    _fastApiPollTimer = Timer.periodic(const Duration(seconds: 2), (_) {
      if (_isRunning && _mode == DataSourceMode.kuyuAkilFastApi) {
        unawaited(_pollKuyuAkilFastApi());
      }
    });
  }

  Future<void> _pollKuyuAkilFastApi() async {
    final client = _fastApiClient;
    if (client == null ||
        !_isRunning ||
        _mode != DataSourceMode.kuyuAkilFastApi ||
        _controller.isClosed) {
      return;
    }

    try {
      final pumpMap = {
        for (final d in _devices) d.deviceId: d.pumpState,
      };
      final fetched = await client.fetchAllDevices(
        limit: 60,
        existingPumpStates: pumpMap,
      );
      if (!_isRunning || _mode != DataSourceMode.kuyuAkilFastApi) return;

      if (fetched.isNotEmpty) {
        _devices = fetched;
        for (final d in _devices) {
          _checkAndRecordStatusChange(d);
        }
      }
      _connectionStatus = ConnectionStateStatus.connected;
      _connectionMessage =
          'FastAPI Bağlı ($_fastApiBaseUrl • ${fetched.length} cihaz, 2 sn yenileme)';
      _emit();
    } catch (_) {
      _connectionStatus = ConnectionStateStatus.error;
      _connectionMessage =
          'FastAPI erişilemedi ($_fastApiBaseUrl). Chrome CORS kısıtlıysa "flutter run -d windows" ile açın.';
      _emit();
    }
  }

  // -------------------------------------------------------------------------
  // 1) REST API (Dio) + WebSocket Bağlantısı
  // -------------------------------------------------------------------------
  Uri _buildWebSocketUri() {
    final httpUri = Uri.parse(_apiBaseUrl);
    final wsScheme = httpUri.scheme == 'https' ? 'wss' : 'ws';
    return Uri(
      scheme: wsScheme,
      host: httpUri.host,
      port: httpUri.hasPort ? httpUri.port : (wsScheme == 'wss' ? 443 : 80),
      path: '/ws',
    );
  }

  Future<void> _connectApiAndWebSocket() async {
    if (!_isRunning || _mode != DataSourceMode.apiWebSocket || _controller.isClosed) {
      return;
    }

    _connectionStatus = ConnectionStateStatus.connecting;
    _connectionMessage = 'API sunucusuna bağlanılıyor ($_apiBaseUrl)...';
    _emit();

    _apiClient?.close();
    final api = TelemetryApiClient(baseUrl: _apiBaseUrl);
    _apiClient = api;

    try {
      // 1. Adım: Dio ile ilk kuyu listesi ve 60 sn / 18 saat geçmişini çek
      final fetched = await api.fetchWells();
      if (!_isRunning || _mode != DataSourceMode.apiWebSocket) return;

      _devices = fetched;
      for (final d in _devices) {
        _checkAndRecordStatusChange(d);
      }

      // 2. Adım: Canlı 1 sn akış için WebSocket kanalını aç
      final wsUri = _buildWebSocketUri();
      final channel = WebSocketChannel.connect(wsUri);
      _wsChannel = channel;

      _connectionStatus = ConnectionStateStatus.connected;
      _connectionMessage = 'API + WS Bağlı (${wsUri.host}:${wsUri.port})';
      _emit();

      _wsSubscription = channel.stream.listen(
        (dynamic message) {
          if (message is String) {
            _handleWebSocketMessage(message);
          }
        },
        onError: (_) => _scheduleApiReconnect('WebSocket bağlantısı kesildi'),
        onDone: () => _scheduleApiReconnect('Sunucu bağlantısı kapandı'),
      );
    } catch (_) {
      _scheduleApiReconnect(
        'Sunucuya ulaşılamadı ($_apiBaseUrl). "node mock_server/server.js" çalışıyor mu?',
      );
    }
  }

  void _scheduleApiReconnect(String reason) {
    if (!_isRunning || _mode != DataSourceMode.apiWebSocket || _controller.isClosed) {
      return;
    }
    _wsSubscription?.cancel();
    _wsSubscription = null;
    _wsChannel?.sink.close();
    _wsChannel = null;

    _connectionStatus = ConnectionStateStatus.error;
    _connectionMessage = reason;
    _emit();

    _reconnectTimer?.cancel();
    _reconnectTimer = Timer(const Duration(seconds: 3), () {
      if (_isRunning && _mode == DataSourceMode.apiWebSocket) {
        unawaited(_connectApiAndWebSocket());
      }
    });
  }

  void _handleWebSocketMessage(String rawJson) {
    try {
      final decoded = jsonDecode(rawJson) as Map<String, dynamic>;
      final type = decoded['type'] as String?;

      if (type == 'telemetry' && decoded['wells'] is List) {
        final list = decoded['wells'] as List<dynamic>;
        for (final item in list) {
          _applyTelemetryItem(item as Map<String, dynamic>);
        }
        _emit();
      } else if (type == 'pump_status') {
        _applyTelemetryItem(decoded);
        _emit();
      }
    } catch (_) {
      // Hatalı JSON çerçevesini sessizce yoksay
    }
  }

  void _applyTelemetryItem(Map<String, dynamic> item) {
    final wellId = item['well_id'] as String?;
    final deviceId = item['device_id'] as String?;
    final index = _devices.indexWhere(
      (d) =>
          (wellId != null && d.id == wellId) ||
          (deviceId != null && d.deviceId == deviceId),
    );
    if (index == -1) return;

    final existing = _devices[index];
    final tsRaw = item['timestamp'] as String?;
    final timestamp = tsRaw != null
        ? DateTime.tryParse(tsRaw)?.toLocal() ?? DateTime.now()
        : DateTime.now();
    final cutoff = timestamp.subtract(windowDuration);

    final seviye = (item['seviye'] as num?)?.toDouble() ?? existing.latestWaterLevel;
    final akim = (item['akim'] as num?)?.toDouble() ?? existing.latestCurrent;
    final debi = (item['debi'] as num?)?.toDouble() ?? existing.latestFlowRate;
    final pumpState = item['pompa_durum'] is String
        ? PumpState.fromWire(item['pompa_durum'] as String)
        : existing.pumpState;

    if (item['scenario'] is String) {
      final rawScenario = item['scenario'] as String;
      for (final s in SimulationScenario.values) {
        if (s.name == rawScenario) {
          _scenarios[existing.id] = s;
        }
      }
    }

    final updatedWater = [
      ...existing.liveWaterLevelData.where((p) => !p.timestamp.isBefore(cutoff)),
      SensorPoint(timestamp: timestamp, value: seviye),
    ];
    final updatedCurrent = [
      ...existing.liveCurrentData.where((p) => !p.timestamp.isBefore(cutoff)),
      SensorPoint(timestamp: timestamp, value: akim),
    ];

    final updated = existing.copyWith(
      deviceId: deviceId ?? existing.deviceId,
      liveWaterLevelData: updatedWater,
      liveCurrentData: updatedCurrent,
      latestFlowRate: debi,
      pumpState: pumpState,
    );

    _devices = List<WellDevice>.of(_devices)..[index] = updated;
    _checkAndRecordStatusChange(updated);
  }

  // -------------------------------------------------------------------------
  // 2) MQTT Broker Bağlantısı (Onur'un Sözleşmesi — Ek Çalışma)
  // -------------------------------------------------------------------------
  Future<void> _connectMqtt() async {
    if (!_isRunning || _mode != DataSourceMode.mqtt || _controller.isClosed) {
      return;
    }

    _connectionStatus = ConnectionStateStatus.connecting;
    _connectionMessage =
        'MQTT broker bağlanılıyor (${_mqttConfig.host} • ${_mqttConfig.telemetryTopic})...';
    _emit();

    final clientId = 'flutter_kuyu_${DateTime.now().millisecondsSinceEpoch % 100000}';
    final client = createPlatformMqttClient(
      host: _mqttConfig.host,
      tcpPort: _mqttConfig.tcpPort,
      wsPort: _mqttConfig.wsPort,
      clientId: clientId,
    );
    _mqttClient = client;

    client.onDisconnected = () {
      if (_isRunning && _mode == DataSourceMode.mqtt) {
        _connectionStatus = ConnectionStateStatus.disconnected;
        _connectionMessage = 'MQTT bağlantısı kesildi (${_mqttConfig.host})';
        _emit();
      }
    };

    try {
      await client.connect();
      if (client.connectionStatus?.state != MqttConnectionState.connected) {
        throw Exception('MQTT bağlantı reddedildi: ${client.connectionStatus}');
      }

      // Onur'un topic sözleşmesi: telemetri + pompa/durum (QoS 1)
      client.subscribe(_mqttConfig.telemetryTopic, MqttQos.atLeastOnce);
      client.subscribe(_mqttConfig.pumpStatusTopic, MqttQos.atLeastOnce);

      _connectionStatus = ConnectionStateStatus.connected;
      _connectionMessage =
          'MQTT Bağlı: ${_mqttConfig.host} (${_mqttConfig.telemetryTopic})';
      _emit();

      _mqttSubscription = client.updates?.listen((messages) {
        for (final msg in messages) {
          final publish = msg.payload as MqttPublishMessage;
          final payload =
              MqttPublishPayload.bytesToStringAsString(publish.payload.message);

          if (msg.topic == _mqttConfig.telemetryTopic) {
            applyMqttTelemetryPayload(payload);
          } else if (msg.topic == _mqttConfig.pumpStatusTopic) {
            applyMqttPumpStatusPayload(payload);
          }
        }
      });
    } catch (e) {
      _connectionStatus = ConnectionStateStatus.error;
      _connectionMessage =
          'MQTT bağlanılamadı (${_mqttConfig.host}). Broker açık mı?';
      _emit();
    }
  }

  /// Onur'un `kuyu/1/telemetri` JSON formatını işler:
  /// `{"timestamp": "...", "device_id": "esp32_kuyu_01", "akim": 3.45, "debi": 14.2, "seviye": 78}`
  void applyMqttTelemetryPayload(String rawJson) {
    try {
      final map = jsonDecode(rawJson) as Map<String, dynamic>;
      // KUYU-01'e (kuyu/1) eşle
      final normalized = <String, dynamic>{
        'well_id': 'KUYU-01',
        'device_id': map['device_id'] ?? 'esp32_kuyu_01',
        'timestamp': map['timestamp'],
        'seviye': map['seviye'],
        'akim': map['akim'],
        'debi': map['debi'],
      };
      _applyTelemetryItem(normalized);
      _emit();
    } catch (_) {
      // Geçersiz JSON mesajını yoksay
    }
  }

  /// Onur'un `kuyu/1/pompa/durum` düz metin payload'ını işler (`acik` / `kapali`).
  void applyMqttPumpStatusPayload(String rawStatus) {
    final newState = PumpState.fromWire(rawStatus);
    final index = _devices.indexWhere((d) => d.id == 'KUYU-01');
    if (index == -1) return;

    final existing = _devices[index];
    final updated = existing.copyWith(pumpState: newState);
    _devices = List<WellDevice>.of(_devices)..[index] = updated;
    _emit();
  }

  // -------------------------------------------------------------------------
  // 3) Pompa Durdurma / Başlatma ve Senaryo Komutları (Tüm Modlar)
  // -------------------------------------------------------------------------
  /// Seçili kuyunun pompasını durdurur (`stop: true` -> `"durdur"`) veya
  /// yeniden başlatır (`stop: false` -> `"baslat"`).
  ///
  /// Başarılıysa `null`, hata varsa kullanıcıya gösterilecek hata metnini döner.
  Future<String?> sendPumpCommand(
    String wellId, {
    required bool stop,
  }) async {
    final targetState = stop ? PumpState.kapali : PumpState.acik;
    final commandText = stop ? 'durdur' : 'baslat';
    final index = _devices.indexWhere((d) => d.id == wellId);
    if (index == -1) return 'Kuyu bulunamadı: $wellId';
    final well = _devices[index];

    try {
      if (_mode == DataSourceMode.apiWebSocket && _apiClient != null) {
        final serverState = await _apiClient!.sendPumpCommand(
          wellId: wellId,
          stop: stop,
        );
        _updatePumpLocally(wellId, serverState);
      } else if (_mode == DataSourceMode.mqtt) {
        final client = _mqttClient;
        if (client == null ||
            client.connectionStatus?.state != MqttConnectionState.connected) {
          return 'MQTT broker bağlı değil. Önce bağlantıyı kontrol edin.';
        }
        // Onur'un sözleşmesi: kuyu/1/pompa/komut -> "durdur" | "baslat" (QoS 1, retain: false)
        final builder = MqttClientPayloadBuilder()..addString(commandText);
        client.publishMessage(
          _mqttConfig.pumpCommandTopic,
          MqttQos.atLeastOnce,
          builder.payload!,
          retain: false,
        );
        _updatePumpLocally(wellId, targetState);
      } else {
        _updatePumpLocally(wellId, targetState);
      }

      _addAlarmEvent(
        AlarmEvent(
          id: 'cmd-${++_eventSequence}',
          wellId: well.id,
          wellName: well.name,
          title: stop
              ? '${well.id} — Pompa Durdurma Komutu Gönderildi'
              : '${well.id} — Pompa Yeniden Başlatıldı',
          description: stop
              ? 'Operatör onayıyla "$commandText" komutu iletildi (${_mode.label}).'
              : 'Operatör tarafından "$commandText" komutu iletildi (${_mode.label}).',
          severity: WellStatus.normal,
          timestamp: DateTime.now(),
          isActionLog: true,
        ),
      );
      _emit();
      return null;
    } catch (e) {
      return 'Komut gönderilemedi: $e';
    }
  }

  void _updatePumpLocally(String wellId, PumpState state) {
    final index = _devices.indexWhere((d) => d.id == wellId);
    if (index == -1) return;
    final existing = _devices[index];

    final now = DateTime.now();
    final cutoff = now.subtract(windowDuration);
    final updatedCurrent = state == PumpState.kapali
        ? [
            ...existing.liveCurrentData
                .where((p) => !p.timestamp.isBefore(cutoff)),
            SensorPoint(timestamp: now, value: 0.0),
          ]
        : existing.liveCurrentData;

    final updated = existing.copyWith(
      pumpState: state,
      liveCurrentData: updatedCurrent,
      latestFlowRate: state == PumpState.kapali ? 0.0 : existing.latestFlowRate,
    );
    _devices = List<WellDevice>.of(_devices)..[index] = updated;
    _checkAndRecordStatusChange(updated);
  }

  /// Canlı simülasyon senaryosunu değiştirir (API modunda sunucuya da yollar).
  void setScenario(String deviceId, SimulationScenario scenario) {
    _scenarios[deviceId] = scenario;
    if (_mode == DataSourceMode.apiWebSocket && _apiClient != null) {
      unawaited(
        _apiClient!
            .setScenario(wellId: deviceId, scenario: scenario.name)
            .catchError((_) {}),
      );
    }
    _emit();
  }

  // -------------------------------------------------------------------------
  // 4) Yerel Demo Modu ve Testler İçin Deterministik Adım (tickNow)
  // -------------------------------------------------------------------------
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
        .map((device) => _advanceLocalDevice(device, now: now, cutoff: cutoff))
        .toList(growable: false);

    for (final d in _devices) {
      _checkAndRecordStatusChange(d);
    }
    _emit();
  }

  WellDevice _advanceLocalDevice(
    WellDevice device, {
    required DateTime now,
    required DateTime cutoff,
  }) {
    final prevWater = device.latestWaterLevel;
    final prevCurrent = device.latestCurrent;
    final waterBand = device.waterWarningThreshold - device.waterCriticalThreshold;

    double nextWater;
    double nextCurrent;
    double nextDebi;

    if (!device.isPumpRunning) {
      final recoveryTarget = device.waterWarningThreshold + waterBand * 1.4;
      nextWater = _roundToTwoDecimals(
        prevWater + (recoveryTarget - prevWater) * 0.14,
      );
      nextCurrent = 0.0;
      nextDebi = 0.0;
    } else {
      final scenario = scenarioFor(device.id);
      final (targetWater, targetCurrent, targetDebi) =
          _localTargetsFor(device, scenario);

      final waterNoise = (_random.nextDouble() - 0.5) * 0.14;
      final currentNoise = (_random.nextDouble() - 0.5) * 0.18;

      nextWater = _roundToTwoDecimals(
        math.max(0.5, prevWater + (targetWater - prevWater) * 0.30 + waterNoise),
      );
      nextCurrent = _roundToTwoDecimals(
        math.max(1.0, prevCurrent + (targetCurrent - prevCurrent) * 0.30 + currentNoise),
      );
      nextDebi = _roundToOneDecimal(
        math.max(0.0, device.latestFlowRate + (targetDebi - device.latestFlowRate) * 0.30),
      );
    }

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
      latestFlowRate: nextDebi,
    );
  }

  (double, double, double) _localTargetsFor(
    WellDevice device,
    SimulationScenario scenario,
  ) {
    final waterBand = device.waterWarningThreshold - device.waterCriticalThreshold;
    final currentBand =
        device.currentCriticalThreshold - device.currentWarningThreshold;

    switch (scenario) {
      case SimulationScenario.normal:
        return (
          device.waterWarningThreshold + waterBand * 1.15,
          device.currentWarningThreshold - currentBand * 1.2,
          17.8,
        );
      case SimulationScenario.warning:
        return (
          device.waterCriticalThreshold + waterBand * 0.45,
          device.currentWarningThreshold + currentBand * 0.50,
          13.4,
        );
      case SimulationScenario.critical:
        return (
          device.waterCriticalThreshold - waterBand * 0.85,
          device.currentCriticalThreshold + currentBand * 0.95,
          8.6,
        );
      case SimulationScenario.auto:
        if (device.id == 'KUYU-01') {
          final wave = math.sin(_tickCount * 2 * math.pi / 28);
          final waterCenter =
              (device.waterWarningThreshold + device.waterCriticalThreshold) / 2;
          final currentCenter =
              (device.currentWarningThreshold + device.currentCriticalThreshold) /
                  2;
          return (
            waterCenter - wave * (waterBand * 1.45),
            currentCenter + wave * (currentBand * 1.45),
            13.5 - wave * 4.0,
          );
        }
        final gentleWave = math.sin(_tickCount * 2 * math.pi / 20);
        return (
          device.waterWarningThreshold + 3.4 + gentleWave * 0.45,
          device.currentWarningThreshold - 2.2 - gentleWave * 0.35,
          18.2 + gentleWave * 0.5,
        );
    }
  }

  void _checkAndRecordStatusChange(WellDevice device) {
    final previous = _lastRecordedStatus[device.id];
    final current = device.overallStatus;
    if (previous == current) return;

    _lastRecordedStatus[device.id] = current;
    final ts = device.lastUpdated ?? DateTime.now();

    if (current == WellStatus.critical || current == WellStatus.warning) {
      _addAlarmEvent(
        AlarmEvent(
          id: 'alarm-${++_eventSequence}',
          wellId: device.id,
          wellName: device.name,
          title: '${device.id} — ${current.label} Alarmı Tetiklendi',
          description: device.alarmReasonSummary,
          severity: current,
          timestamp: ts,
        ),
      );
    } else if (previous != null && previous != WellStatus.normal) {
      _addAlarmEvent(
        AlarmEvent(
          id: 'ok-${++_eventSequence}',
          wellId: device.id,
          wellName: device.name,
          title: '${device.id} — Değerler Normale Döndü',
          description:
              'Su seviyesi: ${device.latestWaterLevel.toStringAsFixed(2)} m, '
              'Akım: ${device.latestCurrent.toStringAsFixed(2)} A',
          severity: WellStatus.normal,
          timestamp: ts,
        ),
      );
    }
  }

  void _addAlarmEvent(AlarmEvent event) {
    _alarmHistory.insert(0, event);
    if (_alarmHistory.length > 50) {
      _alarmHistory.removeRange(50, _alarmHistory.length);
    }
  }

  void _emit() {
    if (!_controller.isClosed) {
      _controller.add(currentDevices);
    }
  }

  void dispose() {
    _isRunning = false;
    _teardownActiveTransport();
    if (!_controller.isClosed) {
      _controller.close();
    }
  }

  static double _roundToOneDecimal(double value) =>
      (value * 10).roundToDouble() / 10;

  static double _roundToTwoDecimals(double value) =>
      (value * 100).roundToDouble() / 100;
}
