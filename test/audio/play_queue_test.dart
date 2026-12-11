import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:muse_player/audio/play_queue.dart';

void main() {
  const ids = ['a', 'b', 'c', 'd'];

  group('替换队列', () {
    test('空队列没有当前位置', () {
      final queue = const PlayQueue().replaceWith(const []);
      expect(queue.items, isEmpty);
      expect(queue.index, isNull);
      expect(queue.current, isNull);
    });

    test('默认从第一首开始，起点越界时夹到范围内', () {
      expect(const PlayQueue().replaceWith(ids).index, 0);
      expect(const PlayQueue().replaceWith(ids, startIndex: 9).index, 3);
      expect(const PlayQueue().replaceWith(ids, startIndex: -4).index, 0);
    });

    test('替换后随机清空、循环模式保留', () {
      final queue = const PlayQueue()
          .replaceWith(ids)
          .setShuffle(true, random: Random(1))
          .setRepeat(RepeatMode.all);
      final replaced = queue.replaceWith(['x', 'y']);
      expect(replaced.shuffle, isFalse);
      expect(replaced.shuffleOrder, isEmpty);
      expect(replaced.repeat, RepeatMode.all);
    });
  });

  group('下一首', () {
    test('顺序推进，自动播放到队尾停止', () {
      var queue = const PlayQueue().replaceWith(ids);
      expect(queue.next(userInitiated: false), 1);
      queue = queue.playAt(1);
      expect(queue.next(userInitiated: false), 2);
      queue = queue.playAt(3);
      expect(queue.next(userInitiated: false), isNull);
    });

    test('用户手动点下一首在队尾回到第一首', () {
      final queue = const PlayQueue().replaceWith(ids).playAt(3);
      expect(queue.next(userInitiated: true), 0);
    });

    test('列表循环在队尾回到第一首', () {
      final queue = const PlayQueue()
          .replaceWith(ids)
          .playAt(3)
          .setRepeat(RepeatMode.all);
      expect(queue.next(userInitiated: false), 0);
    });

    test('单曲循环：自动播放停在当前曲目，手动则前进', () {
      final queue = const PlayQueue()
          .replaceWith(ids)
          .playAt(1)
          .setRepeat(RepeatMode.one);
      expect(queue.next(userInitiated: false), 1);
      expect(queue.next(userInitiated: true), 2);
    });

    test('空队列与没有当前位置的队列', () {
      expect(const PlayQueue().next(userInitiated: false), isNull);
      final appended = const PlayQueue()
          .append('a')
          .copyWith(index: () => null);
      expect(appended.next(userInitiated: false), 0);
    });
  });

  group('上一首', () {
    test('进度未过阈值时从头播放当前曲目', () {
      final queue = const PlayQueue().replaceWith(ids).playAt(2);
      expect(queue.previous(atStart: false), isA<RestartCurrent>());
    });

    test('跳到上一首；第一首且不循环停在原处；列表循环回到最后一首', () {
      final queue = const PlayQueue().replaceWith(ids);
      expect(
        queue.playAt(2).previous(atStart: true),
        isA<JumpTo>().having((value) => value.index, 'index', 1),
      );
      expect(queue.previous(atStart: true), isA<StayAtFirst>());
      expect(
        queue.setRepeat(RepeatMode.all).previous(atStart: true),
        isA<JumpTo>().having((value) => value.index, 'index', 3),
      );
      expect(const PlayQueue().previous(atStart: true), isA<StayAtFirst>());
    });
  });

  group('随机', () {
    test('固定种子：当前曲目排第一，一轮内每首都播到，队尾停止', () {
      var queue = const PlayQueue()
          .replaceWith(ids)
          .playAt(2)
          .setShuffle(true, random: Random(7));
      expect(queue.shuffle, isTrue);
      expect(queue.isShuffled, isTrue);
      expect(queue.current, 'c');
      expect(queue.shuffleOrder.first, 2);
      expect(queue.shuffleOrder.toSet(), {0, 1, 2, 3});
      final visited = <int>[queue.index!];
      for (var step = 0; step < 3; step += 1) {
        queue = queue.playAt(queue.next(userInitiated: false)!);
        visited.add(queue.index!);
      }
      expect(visited.toSet(), {0, 1, 2, 3});
      expect(queue.next(userInitiated: false), isNull);
    });

    test('列表循环时随机顺序也回到第一首', () {
      final queue = const PlayQueue()
          .replaceWith(ids)
          .playAt(1)
          .setShuffle(true, random: Random(3))
          .setRepeat(RepeatMode.all);
      var cursor = queue;
      for (var step = 1; step < ids.length; step += 1) {
        cursor = cursor.playAt(cursor.next(userInitiated: false)!);
      }
      expect(cursor.next(userInitiated: false), 1);
    });

    test('关闭随机回到原始顺序且仍是同一首', () {
      final queue = const PlayQueue()
          .replaceWith(ids)
          .playAt(3)
          .setShuffle(true, random: Random(5));
      final restored = queue.setShuffle(false);
      expect(restored.shuffle, isFalse);
      expect(restored.shuffleOrder, isEmpty);
      expect(restored.index, 3);
      expect(restored.next(userInitiated: false), isNull);
    });

    test('重复设置同一开关不改变状态', () {
      final queue = const PlayQueue()
          .replaceWith(ids)
          .setShuffle(true, random: Random(9));
      expect(
        identical(queue.setShuffle(true, random: Random(9)), queue),
        isTrue,
      );
      final plain = const PlayQueue();
      expect(identical(plain.setShuffle(false), plain), isTrue);
    });

    test('随机状态下移除曲目后顺序保持连续', () {
      final queue = const PlayQueue()
          .replaceWith(ids)
          .playAt(0)
          .setShuffle(true, random: Random(11));
      final removed = queue.removeAt(1);
      expect(removed.items, ['a', 'c', 'd']);
      expect(removed.shuffleOrder, hasLength(3));
      expect(removed.shuffleOrder.toSet(), {0, 1, 2});
      expect(removed.shuffleOrder.first, removed.index);
      final visited = <int>[removed.index!];
      var cursor = removed;
      while (true) {
        final following = cursor.next(userInitiated: false);
        if (following == null) {
          break;
        }
        cursor = cursor.playAt(following);
        visited.add(following);
      }
      expect(visited, hasLength(3));
      expect(visited.toSet(), {0, 1, 2});
    });

    test('随机状态下插队插在当前之后', () {
      final queue = const PlayQueue()
          .replaceWith(ids)
          .playAt(1)
          .setShuffle(true, random: Random(2));
      final inserted = queue.insertNext('x');
      expect(inserted.items, ['a', 'b', 'x', 'c', 'd']);
      expect(inserted.index, 1);
      expect(inserted.next(userInitiated: false), 2);
      expect(inserted.current, 'b');
    });
  });

  group('增删移', () {
    test('追加到空队列时从第一首开始', () {
      final queue = const PlayQueue().append('a');
      expect(queue.index, 0);
      expect(queue.current, 'a');
      final several = const PlayQueue().appendAll(['a', 'b']);
      expect(several.index, 0);
      expect(several.items, ['a', 'b']);
    });

    test('插到当前之后，队列为空时等同于追加', () {
      final queue = const PlayQueue()
          .replaceWith(ids)
          .playAt(1)
          .insertNext('x');
      expect(queue.items, ['a', 'b', 'x', 'c', 'd']);
      expect(queue.next(userInitiated: false), 2);
      expect(const PlayQueue().insertNext('x').items, ['x']);
    });

    test('移除当前曲目后指向下一首；移除末尾后指向新的末尾；移除空后为空', () {
      final middle = const PlayQueue().replaceWith(ids).playAt(1).removeAt(1);
      expect(middle.items, ['a', 'c', 'd']);
      expect(middle.index, 1);
      expect(middle.current, 'c');

      final last = const PlayQueue().replaceWith(ids).playAt(3).removeAt(3);
      expect(last.items, ['a', 'b', 'c']);
      expect(last.index, 2);

      final onlyOne = const PlayQueue().replaceWith(['a']).removeAt(0);
      expect(onlyOne.items, isEmpty);
      expect(onlyOne.index, isNull);
    });

    test('移除当前之前的曲目时下标前移，之后的下标不变，越界忽略', () {
      final before = const PlayQueue().replaceWith(ids).playAt(2).removeAt(0);
      expect(before.index, 1);
      expect(before.current, 'c');
      final after = const PlayQueue().replaceWith(ids).playAt(2).removeAt(3);
      expect(after.index, 2);
      final untouched = const PlayQueue()
          .replaceWith(ids)
          .playAt(2)
          .removeAt(9);
      expect(untouched.items, ids);
      expect(untouched.index, 2);
    });

    test('移动曲目时当前位置跟随，非法位置忽略', () {
      final moved = const PlayQueue().replaceWith(ids).playAt(3).move(0, 3);
      expect(moved.items, ['b', 'c', 'd', 'a']);
      expect(moved.index, 2);
      expect(moved.current, 'd');
      final backwards = const PlayQueue().replaceWith(ids).playAt(0).move(3, 0);
      expect(backwards.items, ['d', 'a', 'b', 'c']);
      expect(backwards.index, 1);
      expect(const PlayQueue().replaceWith(ids).playAt(1).move(1, 1).index, 1);
      expect(const PlayQueue().replaceWith(ids).move(0, 9).items, ids);
    });

    test('播放指定位置与清空', () {
      final queue = const PlayQueue().replaceWith(ids).playAt(9);
      expect(queue.index, 0);
      expect(queue.playAt(2).index, 2);
      final cleared = queue.setRepeat(RepeatMode.one).clear();
      expect(cleared.items, isEmpty);
      expect(cleared.index, isNull);
      expect(cleared.repeat, RepeatMode.one);
    });
  });

  test('值相等', () {
    final first = const PlayQueue().replaceWith(ids).playAt(1);
    final second = const PlayQueue().replaceWith(ids).playAt(1);
    expect(first, equals(second));
    expect(first.hashCode, second.hashCode);
    expect(first, isNot(equals(first.playAt(2))));
    expect(first, isNot(equals(first.setRepeat(RepeatMode.all))));
  });
}
