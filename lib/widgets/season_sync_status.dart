import 'package:flutter/material.dart';

class SeasonSyncStatus extends StatelessWidget {
  final String? lastUpdated;
  final bool isSynced;

  const SeasonSyncStatus({
    super.key,
    required this.lastUpdated,
    this.isSynced = true,
  });

  static String formatLastUpdated(String? raw) {
    if (raw == null || raw.trim().isEmpty) {
      return 'Обновлено: нет данных';
    }

    final trimmed = raw.trim();
    final isoCandidate = trimmed.replaceFirst(' ', 'T');
    final utcCandidate =
        isoCandidate.endsWith('Z') ? isoCandidate : '${isoCandidate}Z';
    final parsed =
        (DateTime.tryParse(utcCandidate) ?? DateTime.tryParse(isoCandidate))
            ?.toLocal();

    if (parsed == null) {
      return 'Обновлено: $trimmed';
    }

    String twoDigits(int n) => n.toString().padLeft(2, '0');
    final day = twoDigits(parsed.day);
    final month = twoDigits(parsed.month);
    final hour = twoDigits(parsed.hour);
    final minute = twoDigits(parsed.minute);

    return 'Обновлено: $day.$month в $hour:$minute';
  }

  @override
  Widget build(BuildContext context) {
    final badgeText = isSynced ? 'SYNCED' : 'OFFLINE';
    final badgeColor = isSynced ? const Color(0xFF4ADE80) : Colors.amber;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.end,
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
          decoration: BoxDecoration(
            color: badgeColor.withValues(alpha: 0.16),
            borderRadius: BorderRadius.circular(8),
            border: Border.all(color: badgeColor.withValues(alpha: 0.45)),
          ),
          child: Text(
            badgeText,
            style: TextStyle(
              color: badgeColor,
              fontSize: 11,
              fontWeight: FontWeight.w700,
              letterSpacing: 0.6,
            ),
          ),
        ),
        const SizedBox(height: 6),
        Text(
          formatLastUpdated(lastUpdated),
          style: TextStyle(
            color: Colors.white.withValues(alpha: 0.75),
            fontSize: 11,
            fontWeight: FontWeight.w400,
          ),
        ),
      ],
    );
  }
}
