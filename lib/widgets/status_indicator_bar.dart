import 'package:flutter/material.dart';

import '../models/sensor_models.dart';

/// [WellStatus] seviyeleri için tema uyumlu renk ve ikon yardımcıları.
class WellStatusStyle {
  const WellStatusStyle._();

  /// Duruma göre ana vurgu rengini döndürür:
  /// - Normal -> Yeşil
  /// - Uyarı  -> Turuncu/Amber
  /// - Kritik -> Kırmızı
  static Color colorFor(WellStatus status, ColorScheme colorScheme, Brightness brightness) {
    final isDark = brightness == Brightness.dark;
    return switch (status) {
      WellStatus.normal =>
        isDark ? const Color(0xFF4ADE80) : const Color(0xFF16A34A),
      WellStatus.warning =>
        isDark ? const Color(0xFFFBBF24) : const Color(0xFFD97706),
      WellStatus.critical => colorScheme.error,
    };
  }

  /// Duruma uygun Material ikonunu döndürür.
  static IconData iconFor(WellStatus status) {
    return switch (status) {
      WellStatus.normal => Icons.check_circle_outline_rounded,
      WellStatus.warning => Icons.warning_amber_rounded,
      WellStatus.critical => Icons.dangerous_outlined,
    };
  }

  /// Duruma göre kısa açıklama mesajı üretir.
  static String summaryFor(WellStatus status) {
    return switch (status) {
      WellStatus.normal => 'Tüm sensör değerleri güvenli çalışma aralığında',
      WellStatus.warning => 'Uyarı eşiği aşıldı — su seviyesi veya akım takipte',
      WellStatus.critical => 'Kritik eşik ihlali! Pompa koruma alarmı aktif',
    };
  }
}

/// Tek bakışta 3 seviyeyi (`Normal` / `Uyarı` / `Kritik`) yan yana gösteren
/// ve aktif durumu rengiyle vurgulayan canlı durum göstergesi bileşeni.
class StatusIndicatorBar extends StatelessWidget {
  const StatusIndicatorBar({
    super.key,
    required this.status,
    required this.subtitle,
    this.isLive = true,
  });

  final WellStatus status;
  final String subtitle;
  final bool isLive;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final activeColor = WellStatusStyle.colorFor(
      status,
      colorScheme,
      theme.brightness,
    );

    return AnimatedContainer(
      duration: const Duration(milliseconds: 280),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: activeColor.withValues(alpha: 0.10),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: activeColor.withValues(alpha: 0.45),
          width: 1.4,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                WellStatusStyle.iconFor(status),
                color: activeColor,
                size: 22,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Durum: ${status.label}',
                      style: theme.textTheme.titleSmall?.copyWith(
                        color: activeColor,
                        fontWeight: FontWeight.w800,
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
              _LiveBadge(isLive: isLive, color: activeColor),
            ],
          ),
          const SizedBox(height: 12),

          // 3 kademeli görsel durum çubuğu: Normal | Uyarı | Kritik
          Row(
            children: WellStatus.values.map((level) {
              final isSelected = level == status;
              final levelColor = WellStatusStyle.colorFor(
                level,
                colorScheme,
                theme.brightness,
              );

              return Expanded(
                child: Padding(
                  padding: EdgeInsets.only(
                    right: level == WellStatus.critical ? 0 : 8,
                  ),
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 240),
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    decoration: BoxDecoration(
                      color: isSelected
                          ? levelColor
                          : colorScheme.surface.withValues(alpha: 0.65),
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(
                        color: isSelected
                            ? levelColor
                            : colorScheme.outlineVariant.withValues(alpha: 0.55),
                      ),
                    ),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Container(
                          width: 7,
                          height: 7,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: isSelected
                                ? Colors.white
                                : levelColor.withValues(alpha: 0.7),
                          ),
                        ),
                        const SizedBox(width: 6),
                        Text(
                          level.label,
                          style: theme.textTheme.labelMedium?.copyWith(
                            color: isSelected
                                ? Colors.white
                                : colorScheme.onSurfaceVariant,
                            fontWeight:
                                isSelected ? FontWeight.w800 : FontWeight.w500,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              );
            }).toList(growable: false),
          ),
        ],
      ),
    );
  }
}

/// Kartlarda ve başlıkta kullanılan kompakt 3 kademeli durum rozeti.
class StatusBadgeChip extends StatelessWidget {
  const StatusBadgeChip({
    super.key,
    required this.status,
  });

  final WellStatus status;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final fgColor = WellStatusStyle.colorFor(
      status,
      theme.colorScheme,
      theme.brightness,
    );

    return AnimatedContainer(
      duration: const Duration(milliseconds: 240),
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
      decoration: BoxDecoration(
        color: fgColor.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: fgColor.withValues(alpha: 0.35)),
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
            status.label,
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

class _LiveBadge extends StatelessWidget {
  const _LiveBadge({
    required this.isLive,
    required this.color,
  });

  final bool isLive;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final badgeColor = isLive ? color : theme.colorScheme.onSurfaceVariant;

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: badgeColor.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 7,
            height: 7,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: badgeColor,
            ),
          ),
          const SizedBox(width: 5),
          Text(
            isLive ? 'CANLI' : 'DURAKLATILDI',
            style: theme.textTheme.labelSmall?.copyWith(
              color: badgeColor,
              fontWeight: FontWeight.w800,
              letterSpacing: 0.4,
            ),
          ),
        ],
      ),
    );
  }
}
