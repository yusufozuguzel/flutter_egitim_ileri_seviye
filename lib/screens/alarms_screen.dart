import 'package:flutter/material.dart';

import '../models/sensor_models.dart';
import '../services/live_sensor_stream.dart';
import '../widgets/pump_stop_confirm_dialog.dart';
import '../widgets/status_indicator_bar.dart';
import '../widgets/time_series_chart.dart';
import 'device_detail_screen.dart';

/// Eşik aşımlarını, aktif uyarı kartlarını, "Pompayı Durdur / Başlat"
/// aksiyonlarını ve kronolojik olay günlüğünü gösteren Alarm Ekranı.
class AlarmsScreen extends StatelessWidget {
  const AlarmsScreen({
    super.key,
    required this.liveService,
  });

  final LiveSensorStreamService liveService;

  Future<void> _handlePumpStop(
    BuildContext context,
    WellDevice device,
  ) async {
    final confirmed = await showPumpStopConfirmDialog(
      context,
      device: device,
      liveService: liveService,
    );
    if (!confirmed || !context.mounted) return;

    final error = await liveService.sendPumpCommand(device.id, stop: true);
    if (!context.mounted) return;

    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          error ?? '${device.id} pompası için DURDUR komutu gönderildi.',
        ),
        backgroundColor: error != null
            ? Theme.of(context).colorScheme.error
            : const Color(0xFF16A34A),
      ),
    );
  }

  Future<void> _handlePumpStart(
    BuildContext context,
    WellDevice device,
  ) async {
    final error = await liveService.sendPumpCommand(device.id, stop: false);
    if (!context.mounted) return;

    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          error ?? '${device.id} pompası için BAŞLAT komutu gönderildi.',
        ),
        backgroundColor: error != null
            ? Theme.of(context).colorScheme.error
            : Theme.of(context).colorScheme.primary,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    return StreamBuilder<List<WellDevice>>(
      stream: liveService.stream,
      initialData: liveService.currentDevices,
      builder: (context, snapshot) {
        final devices = snapshot.data ?? liveService.currentDevices;
        final activeAlertDevices = devices
            .where((d) => d.overallStatus != WellStatus.normal)
            .toList(growable: false);
        final stoppedDevices = devices
            .where((d) => !d.isPumpRunning)
            .toList(growable: false);
        final history = liveService.alarmHistory;

        return Scaffold(
          appBar: AppBar(
            title: const Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Alarmlar & Pompa Koruma'),
                Text(
                  'Anlık eşik ihlalleri ve uzaktan müdahale',
                  style: TextStyle(fontSize: 12, fontWeight: FontWeight.w400),
                ),
              ],
            ),
          ),
          body: ListView(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 28),
            children: [
              // 1. Bölüm: Aktif Alarmlar
              _SectionTitle(
                title: 'Aktif Alarmlar (${activeAlertDevices.length})',
                icon: Icons.notifications_active_outlined,
                color: activeAlertDevices.isNotEmpty
                    ? colorScheme.error
                    : colorScheme.primary,
              ),
              const SizedBox(height: 10),

              if (activeAlertDevices.isEmpty)
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Row(
                      children: [
                        Icon(
                          Icons.verified_user_outlined,
                          color: WellStatusStyle.colorFor(
                            WellStatus.normal,
                            colorScheme,
                            theme.brightness,
                          ),
                          size: 28,
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'Aktif Alarm Bulunmuyor',
                                style: theme.textTheme.titleSmall?.copyWith(
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                'Tüm kuyular güvenli çalışma sınırları içinde izleniyor.',
                                style: theme.textTheme.bodySmall?.copyWith(
                                  color: colorScheme.onSurfaceVariant,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                )
              else
                ...activeAlertDevices.map(
                  (device) => Padding(
                    padding: const EdgeInsets.only(bottom: 12),
                    child: _ActiveAlarmCard(
                      device: device,
                      onStopPump: () => _handlePumpStop(context, device),
                      onStartPump: () => _handlePumpStart(context, device),
                      onOpenDetail: () {
                        Navigator.of(context).push(
                          MaterialPageRoute<void>(
                            builder: (_) => DeviceDetailScreen(
                              deviceId: device.id,
                              liveService: liveService,
                            ),
                          ),
                        );
                      },
                    ),
                  ),
                ),

              // 2. Bölüm: Durdurulmuş Pompalar (güvenlik sonrası yeniden başlatma)
              if (stoppedDevices.isNotEmpty) ...[
                const SizedBox(height: 14),
                _SectionTitle(
                  title: 'Durdurulmuş Pompalar (${stoppedDevices.length})',
                  icon: Icons.power_off_outlined,
                  color: colorScheme.primary,
                ),
                const SizedBox(height: 10),
                ...stoppedDevices.map(
                  (device) => Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: Card(
                      child: ListTile(
                        leading: CircleAvatar(
                          backgroundColor: colorScheme.secondaryContainer,
                          child: Icon(
                            Icons.power_settings_new_rounded,
                            color: colorScheme.onSecondaryContainer,
                          ),
                        ),
                        title: Text(
                          '${device.id} — ${device.name}',
                          style: const TextStyle(fontWeight: FontWeight.w700),
                        ),
                        subtitle: Text(
                          'Pompa KAPALI • Su: ${device.latestWaterLevel.toStringAsFixed(2)} ${device.waterUnit} • Akım: ${device.latestCurrent.toStringAsFixed(2)} A',
                        ),
                        trailing: FilledButton.tonalIcon(
                          onPressed: () => _handlePumpStart(context, device),
                          icon: const Icon(Icons.play_arrow_rounded, size: 18),
                          label: const Text('Başlat'),
                        ),
                      ),
                    ),
                  ),
                ),
              ],

              // 3. Bölüm: Olay & Alarm Geçmişi
              const SizedBox(height: 16),
              _SectionTitle(
                title: 'Alarm ve Komut Geçmişi (${history.length})',
                icon: Icons.history_rounded,
                color: colorScheme.onSurfaceVariant,
              ),
              const SizedBox(height: 10),

              if (history.isEmpty)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 16),
                  child: Text(
                    'Henüz kaydedilmiş alarm veya pompa komutu bulunmuyor.',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: colorScheme.onSurfaceVariant,
                    ),
                  ),
                )
              else
                Card(
                  child: ListView.separated(
                    shrinkWrap: true,
                    physics: const NeverScrollableScrollPhysics(),
                    itemCount: history.length,
                    separatorBuilder: (_, _) => Divider(
                      height: 1,
                      color: colorScheme.outlineVariant.withValues(alpha: 0.45),
                    ),
                    itemBuilder: (context, index) {
                      final event = history[index];
                      final color = event.isActionLog
                          ? colorScheme.primary
                          : WellStatusStyle.colorFor(
                              event.severity,
                              colorScheme,
                              theme.brightness,
                            );
                      final timeText =
                          TimeSeriesChart.formatEpochToHourMinuteSecond(
                        event.timestamp.millisecondsSinceEpoch.toDouble(),
                      );

                      return ListTile(
                        leading: Container(
                          padding: const EdgeInsets.all(8),
                          decoration: BoxDecoration(
                            color: color.withValues(alpha: 0.12),
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: Icon(
                            event.isActionLog
                                ? Icons.power_settings_new_rounded
                                : WellStatusStyle.iconFor(event.severity),
                            color: color,
                            size: 20,
                          ),
                        ),
                        title: Text(
                          event.title,
                          style: theme.textTheme.bodyMedium?.copyWith(
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        subtitle: Text(
                          event.description,
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: colorScheme.onSurfaceVariant,
                          ),
                        ),
                        trailing: Text(
                          timeText,
                          style: theme.textTheme.labelSmall?.copyWith(
                            color: colorScheme.onSurfaceVariant,
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                        ),
                      );
                    },
                  ),
                ),
            ],
          ),
        );
      },
    );
  }
}

