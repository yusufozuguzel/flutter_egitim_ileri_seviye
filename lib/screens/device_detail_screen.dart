import 'package:flutter/material.dart';

import '../models/sensor_models.dart';
import '../widgets/time_series_chart.dart';

/// Detay ekranındaki zaman aralığı filtresi seçenekleri.
enum TimeRangeFilter {
  last6Hours('Son 6 Saat', Duration(hours: 6)),
  last12Hours('Son 12 Saat', Duration(hours: 12)),
  all('Tümü', null);

  const TimeRangeFilter(this.label, this.duration);

  final String label;

  /// `null` ise zaman sınırı uygulanmadan tüm geçmiş noktalar gösterilir.
  final Duration? duration;
}

/// Seçilen kuyunun su seviyesi ve pompa motor akımı zaman serilerini
/// ayrı kartlarda, interaktif grafikler ve Min/Ort/Max istatistikleriyle gösterir.
class DeviceDetailScreen extends StatefulWidget {
  const DeviceDetailScreen({
    super.key,
    required this.device,
  });

  final WellDevice device;

  @override
  State<DeviceDetailScreen> createState() => _DeviceDetailScreenState();
}

class _DeviceDetailScreenState extends State<DeviceDetailScreen> {
  TimeRangeFilter _selectedRange = TimeRangeFilter.last12Hours;

  /// Verilen zaman serisini seçili [TimeRangeFilter] penceresine göre filtreler.
  ///
  /// Referans olarak cihazın son ölçüm zamanı alınır; böylece veri akışı
  /// gecikse veya geçmişe dönük kayıt incelense bile filtre tutarlı çalışır.
  List<SensorPoint> _filterPoints(List<SensorPoint> points) {
    final duration = _selectedRange.duration;
    if (duration == null || points.isEmpty) {
      return points;
    }

    final anchorTime = widget.device.lastUpdated ?? points.last.timestamp;
    final cutoff = anchorTime.subtract(duration);

    return points
        .where((point) => !point.timestamp.isBefore(cutoff))
        .toList(growable: false);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;
    final device = widget.device;

    final filteredWaterData = _filterPoints(device.waterLevelData);
    final filteredCurrentData = _filterPoints(device.currentData);

    final waterColor =
        isDark ? const Color(0xFF38BDF8) : const Color(0xFF0284C7);
    final currentColor =
        isDark ? const Color(0xFFFBBF24) : const Color(0xFFD97706);

    return Scaffold(
      appBar: AppBar(
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(device.name),
            Text(
              '${device.id} • ${device.location}',
              style: theme.textTheme.bodySmall?.copyWith(
                color: colorScheme.onSurfaceVariant,
              ),
            ),
          ],
        ),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 28),
        children: [
          _DeviceStatusHeader(device: device),
          const SizedBox(height: 16),

          // Zaman aralığı seçici (Son 6 Saat / Son 12 Saat / Tümü)
          SegmentedButton<TimeRangeFilter>(
            segments: TimeRangeFilter.values
                .map(
                  (range) => ButtonSegment<TimeRangeFilter>(
                    value: range,
                    label: Text(range.label),
                  ),
                )
                .toList(growable: false),
            selected: {_selectedRange},
            showSelectedIcon: false,
            onSelectionChanged: (selection) {
              setState(() {
                _selectedRange = selection.first;
              });
            },
          ),
          const SizedBox(height: 16),

          // 1. Kart: Yeraltı Su Seviyesi (m)
          _MetricChartCard(
            title: 'Yeraltı Su Seviyesi',
            subtitle: 'Kuyu içi statik/dinamik su yüksekliği',
            unit: 'm',
            icon: Icons.water_drop_outlined,
            accentColor: waterColor,
            points: filteredWaterData,
            latestValue: device.latestWaterLevel,
            warningThreshold: device.waterWarningThreshold,
            thresholdDirection: ThresholdDirection.below,
            thresholdDescription:
                'Alt Eşik: ${device.waterWarningThreshold.toStringAsFixed(1)} m',
            isCritical: device.isWaterLevelCritical,
            criticalNote: 'Kuru çalışma riski (eşik altı)',
          ),
          const SizedBox(height: 16),

          // 2. Kart: Pompa Motor Akımı (A)
          _MetricChartCard(
            title: 'Pompa Motor Akımı',
            subtitle: 'Dalgıç pompa faz akımı takibi',
            unit: 'A',
            icon: Icons.electric_bolt_outlined,
            accentColor: currentColor,
            points: filteredCurrentData,
            latestValue: device.latestCurrent,
            warningThreshold: device.currentWarningThreshold,
            thresholdDirection: ThresholdDirection.above,
            thresholdDescription:
                'Üst Eşik: ${device.currentWarningThreshold.toStringAsFixed(1)} A',
            isCritical: device.isCurrentCritical,
            criticalNote: 'Aşırı akım uyarısı (eşik üstü)',
          ),
        ],
      ),
    );
  }
}

