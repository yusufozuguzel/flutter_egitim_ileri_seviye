import 'package:flutter/material.dart';

import '../models/sensor_models.dart';
import '../services/live_sensor_stream.dart';
import '../widgets/pump_stop_confirm_dialog.dart';
import '../widgets/status_indicator_bar.dart';
import '../widgets/time_series_chart.dart';
import 'alarms_screen.dart';

/// Detay ekranındaki zaman aralığı filtresi seçenekleri.
enum TimeRangeFilter {
  live60Seconds('Canlı (60 sn)', Duration(seconds: 60)),
  last6Hours('6 Saat', Duration(hours: 6)),
  last12Hours('12 Saat', Duration(hours: 12)),
  all('Tümü', null);

  const TimeRangeFilter(this.label, this.duration);

  final String label;

  /// `null` ise zaman sınırı uygulanmadan tüm geçmiş noktalar gösterilir.
  final Duration? duration;

  bool get isLive => this == TimeRangeFilter.live60Seconds;
}

/// Seçilen kuyunun canlı (60 sn kayan) veya geçmiş zaman serilerini,
/// 3 kademeli durum göstergesini (`Normal / Uyarı / Kritik`), eşik çizgilerini
/// ve uzaktan **"Pompayı Durdur / Başlat"** kontrolünü sunan detay ekranı.
class DeviceDetailScreen extends StatefulWidget {
  const DeviceDetailScreen({
    super.key,
    required this.deviceId,
    required this.liveService,
  });

  final String deviceId;
  final LiveSensorStreamService liveService;

  @override
  State<DeviceDetailScreen> createState() => _DeviceDetailScreenState();
}

class _DeviceDetailScreenState extends State<DeviceDetailScreen> {
  TimeRangeFilter _selectedRange = TimeRangeFilter.live60Seconds;

  List<SensorPoint> _filterHistoricalPoints(
    List<SensorPoint> points,
    DateTime? anchorTime,
  ) {
    final duration = _selectedRange.duration;
    if (duration == null || points.isEmpty) {
      return points;
    }

    final ref = anchorTime ?? points.last.timestamp;
    final cutoff = ref.subtract(duration);

    return points
        .where((point) => !point.timestamp.isBefore(cutoff))
        .toList(growable: false);
  }

