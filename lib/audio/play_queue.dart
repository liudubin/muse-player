import 'dart:math';

import 'package:collection/collection.dart';

/// 循环模式。
enum RepeatMode { off, all, one }

/// 上一首的结果。
sealed class PreviousDecision {
  const PreviousDecision();
}

/// 当前进度还没过阈值：把当前曲目从头播放。
class RestartCurrent extends PreviousDecision {
  const RestartCurrent();
}

/// 跳到指定位置。
class JumpTo extends PreviousDecision {
  const JumpTo(this.index);

  final int index;
}

/// 已经在第一首且不循环：停在原处。
class StayAtFirst extends PreviousDecision {
  const StayAtFirst();
}

/// 播放队列的纯状态逻辑：不依赖播放器，所有操作都返回新状态。
///
/// [items] 保持原始顺序；[shuffleOrder] 是随机播放时的顺序（[items] 的下标排列），
/// 当前曲目始终在随机顺序的第一位，所以关掉随机后 [index] 仍指向同一首。
class PlayQueue {
  const PlayQueue({
    this.items = const [],
    this.index,
    this.repeat = RepeatMode.off,
    this.shuffle = false,
    this.shuffleOrder = const [],
  });

  final List<String> items;
  final int? index;
  final RepeatMode repeat;
  final bool shuffle;
  final List<int> shuffleOrder;

  static const _itemEquality = ListEquality<String>();
  static const _orderEquality = ListEquality<int>();

  bool get isEmpty => items.isEmpty;
  bool get isNotEmpty => items.isNotEmpty;
  bool get isShuffled => shuffle;

  String? get current {
    final position = index;
    if (position == null || position < 0 || position >= items.length) {
      return null;
    }
    return items[position];
  }

  PlayQueue copyWith({
    List<String>? items,
    int? Function()? index,
    RepeatMode? repeat,
    bool? shuffle,
    List<int>? shuffleOrder,
  }) {
    return PlayQueue(
      items: items ?? this.items,
      index: index == null ? this.index : index(),
      repeat: repeat ?? this.repeat,
      shuffle: shuffle ?? this.shuffle,
      shuffleOrder: shuffleOrder ?? this.shuffleOrder,
    );
  }

  /// 替换整个队列；随机状态清空，循环模式保留。
  PlayQueue replaceWith(List<String> ids, {int? startIndex}) {
    if (ids.isEmpty) {
      return copyWith(
        items: [],
        index: () => null,
        shuffle: false,
        shuffleOrder: [],
      );
    }
    final start = startIndex == null ? 0 : startIndex.clamp(0, ids.length - 1);
    return copyWith(
      items: List.of(ids),
      index: () => start,
      shuffle: false,
      shuffleOrder: [],
    );
  }

  PlayQueue playAt(int position) {
    if (position < 0 || position >= items.length) {
      return this;
    }
    return copyWith(index: () => position);
  }

  PlayQueue append(String id) {
    final next = List.of(items)..add(id);
    return copyWith(items: next, index: index == null ? () => 0 : null);
  }

  PlayQueue appendAll(List<String> ids) {
    if (ids.isEmpty) {
      return this;
    }
    final next = List.of(items)..addAll(ids);
    return copyWith(items: next, index: index == null ? () => 0 : null);
  }

  /// 插到当前曲目之后；队列为空时等同于追加。
  PlayQueue insertNext(String id) {
    if (items.isEmpty || index == null) {
      return append(id);
    }
    final insertion = index! + 1;
    final next = List.of(items)..insert(insertion, id);
    final order = <int>[
      for (final value in shuffleOrder) value >= insertion ? value + 1 : value,
    ];
    if (shuffle) {
      order.insert(order.indexOf(index!) + 1, insertion);
    }
    return copyWith(items: next, shuffleOrder: shuffle ? order : const []);
  }

  PlayQueue removeAt(int position) {
    if (position < 0 || position >= items.length) {
      return this;
    }
    final next = List.of(items)..removeAt(position);
    final order = <int>[
      for (final value in shuffleOrder)
        if (value != position) value > position ? value - 1 : value,
    ];
    final current = index;
    final int? adjusted;
    if (current == null) {
      adjusted = null;
    } else if (position < current) {
      adjusted = current - 1;
    } else if (position == current) {
      adjusted = next.isEmpty ? null : min(current, next.length - 1);
    } else {
      adjusted = current;
    }
    return copyWith(
      items: next,
      index: () => adjusted,
      shuffleOrder: shuffle ? order : const [],
    );
  }