class _SectionTitle extends StatelessWidget {
  const _SectionTitle({
    required this.title,
    required this.icon,
    required this.color,
  });

  final String title;
  final IconData icon;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Row(
      children: [
        Icon(icon, size: 18, color: color),
        const SizedBox(width: 8),
        Text(
          title,
          style: theme.textTheme.titleSmall?.copyWith(
            fontWeight: FontWeight.w800,
            color: color,
          ),
        ),
      ],
    );
  }
}

class _ActiveAlarmCard extends StatelessWidget {
  const _ActiveAlarmCard({
    required this.device,
    required this.onStopPump,
    required this.onStartPump,
    required this.onOpenDetail,
  });

  final WellDevice device;
  final VoidCallback onStopPump;
  final VoidCallback onStartPump;
  final VoidCallback onOpenDetail;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final accent = WellStatusStyle.colorFor(
      device.overallStatus,
      colorScheme,
      theme.brightness,
    );

    return Card(
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(color: accent.withValues(alpha: 0.65), width: 1.5),
      ),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(
                  WellStatusStyle.iconFor(device.overallStatus),
                  color: accent,
                  size: 22,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    '${device.id} • ${device.name}',
                    style: theme.textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
                StatusBadgeChip(status: device.overallStatus),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              device.alarmReasonSummary,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: accent,
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: 12),

            // Anlık değer şeridi
            Wrap(
              spacing: 12,
              runSpacing: 6,
              children: [
                _InfoTag(
                  label:
                      'Su: ${device.latestWaterLevel.toStringAsFixed(2)} ${device.waterUnit}',
                  icon: Icons.water_drop_outlined,
                ),
                _InfoTag(
                  label: 'Akım: ${device.latestCurrent.toStringAsFixed(2)} A',
                  icon: Icons.electric_bolt_outlined,
                ),
                _InfoTag(
                  label: 'Debi: ${device.latestFlowRate.toStringAsFixed(1)} L/dk',
                  icon: Icons.speed_rounded,
                ),
                _InfoTag(
                  label: 'Pompa: ${device.pumpState.label}',
                  icon: Icons.power_settings_new_rounded,
                ),
              ],
            ),
            const SizedBox(height: 14),

            // Aksiyon butonları: Pompayı Durdur + Grafiği İncele
            Row(
              children: [
                Expanded(
                  child: device.isPumpRunning
                      ? FilledButton.icon(
                          onPressed: onStopPump,
                          style: FilledButton.styleFrom(
                            backgroundColor: colorScheme.error,
                            foregroundColor: colorScheme.onError,
                          ),
                          icon: const Icon(Icons.stop_circle_outlined, size: 18),
                          label: const Text('Pompayı Durdur'),
                        )
                      : FilledButton.tonalIcon(
                          onPressed: onStartPump,
                          icon: const Icon(Icons.play_arrow_rounded, size: 18),
                          label: const Text('Pompayı Başlat'),
                        ),
                ),
                const SizedBox(width: 10),
                OutlinedButton(
                  onPressed: onOpenDetail,
                  child: const Text('Detay'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _InfoTag extends StatelessWidget {
  const _InfoTag({
    required this.label,
    required this.icon,
  });

  final String label;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerHighest.withValues(alpha: 0.55),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 13, color: theme.colorScheme.onSurfaceVariant),
          const SizedBox(width: 4),
          Text(
            label,
            style: theme.textTheme.labelSmall?.copyWith(
              fontWeight: FontWeight.w600,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        ],
      ),
    );
  }
}
