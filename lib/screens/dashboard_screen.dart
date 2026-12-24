import 'package:flutter/material.dart';

import '../models/sensor_models.dart';
import '../services/live_sensor_stream.dart';
import '../widgets/connection_settings_sheet.dart';
import '../widgets/pump_stop_confirm_dialog.dart';
import '../widgets/status_indicator_bar.dart';
import '../widgets/time_series_chart.dart';
import 'alarms_screen.dart';
import 'device_detail_screen.dart';

/// Kuyu ve pompa istasyonlarını canlı akan (`StreamBuilder`) özet kartlar,
/// bağlantı durumu ve aktif alarm uyarı kartıyla listeleyen ana panel ekranı.
class DashboardScreen extends StatelessWidget {
  const DashboardScreen({
    super.key,
    required this.liveService,
    required this.isDarkMode,
    required this.onToggleTheme,
  });

  final LiveSensorStreamService liveService;
  final bool isDarkMode;
  final VoidCallback onToggleTheme;

  Future<void> _confirmAndStopPump(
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
          error ?? '${device.id} pompası için DURDUR komutu iletildi.',
        ),
        backgroundColor: error != null
            ? Theme.of(context).colorScheme.error
            : const Color(0xFF16A34A),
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
        final isRunning = liveService.isRunning;

        final normalCount =
            devices.where((d) => d.overallStatus == WellStatus.normal).length;
        final warningCount =
            devices.where((d) => d.overallStatus == WellStatus.warning).length;
        final criticalCount =
            devices.where((d) => d.overallStatus == WellStatus.critical).length;

        final activeAlarms = devices
            .where((d) => d.overallStatus != WellStatus.normal)
            .toList(growable: false);

