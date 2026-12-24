import 'package:flutter/material.dart';

import '../services/live_sensor_stream.dart';

/// Veri kaynağını (`Sahte API + WS`, `KUYU-AKIL FastAPI`, `MQTT Broker` veya
/// `Yerel Demo`) ve bağlantı adreslerini tek yerden yöneten alt pencere.
Future<void> showConnectionSettingsSheet(
  BuildContext context, {
  required LiveSensorStreamService liveService,
}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (sheetContext) => _ConnectionSettingsSheet(
      liveService: liveService,
    ),
  );
}

class _ConnectionSettingsSheet extends StatefulWidget {
  const _ConnectionSettingsSheet({required this.liveService});

  final LiveSensorStreamService liveService;

  @override
  State<_ConnectionSettingsSheet> createState() =>
      _ConnectionSettingsSheetState();
}

class _ConnectionSettingsSheetState extends State<_ConnectionSettingsSheet> {
  late DataSourceMode _mode;
  late final TextEditingController _apiUrlController;
  late final TextEditingController _fastApiUrlController;
  late final TextEditingController _mqttHostController;
  late final TextEditingController _mqttTcpPortController;
  late final TextEditingController _mqttWsPortController;
  late final TextEditingController _mqttPrefixController;

  @override
  void initState() {
    super.initState();
    _mode = widget.liveService.mode;
    _apiUrlController =
        TextEditingController(text: widget.liveService.apiBaseUrl);
    _fastApiUrlController =
        TextEditingController(text: widget.liveService.fastApiBaseUrl);
    final cfg = widget.liveService.mqttConfig;
    _mqttHostController = TextEditingController(text: cfg.host);
    _mqttTcpPortController = TextEditingController(text: '${cfg.tcpPort}');
    _mqttWsPortController = TextEditingController(text: '${cfg.wsPort}');
    _mqttPrefixController = TextEditingController(text: cfg.topicPrefix);
  }

  @override
  void dispose() {
    _apiUrlController.dispose();
    _fastApiUrlController.dispose();
    _mqttHostController.dispose();
    _mqttTcpPortController.dispose();
    _mqttWsPortController.dispose();
    _mqttPrefixController.dispose();
    super.dispose();
  }

  void _applyMqttPreset({
    required String host,
    required int tcpPort,
    required int wsPort,
  }) {
    setState(() {
      _mode = DataSourceMode.mqtt;
      _mqttHostController.text = host;
      _mqttTcpPortController.text = '$tcpPort';
      _mqttWsPortController.text = '$wsPort';
    });
  }