  Future<void> _handlePumpStop(WellDevice device) async {
    final confirmed = await showPumpStopConfirmDialog(
      context,
      device: device,
      liveService: widget.liveService,
    );
    if (!confirmed || !mounted) return;

    final error =
        await widget.liveService.sendPumpCommand(device.id, stop: true);
    if (!mounted) return;

    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          error ?? '${device.id} pompası durduruldu (komut: "durdur").',
        ),
        backgroundColor: error != null
            ? Theme.of(context).colorScheme.error
            : const Color(0xFF16A34A),
      ),
    );
  }

  Future<void> _handlePumpStart(WellDevice device) async {
    final error =
        await widget.liveService.sendPumpCommand(device.id, stop: false);
    if (!mounted) return;

    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          error ?? '${device.id} pompası yeniden başlatıldı (komut: "baslat").',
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
      stream: widget.liveService.stream,
      initialData: widget.liveService.currentDevices,
      builder: (context, snapshot) {
        final devices = snapshot.data ?? widget.liveService.currentDevices;
        final device = devices.firstWhere(
          (d) => d.id == widget.deviceId,
          orElse: () => devices.first,
        );

        final isLiveMode = _selectedRange.isLive;
        final isRunning = widget.liveService.isRunning;
        final activeScenario = widget.liveService.scenarioFor(device.id);
        final activeAlarmCount = widget.liveService.activeAlarmCount;

        final waterPoints = isLiveMode
            ? device.liveWaterLevelData
            : _filterHistoricalPoints(
                device.waterLevelData,
                device.waterLevelData.isEmpty
                    ? null
                    : device.waterLevelData.last.timestamp,
              );
        final currentPoints = isLiveMode
            ? device.liveCurrentData
            : _filterHistoricalPoints(
                device.currentData,
                device.currentData.isEmpty
                    ? null
                    : device.currentData.last.timestamp,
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

        return Scaffold(
          appBar: AppBar(
            title: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(device.name),
                Text(
                  '${device.id} • ${device.deviceId} • ${device.location}',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: colorScheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
            actions: [
              IconButton(
                tooltip: 'Alarmlar',
                onPressed: () {
                  Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) =>
                          AlarmsScreen(liveService: widget.liveService),
                    ),
                  );
                },
                icon: Badge.count(
                  count: activeAlarmCount,
                  isLabelVisible: activeAlarmCount > 0,
                  child: const Icon(Icons.notifications_outlined),
                ),
              ),
              IconButton(
                tooltip: isRunning ? 'Canlı akışı duraklat' : 'Canlı akışı başlat',
                onPressed: widget.liveService.toggleRunning,
                icon: Icon(
                  isRunning
                      ? Icons.pause_circle_outline_rounded
                      : Icons.play_circle_outline_rounded,
                ),
              ),
              const SizedBox(width: 4),
            ],
          ),
          body: ListView(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 28),
            children: [
              // 3 kademeli canlı durum göstergesi (Normal / Uyarı / Kritik)
              StatusIndicatorBar(
                status: device.overallStatus,
                subtitle:
                    '${WellStatusStyle.summaryFor(device.overallStatus)} • Son veri: $lastTimeText',
                isLive: isRunning,
              ),
              const SizedBox(height: 12),

              // Pompa Kontrol & Debi Kartı ("Pompayı Durdur" onay akışına bağlı)
              _PumpControlCard(
                device: device,
                sourceLabel: widget.liveService.mode.label,
                onStopPump: () => _handlePumpStop(device),
                onStartPump: () => _handlePumpStart(device),
              ),
              const SizedBox(height: 14),

              // Zaman aralığı seçici (Canlı 60 sn / 6 Saat / 12 Saat / Tümü)
              SegmentedButton<TimeRangeFilter>(
                segments: TimeRangeFilter.values
                    .map(
                      (range) => ButtonSegment<TimeRangeFilter>(
                        value: range,
                        label: Text(
                          range.label,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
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

              // Canlı modda API/WS veya Yerel Demo senaryo kontrol çubuğu
              if (isLiveMode &&
                  widget.liveService.mode != DataSourceMode.mqtt &&
                  widget.liveService.mode != DataSourceMode.kuyuAkilFastApi) ...[
                const SizedBox(height: 12),
                _ScenarioControlCard(
                  activeScenario: activeScenario,
                  isRunning: isRunning,
                  onScenarioSelected: (scenario) {
                    widget.liveService.setScenario(device.id, scenario);
                    if (!widget.liveService.isRunning) {
                      widget.liveService.start();
                    }
                  },
                  onToggleRunning: widget.liveService.toggleRunning,
                ),
              ],
              const SizedBox(height: 16),

              // 1. Kart: Yeraltı Su Seviyesi
              _MetricChartCard(
                title: 'Yeraltı Su Seviyesi',
                subtitle: isLiveMode
                    ? (widget.liveService.mode == DataSourceMode.kuyuAkilFastApi
                        ? 'KUYU-AKIL FastAPI canlı sensör verisi (2 sn yenileme)'
                        : 'Son 60 saniye canlı akış (1 sn aralıkla kayar)')
                    : 'Kuyu içi statik/dinamik su yüksekliği',
                unit: device.waterUnit,
                icon: Icons.water_drop_outlined,
                accentColor: waterColor,
                status: device.waterStatus,
                points: waterPoints,
                latestValue: device.latestWaterLevel,
                warningThreshold: device.waterWarningThreshold,
                criticalThreshold: device.waterCriticalThreshold,
                thresholdDirection: ThresholdDirection.below,
                warningLabel:
                    'Uyarı: ${device.waterWarningThreshold.toStringAsFixed(1)} ${device.waterUnit}',
                criticalLabel:
                    'Kritik: ${device.waterCriticalThreshold.toStringAsFixed(1)} ${device.waterUnit}',
                isLiveMode: isLiveMode &&
                    widget.liveService.mode != DataSourceMode.kuyuAkilFastApi,
                showSeconds: isLiveMode,
                liveWindowDuration: widget.liveService.windowDuration,
                statusNote: switch (device.waterStatus) {
                  WellStatus.normal => null,
                  WellStatus.warning =>
                    'Su seviyesi uyarı eşiğinin (${device.waterWarningThreshold.toStringAsFixed(1)} ${device.waterUnit}) altında',
                  WellStatus.critical =>
                    'Kuru çalışma riski! Kritik eşiğin (${device.waterCriticalThreshold.toStringAsFixed(1)} ${device.waterUnit}) altında',
                },
              ),
              const SizedBox(height: 16),

              // 2. Kart: Pompa Motor Akımı (A)
              _MetricChartCard(
                title: 'Pompa Motor Akımı',
                subtitle: isLiveMode
                    ? (widget.liveService.mode == DataSourceMode.kuyuAkilFastApi
                        ? 'KUYU-AKIL FastAPI canlı faz akımı (2 sn yenileme)'
                        : 'Son 60 saniye canlı faz akımı takibi')
                    : 'Dalgıç pompa faz akımı geçmişi',
                unit: 'A',
                icon: Icons.electric_bolt_outlined,
                accentColor: currentColor,
                status: device.currentStatus,
                points: currentPoints,
                latestValue: device.latestCurrent,
                warningThreshold: device.currentWarningThreshold,
                criticalThreshold: device.currentCriticalThreshold,
                thresholdDirection: ThresholdDirection.above,
                warningLabel:
                    'Uyarı: ${device.currentWarningThreshold.toStringAsFixed(1)} A',
                criticalLabel:
                    'Kritik: ${device.currentCriticalThreshold.toStringAsFixed(1)} A',
                isLiveMode: isLiveMode &&
                    widget.liveService.mode != DataSourceMode.kuyuAkilFastApi,
                showSeconds: isLiveMode,
                liveWindowDuration: widget.liveService.windowDuration,
                statusNote: switch (device.currentStatus) {
                  WellStatus.normal => null,
                  WellStatus.warning =>
                    'Motor akımı uyarı eşiğinin (${device.currentWarningThreshold.toStringAsFixed(1)} A) üstünde',
                  WellStatus.critical =>
                    'Aşırı yük uyarısı! Kritik eşiğin (${device.currentCriticalThreshold.toStringAsFixed(1)} A) üstünde',
                },
              ),
            ],
          ),
        );
      },
    );
  }
}

