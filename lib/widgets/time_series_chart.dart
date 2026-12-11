import 'dart:math' as math;

import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';

import '../models/sensor_models.dart';

/// Eşik karşılaştırma yönü:
/// - [ThresholdDirection.below]: Değer eşiğin ALTINA düştüğünde kritik (örn. su seviyesi).
/// - [ThresholdDirection.above]: Değer eşiğin ÜSTÜNE çıktığında kritik (örn. motor akımı).
enum ThresholdDirection { below, above }

/// `fl_chart` tabanlı, yeniden kullanılabilir zaman serisi grafik bileşeni.
///
/// X ekseninde dizi indeksi (0, 1, 2...) yerine gerçek Unix epoch zaman damgası
/// (`timestamp.millisecondsSinceEpoch`) kullanır. Böylece ileride düzensiz
/// aralıklı IoT/MQTT paketleri geldiğinde zaman ölçeği bozulmaz.
class TimeSeriesChart extends StatelessWidget {
  const TimeSeriesChart({
    super.key,
    required this.points,
    required this.unit,
    required this.lineColor,
    this.isCompact = false,
    this.warningThreshold,
    this.thresholdDirection = ThresholdDirection.below,
    this.thresholdLabel,
  });

  /// Çizilecek kronolojik sensör noktaları.
  final List<SensorPoint> points;

  /// Ölçüm birimi (örn. `m`, `A`).
  final String unit;

  /// Ana çizgi ve dolgu rengi.
  final Color lineColor;

  /// `true` ise ana panel kartları için mini sparkline modunda çizilir
  /// (eksenler, grid, noktalar ve tooltip gizlenir).
  /// `false` ise detay ekranı için eksenli, eşik çizgili ve interaktif mod açılır.
  final bool isCompact;

  /// Kritik eşik değeri. Yalnızca `isCompact == false` iken kesikli kırmızı
  /// yatay çizgi (`HorizontalLine`) olarak çizilir.
  final double? warningThreshold;

  /// Kritik nokta vurgusunun eşik altı mı yoksa eşik üstü mü olduğunu belirler.
  final ThresholdDirection thresholdDirection;

  /// Eşik çizgisi üzerinde gösterilecek kısa etiket (boş bırakılırsa otomatik üretilir).
  final String? thresholdLabel;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    if (points.isEmpty) {
      return Center(
        child: Text(
          'Seçili aralıkta veri bulunmuyor',
          style: theme.textTheme.bodySmall?.copyWith(
            color: colorScheme.onSurfaceVariant,
          ),
        ),
      );
    }

    // Düzensiz sırayla gelebilecek dış verileri garantiye almak için zamana göre sırala.
    final sortedPoints = List<SensorPoint>.of(points)
      ..sort((a, b) => a.timestamp.compareTo(b.timestamp));

    // X EKSENİ HESABI (Epoch ms):
    // Her noktanın X koordinatı, indeks yerine gerçek zaman damgasının milisaniye
    // karşılığıdır. Bu sayede 15 dk ile 1 saat arasındaki zaman boşluğu grafikte
    // gerçek oranıyla görünür.
    var minX = sortedPoints.first.timestamp.millisecondsSinceEpoch.toDouble();
    var maxX = sortedPoints.last.timestamp.millisecondsSinceEpoch.toDouble();

    // Tek nokta gelmesi durumunda fl_chart'ta 0 genişlik hatasını önlemek için
    // +/- 30 dakikalık güvenlik payı eklenir.
    if ((maxX - minX).abs() < 1) {
      const thirtyMinutesMs = 30 * 60 * 1000.0;
      minX -= thirtyMinutesMs;
      maxX += thirtyMinutesMs;
    }

    // Y EKSENİ DİNAMİK SINIR HESABI:
    // Verideki en küçük ve en büyük değerler bulunur; tam grafik modunda
    // kritik eşik çizgisinin kadraj dışına taşmaması için eşik değeri de dahil edilir.
    final yBounds = _calculateYAxisBounds(sortedPoints);
    final xInterval = _calculateTimeIntervalMs(maxX - minX);

