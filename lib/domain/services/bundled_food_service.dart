import 'dart:isolate';

import '../repositories/repositories.dart';
import 'south_indian_food_dataset.dart';

/// What the Integrations page shows for the bundled food dataset.
class BundledFoodStatus {
  const BundledFoodStatus({
    required this.version,
    required this.foodCount,
    required this.available,
  }) : error = null;

  const BundledFoodStatus.failed(this.error)
    : version = null,
      foodCount = 0,
      available = false;

  /// Version of the bundled file. Null when the file could not be read.
  final String? version;

  /// Foods in the bundled file.
  final int foodCount;

  /// True when the dataset is stored on this device, so search works offline.
  final bool available;

  final String? error;
}

/// Loads the bundled food file into the local database. It loads on first
/// use and again only when the file's version differs from the one stored.
/// If the user deletes the dataset, it is not loaded again until the version
/// changes.
class BundledFoodService {
  BundledFoodService({
    required this.foods,
    required this.store,
    required this.readAsset,
  });

  static const versionKey = 'food.bundled_version';

  final FoodRepository foods;
  final KeyValueStore store;
  final Future<String> Function() readAsset;

  Future<BundledFoodStatus> ensureLoaded() async {
    final BundledFoodDataset dataset;
    try {
      final content = await readAsset();
      // Parsing a few hundred records is quick, but it is kept off the UI
      // isolate so the first search does not stutter.
      dataset = await Isolate.run(() => SouthIndianFoodDataset.parse(content));
    } catch (_) {
      return const BundledFoodStatus.failed(
        'The bundled food file could not be read.',
      );
    }

    final version = dataset.info.version ?? '';
    try {
      final stored = await store.read(versionKey);
      if (stored != version) {
        await foods.replaceBundledDataset(dataset.info, dataset.foods);
        await store.write(versionKey, version);
      }
      final present =
          await foods.datasetNamed(SouthIndianFoodDataset.datasetName) != null;
      return BundledFoodStatus(
        version: version,
        foodCount: dataset.foods.length,
        available: present,
      );
    } catch (_) {
      return const BundledFoodStatus.failed(
        'The food dataset could not be saved on this device.',
      );
    }
  }
}