class _PumpControlCard extends StatelessWidget {
  const _PumpControlCard({
    required this.device,
    required this.sourceLabel,
    required this.onStopPump,
    required this.onStartPump,
  });

  final WellDevice device;
  final String sourceLabel;
  final VoidCallback onStopPump;
  final VoidCallback onStartPump;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final isRunning = device.isPumpRunning;

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Row(
          children: [
            Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: (isRunning ? colorScheme.primary : colorScheme.outline)
                    .withValues(alpha: 0.14),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Icon(
                isRunning ? Icons.power_rounded : Icons.power_off_rounded,
                color: isRunning
                    ? colorScheme.primary
                    : colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Pompa: ${device.pumpState.label}',
                    style: theme.textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    'Debi: ${device.latestFlowRate.toStringAsFixed(1)} L/dk • $sourceLabel',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: colorScheme.onSurfaceVariant,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 10),
            if (isRunning)
              FilledButton.icon(
                onPressed: onStopPump,
                style: FilledButton.styleFrom(
                  backgroundColor: colorScheme.error,
                  foregroundColor: colorScheme.onError,
                ),
                icon: const Icon(Icons.stop_circle_outlined, size: 18),
                label: const Text('Pompayı Durdur'),
              )
            else
              FilledButton.tonalIcon(
                onPressed: onStartPump,
                icon: const Icon(Icons.play_arrow_rounded, size: 18),
                label: const Text('Pompayı Başlat'),
              ),
          ],
        ),
      ),
    );
  }
}

class _ScenarioControlCard extends StatelessWidget {
  const _ScenarioControlCard({
    required this.activeScenario,
    required this.isRunning,
    required this.onScenarioSelected,
    required this.onToggleRunning,
  });

