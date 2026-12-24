import 'package:mqtt_client/mqtt_browser_client.dart';
import 'package:mqtt_client/mqtt_client.dart';

/// Web (Chrome/Edge) platformunda tarayıcı TCP soketi açamadığı için
/// WebSocket portunu (yerel Mosquitto: `9001`, test.mosquitto.org: `8080`)
/// kullanan `MqttBrowserClient` üretir.
MqttClient createMqttClient({
  required String host,
  required int tcpPort,
  required int wsPort,
  required String clientId,
}) {
  // MqttBrowserClient.withPort port bilgisini kendi eklediği için URL
  // sonuna tekrar `:port` yazılmamalıdır (örn. `ws://test.mosquitto.org`).
  final cleanHost = host
      .trim()
      .replaceFirst(RegExp(r'^wss?://'), '')
      .split(':')
      .first;
  final url = 'ws://$cleanHost';

  final client = MqttBrowserClient.withPort(url, clientId, wsPort);
  client.setProtocolV311();
  client.websocketProtocols = MqttClientConstants.protocolsSingleDefault;
  client.keepAlivePeriod = 20;
  client.connectTimeoutPeriod = 4000;
  client.logging(on: false);
  return client;
}