    final spots = sortedPoints
        .map(
          (point) => FlSpot(
            point.timestamp.millisecondsSinceEpoch.toDouble(),
            point.value,
          ),
        )
        .toList(growable: false);

    return LineChart(
      LineChartData(
        minX: minX,
        maxX: maxX,
        minY: yBounds.minY,
        maxY: yBounds.maxY,
        clipData: const FlClipData.all(),
        gridData: _buildGridData(colorScheme, yBounds.interval),
        borderData: FlBorderData(
          show: !isCompact,
          border: Border(
            left: BorderSide(
              color: colorScheme.outlineVariant.withValues(alpha: 0.7),
            ),
            bottom: BorderSide(
              color: colorScheme.outlineVariant.withValues(alpha: 0.7),
            ),
          ),
        ),
        titlesData: _buildTitlesData(
          theme: theme,
          minX: minX,
          maxX: maxX,
          xInterval: xInterval,
          yInterval: yBounds.interval,
        ),
        extraLinesData: _buildThresholdLines(theme),
        lineTouchData: _buildTouchData(theme),
        lineBarsData: [
          LineChartBarData(
            spots: spots,
            isCurved: true,
            curveSmoothness: 0.25,
            preventCurveOverShooting: true,
            color: lineColor,
            barWidth: isCompact ? 2.2 : 2.8,
            isStrokeCapRound: true,
            dotData: _buildDotData(colorScheme),
            belowBarData: BarAreaData(
              show: true,
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [
                  lineColor.withValues(alpha: isCompact ? 0.24 : 0.22),
                  lineColor.withValues(alpha: 0.0),
                ],
              ),
            ),
          ),
        ],
      ),
      duration: const Duration(milliseconds: 250),
    );
  }

  /// Verinin min/max aralığına göre dinamik alt/üst boşluklu Y ekseni sınırları üretir.
  _YAxisBounds _calculateYAxisBounds(List<SensorPoint> sortedPoints) {
    var rawMin = sortedPoints.first.value;
    var rawMax = sortedPoints.first.value;

    for (final point in sortedPoints) {
      if (point.value < rawMin) rawMin = point.value;
      if (point.value > rawMax) rawMax = point.value;
    }

    // Tam görünümde kırmızı eşik çizgisi her zaman görünür kalsın.
    if (!isCompact && warningThreshold != null) {
      rawMin = math.min(rawMin, warningThreshold!);
      rawMax = math.max(rawMax, warningThreshold!);
    }

    final span = rawMax - rawMin;
    // Tüm noktalar aynıysa (span == 0) grafik düz çizgi olarak ortalansın.
    final padding = span < 0.001
        ? math.max(1.0, rawMax.abs() * 0.15)
        : span * (isCompact ? 0.15 : 0.20);

    // Su seviyesi ve akım fiziksel olarak negatif olmadığı için 0 altına taşırılmaz.
    final minY = rawMin >= 0 ? math.max(0.0, rawMin - padding) : rawMin - padding;
    final maxY = rawMax + padding;
    final interval = _niceStep((maxY - minY) / 4);

    return _YAxisBounds(minY: minY, maxY: maxY, interval: interval);
  }

  /// Toplam zaman aralığına göre X ekseni için okunaklı saat adımı (ms) seçer.
  double _calculateTimeIntervalMs(double spanMs) {
    const minuteMs = 60 * 1000.0;
    const hourMs = 60 * minuteMs;

    if (spanMs <= 2 * hourMs) return 30 * minuteMs;
    if (spanMs <= 6 * hourMs) return 2 * hourMs;
    if (spanMs <= 12 * hourMs) return 3 * hourMs;
    if (spanMs <= 24 * hourMs) return 4 * hourMs;
    return 6 * hourMs;
  }

  /// Y ekseni etiketlerinin temiz adımlarla (0.5, 1, 2, 5...) görünmesini sağlar.
  double _niceStep(double rawStep) {
    if (rawStep <= 0) return 1.0;
    final magnitude = math.pow(10, (math.log(rawStep) / math.ln10).floor());
    final normalized = rawStep / magnitude;

    final double niceFactor;
    if (normalized <= 1.0) {
      niceFactor = 1.0;
    } else if (normalized <= 2.0) {
      niceFactor = 2.0;
    } else if (normalized <= 2.5) {
      niceFactor = 2.5;
    } else if (normalized <= 5.0) {
      niceFactor = 5.0;
    } else {
      niceFactor = 10.0;
    }
    return niceFactor * magnitude;
  }

  FlGridData _buildGridData(ColorScheme colorScheme, double yInterval) {
    if (isCompact) {
      return const FlGridData(show: false);
    }
    return FlGridData(
      show: true,
      drawVerticalLine: false,
      horizontalInterval: yInterval,
      getDrawingHorizontalLine: (_) => FlLine(
        color: colorScheme.outlineVariant.withValues(alpha: 0.45),
        strokeWidth: 1,
        dashArray: const [4, 4],
      ),
    );
  }

  FlTitlesData _buildTitlesData({
    required ThemeData theme,
    required double minX,
    required double maxX,
    required double xInterval,
    required double yInterval,
  }) {
    if (isCompact) {
      return const FlTitlesData(show: false);
    }

    final labelStyle = theme.textTheme.labelSmall?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
      fontWeight: FontWeight.w500,
    );

    return FlTitlesData(
      topTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
      rightTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
      leftTitles: AxisTitles(
        sideTitles: SideTitles(
          showTitles: true,
          reservedSize: 46,
          interval: yInterval,
          getTitlesWidget: (value, meta) {
            // Üst/alt uç değerler komşu etiketle çakışmaması için gizlenir.
            if (value == meta.min || value == meta.max) {
              return const SizedBox.shrink();
            }
            return SideTitleWidget(
              meta: meta,
              space: 8,
              child: Text(
                value.toStringAsFixed(1),
                style: labelStyle,
              ),
            );
          },
        ),
      ),
      bottomTitles: AxisTitles(
        sideTitles: SideTitles(
          showTitles: true,
          reservedSize: 30,
          interval: xInterval,
          getTitlesWidget: (value, meta) {
            // Kenar etiketleri (minX/maxX) bir sonraki saat etiketine çok
            // yakınsa çakışmayı önlemek için çizilmez.
            if (_shouldSkipEdgeTimeLabel(
              value: value,
              minX: minX,
              maxX: maxX,
              interval: xInterval,
            )) {
              return const SizedBox.shrink();
            }

            // EPOCH -> HH:mm DÖNÜŞÜMÜ:
            // Eksen üzerindeki milisaniye değerini yerel DateTime nesnesine
            // çevirip iki haneli saat:dakika biçiminde yazdırıyoruz.
            final timeText = formatEpochToHourMinute(value);

            return SideTitleWidget(
              meta: meta,
              space: 8,
              child: Text(timeText, style: labelStyle),
            );
          },
        ),
      ),
    );
  }

  /// İlk/son zaman damgasının en yakın periyodik etikete üst üste binmesini engeller.
  bool _shouldSkipEdgeTimeLabel({
    required double value,
    required double minX,
    required double maxX,
    required double interval,
  }) {
    if ((value - minX).abs() < 1) {
      final nextAligned = (minX / interval).ceil() * interval;
      return (nextAligned - minX) < interval * 0.45;
    }
    if ((value - maxX).abs() < 1) {
      final prevAligned = (maxX / interval).floor() * interval;
      return (maxX - prevAligned) < interval * 0.45;
    }
    return false;
  }

  ExtraLinesData _buildThresholdLines(ThemeData theme) {
    if (isCompact || warningThreshold == null) {
      return const ExtraLinesData();
    }

    final errorColor = theme.colorScheme.error;
    final labelText =
        thresholdLabel ?? 'Kritik Eşik: ${warningThreshold!.toStringAsFixed(1)} $unit';

    return ExtraLinesData(
      horizontalLines: [
        HorizontalLine(
          y: warningThreshold!,
          color: errorColor.withValues(alpha: 0.9),
          strokeWidth: 1.6,
          dashArray: const [6, 4],
          label: HorizontalLineLabel(
            show: true,
            alignment: Alignment.topRight,
            padding: const EdgeInsets.only(right: 6, bottom: 4),
            style: theme.textTheme.labelSmall?.copyWith(
              color: errorColor,
              fontWeight: FontWeight.w700,
            ),
            labelResolver: (_) => labelText,
          ),
        ),
      ],
    );
  }

  FlDotData _buildDotData(ColorScheme colorScheme) {
    if (isCompact) {
      return const FlDotData(show: false);
    }

    // Tam grafik modunda yalnızca kritik eşiği ihlal eden noktaları kırmızı
    // nokta olarak vurgula; böylece anomali anları tek bakışta seçilir.
    return FlDotData(
      show: true,
      checkToShowDot: (spot, _) => _isPointCritical(spot.y),
      getDotPainter: (spot, _, _, _) => FlDotCirclePainter(
        radius: 3.6,
        color: colorScheme.error,
        strokeWidth: 1.5,
        strokeColor: colorScheme.surface,
      ),
    );
  }

  LineTouchData _buildTouchData(ThemeData theme) {
    if (isCompact) {
      return const LineTouchData(enabled: false);
    }

    final colorScheme = theme.colorScheme;

    return LineTouchData(
      enabled: true,
      handleBuiltInTouches: true,
      touchSpotThreshold: 24,
      getTouchedSpotIndicator: (_, spotIndexes) {
        return spotIndexes.map((_) {
          return TouchedSpotIndicatorData(
            FlLine(
              color: lineColor.withValues(alpha: 0.45),
              strokeWidth: 1.5,
              dashArray: const [4, 4],
            ),
            FlDotData(
              show: true,
              getDotPainter: (spot, _, _, _) {
                final dotColor =
                    _isPointCritical(spot.y) ? colorScheme.error : lineColor;
                return FlDotCirclePainter(
                  radius: 5,
                  color: dotColor,
                  strokeWidth: 2,
                  strokeColor: colorScheme.surface,
                );
              },
            ),
          );
        }).toList(growable: false);
      },
      touchTooltipData: LineTouchTooltipData(
        fitInsideHorizontally: true,
        fitInsideVertically: true,
        tooltipPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        getTooltipColor: (_) => colorScheme.inverseSurface,
        getTooltipItems: (touchedSpots) {
          return touchedSpots.map((spot) {
            final timeText = formatEpochToHourMinute(spot.x);
            final valueText = '${spot.y.toStringAsFixed(1)} $unit';
            return LineTooltipItem(
              '$timeText\n',
              TextStyle(
                color: colorScheme.onInverseSurface.withValues(alpha: 0.78),
                fontSize: 11,
                fontWeight: FontWeight.w500,
              ),
              children: [
                TextSpan(
                  text: valueText,
                  style: TextStyle(
                    color: colorScheme.onInverseSurface,
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
            );
          }).toList(growable: false);
        },
      ),
    );
  }

  bool _isPointCritical(double value) {
    final threshold = warningThreshold;
    if (threshold == null) return false;
    return switch (thresholdDirection) {
      ThresholdDirection.below => value < threshold,
      ThresholdDirection.above => value > threshold,
    };
  }

  /// Epoch milisaniye değerini `HH:mm` saat formatına dönüştürür.
  static String formatEpochToHourMinute(double epochMs) {
    final dateTime = DateTime.fromMillisecondsSinceEpoch(epochMs.round());
    final hour = dateTime.hour.toString().padLeft(2, '0');
    final minute = dateTime.minute.toString().padLeft(2, '0');
    return '$hour:$minute';
  }
}

class _YAxisBounds {
  const _YAxisBounds({
    required this.minY,
    required this.maxY,
    required this.interval,
  });

  final double minY;
  final double maxY;
  final double interval;
}
