import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'app/app.dart';
import 'objectbox/objectbox_store.dart';

late ObjectBoxStore globalStore;

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  globalStore = await ObjectBoxStore.create();

  runApp(
    ProviderScope(
      child: const PhotoAIApp(),
    ),
  );
}
