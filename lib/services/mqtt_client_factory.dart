import 'package:mqtt_client/mqtt_client.dart';

import 'mqtt_client_factory_io.dart'
    if (dart.library.js_interop) 'mqtt_client_factory_web.dart' as platform;

/// Platforma uygun `mqtt_client` örneği oluşturur:
/// - Windows / Android / iOS: TCP (`MqttServerClient`, örn. port 1883)
/// - Web (Chrome): WebSocket (`MqttBrowserClient`, örn. port 9001 veya 8080)
MqttClient createPlatformMqttClient({
  required String host,
  required int tcpPort,
  required int wsPort,
  required String clientId,
}) {
  return platform.createMqttClient(
    host: host,
    tcpPort: tcpPort,
    wsPort: wsPort,
    clientId: clientId,
  );
}
