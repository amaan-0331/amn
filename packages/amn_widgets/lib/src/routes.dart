import 'package:amn_ui/amn_ui.dart';
import 'package:material_ui/material_ui.dart';

import 'clock_page.dart';
import 'lab_page.dart';
import 'weather_page.dart';

/// Handles `/widget/weather?id=..&mode=add|edit` and `/widget/clock?...`,
/// which `WidgetConfigActivity` opens, and the widget lab at `/widget/lab`.
/// Returns null for any other route.
Route<void>? widgetConfigRoute(RouteSettings settings) {
  final uri = Uri.tryParse(settings.name ?? '');
  if (uri == null || uri.pathSegments.length != 2 || uri.pathSegments.first != 'widget') return null;
  final id = int.tryParse(uri.queryParameters['id'] ?? '') ?? 0;
  final adding = uri.queryParameters['mode'] != 'edit';
  final Widget? page = switch (uri.pathSegments[1]) {
    'weather' => WeatherConfigPage(widgetId: id, adding: adding),
    'clock' => ClockConfigPage(widgetId: id, adding: adding),
    'lab' => WidgetLabPage(query: uri.queryParameters),
    _ => null,
  };
  if (page == null) return null;
  // Pages with a purpose: the sky mutes while they're open.
  return MaterialPageRoute<void>(settings: settings, builder: (_) => DriftMute(child: page));
}
