import 'package:material_ui/material_ui.dart';

import 'config.dart';
import 'models.dart';
import 'theme.dart';

/// Series cover with a graceful placeholder: the catalogue is served from a
/// home server, so a missing or slow image must never leave a hole in the grid.
class Cover extends StatelessWidget {
  const Cover({
    super.key,
    required this.series,
    required this.baseUrl,
    this.size,
    this.radius = 16,
    this.uriOverride,
  });

  final Series series;
  final String baseUrl;
  final double? size;
  final double radius;

  /// Show this art instead of the series' own. Used where a screen is about one
  /// kanda/parva (Continue listening) and must carry that book's cover.
  final Uri? uriOverride;

  @override
  Widget build(BuildContext context) {
    final p = Pal.of(context);
    final uri = uriOverride ?? series.coverUri(baseUrl);
    final radiusValue = BorderRadius.circular(radius);

    final placeholder = Container(
      decoration: BoxDecoration(
        borderRadius: radiusValue,
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [p.surface3, p.surface2],
        ),
        border: Border.all(color: p.line),
      ),
      alignment: Alignment.center,
      child: Text(
        Config.brandMark,
        style: T.display(size != null ? size! * 0.34 : 26, color: p.ink3, wght: 600),
      ),
    );

    return SizedBox(
      width: size,
      height: size,
      child: ClipRRect(
        borderRadius: radiusValue,
        child: uri == null
            ? placeholder
            : Image.network(
                uri.toString(),
                fit: BoxFit.cover,
                width: size,
                height: size,
                gaplessPlayback: true,
                errorBuilder: (_, _, _) => placeholder,
                loadingBuilder: (context, child, progress) {
                  if (progress == null) return child;
                  return Stack(
                    fit: StackFit.expand,
                    children: [
                      placeholder,
                      Align(
                        alignment: Alignment.bottomCenter,
                        child: LinearProgressIndicator(
                          value: progress.expectedTotalBytes == null
                              ? null
                              : progress.cumulativeBytesLoaded /
                                    progress.expectedTotalBytes!,
                          minHeight: 2,
                          backgroundColor: Colors.transparent,
                        ),
                      ),
                    ],
                  );
                },
              ),
      ),
    );
  }
}

/// Small uppercase label above a group of content.
class SectionTitle extends StatelessWidget {
  const SectionTitle(this.text, {super.key, this.trailing});

  final String text;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final p = Pal.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 22, 20, 12),
      child: Row(
        children: [
          Expanded(
            child: Text(
              text.toUpperCase(),
              style: T.body(11.5, color: p.ink3, wght: 620, spacing: 1.3),
            ),
          ),
          ?trailing,
        ],
      ),
    );
  }
}

class Pill extends StatelessWidget {
  const Pill({
    super.key,
    required this.label,
    this.icon,
    this.active = false,
    this.onTap,
    this.color,
  });

  final String label;
  final IconData? icon;
  final bool active;
  final VoidCallback? onTap;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final p = Pal.of(context);
    final tint = color ?? p.ink2;
    return Material(
      color: active ? p.accentSoft : p.surface2,
      borderRadius: BorderRadius.circular(999),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(999),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 8),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(999),
            border: Border.all(color: active ? p.accent.withValues(alpha: 0.4) : p.line),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (icon != null) ...[
                Icon(icon, size: 15, color: active ? p.accentText : tint),
                const SizedBox(width: 6),
              ],
              Text(
                label,
                style: T.body(13, color: active ? p.accentText : tint, wght: 540),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class StatusChip extends StatelessWidget {
  const StatusChip({super.key, required this.status, required this.label});

  final String status;
  final String label;

  @override
  Widget build(BuildContext context) {
    final p = Pal.of(context);
    final (Color fg, Color bg) = switch (status) {
      'added' => (p.good, p.goodSoft),
      'accepted' => (p.info, p.infoSoft),
      'declined' => (p.over, p.over.withValues(alpha: 0.14)),
      _ => (p.accentText, p.accentSoft),
    };
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(999)),
      child: Text(label, style: T.body(12, color: fg, wght: 560)),
    );
  }
}

class EmptyState extends StatelessWidget {
  const EmptyState({
    super.key,
    required this.message,
    this.icon = Icons.inbox_outlined,
    this.action,
  });

  final String message;
  final IconData icon;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    final p = Pal.of(context);
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 36, vertical: 48),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 64,
              height: 64,
              decoration: BoxDecoration(color: p.surface2, shape: BoxShape.circle),
              child: Icon(icon, color: p.ink3, size: 28),
            ),
            const SizedBox(height: 16),
            Text(
              message,
              textAlign: TextAlign.center,
              style: T.body(14.5, color: p.ink2, height: 1.5),
            ),
            if (action != null) ...[const SizedBox(height: 18), action!],
          ],
        ),
      ),
    );
  }
}

class ErrorNote extends StatelessWidget {
  const ErrorNote({super.key, required this.message, this.onRetry, this.retryLabel});

  final String message;
  final VoidCallback? onRetry;
  final String? retryLabel;

  @override
  Widget build(BuildContext context) {
    final p = Pal.of(context);
    return Container(
      margin: const EdgeInsets.fromLTRB(20, 12, 20, 4),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: p.over.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: p.over.withValues(alpha: 0.3)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(Icons.error_outline, size: 18, color: p.over),
          const SizedBox(width: 10),
          Expanded(child: Text(message, style: T.body(13.5, color: p.ink, height: 1.45))),
          if (onRetry != null)
            TextButton(
              onPressed: onRetry,
              child: Text(retryLabel ?? 'Retry'),
            ),
        ],
      ),
    );
  }
}

/// Thin progress line used under cover art and episode rows.
class ProgressLine extends StatelessWidget {
  const ProgressLine({super.key, required this.value, this.height = 3});

  /// Null animates an indeterminate line, for a download of unknown size.
  final double? value;
  final double height;

  @override
  Widget build(BuildContext context) {
    final p = Pal.of(context);
    return ClipRRect(
      borderRadius: BorderRadius.circular(999),
      child: LinearProgressIndicator(
        value: value?.clamp(0.0, 1.0),
        minHeight: height,
        backgroundColor: p.lineStrong,
        valueColor: AlwaysStoppedAnimation<Color>(p.accent),
      ),
    );
  }
}
