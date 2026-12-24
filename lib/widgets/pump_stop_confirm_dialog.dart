import 'package:flutter/material.dart';

import '../models/sensor_models.dart';
import '../services/live_sensor_stream.dart';

/// Eşik aşıldığında veya operatör müdahalesinde yanlışlıkla tek tıkla pompa
/// kapatmayı önleyen güvenlik onay ekranı (`"Pompayı Durdur"` onay taslağı).
///
/// Kullanıcı onaylayıp **"Pompayı Acil Durdur"** butonuna basarsa `true`,
/// vazgeçerse `false` döner.
Future<bool> showPumpStopConfirmDialog(
  BuildContext context, {
  required WellDevice device,
  required LiveSensorStreamService liveService,
}) async {
  final confirmed = await showDialog<bool>(
    context: context,
    barrierDismissible: false,
    builder: (dialogContext) => _PumpStopConfirmDialog(
      device: device,
      liveService: liveService,
    ),
  );
  return confirmed ?? false;
}

class _PumpStopConfirmDialog extends StatefulWidget {
  const _PumpStopConfirmDialog({
    required this.device,
    required this.liveService,
  });

  final WellDevice device;
  final LiveSensorStreamService liveService;

  @override
  State<_PumpStopConfirmDialog> createState() => _PumpStopConfirmDialogState();
}

class _PumpStopConfirmDialogState extends State<_PumpStopConfirmDialog> {
  bool _safetyAcknowledged = false;

  String get _protocolCommandNote {
    switch (widget.liveService.mode) {
      case DataSourceMode.apiWebSocket:
        return 'POST /api/wells/${widget.device.id}/pompa/komut → {"komut": "durdur"}';
      case DataSourceMode.kuyuAkilFastApi:
        return 'KUYU-AKIL FastAPI (${widget.device.deviceId}) → yerel durdurma onayı';
      case DataSourceMode.mqtt:
        return 'MQTT ${widget.liveService.mqttConfig.pumpCommandTopic} → "durdur" (QoS 1)';
      case DataSourceMode.localMock:
        return 'Yerel simülasyon → pompa_durum: "kapali"';
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final device = widget.device;

    return AlertDialog(
      icon: Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: colorScheme.errorContainer,
          shape: BoxShape.circle,
        ),
        child: Icon(
          Icons.power_settings_new_rounded,
          color: colorScheme.onErrorContainer,
          size: 28,
        ),
      ),
      title: const Text(
        'Pompayı Durdurma Onayı',
        textAlign: TextAlign.center,
      ),
      content: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 420),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Hedef kuyu bilgisi
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: colorScheme.surfaceContainerHighest.withValues(alpha: 0.55),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '${device.id} • ${device.name}',
                      style: theme.textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '${device.location} (${device.deviceId})',
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: colorScheme.onSurfaceVariant,
                      ),
                    ),
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        Expanded(
                          child: _MiniReading(
                            label: 'Su Seviyesi',
                            value:
                                '${device.latestWaterLevel.toStringAsFixed(2)} ${device.waterUnit}',
                          ),
                        ),
                        Expanded(
                          child: _MiniReading(
                            label: 'Akım',
                            value: '${device.latestCurrent.toStringAsFixed(2)} A',
                          ),
                        ),
                        Expanded(
                          child: _MiniReading(
                            label: 'Debi',
                            value: '${device.latestFlowRate.toStringAsFixed(1)} L/dk',
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 12),

              // Alarm nedeni özeti
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: colorScheme.error.withValues(alpha: 0.10),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(
                    color: colorScheme.error.withValues(alpha: 0.35),
                  ),
                ),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(
                      Icons.warning_amber_rounded,
                      size: 18,
                      color: colorScheme.error,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        device.alarmReasonSummary,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: colorScheme.error,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 10),

              // Gönderilecek komut teknik özeti
              Text(
                'İletilecek Komut:',
                style: theme.textTheme.labelSmall?.copyWith(
                  color: colorScheme.onSurfaceVariant,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 3),
              Text(
                _protocolCommandNote,
                style: theme.textTheme.bodySmall?.copyWith(
                  fontFamily: 'monospace',
                  color: colorScheme.primary,
                ),
              ),
              const SizedBox(height: 12),

              // Yanlışlıkla basmayı engelleyen güvenlik onay kutusu
              InkWell(
                borderRadius: BorderRadius.circular(10),
                onTap: () {
                  setState(() {
                    _safetyAcknowledged = !_safetyAcknowledged;
                  });
                },
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 4),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Checkbox(
                        value: _safetyAcknowledged,
                        onChanged: (v) {
                          setState(() {
                            _safetyAcknowledged = v ?? false;
                          });
                        },
                      ),
                      const SizedBox(width: 4),
                      Expanded(
                        child: Padding(
                          padding: const EdgeInsets.only(top: 10),
                          child: Text(
                            'Dalgıç pompanın uzaktan durdurulacağını ve sulama akışının kesileceğini onaylıyorum.',
                            style: theme.textTheme.bodySmall,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(false),
          child: const Text('Vazgeç'),
        ),
        FilledButton.icon(
          onPressed: _safetyAcknowledged
              ? () => Navigator.of(context).pop(true)
              : null,
          style: FilledButton.styleFrom(
            backgroundColor: colorScheme.error,
            foregroundColor: colorScheme.onError,
          ),
          icon: const Icon(Icons.stop_circle_outlined, size: 18),
          label: const Text('Pompayı Acil Durdur'),
        ),
      ],
    );
  }
}

class _MiniReading extends StatelessWidget {
  const _MiniReading({
    required this.label,
    required this.value,
  });

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: theme.textTheme.labelSmall?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
        Text(
          value,
          style: theme.textTheme.labelLarge?.copyWith(
            fontWeight: FontWeight.w800,
            fontFeatures: const [FontFeature.tabularFigures()],
          ),
        ),
      ],
    );
  }
}
