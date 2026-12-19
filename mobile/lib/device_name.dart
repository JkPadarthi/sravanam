import 'package:device_info_plus/device_info_plus.dart';

/// A name a person recognises on the "Phones signed in" list: manufacturer +
/// model ("Xiaomi Redmi Note 12"), without saying the brand twice
/// ("samsung SM-A515F", not "samsung samsung SM-A515F").
///
/// Never throws: a phone that will not say gets a plain, stable fallback.
Future<String> readDeviceName() async {
  try {
    final info = await DeviceInfoPlugin().androidInfo;
    return formatDeviceName(info.manufacturer, info.model);
  } on Object {
    return fallbackDeviceName;
  }
}

const String fallbackDeviceName = 'Android phone';

String formatDeviceName(String? manufacturer, String? model) {
  final make = (manufacturer ?? '').trim();
  final mdl = (model ?? '').trim();
  if (make.isEmpty && mdl.isEmpty) return fallbackDeviceName;
  if (mdl.isEmpty) return _cap(make);
  if (make.isEmpty || mdl.toLowerCase().startsWith(make.toLowerCase())) {
    return _clip(mdl);
  }
  return _clip('${_cap(make)} $mdl');
}

String _cap(String s) => s.isEmpty ? s : s[0].toUpperCase() + s.substring(1);

/// The server keeps 100 characters.
String _clip(String s) => s.length <= 100 ? s : s.substring(0, 100);
