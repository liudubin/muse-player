import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/app_dependencies.dart';
import '../../app/providers.dart';
import '../../data/db/database.dart' show RadioStationRowMapper;
import '../../data/radio/radio_browser_api.dart';
import '../../domain/radio_station.dart';

final radioBrowserApiProvider = Provider<RadioBrowserApi>((ref) {
  final api = RadioBrowserApi();
  ref.onDispose(api.close);
  return api;
});

/// 收藏的电台，按收藏先后排。
final favoriteStationsProvider = StreamProvider<List<RadioStation>>((ref) {
  final db = ref.watch(depsProvider).db;
  return db.watchRadioStations().map(
    (rows) => [for (final row in rows) row.toDomain()],
  );
});

/// 目录里常见的几个标签。它们是检索词，按原文显示，翻译了就对不上。
const kRadioTags = [
  'pop',
  'news',
  'rock',
  'jazz',
  'classical',
  'electronic',
  'chinese',
  'talk',
];

/// 电台目录浏览的状态：选中的标签、搜索词，以及对应的结果。
class RadioCatalogState {
  const RadioCatalogState({this.selectedTag, this.query, this.stations});

  final String? selectedTag;

  /// 非空表示现在展示的是搜索结果。
  final String? query;

  /// 还没请求过时为空。
  final AsyncValue<List<RadioStation>>? stations;

  static const empty = RadioCatalogState();
}

class RadioCatalogNotifier extends Notifier<RadioCatalogState> {
  @override
  RadioCatalogState build() => RadioCatalogState.empty;

  RadioBrowserApi get _api => ref.read(radioBrowserApiProvider);

  Future<void> browseTag(String tag) async {
    state = RadioCatalogState(selectedTag: tag, stations: const AsyncLoading());
    try {
      final stations = await _api.search(tag: tag);
      state = RadioCatalogState(
        selectedTag: tag,
        stations: AsyncData(stations),
      );
    } on RadioBrowserException catch (error, stackTrace) {
      state = RadioCatalogState(
        selectedTag: tag,
        stations: AsyncError(error, stackTrace),
      );
    }
  }

  Future<void> search(String text) {
    final query = text.trim();
    if (query.isEmpty) {
      return Future<void>.value();
    }
    return _search(query);
  }

  Future<void> _search(String query) async {
    state = RadioCatalogState(query: query, stations: const AsyncLoading());
    try {
      final stations = await _api.search(name: query);
      state = RadioCatalogState(query: query, stations: AsyncData(stations));
    } on RadioBrowserException catch (error, stackTrace) {
      state = RadioCatalogState(
        query: query,
        stations: AsyncError(error, stackTrace),
      );
    }
  }

  /// 上一次请求失败后再来一次。
  Future<void> retry() {
    final query = state.query;
    if (query != null) {
      return _search(query);
    }
    final tag = state.selectedTag;
    if (tag != null) {
      return browseTag(tag);
    }
    return Future<void>.value();
  }

  /// 清掉搜索结果，回到还没请求的状态。
  void clear() {
    state = RadioCatalogState.empty;
  }
}

final radioCatalogProvider =
    NotifierProvider<RadioCatalogNotifier, RadioCatalogState>(
      RadioCatalogNotifier.new,
    );

/// 收藏与取消收藏。取消收藏后把那台电台返回出来，方便界面提供「撤销」。
Future<RadioStation?> toggleFavorite(
  AppDependencies deps,
  RadioStation station, {
  required DateTime now,
}) async {
  final existing = await deps.db.radioStationByUuid(station.uuid);
  if (existing != null) {
    await deps.db.removeRadioStation(station.uuid);
    return station;
  }
  await deps.db.saveRadioStation(station, addedAt: now);
  return null;
}

Future<void> favorite(
  AppDependencies deps,
  RadioStation station, {
  required DateTime now,
}) {
  return deps.db.saveRadioStation(station, addedAt: now);
}
