import 'package:flutter/material.dart';

import '../models/sensor_models.dart';
import '../services/live_sensor_stream.dart';
import '../widgets/status_indicator_bar.dart';
import '../widgets/time_series_chart.dart';
import 'device_detail_screen.dart';

/// Kuyu ve pompa istasyonlarını canlı akan (`StreamBuilder`) özet kartlar
/// halinde listeleyen ana panel ekranı.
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

        return Scaffold(
          appBar: AppBar(
            title: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('Akıllı Yeraltı Suyu İzleme'),
                Text(
                  isRunning
                      ? 'Canlı Telemetri • 1 sn akış aktif'
                      : 'Canlı Telemetri • Duraklatıldı',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: colorScheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
            actions: [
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
          body: ListView.separated(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
            itemCount: devices.length + 1,
            separatorBuilder: (_, _) => const SizedBox(height: 14),
            itemBuilder: (context, index) {
              if (index == 0) {
                return _SystemSummaryBanner(
                  normalCount: normalCount,
                  warningCount: warningCount,
                  criticalCount: criticalCount,
                );
              }

              final device = devices[index - 1];
              return _WellSummaryCard(
                device: device,
                liveWindowDuration: liveService.windowDuration,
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
              );
            },
          ),
          bottomNavigationBar: SafeArea(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 10),
              child: Text(
                'TEKNOFEST Tarım Teknolojileri • Canlı 60 sn Kayan Pencere & Durum İzleme',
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
  final Duration liveWindowDuration;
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
              // Üst satır: Cihaz kodu, durum rozeti, adı ve konumu
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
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
                            const SizedBox(width: 8),
                            StatusBadgeChip(status: device.overallStatus),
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
                                device.location,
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
                      valueText: '${device.latestWaterLevel.toStringAsFixed(2)} m',
                      thresholdText:
                          'Kritik < ${device.waterCriticalThreshold.toStringAsFixed(1)} m',
                      icon: Icons.water_drop_outlined,
                      lineColor: waterColor,
                      status: device.waterStatus,
                      points: device.liveWaterLevelData,
                      liveWindowDuration: liveWindowDuration,
                      unit: 'm',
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
  final Duration liveWindowDuration;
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

          // Ana panel için son 60 saniyeyi kayarak gösteren mini sparkline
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
