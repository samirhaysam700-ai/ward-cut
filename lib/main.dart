import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'app.dart';
import 'features/rendering/data/export_service.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  ExportService.initForegroundTask();
  runApp(const ProviderScope(child: WardCutApp()));
}
