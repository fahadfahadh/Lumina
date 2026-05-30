import 'indexed_photo.dart';

// ignore: depend_on_referenced_packages
import '../objectbox.g.dart';

/// Singleton wrapper around the ObjectBox Store.
class ObjectBoxStore {
  late final Store store;
  late final Box<IndexedPhoto> photoBox;

  ObjectBoxStore._create(this.store) {
    photoBox = store.box<IndexedPhoto>();
  }

  static Future<ObjectBoxStore> create() async {
    final store = await openStore();
    return ObjectBoxStore._create(store);
  }

  void close() => store.close();
}
