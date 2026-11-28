import 'package:flutter/widgets.dart';
import 'app.dart';
export 'app.dart' show DwellioApp;

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const DwellioApp());
}
