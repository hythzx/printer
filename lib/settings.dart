import 'dart:convert';
import 'api.dart';

class PrintSettings {
  String printer = '';
  String sides = 'one-sided', paper = 'A4', media = 'plain', orientation = 'auto';
  String range = '', scaling = 'fit';
  bool color = false;
  int copies = 1, numberUp = 1;
  Json driver = {};
  void apply(Json s) {
    printer = s['printerUri'] as String? ?? printer;
    sides = s['duplex'] as String? ?? 'one-sided';
    paper = s['paperSize'] as String? ?? 'A4';
    media = s['paperType'] as String? ?? 'plain';
    orientation = s['orientation'] as String? ?? 'auto';
    color = s['isColor'] == true;
    copies = (s['copies'] as int? ?? 1).clamp(1,99).toInt();
    numberUp = s['numberUp'] as int? ?? 1;
    scaling = s['printScaling'] as String? ?? 'fit';
    if (scaling == 'custom') scaling = (s['scalePercent'] ?? 100).toString();
    driver = Map<String,dynamic>.from(s['driverOptions'] as Map? ?? {});
    range = '';
  }
  Json snapshot() => {'printerUri': printer, 'duplex': sides, 'paperSize': paper,
    'paperType': media, 'orientation': orientation, 'isColor': color,
    'copies': copies, 'numberUp': numberUp, 'printScaling': scaling, 'driverOptions': driver};
  Json form() => {'printer': printer, 'sides': sides, 'paper_size': paper,
    'paper_type': media, 'orientation': orientation, 'color': color.toString(),
    'copies': copies.toString(), 'number_up': numberUp.toString(),
    'print_scaling': scaling, 'page_range': range, 'driver_options': jsonEncode(driver)};
}