        return Scaffold(
          appBar: AppBar(
            title: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('Akıllı Yeraltı Suyu İzleme'),
                Text(
                  '${liveService.mode.label} • ${liveService.connectionStatus.label}',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: colorScheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
            actions: [
              // Alarmlar ekranı kısayolu (aktif alarm sayısı rozetiyle)
              IconButton(
                tooltip: 'Alarmlar ve Pompa Koruma',
                onPressed: () {
                  Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) => AlarmsScreen(liveService: liveService),
                    ),
                  );
                },
                icon: Badge.count(
                  count: activeAlarms.length,
                  isLabelVisible: activeAlarms.isNotEmpty,
                  child: const Icon(Icons.notifications_outlined),
                ),
              ),
              IconButton(
                tooltip: 'Veri Kaynağı & Bağlantı Ayarları',
                onPressed: () => showConnectionSettingsSheet(
                  context,
                  liveService: liveService,
                ),
                icon: const Icon(Icons.settings_input_antenna_rounded),
              ),
              IconButton(
                tooltip: isRunning ? 'Canlı akışı duraklat' : 'Canlı akışı başlat',
                onPressed: liveService.toggleRunning,
                icon: Icon(
                  isRunning
                      ? Icons.pause_circle_outline_rounded
                      : Icons.play_circle_outline_rounded,
                ),
              ),
              IconButton(
                tooltip: isDarkMode ? 'Açık temaya geç' : 'Koyu temaya geç',
                onPressed: onToggleTheme,
                icon: Icon(
                  isDarkMode
                      ? Icons.light_mode_outlined
                      : Icons.dark_mode_outlined,
                ),
              ),
              const SizedBox(width: 4),
            ],
          ),
          body: ListView(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
            children: [
              // Canlı bağlantı durumu şeridi (dokununca API/WS <-> MQTT ayarları açılır)
              _ConnectionBanner(
                mode: liveService.mode,
                status: liveService.connectionStatus,
                message: liveService.connectionMessage,
                onTap: () => showConnectionSettingsSheet(
                  context,
                  liveService: liveService,
                ),
              ),
              const SizedBox(height: 12),

              // Eşik aşıldığında öne çıkan aktif alarm uyarı kartı
              if (activeAlarms.isNotEmpty) ...[
                _UrgentAlarmBanner(
                  alarmWell: activeAlarms.first,
                  totalAlarmCount: activeAlarms.length,
                  onOpenAlarms: () {
                    Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) => AlarmsScreen(liveService: liveService),
                      ),
                    );
                  },
                  onStopPump: activeAlarms.first.isPumpRunning
                      ? () => _confirmAndStopPump(context, activeAlarms.first)
                      : null,
                ),
                const SizedBox(height: 12),
              ],

              // Normal / Uyarı / Kritik özet sayaçları
              _SystemSummaryBanner(
                normalCount: normalCount,
                warningCount: warningCount,
                criticalCount: criticalCount,
              ),
              const SizedBox(height: 14),

              // Kuyu özet kartları
              ...devices.map(
                (device) => Padding(
                  padding: const EdgeInsets.only(bottom: 14),
                  child: _WellSummaryCard(
                    device: device,
                    liveWindowDuration:
                        liveService.mode == DataSourceMode.kuyuAkilFastApi
                            ? null
                            : liveService.windowDuration,
                    isRunning: isRunning,
                    onTap: () {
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
            ],
          ),
          bottomNavigationBar: SafeArea(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 10),
              child: Text(
                'TEKNOFEST Tarım Teknolojileri • API/WebSocket, MQTT & Pompa Koruma',
                textAlign: TextAlign.center,
                style: theme.textTheme.labelSmall?.copyWith(
                  color: colorScheme.onSurfaceVariant,
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

class _ConnectionBanner extends StatelessWidget {
  const _ConnectionBanner({
    required this.mode,
    required this.status,
    required this.message,
    required this.onTap,
  });

  final DataSourceMode mode;
  final ConnectionStateStatus status;
  final String message;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;

    final Color indicatorColor = switch (status) {
      ConnectionStateStatus.connected =>
        isDark ? const Color(0xFF4ADE80) : const Color(0xFF16A34A),
      ConnectionStateStatus.connecting =>
        isDark ? const Color(0xFFFBBF24) : const Color(0xFFD97706),
      ConnectionStateStatus.disconnected => colorScheme.onSurfaceVariant,
      ConnectionStateStatus.error => colorScheme.error,
    };

    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(12),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        decoration: BoxDecoration(
          color: indicatorColor.withValues(alpha: 0.10),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: indicatorColor.withValues(alpha: 0.35)),
        ),
        child: Row(
          children: [
            Container(
              width: 8,
              height: 8,
              decoration: BoxDecoration(
                color: indicatorColor,
                shape: BoxShape.circle,
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '${mode.label} • ${status.label}',
                    style: theme.textTheme.labelMedium?.copyWith(
                      color: indicatorColor,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  Text(
                    message,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.labelSmall?.copyWith(
                      color: colorScheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            Text(
              'Değiştir',
              style: theme.textTheme.labelSmall?.copyWith(
                color: colorScheme.primary,
                fontWeight: FontWeight.w700,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _UrgentAlarmBanner extends StatelessWidget {
  const _UrgentAlarmBanner({
    required this.alarmWell,
    required this.totalAlarmCount,
    required this.onOpenAlarms,
    required this.onStopPump,
  });

  final WellDevice alarmWell;
  final int totalAlarmCount;
  final VoidCallback onOpenAlarms;
  final VoidCallback? onStopPump;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final accent = WellStatusStyle.colorFor(
      alarmWell.overallStatus,
      colorScheme,
      theme.brightness,
    );

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: accent.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: accent.withValues(alpha: 0.55), width: 1.4),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                Icons.warning_amber_rounded,
                color: accent,
                size: 22,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Aktif Alarm: ${alarmWell.id} (${alarmWell.overallStatus.label})'
                  '${totalAlarmCount > 1 ? ' +${totalAlarmCount - 1}' : ''}',
                  style: theme.textTheme.titleSmall?.copyWith(
                    color: accent,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            alarmWell.alarmReasonSummary,
            style: theme.textTheme.bodySmall?.copyWith(
              color: colorScheme.onSurface,
              fontWeight: FontWeight.w500,
            ),
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              if (onStopPump != null) ...[
                Expanded(
                  child: FilledButton.icon(
                    onPressed: onStopPump,
                    style: FilledButton.styleFrom(
                      backgroundColor: colorScheme.error,
                      foregroundColor: colorScheme.onError,
                    ),
                    icon: const Icon(Icons.stop_circle_outlined, size: 18),
                    label: const Text('Pompayı Durdur'),
                  ),
                ),
                const SizedBox(width: 10),
              ],
              OutlinedButton.icon(
                onPressed: onOpenAlarms,
                icon: const Icon(Icons.notifications_active_outlined, size: 18),
                label: const Text('Alarmlar'),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _SystemSummaryBanner extends StatelessWidget {
  const _SystemSummaryBanner({
    required this.normalCount,
    required this.warningCount,
    required this.criticalCount,
  });

  final int normalCount;
  final int warningCount;
  final int criticalCount;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    return Row(
      children: [
        Expanded(
          child: _SummaryCounterCard(
            icon: WellStatusStyle.iconFor(WellStatus.normal),
            label: WellStatus.normal.label,
            value: '$normalCount',
            color: WellStatusStyle.colorFor(
              WellStatus.normal,
              colorScheme,
              theme.brightness,
            ),
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: _SummaryCounterCard(
            icon: WellStatusStyle.iconFor(WellStatus.warning),
            label: WellStatus.warning.label,
            value: '$warningCount',
            color: WellStatusStyle.colorFor(
              WellStatus.warning,
              colorScheme,
              theme.brightness,
            ),
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: _SummaryCounterCard(
            icon: WellStatusStyle.iconFor(WellStatus.critical),
            label: WellStatus.critical.label,
            value: '$criticalCount',
            color: criticalCount > 0
                ? colorScheme.error
                : colorScheme.onSurfaceVariant,
          ),
        ),
      ],
    );
  }
}

class _SummaryCounterCard extends StatelessWidget {
  const _SummaryCounterCard({
    required this.icon,
    required this.label,
    required this.value,
    required this.color,
  });

  final IconData icon;
  final String label;
  final String value;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
      decoration: BoxDecoration(
        color: colorScheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: colorScheme.outlineVariant.withValues(alpha: 0.6),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 18, color: color),
          const SizedBox(height: 6),
          Text(
            value,
            style: theme.textTheme.titleLarge?.copyWith(
              fontWeight: FontWeight.w800,
              color: color,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
          Text(
            label,
            style: theme.textTheme.labelSmall?.copyWith(
              color: colorScheme.onSurfaceVariant,
            ),
          ),
        ],
      ),
    );
  }
}

class _WellSummaryCard extends StatelessWidget {
  const _WellSummaryCard({
    required this.device,
    required this.liveWindowDuration,
    required this.isRunning,
    required this.onTap,
  });

  final WellDevice device;
  final Duration? liveWindowDuration;
  final bool isRunning;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    final overallColor = WellStatusStyle.colorFor(
      device.overallStatus,
      colorScheme,
      theme.brightness,
    );
    final waterColor = WellStatusStyle.colorFor(
      device.waterStatus,
      colorScheme,
      theme.brightness,
    );
    final currentColor = WellStatusStyle.colorFor(
      device.currentStatus,
      colorScheme,
      theme.brightness,
    );

    final lastUpdated = device.lastUpdated;
    final lastTimeText = lastUpdated == null
        ? '--:--:--'
        : TimeSeriesChart.formatEpochToHourMinuteSecond(
            lastUpdated.millisecondsSinceEpoch.toDouble(),
          );

    return Card(
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(
          color: device.overallStatus == WellStatus.normal
              ? colorScheme.outlineVariant.withValues(alpha: 0.65)
              : overallColor.withValues(alpha: 0.55),
          width: device.overallStatus == WellStatus.normal ? 1 : 1.5,
        ),
      ),
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Üst satır: Cihaz kodu, durum rozeti, pompa durumu, adı ve konumu
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Wrap(
                          spacing: 6,
                          runSpacing: 6,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 8,
                                vertical: 3,
                              ),
                              decoration: BoxDecoration(
                                color: colorScheme.primaryContainer,
                                borderRadius: BorderRadius.circular(6),
                              ),
                              child: Text(
                                device.id,
                                style: theme.textTheme.labelSmall?.copyWith(
                                  color: colorScheme.onPrimaryContainer,
                                  fontWeight: FontWeight.w800,
                                  letterSpacing: 0.4,
                                ),
                              ),
                            ),
                            StatusBadgeChip(status: device.overallStatus),
                            _PumpStateBadge(pumpState: device.pumpState),
                          ],
                        ),
                        const SizedBox(height: 8),
                        Text(
                          device.name,
                          style: theme.textTheme.titleMedium?.copyWith(
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Row(
                          children: [
                            Icon(
                              Icons.location_on_outlined,
                              size: 14,
                              color: colorScheme.onSurfaceVariant,
                            ),
                            const SizedBox(width: 4),
                            Expanded(
                              child: Text(
                                '${device.location} • Debi: ${device.latestFlowRate.toStringAsFixed(1)} L/dk',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: theme.textTheme.bodySmall?.copyWith(
                                  color: colorScheme.onSurfaceVariant,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                  Icon(
                    Icons.chevron_right_rounded,
                    color: colorScheme.onSurfaceVariant,
                  ),
                ],
              ),
              const SizedBox(height: 16),

              // Yan yana iki canlı metrik kutusu (anlık değer + 60 sn kayan sparkline)
              Row(
                children: [
                  Expanded(
                    child: _CompactMetricBox(
                      label: 'Su Seviyesi',
                      valueText:
                          '${device.latestWaterLevel.toStringAsFixed(2)} ${device.waterUnit}',
                      thresholdText:
                          'Kritik < ${device.waterCriticalThreshold.toStringAsFixed(1)} ${device.waterUnit}',
                      icon: Icons.water_drop_outlined,
                      lineColor: waterColor,
                      status: device.waterStatus,
                      points: device.liveWaterLevelData,
                      liveWindowDuration: liveWindowDuration,
                      unit: device.waterUnit,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: _CompactMetricBox(
                      label: 'Pompa Akımı',
                      valueText: '${device.latestCurrent.toStringAsFixed(2)} A',
                      thresholdText:
                          'Kritik > ${device.currentCriticalThreshold.toStringAsFixed(1)} A',
                      icon: Icons.electric_bolt_outlined,
                      lineColor: currentColor,
                      status: device.currentStatus,
                      points: device.liveCurrentData,
                      liveWindowDuration: liveWindowDuration,
                      unit: 'A',
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),

              // Alt bilgi satırı
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    '${isRunning ? 'Canlı' : 'Duraklatıldı'} • Son: $lastTimeText',
                    style: theme.textTheme.labelSmall?.copyWith(
                      color: colorScheme.onSurfaceVariant,
                    ),
                  ),
                  Text(
                    'Canlı grafiği aç →',
                    style: theme.textTheme.labelMedium?.copyWith(
                      color: colorScheme.primary,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _PumpStateBadge extends StatelessWidget {
  const _PumpStateBadge({required this.pumpState});

  final PumpState pumpState;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isRunning = pumpState == PumpState.acik;
    final fgColor = isRunning
        ? theme.colorScheme.primary
        : theme.colorScheme.onSurfaceVariant;

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: fgColor.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            isRunning ? Icons.power_rounded : Icons.power_off_rounded,
            size: 12,
            color: fgColor,
          ),
          const SizedBox(width: 4),
          Text(
            'Pompa: ${pumpState.label}',
            style: theme.textTheme.labelSmall?.copyWith(
              color: fgColor,
              fontWeight: FontWeight.w700,
            ),
          ),
        ],
      ),
    );
  }
}

class _CompactMetricBox extends StatelessWidget {
  const _CompactMetricBox({
    required this.label,
    required this.valueText,
    required this.thresholdText,
    required this.icon,
    required this.lineColor,
    required this.status,
    required this.points,
    required this.liveWindowDuration,
    required this.unit,
  });

  final String label;
  final String valueText;
  final String thresholdText;
  final IconData icon;
  final Color lineColor;
  final WellStatus status;
  final List<SensorPoint> points;
  final Duration? liveWindowDuration;
  final String unit;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final isAlert = status != WellStatus.normal;

    return AnimatedContainer(
      duration: const Duration(milliseconds: 240),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: isAlert
            ? lineColor.withValues(alpha: 0.12)
            : colorScheme.surfaceContainerHighest.withValues(alpha: 0.45),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(icon, size: 15, color: lineColor),
              const SizedBox(width: 5),
              Expanded(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.labelMedium?.copyWith(
                    color: colorScheme.onSurfaceVariant,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            valueText,
            style: theme.textTheme.titleLarge?.copyWith(
              fontWeight: FontWeight.w800,
              color: isAlert ? lineColor : colorScheme.onSurface,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
          Text(
            thresholdText,
            style: theme.textTheme.labelSmall?.copyWith(
              color: colorScheme.onSurfaceVariant,
              fontSize: 10.5,
            ),
          ),
          const SizedBox(height: 10),
          SizedBox(
            height: 48,
            child: TimeSeriesChart(
              points: points,
              unit: unit,
              lineColor: lineColor,
              isCompact: true,
              fixedWindowDuration: liveWindowDuration,
              showSeconds: true,
            ),
          ),
        ],
      ),
    );
  }
}