  Future<void> _saveAndConnect() async {
    final tcpPort = int.tryParse(_mqttTcpPortController.text.trim()) ?? 1883;
    final wsPort = int.tryParse(_mqttWsPortController.text.trim()) ?? 9001;

    await widget.liveService.configureSource(
      mode: _mode,
      apiBaseUrl: _apiUrlController.text.trim(),
      fastApiBaseUrl: _fastApiUrlController.text.trim(),
      mqttConfig: MqttConnectionConfig(
        host: _mqttHostController.text.trim().isEmpty
            ? '127.0.0.1'
            : _mqttHostController.text.trim(),
        tcpPort: tcpPort,
        wsPort: wsPort,
        topicPrefix: _mqttPrefixController.text.trim(),
      ),
    );
    if (mounted) {
      Navigator.of(context).pop();
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final previewCfg = MqttConnectionConfig(
      host: _mqttHostController.text.trim(),
      tcpPort: int.tryParse(_mqttTcpPortController.text.trim()) ?? 1883,
      wsPort: int.tryParse(_mqttWsPortController.text.trim()) ?? 9001,
      topicPrefix: _mqttPrefixController.text.trim(),
    );

    return Padding(
      padding: EdgeInsets.fromLTRB(
        20,
        0,
        20,
        MediaQuery.viewInsetsOf(context).bottom + 24,
      ),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Veri Kaynağı & Bağlantı Ayarları',
              style: theme.textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.w800,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              'Sahte Node.js API/WS, Onur\'un KUYU-AKIL FastAPI (:8000), MQTT veya yerel demo arasında geçiş yapın.',
              style: theme.textTheme.bodySmall?.copyWith(
                color: colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 14),

            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: DataSourceMode.values.map((m) {
                return ChoiceChip(
                  label: Text(m.label),
                  selected: _mode == m,
                  onSelected: (_) => setState(() => _mode = m),
                );
              }).toList(growable: false),
            ),
            const SizedBox(height: 16),

            if (_mode == DataSourceMode.apiWebSocket) ...[
              TextField(
                controller: _apiUrlController,
                decoration: const InputDecoration(
                  labelText: 'Node.js Sahte API / WebSocket Adresi',
                  hintText: 'http://127.0.0.1:8085',
                  border: OutlineInputBorder(),
                  prefixIcon: Icon(Icons.dns_outlined),
                ),
              ),
              const SizedBox(height: 8),
              Text(
                'Başlatmak için: node mock_server/server.js',
                style: theme.textTheme.bodySmall?.copyWith(
                  fontFamily: 'monospace',
                  color: colorScheme.primary,
                ),
              ),
            ],

            if (_mode == DataSourceMode.kuyuAkilFastApi) ...[
              Wrap(
                spacing: 8,
                runSpacing: 6,
                children: [
                  ActionChip(
                    avatar: const Icon(Icons.public, size: 16),
                    label: const Text('Chrome Proxy → Onur (192.168.1.7)'),
                    onPressed: () {
                      setState(() {
                        _fastApiUrlController.text =
                            'http://127.0.0.1:8085/proxy/fastapi';
                      });
                    },
                  ),
                  ActionChip(
                    avatar: const Icon(Icons.wifi, size: 16),
                    label: const Text('Doğrudan (192.168.1.7:8000)'),
                    onPressed: () {
                      setState(() {
                        _fastApiUrlController.text = 'http://192.168.1.7:8000';
                      });
                    },
                  ),
                ],
              ),
              const SizedBox(height: 10),
              TextField(
                controller: _fastApiUrlController,
                decoration: const InputDecoration(
                  labelText: 'KUYU-AKIL FastAPI Adresi (GET /devices, /measurements)',
                  hintText: 'http://127.0.0.1:8085/proxy/fastapi',
                  border: OutlineInputBorder(),
                  prefixIcon: Icon(Icons.api_rounded),
                ),
              ),
              const SizedBox(height: 8),
              Text(
                'Chrome için "Chrome Proxy" seçip node mock_server/server.js çalıştırın; mobil/emülatörde doğrudan adresi kullanabilirsiniz.',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: colorScheme.onSurfaceVariant,
                ),
              ),
            ],

            if (_mode == DataSourceMode.mqtt) ...[
              Wrap(
                spacing: 8,
                runSpacing: 6,
                children: [
                  ActionChip(
                    avatar: const Icon(Icons.cloud_outlined, size: 16),
                    label: const Text('Ortak (test.mosquitto.org)'),
                    onPressed: () => _applyMqttPreset(
                      host: 'test.mosquitto.org',
                      tcpPort: 1883,
                      wsPort: 8080,
                    ),
                  ),
                  ActionChip(
                    avatar: const Icon(Icons.computer, size: 16),
                    label: const Text('Yerel (127.0.0.1)'),
                    onPressed: () => _applyMqttPreset(
                      host: '127.0.0.1',
                      tcpPort: 1883,
                      wsPort: 9001,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _mqttHostController,
                decoration: const InputDecoration(
                  labelText: 'MQTT Broker Adresi (şifresiz)',
                  border: OutlineInputBorder(),
                ),
                onChanged: (_) => setState(() {}),
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _mqttTcpPortController,
                      keyboardType: TextInputType.number,
                      decoration: const InputDecoration(
                        labelText: 'TCP Port (Windows/Android)',
                        border: OutlineInputBorder(),
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: TextField(
                      controller: _mqttWsPortController,
                      keyboardType: TextInputType.number,
                      decoration: const InputDecoration(
                        labelText: 'WS Port (Chrome Web)',
                        border: OutlineInputBorder(),
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              TextField(
                controller: _mqttPrefixController,
                decoration: const InputDecoration(
                  labelText: 'Topic Ön Eki (opsiyonel, ortak test için)',
                  hintText: 'boş bırakılırsa kuyu/1/...',
                  border: OutlineInputBorder(),
                ),
                onChanged: (_) => setState(() {}),
              ),
              const SizedBox(height: 10),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: colorScheme.surfaceContainerHighest.withValues(alpha: 0.5),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Aktif MQTT Topic Sözleşmesi (QoS 1):',
                      style: theme.textTheme.labelSmall?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      '• Telemetri : ${previewCfg.telemetryTopic}\n'
                      '• Komut     : ${previewCfg.pumpCommandTopic} (durdur / baslat)\n'
                      '• Durum     : ${previewCfg.pumpStatusTopic} (acik / kapali)',
                      style: theme.textTheme.bodySmall?.copyWith(
                        fontFamily: 'monospace',
                        fontSize: 11.5,
                      ),
                    ),
                  ],
                ),
              ),
            ],

            if (_mode == DataSourceMode.localMock)
              Text(
                'Sunucu veya MQTT broker olmadan uygulama içi 1 saniyelik simülasyon kullanılır.',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: colorScheme.onSurfaceVariant,
                ),
              ),

            const SizedBox(height: 18),
            SizedBox(
              width: double.infinity,
              child: FilledButton.icon(
                onPressed: _saveAndConnect,
                icon: const Icon(Icons.link_rounded),
                label: const Text('Kaydet ve Bağlan'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