class _DeviceStatusHeader extends StatelessWidget {
  const _DeviceStatusHeader({required this.device});

  final WellDevice device;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final hasWarning = device.hasWarning;

    final containerColor = hasWarning
        ? colorScheme.errorContainer
        : colorScheme.primaryContainer;
    final contentColor = hasWarning
        ? colorScheme.onErrorContainer
        : colorScheme.onPrimaryContainer;

    final lastUpdated = device.lastUpdated;
    final lastTimeText = lastUpdated == null
        ? '--:--'
        : TimeSeriesChart.formatEpochToHourMinute(
            lastUpdated.millisecondsSinceEpoch.toDouble(),
          );

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        color: containerColor.withValues(alpha: 0.72),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Row(
        children: [
          Icon(
            hasWarning
                ? Icons.warning_amber_rounded
                : Icons.verified_outlined,
            color: contentColor,
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  hasWarning
                      ? 'Kritik Eşik İhlali Algılandı'
                      : 'Pompa ve Kuyu Normal Çalışıyor',
                  style: theme.textTheme.titleSmall?.copyWith(
                    color: contentColor,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  'Son veri paketi: $lastTimeText • ${device.waterLevelData.length} kayıt',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: contentColor.withValues(alpha: 0.85),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _MetricChartCard extends StatelessWidget {
  const _MetricChartCard({
    required this.title,
    required this.subtitle,
    required this.unit,
    required this.icon,
    required this.accentColor,
    required this.points,
    required this.latestValue,
    required this.warningThreshold,
    required this.thresholdDirection,
    required this.thresholdDescription,
    required this.isCritical,
    required this.criticalNote,
  });

  final String title;
  final String subtitle;
  final String unit;
  final IconData icon;
  final Color accentColor;
  final List<SensorPoint> points;
  final double latestValue;
  final double warningThreshold;
  final ThresholdDirection thresholdDirection;
  final String thresholdDescription;
  final bool isCritical;
  final String criticalNote;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final stats = SeriesStats.fromPoints(points);

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Kart başlığı ve anlık değer
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: accentColor.withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Icon(icon, color: accentColor, size: 22),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        style: theme.textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        subtitle,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Text(
                      '${latestValue.toStringAsFixed(1)} $unit',
                      style: theme.textTheme.titleLarge?.copyWith(
                        fontWeight: FontWeight.w800,
                        color: isCritical ? colorScheme.error : accentColor,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                    Text(
                      'Anlık',
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ],
            ),

            if (isCritical) ...[
              const SizedBox(height: 10),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                decoration: BoxDecoration(
                  color: colorScheme.error.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      Icons.error_outline,
                      size: 16,
                      color: colorScheme.error,
                    ),
                    const SizedBox(width: 6),
                    Text(
                      criticalNote,
                      style: theme.textTheme.labelMedium?.copyWith(
                        color: colorScheme.error,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
              ),
            ],

            const SizedBox(height: 14),

            // Seçili zaman aralığına ait Min / Ortalama / Max kutucukları
            Row(
              children: [
                Expanded(
                  child: _StatPill(
                    label: 'Min',
                    value: stats == null
                        ? '--'
                        : '${stats.min.toStringAsFixed(1)} $unit',
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: _StatPill(
                    label: 'Ortalama',
                    value: stats == null
                        ? '--'
                        : '${stats.average.toStringAsFixed(1)} $unit',
                    highlightedColor: accentColor,
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: _StatPill(
                    label: 'Max',
                    value: stats == null
                        ? '--'
                        : '${stats.max.toStringAsFixed(1)} $unit',
                  ),
                ),
              ],
            ),
            const SizedBox(height: 18),

            // Tam boyutlu interaktif zaman serisi grafiği
            SizedBox(
              height: 220,
              child: TimeSeriesChart(
                points: points,
                unit: unit,
                lineColor: accentColor,
                isCompact: false,
                warningThreshold: warningThreshold,
                thresholdDirection: thresholdDirection,
                thresholdLabel: thresholdDescription,
              ),
            ),
            const SizedBox(height: 10),

            Row(
              children: [
                Icon(
                  Icons.touch_app_outlined,
                  size: 14,
                  color: colorScheme.onSurfaceVariant,
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    'Saat ve değeri incelemek için grafik üzerinde dokunun veya kaydırın.',
                    style: theme.textTheme.labelSmall?.copyWith(
                      color: colorScheme.onSurfaceVariant,
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _StatPill extends StatelessWidget {
  const _StatPill({
    required this.label,
    required this.value,
    this.highlightedColor,
  });

  final String label;
  final String value;
  final Color? highlightedColor;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: BoxDecoration(
        color: colorScheme.surfaceContainerHighest.withValues(alpha: 0.55),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: theme.textTheme.labelSmall?.copyWith(
              color: colorScheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            value,
            style: theme.textTheme.titleSmall?.copyWith(
              fontWeight: FontWeight.w700,
              color: highlightedColor ?? colorScheme.onSurface,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        ],
      ),
    );
  }
}
