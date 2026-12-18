import 'dart:math' as math;

import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';

import '../models/sensor_models.dart';

/// Eşik karşılaştırma yönü:
/// - [ThresholdDirection.below]: Değer eşiğin ALTINA düştüğünde risk artar (su seviyesi).
/// - [ThresholdDirection.above]: Değer eşiğin ÜSTÜNE çıktığında risk artar (motor akımı).
enum ThresholdDirection { below, above }

/// `fl_chart` tabanlı, hem geçmiş veriler hem de saniyelik canlı kayan pencere
/// (60 sn) için yeniden kullanılabilir zaman serisi grafik bileşeni.
///
/// X ekseninde dizi indeksi (0, 1, 2...) yerine gerçek Unix epoch zaman damgası
/// (`timestamp.millisecondsSinceEpoch`) kullanır.
class TimeSeriesChart extends StatelessWidget {
  const TimeSeriesChart({
    super.key,
    required this.points,
    required this.unit,
    required this.lineColor,
    this.isCompact = false,
    this.warningThreshold,
    this.criticalThreshold,
    this.thresholdDirection = ThresholdDirection.below,
    this.warningThresholdLabel,
    this.criticalThresholdLabel,
    this.fixedWindowDuration,
    this.showSeconds = false,
  });

  /// Çizilecek kronolojik sensör noktaları.
  final List<SensorPoint> points;

  /// Ölçüm birimi (örn. `m`, `A`).
  final String unit;

  /// Ana çizgi ve alan dolgusu rengi (duruma göre dinamik değiştirilebilir).
  final Color lineColor;

  /// `true` ise ana panel kartları için mini sparkline modunda çizilir.
  /// `false` ise detay ekranı için eksenli, eşik çizgili ve interaktif mod açılır.
  final bool isCompact;

  /// Uyarı eşiği (turuncu kesikli yatay çizgi).
  final double? warningThreshold;

  /// Kritik eşik (kırmızı kesikli yatay çizgi).
  final double? criticalThreshold;

  /// Eşik ihlali yönü (altı mı, üstü mü kritik?).
  final ThresholdDirection thresholdDirection;

  /// Uyarı çizgisi etiketi.
  final String? warningThresholdLabel;

  /// Kritik çizgisi etiketi.
  final String? criticalThresholdLabel;

  /// Verildiğinde (örn. `Duration(seconds: 60)`), X ekseni son ölçümden geriye
  /// doğru sabit genişlikte bir kayan pencere (sliding window) olarak kilitlenir
  /// ve saniyelik güncellemelerde titremesiz (Duration.zero) akar.
  final Duration? fixedWindowDuration;

  /// `true` ise X ekseni ve tooltip `HH:mm:ss`, `false` ise `HH:mm` gösterilir.
  final bool showSeconds;

  bool get _isLiveSlidingWindow => fixedWindowDuration != null;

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

    final sortedPoints = List<SensorPoint>.of(points)
      ..sort((a, b) => a.timestamp.compareTo(b.timestamp));

    // X EKSENİ HESABI (Epoch ms + Kayan Pencere):
    // Canlı modda sabit 60 saniyelik pencere (maxX - 60s .. maxX) kullanılır.
    // Böylece her saniye yeni veri geldikçe grafik sola doğru akıcı biçimde kayar.
    var maxX = sortedPoints.last.timestamp.millisecondsSinceEpoch.toDouble();
    var minX = _isLiveSlidingWindow
        ? maxX - fixedWindowDuration!.inMilliseconds.toDouble()
        : sortedPoints.first.timestamp.millisecondsSinceEpoch.toDouble();