  final SimulationScenario activeScenario;
  final bool isRunning;
  final ValueChanged<SimulationScenario> onScenarioSelected;
  final VoidCallback onToggleRunning;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    return Card(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(
                  Icons.tune_rounded,
                  size: 16,
                  color: colorScheme.primary,
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    'Canlı Simülasyon Senaryosu',
                    style: theme.textTheme.labelLarge?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                TextButton.icon(
                  onPressed: onToggleRunning,
                  style: TextButton.styleFrom(
                    visualDensity: VisualDensity.compact,
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                  ),
                  icon: Icon(
                    isRunning ? Icons.pause_rounded : Icons.play_arrow_rounded,
                    size: 18,
                  ),
                  label: Text(isRunning ? 'Duraklat' : 'Devam Et'),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 6,
              children: SimulationScenario.values.map((scenario) {
                final selected = scenario == activeScenario;
                return ChoiceChip(
                  label: Text(scenario.label),
                  selected: selected,
                  visualDensity: VisualDensity.compact,
                  onSelected: (_) => onScenarioSelected(scenario),
                );
              }).toList(growable: false),
            ),
          ],
        ),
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
    required this.status,
    required this.points,
    required this.latestValue,
    required this.warningThreshold,
    required this.criticalThreshold,
    required this.thresholdDirection,
    required this.warningLabel,
    required this.criticalLabel,
    required this.isLiveMode,
    required this.showSeconds,
    required this.liveWindowDuration,
    required this.statusNote,
  });

  final String title;
  final String subtitle;
  final String unit;
  final IconData icon;
  final Color accentColor;
  final WellStatus status;
  final List<SensorPoint> points;
  final double latestValue;
  final double warningThreshold;
  final double criticalThreshold;
  final ThresholdDirection thresholdDirection;
  final String warningLabel;
  final String criticalLabel;
  final bool isLiveMode;
  final bool showSeconds;
  final Duration liveWindowDuration;
  final String? statusNote;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final stats = SeriesStats.fromPoints(points);

    return Card(
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(
          color: status == WellStatus.normal
              ? colorScheme.outlineVariant.withValues(alpha: 0.6)
              : accentColor.withValues(alpha: 0.55),
          width: status == WellStatus.normal ? 1 : 1.4,
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                AnimatedContainer(
                  duration: const Duration(milliseconds: 240),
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
                      Row(
                        children: [
                          Flexible(
                            child: Text(
                              title,
                              style: theme.textTheme.titleMedium?.copyWith(
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          StatusBadgeChip(status: status),
                        ],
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
                const SizedBox(width: 8),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Text(
                      '${latestValue.toStringAsFixed(2)} $unit',
                      style: theme.textTheme.titleLarge?.copyWith(
                        fontWeight: FontWeight.w800,
                        color: accentColor,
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

            if (statusNote != null) ...[
              const SizedBox(height: 10),
              AnimatedContainer(
                duration: const Duration(milliseconds: 240),
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                decoration: BoxDecoration(
                  color: accentColor.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Row(
                  children: [
                    Icon(
                      WellStatusStyle.iconFor(status),
                      size: 16,
                      color: accentColor,
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        statusNote!,
                        style: theme.textTheme.labelMedium?.copyWith(
                          color: accentColor,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],

            const SizedBox(height: 14),

            Row(
              children: [
                Expanded(
                  child: _StatPill(
                    label: 'Min',
                    value: stats == null
                        ? '--'
                        : '${stats.min.toStringAsFixed(2)} $unit',
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: _StatPill(
                    label: 'Ortalama',
                    value: stats == null
                        ? '--'
                        : '${stats.average.toStringAsFixed(2)} $unit',
                    highlightedColor: accentColor,
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: _StatPill(
                    label: 'Max',
                    value: stats == null
                        ? '--'
                        : '${stats.max.toStringAsFixed(2)} $unit',
                  ),
                ),
              ],
            ),
            const SizedBox(height: 18),

            SizedBox(
              height: 225,
              child: TimeSeriesChart(
                points: points,
                unit: unit,
                lineColor: accentColor,
                isCompact: false,
                warningThreshold: warningThreshold,
                criticalThreshold: criticalThreshold,
                thresholdDirection: thresholdDirection,
                warningThresholdLabel: warningLabel,
                criticalThresholdLabel: criticalLabel,
                fixedWindowDuration: isLiveMode ? liveWindowDuration : null,
                showSeconds: showSeconds,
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
                    isLiveMode
                        ? 'Grafik her saniye sola kayar; değer incelemek için dokunun.'
                        : 'Saat ve değeri incelemek için grafik üzerinde dokunun veya kaydırın.',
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
