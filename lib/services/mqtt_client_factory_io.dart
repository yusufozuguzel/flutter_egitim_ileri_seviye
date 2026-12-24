import 'package:mqtt_client/mqtt_client.dart';
import 'package:mqtt_client/mqtt_server_client.dart';

/// Native (Windows / Android / iOS) platformlarda standart TCP portunu
/// (örn. 1883) kullanan `MqttServerClient` üretir.
MqttClient createMqttClient({
  required String host,
  required int tcpPort,
  required int wsPort,
  required String clientId,
}) {
  final client = MqttServerClient.withPort(host, clientId, tcpPort);
  client.setProtocolV311();
  client.keepAlivePeriod = 20;
  client.connectTimeoutPeriod = 4000;
  client.logging(on: false);
  return client;
}