    // Tek nokta gelmesi durumunda fl_chart'ta 0 genişlik hatasını önle.
    if ((maxX - minX).abs() < 1) {
      final fallbackMarginMs =
          showSeconds ? 30 * 1000.0 : 30 * 60 * 1000.0;
      minX -= fallbackMarginMs;
      maxX += fallbackMarginMs;
    }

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
            curveSmoothness: 0.22,
            preventCurveOverShooting: true,
            color: lineColor,
            barWidth: isCompact ? 2.2 : 2.8,
            isStrokeCapRound: true,
            dotData: _buildDotData(colorScheme, lastSpot: spots.last),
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
      // Canlı kayan pencerede animasyon süresi 0 ms yapılarak her saniye
      // çizginin yatayda gerilmeden akıcı kayması sağlanır.
      duration: _isLiveSlidingWindow
          ? Duration.zero
          : const Duration(milliseconds: 240),
    );
  }

  /// Verinin ve eşik çizgilerinin kadraj içinde rahat görünmesi için dinamik
  /// alt/üst paylı Y ekseni sınırları hesaplar.
  _YAxisBounds _calculateYAxisBounds(List<SensorPoint> sortedPoints) {
    var rawMin = sortedPoints.first.value;
    var rawMax = sortedPoints.first.value;

    for (final point in sortedPoints) {
      if (point.value < rawMin) rawMin = point.value;
      if (point.value > rawMax) rawMax = point.value;
    }

    if (!isCompact) {
      if (warningThreshold != null) {
        rawMin = math.min(rawMin, warningThreshold!);
        rawMax = math.max(rawMax, warningThreshold!);
      }
      if (criticalThreshold != null) {
        rawMin = math.min(rawMin, criticalThreshold!);
        rawMax = math.max(rawMax, criticalThreshold!);
      }
    }

    final span = rawMax - rawMin;
    final padding = span < 0.001
        ? math.max(1.0, rawMax.abs() * 0.15)
        : span * (isCompact ? 0.15 : 0.20);

    final minY = rawMin >= 0 ? math.max(0.0, rawMin - padding) : rawMin - padding;
    final maxY = rawMax + padding;
    final interval = _niceStep((maxY - minY) / 4);

    return _YAxisBounds(minY: minY, maxY: maxY, interval: interval);
  }

  /// Zaman penceresine göre okunaklı X ekseni adımını (ms) seçer.
  double _calculateTimeIntervalMs(double spanMs) {
    const secondMs = 1000.0;
    const minuteMs = 60 * secondMs;
    const hourMs = 60 * minuteMs;

    if (spanMs <= 90 * secondMs) return 15 * secondMs;
    if (spanMs <= 5 * minuteMs) return minuteMs;
    if (spanMs <= 2 * hourMs) return 30 * minuteMs;
    if (spanMs <= 6 * hourMs) return 2 * hourMs;
    if (spanMs <= 12 * hourMs) return 3 * hourMs;
    if (spanMs <= 24 * hourMs) return 4 * hourMs;
    return 6 * hourMs;
  }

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
            if (value == meta.min || value == meta.max) {
              return const SizedBox.shrink();
            }
            return SideTitleWidget(
              meta: meta,
              space: 8,
              child: Text(value.toStringAsFixed(1), style: labelStyle),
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
            if (_shouldSkipEdgeTimeLabel(
              value: value,
              minX: minX,
              maxX: maxX,
              interval: xInterval,
            )) {
              return const SizedBox.shrink();
            }

            // EPOCH -> SAAT DÖNÜŞÜMÜ:
            // Canlı modda HH:mm:ss, geçmiş modda HH:mm formatında gösterilir.
            final timeText = showSeconds
                ? formatEpochToHourMinuteSecond(value)
                : formatEpochToHourMinute(value);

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

  bool _shouldSkipEdgeTimeLabel({
    required double value,
    required double minX,
    required double maxX,
    required double interval,
  }) {
    if ((value - minX).abs() < 1) {
      final nextAligned = (minX / interval).ceil() * interval;
      return (nextAligned - minX) < interval * 0.48;
    }
    if ((value - maxX).abs() < 1) {
      final prevAligned = (maxX / interval).floor() * interval;
      return (maxX - prevAligned) < interval * 0.48;
    }
    return false;
  }

  ExtraLinesData _buildThresholdLines(ThemeData theme) {
    if (isCompact) {
      return const ExtraLinesData();
    }

    final isDark = theme.brightness == Brightness.dark;
    final warningColor =
        isDark ? const Color(0xFFFBBF24) : const Color(0xFFD97706);
    final errorColor = theme.colorScheme.error;

    final lines = <HorizontalLine>[];

    if (warningThreshold != null) {
      final label = warningThresholdLabel ??
          'Uyarı: ${warningThreshold!.toStringAsFixed(1)} $unit';
      lines.add(
        HorizontalLine(
          y: warningThreshold!,
          color: warningColor.withValues(alpha: 0.9),
          strokeWidth: 1.4,
          dashArray: const [5, 4],
          label: HorizontalLineLabel(
            show: true,
            alignment: Alignment.topRight,
            padding: const EdgeInsets.only(right: 6, bottom: 2),
            style: theme.textTheme.labelSmall?.copyWith(
              color: warningColor,
              fontWeight: FontWeight.w700,
              fontSize: 10,
            ),
            labelResolver: (_) => label,
          ),
        ),
      );
    }

    if (criticalThreshold != null) {
      final label = criticalThresholdLabel ??
          'Kritik: ${criticalThreshold!.toStringAsFixed(1)} $unit';
      lines.add(
        HorizontalLine(
          y: criticalThreshold!,
          color: errorColor.withValues(alpha: 0.92),
          strokeWidth: 1.6,
          dashArray: const [6, 4],
          label: HorizontalLineLabel(
            show: true,
            alignment: Alignment.topRight,
            padding: const EdgeInsets.only(right: 6, bottom: 2),
            style: theme.textTheme.labelSmall?.copyWith(
              color: errorColor,
              fontWeight: FontWeight.w700,
              fontSize: 10,
            ),
            labelResolver: (_) => label,
          ),
        ),
      );
    }

    return ExtraLinesData(horizontalLines: lines);
  }

  FlDotData _buildDotData(
    ColorScheme colorScheme, {
    required FlSpot lastSpot,
  }) {
    if (isCompact) {
      return const FlDotData(show: false);
    }

    // Canlı 60 sn modunda en güncel noktayı (uç noktayı) canlı işaretçi olarak
    // vurgula; geçmiş modda kritik eşiği aşan tüm noktaları kırmızı işaretle.
    if (_isLiveSlidingWindow) {
      return FlDotData(
        show: true,
        checkToShowDot: (spot, _) => spot.x == lastSpot.x,
        getDotPainter: (_, _, _, _) => FlDotCirclePainter(
          radius: 4.5,
          color: lineColor,
          strokeWidth: 2.2,
          strokeColor: colorScheme.surface,
        ),
      );
    }

    return FlDotData(
      show: true,
      checkToShowDot: (spot, _) => _isPointCritical(spot.y),
      getDotPainter: (_, _, _, _) => FlDotCirclePainter(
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
            final timeText = showSeconds
                ? formatEpochToHourMinuteSecond(spot.x)
                : formatEpochToHourMinute(spot.x);
            final valueText = '${spot.y.toStringAsFixed(2)} $unit';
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
    final threshold = criticalThreshold ?? warningThreshold;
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

  /// Epoch milisaniye değerini canlı mod için `HH:mm:ss` formatına dönüştürür.
  static String formatEpochToHourMinuteSecond(double epochMs) {
    final dateTime = DateTime.fromMillisecondsSinceEpoch(epochMs.round());
    final hour = dateTime.hour.toString().padLeft(2, '0');
    final minute = dateTime.minute.toString().padLeft(2, '0');
    final second = dateTime.second.toString().padLeft(2, '0');
    return '$hour:$minute:$second';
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