  PlayQueue move(int from, int to) {
    if (from == to ||
        from < 0 ||
        to < 0 ||
        from >= items.length ||
        to >= items.length) {
      return this;
    }
    final next = List.of(items);
    final moved = next.removeAt(from);
    next.insert(to, moved);

    int remap(int old) {
      if (from < to) {
        if (old == from) {
          return to;
        }
        return old > from && old <= to ? old - 1 : old;
      }
      if (old == from) {
        return to;
      }
      return old >= to && old < from ? old + 1 : old;
    }

    final current = index;
    return copyWith(
      items: next,
      index: current == null ? () => null : () => remap(current),
      shuffleOrder: [for (final value in shuffleOrder) remap(value)],
    );
  }

  PlayQueue clear() => PlayQueue(repeat: repeat);

  PlayQueue setRepeat(RepeatMode mode) => copyWith(repeat: mode);

  PlayQueue setShuffle(bool enabled, {Random? random}) {
    if (enabled == shuffle) {
      return this;
    }
    if (!enabled) {
      return copyWith(shuffle: false, shuffleOrder: const []);
    }
    final source = random ?? Random();
    final order = List<int>.generate(items.length, (position) => position)
      ..shuffle(source);
    final current = index;
    if (current != null) {
      order.remove(current);
      order.insert(0, current);
    }
    return copyWith(shuffle: true, shuffleOrder: order);
  }

  /// 下一首的位置；返回 null 表示队列播放完毕（只在自动播放到队尾且不循环时出现）。
  ///
  /// 用户手动点下一首时，队尾回到第一首；循环一首时自动播放仍停在当前曲目，
  /// 由调用方决定从头播放。
  int? next({required bool userInitiated}) {
    if (items.isEmpty) {
      return null;
    }
    final current = index;
    if (current == null) {
      return 0;
    }
    if (repeat == RepeatMode.one && !userInitiated) {
      return current;
    }

    final following = shuffle
        ? _followingInOrder(current)
        : _followingInList(current);
    if (following != null) {
      return following;
    }
    switch (repeat) {
      case RepeatMode.all:
        return shuffle ? shuffleOrder.first : 0;
      case RepeatMode.one:
      case RepeatMode.off:
        return userInitiated ? (shuffle ? shuffleOrder.first : 0) : null;
    }
  }

  /// 上一首的判定：进度还没过阈值时从头播放，否则跳到上一首。
  PreviousDecision previous({required bool atStart}) {
    if (items.isEmpty || index == null) {
      return const StayAtFirst();
    }
    if (!atStart) {
      return const RestartCurrent();
    }
    final order = shuffle ? shuffleOrder : null;
    final current = index!;
    final preceding = order == null
        ? (current > 0 ? current - 1 : null)
        : _precedingInOrder(order, current);
    if (preceding != null) {
      return JumpTo(preceding);
    }
    if (repeat == RepeatMode.all) {
      return JumpTo(order == null ? items.length - 1 : order.last);
    }
    return const StayAtFirst();
  }

  int? _followingInList(int current) =>
      current + 1 < items.length ? current + 1 : null;

  int? _followingInOrder(int current) {
    final position = shuffleOrder.indexOf(current);
    if (position < 0) {
      return current + 1 < items.length ? current + 1 : null;
    }
    return position + 1 < shuffleOrder.length
        ? shuffleOrder[position + 1]
        : null;
  }

  int? _precedingInOrder(List<int> order, int current) {
    final position = order.indexOf(current);
    return position > 0 ? order[position - 1] : null;
  }

  @override
  bool operator ==(Object other) =>
      other is PlayQueue &&
      _itemEquality.equals(other.items, items) &&
      other.index == index &&
      other.repeat == repeat &&
      other.shuffle == shuffle &&
      _orderEquality.equals(other.shuffleOrder, shuffleOrder);

  @override
  int get hashCode => Object.hash(
    _itemEquality.hash(items),
    index,
    repeat,
    shuffle,
    _orderEquality.hash(shuffleOrder),
  );
}
