import 'package:flutter/material.dart';

import '../models/sensor_models.dart';
import '../widgets/time_series_chart.dart';
import 'device_detail_screen.dart';

/// Kuyu ve pompa istasyonlarını özet kartlar halinde listeleyen ana panel ekranı.
class DashboardScreen extends StatelessWidget {
  const DashboardScreen({
    super.key,
    required this.devices,
    required this.isDarkMode,
    required this.onToggleTheme,
  });

  final List<WellDevice> devices;
  final bool isDarkMode;
  final VoidCallback onToggleTheme;

  /// Ana paneldeki mini grafiklerde son 12 saatlik özet trendi gösterir.
  List<SensorPoint> _lastTwelveHours(List<SensorPoint> points, DateTime? anchor) {
    if (points.isEmpty) return points;
    final ref = anchor ?? points.last.timestamp;
    final cutoff = ref.subtract(const Duration(hours: 12));
    return points
        .where((point) => !point.timestamp.isBefore(cutoff))
        .toList(growable: false);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final warningCount = devices.where((d) => d.hasWarning).length;

    return Scaffold(
      appBar: AppBar(
        title: const Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Akıllı Yeraltı Suyu İzleme'),
            Text(
              'Pompa Koruma & Telemetri Paneli',
              style: TextStyle(fontSize: 12, fontWeight: FontWeight.w400),
            ),
          ],
        ),
        actions: [
          IconButton(
            tooltip: isDarkMode ? 'Açık temaya geç' : 'Koyu temaya geç',
            onPressed: onToggleTheme,
            icon: Icon(
              isDarkMode ? Icons.light_mode_outlined : Icons.dark_mode_outlined,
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
              totalCount: devices.length,
              warningCount: warningCount,
            );
          }

          final device = devices[index - 1];
          return _WellSummaryCard(
            device: device,
            waterSparklineData:
                _lastTwelveHours(device.waterLevelData, device.lastUpdated),
            currentSparklineData:
                _lastTwelveHours(device.currentData, device.lastUpdated),
            onTap: () {
              Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => DeviceDetailScreen(device: device),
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
            'TEKNOFEST Tarım Teknolojileri • Canlı IoT verisi için hazır modüler mimari',
            textAlign: TextAlign.center,
            style: theme.textTheme.labelSmall?.copyWith(
              color: colorScheme.onSurfaceVariant,
            ),
          ),
        ),
      ),
    );
  }
}

class _SystemSummaryBanner extends StatelessWidget {
  const _SystemSummaryBanner({
    required this.totalCount,
    required this.warningCount,
  });

  final int totalCount;
  final int warningCount;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final normalCount = totalCount - warningCount;

    return Row(
      children: [
        Expanded(
          child: _SummaryCounterCard(
            icon: Icons.sensors,
            label: 'Aktif Kuyu',
            value: '$totalCount',
            color: colorScheme.primary,
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: _SummaryCounterCard(
            icon: Icons.check_circle_outline,
            label: 'Normal',
            value: '$normalCount',
            color: const Color(0xFF16A34A),
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: _SummaryCounterCard(
            icon: Icons.warning_amber_rounded,
            label: 'Kritik Uyarı',
            value: '$warningCount',
            color: warningCount > 0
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
    required this.waterSparklineData,
    required this.currentSparklineData,
    required this.onTap,
  });

  final WellDevice device;
  final List<SensorPoint> waterSparklineData;
  final List<SensorPoint> currentSparklineData;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;

    final waterColor =
        isDark ? const Color(0xFF38BDF8) : const Color(0xFF0284C7);
    final currentColor =
        isDark ? const Color(0xFFFBBF24) : const Color(0xFFD97706);

    final lastUpdated = device.lastUpdated;
    final lastTimeText = lastUpdated == null
        ? '--:--'
        : TimeSeriesChart.formatEpochToHourMinute(
            lastUpdated.millisecondsSinceEpoch.toDouble(),
          );

    return Card(
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(
          color: device.hasWarning
              ? colorScheme.error.withValues(alpha: 0.55)
              : colorScheme.outlineVariant.withValues(alpha: 0.65),
          width: device.hasWarning ? 1.4 : 1,
        ),
      ),
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Üst satır: Cihaz kodu, adı, konumu ve durum rozeti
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
                            _StatusChip(hasWarning: device.hasWarning),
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

              // Yan yana iki metrik kutusu (anlık değer + mini sparkline)
              Row(
                children: [
                  Expanded(
                    child: _CompactMetricBox(
                      label: 'Su Seviyesi',
                      valueText: '${device.latestWaterLevel.toStringAsFixed(1)} m',
                      thresholdText:
                          'Eşik: > ${device.waterWarningThreshold.toStringAsFixed(1)} m',
                      icon: Icons.water_drop_outlined,
                      lineColor: device.isWaterLevelCritical
                          ? colorScheme.error
                          : waterColor,
                      isCritical: device.isWaterLevelCritical,
                      points: waterSparklineData,
                      unit: 'm',
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: _CompactMetricBox(
                      label: 'Pompa Akımı',
                      valueText: '${device.latestCurrent.toStringAsFixed(1)} A',
                      thresholdText:
                          'Eşik: < ${device.currentWarningThreshold.toStringAsFixed(1)} A',
                      icon: Icons.electric_bolt_outlined,
                      lineColor: device.isCurrentCritical
                          ? colorScheme.error
                          : currentColor,
                      isCritical: device.isCurrentCritical,
                      points: currentSparklineData,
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
                    'Son ölçüm: $lastTimeText (Son 12 saat)',
                    style: theme.textTheme.labelSmall?.copyWith(
                      color: colorScheme.onSurfaceVariant,
                    ),
                  ),
                  Text(
                    'Detaylı analiz →',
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

class _StatusChip extends StatelessWidget {
  const _StatusChip({required this.hasWarning});

  final bool hasWarning;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    final fgColor = hasWarning ? colorScheme.error : const Color(0xFF15803D);
    final bgColor = fgColor.withValues(alpha: 0.13);

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: bgColor,
        borderRadius: BorderRadius.circular(20),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 6,
            height: 6,
            decoration: BoxDecoration(
              color: fgColor,
              shape: BoxShape.circle,
            ),
          ),
          const SizedBox(width: 5),
          Text(
            hasWarning ? 'Kritik Uyarı' : 'Normal',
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
    required this.isCritical,
    required this.points,
    required this.unit,
  });

  final String label;
  final String valueText;
  final String thresholdText;
  final IconData icon;
  final Color lineColor;
  final bool isCritical;
  final List<SensorPoint> points;
  final String unit;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: isCritical
            ? colorScheme.errorContainer.withValues(alpha: 0.28)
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
              color: isCritical ? colorScheme.error : colorScheme.onSurface,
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

          // Ana panel için eksensiz, sade mini zaman serisi (sparkline)
          SizedBox(
            height: 48,
            child: TimeSeriesChart(
              points: points,
              unit: unit,
              lineColor: lineColor,
              isCompact: true,
            ),
          ),
        ],
      ),
    );
  }
}
