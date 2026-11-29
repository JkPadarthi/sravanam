import 'package:material_ui/material_ui.dart';

import 'models.dart';
import 'strings.dart';
import 'telugu_titles.dart';
import 'theme.dart';
import 'widgets.dart';

/// Grid tile: square cover, title, one line of metadata.
class SeriesCard extends StatelessWidget {
  const SeriesCard({
    super.key,
    required this.series,
    required this.baseUrl,
    required this.onTap,
  });

  final Series series;
  final String baseUrl;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final p = Pal.of(context);
    final s = context.s;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          AspectRatio(
            aspectRatio: 1,
            child: Cover(series: series, baseUrl: baseUrl, radius: 18),
          ),
          const SizedBox(height: 9),
          Text(
            seriesTitle(series.title, s.lang),
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: T.display(14.5, color: p.ink, wght: 600, spacing: -0.2, height: 1.22),
          ),
          const SizedBox(height: 3),
          Text(
            episodeCount(s, series.itemCount),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: T.body(11.5, color: p.ink3),
          ),
        ],
      ),
    );
  }
}
