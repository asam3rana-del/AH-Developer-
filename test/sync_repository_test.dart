import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:ah_developer_kiryana_store/sync/clock_check.dart';
import 'package:ah_developer_kiryana_store/models/misc_entities.dart';
import 'package:ah_developer_kiryana_store/sync/sync_queue_dao.dart';
import 'package:ah_developer_kiryana_store/sync/sync_repository.dart';
import 'package:ah_developer_kiryana_store/sync/sync_types.dart';

/// Phase 10: SyncQueueDao + SyncRepository.syncNow (push -> pull -> apply), Kotlin SyncRepository jaisa.
/// Pull ko tab tak rokta hai jab tak [gate] complete na ho (restore beech mein shuru karne ke liye).
class SlowPullFake extends FakeBackend {
  SlowPullFake({super.result});
  final gate = Completer<void>();
  final started = Completer<void>();
  @override
  Future<PullResult> pull(int since) async {
    if (!started.isCompleted) started.complete();
    await gate.future;
    return super.pull(since);
  }
}

class FakeBackend implements SyncBackend {
  final Set<String> failIds;

  /// entityId -> push par phenka jane wala error.
  final Map<String, Object> throwIds;
  Object? pullError;
  PullResult result;
  final pushed = <String>[];
  int? pulledSince;
  int applied = 0;

  FakeBackend({this.failIds = const {}, this.throwIds = const {}, PullResult? result})
      : result = result ?? PullResult(serverTime: 5000);

  @override
  Future<bool> push(SyncQueueEntry entry) async {
    final err = throwIds[entry.entityId];
    if (err != null) throw err;
    if (failIds.contains(entry.entityId)) return false;
    pushed.add(entry.entityId);
    return true;
  }

  @override
  Future<PullResult> pull(int since) async {
    pulledSince = since;
    if (pullError != null) throw pullError!;
    return result;
  }

  @override
  Future<void> applyServerChanges(Database db, PullResult changes) async => applied++;

  @override
  bool isPermissionDenied(Object e) => e is StateError;

  @override
  String permissionDeniedMessage() => 'denied!';
}

/// Heartbeat wala fake: `hb` cloud ka marker; push par badalta hai.
class HeartbeatFake extends FakeBackend implements SyncHeartbeat {
  String hb = 'h1';
  int pulls = 0;
  bool readFails = false;
  HeartbeatFake({super.result});

  @override
  Future<PullResult> pull(int since) {
    pulls++;
    return super.pull(since);
  }

  @override
  Future<String> readHeartbeat() async {
    if (readFails) throw StateError('rules');
    return hb;
  }

  @override
  Future<void> bumpHeartbeat() async => hb = '${hb}x';
}

/// Counter wala heartbeat ("at|n", push par n+1) — asli SyncApi / RestSyncApi jaisa.
class CounterHeartbeatFake extends HeartbeatFake {
  int n = 5;
  int othersBumpOnPush = 0;
  CounterHeartbeatFake({super.result});

  @override
  Future<String> readHeartbeat() async => '100|$n';

  @override
  Future<void> bumpHeartbeat() async => n += 1 + othersBumpOnPush;
}

Future<Database> _memDb() async {
  final db = await databaseFactoryFfi.openDatabase(inMemoryDatabasePath);
  await db.execute('''
    CREATE TABLE sync_queue (
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      entityType TEXT NOT NULL, entityId TEXT NOT NULL, operation TEXT NOT NULL,
      payloadJson TEXT NOT NULL, createdAt INTEGER NOT NULL, syncedAt INTEGER,
      retryCount INTEGER NOT NULL DEFAULT 0, lastError TEXT)
  ''');
  return db;
}

SyncQueueEntry _e(String id, {int at = 1, String type = 'customer', String op = 'upsert', int? synced, int retry = 0}) =>
    SyncQueueEntry(
        entityType: type, entityId: id, operation: op, payloadJson: '{}', createdAt: at, syncedAt: synced, retryCount: retry);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();

  group('SyncQueueDao', () {
    late Database db;
    late SyncQueueDao q;
    setUp(() async {
    ClockCheck.serverNow = () async => null; // network nahi (ghadi check band)
    ClockCheck.resetForTest();
      db = await _memDb();
      q = SyncQueueDao(db);
    });
    tearDown(() => db.close());

    test('pending: purani pehle, synced aur retry>=10 bahar, limit', () async {
      await q.enqueue(_e('b', at: 20));
      await q.enqueue(_e('a', at: 10));
      await q.enqueue(_e('done', at: 5, synced: 99));
      await q.enqueue(_e('stuck', at: 6, retry: 10));
      expect((await q.pending()).map((e) => e.entityId), ['a', 'b']);
      expect((await q.pending(limit: 1)).single.entityId, 'a');
      expect((await q.stuck()).single.entityId, 'stuck');
    });

    test('markFailed retry badhata hai; 10 ke baad pending se nikal kar stuck; resetRetry wapas', () async {
      final id = await q.enqueue(_e('x'));
      for (var i = 0; i < 10; i++) {
        await q.markFailed(id, 'boom');
      }
      expect(await q.pending(), isEmpty);
      final st = (await q.stuck()).single;
      expect(st.retryCount, 10);
      expect(st.lastError, 'boom');
      await q.resetRetry(id);
      final back = (await q.pending()).single;
      expect(back.retryCount, 0);
      expect(back.lastError, isNull);
      await q.markFailed(id, 'e');
      for (var i = 0; i < 9; i++) {
        await q.markFailed(id, 'e');
      }
      await q.resetAllStuck();
      expect((await q.pending()).single.retryCount, 0);
    });

    test('pendingForEntity vs AnyRetry vs pendingCountForEntity', () async {
      await q.enqueue(_e('p1', type: 'supplier', op: 'delta', at: 1));
      await q.enqueue(_e('p1', type: 'supplier', op: 'delta', at: 2, retry: 10));
      await q.enqueue(_e('p1', type: 'supplier', op: 'upsert', at: 3));
      await q.enqueue(_e('p1', type: 'supplier', op: 'delta', at: 4, synced: 50));
      expect((await q.pendingForEntity('supplier', 'p1', 'delta')).length, 1);
      expect((await q.pendingForEntityAnyRetry('supplier', 'p1', 'delta')).length, 2);
      expect(await q.pendingCountForEntity('supplier', 'p1'), 3);
      expect(await q.pendingCount(), 3);
    });

    test('pruneSynced sirf purani synced rows hatata hai', () async {
      await q.enqueue(_e('old', synced: 100));
      await q.enqueue(_e('new', synced: 900));
      await q.enqueue(_e('unsynced'));
      await q.pruneSynced(500);
      final rows = await db.query('sync_queue', orderBy: 'entityId');
      expect(rows.map((r) => r['entityId']), ['new', 'unsynced']);
    });
  });

  group('SyncRepository.syncNow', () {
    late Database db;
    late SyncQueueDao q;
    setUp(() async {
    ClockCheck.serverNow = () async => null; // network nahi (ghadi check band)
    ClockCheck.resetForTest();
      SharedPreferences.setMockInitialValues({});
      db = await _memDb();
      q = SyncQueueDao(db);
      SyncRepository.openDb = () async => db;
      SyncRepository.isCloudReady = () async => true;
      SyncRepository.afterApply = null;
      SyncRepository.nowMs = () => 10 * 24 * 60 * 60 * 1000;
    });
    tearDown(() async {
      SyncRepository.backend = null;
      SyncRepository.forceNextPull = false;
      await db.close();
    });

    test('restore + sync: chalti sync restore ke baad checkpoint nahi likhti; restore ke dauran nayi sync band', () async {
      final fake = SlowPullFake(result: PullResult(customers: [{}], serverTime: 9999));
      SyncRepository.backend = fake;
      final running = SyncRepository.syncNow();
      await fake.started.future; // pull beech mein
      // Restore shuru: chalti sync ka intezar (thora), phir checkpoint 0.
      final hold = SyncRepository.holdForRestore(wait: const Duration(milliseconds: 50));
      await hold;
      await SyncRepository.resetSyncCheckpoint(0);
      final during = await SyncRepository.syncNow();
      expect(during.error, contains('restore'));
      fake.gate.complete(); // purani pull ab poori hui
      final r = await running;
      expect(r.pulledOk, isFalse);
      expect(fake.applied, 0, reason: 'restore ke baad purani pull apply nahi');
      expect(await SyncRepository.lastSyncTime(), 0, reason: 'restore ka reset bacha rahe (dobara poori pull)');
      SyncRepository.releaseAfterRestore();
      expect(SyncRepository.forceNextPull, isTrue);
      final after = await SyncRepository.syncNow();
      expect(after.pulledOk, isTrue);
      expect(fake.pulledSince, 0);
      expect(await SyncRepository.lastSyncTime(), greaterThan(0));
    });

    test('cloud set up nahi => saaf paighaam, kuch push/pull nahi', () async {
      SyncRepository.isCloudReady = () async => false;
      final fake = FakeBackend();
      SyncRepository.backend = fake;
      final r = await SyncRepository.syncNow();
      expect(r.pulledOk, isFalse);
      expect(r.error, startsWith('Cloud sync not set up'));
      expect(fake.pulledSince, isNull);
    });

    test('push: kamyab markSynced, nakaam markFailed("push failed"); phir pull + apply + checkpoint', () async {
      await q.enqueue(_e('ok1', at: 1));
      await q.enqueue(_e('bad', at: 2));
      await q.enqueue(_e('ok2', at: 3));
      final fake = FakeBackend(failIds: {'bad'}, result: PullResult(customers: [{}, {}], sales: [{}], serverTime: 7777));
      SyncRepository.backend = fake;
      final r = await SyncRepository.syncNow();
      expect(fake.pushed, ['ok1', 'ok2']);
      expect(r.pushedCount, 2);
      expect(r.failedCount, 1);
      expect(r.pulledOk, isTrue);
      expect(r.customersReceived, 2);
      expect(r.salesReceived, 1);
      expect(fake.applied, 1);
      expect(fake.pulledSince, 0);
      expect(await SyncRepository.lastSyncTime(), 7777);
      final left = await q.pending();
      expect(left.single.entityId, 'bad');
      expect(left.single.retryCount, 1);
      expect(left.single.lastError, 'push failed');
      expect(r.summary(), 'Sent 2, received 3, 1 failed');
    });

    test('agli sync pichla checkpoint istemal karti hai; resetSyncCheckpoint pull ko pichhe karta hai', () async {
      final fake = FakeBackend(result: PullResult(serverTime: 9000));
      SyncRepository.backend = fake;
      await SyncRepository.syncNow();
      await SyncRepository.syncNow();
      expect(fake.pulledSince, 9000);
      await SyncRepository.resetSyncCheckpoint(1234);
      await SyncRepository.syncNow();
      expect(fake.pulledSince, 1234);
    });

    test('heartbeat: cloud par kuch naya nahi => poori pull nahi; badla / push / Sync Now => pull', () async {
      final fake = HeartbeatFake(result: PullResult(serverTime: 9000));
      SyncRepository.backend = fake;
      await SyncRepository.syncNow(); // pehli dafa: poori pull
      expect(fake.pulls, 1);
      final r = await SyncRepository.syncNow(); // kuch nahi badla: skip
      expect(fake.pulls, 1);
      expect(r.pulledOk, isTrue);
      expect(r.summary(), 'Already up to date');
      fake.hb = 'h2'; // doosre device ne push kiya
      await SyncRepository.syncNow();
      expect(fake.pulls, 2);
      await q.enqueue(_e('mine'));
      await SyncRepository.syncNow(); // apna push => heartbeat badla => pull
      expect(fake.pushed, ['mine']);
      expect(fake.pulls, 3);
      SyncRepository.forceNextPull = true;
      await SyncRepository.syncNow();
      expect(fake.pulls, 4);
      fake.readFails = true; // rules mein branch_sync nahi => hamesha pull
      await SyncRepository.syncNow();
      expect(fake.pulls, 5);
    });

    test('quota: counter heartbeat — sirf apna push (n+1) => poori pull nahi; beech mein doosra bhi (n+2) => pull',
        () async {
      final fake = CounterHeartbeatFake(result: PullResult(serverTime: 9000));
      SyncRepository.backend = fake;
      await SyncRepository.syncNow(); // pehli dafa: poori pull
      expect(fake.pulls, 1);
      await q.enqueue(_e('mine1'));
      await SyncRepository.syncNow(); // sirf mera push => counter +1 => pull nahi
      expect(fake.pushed, ['mine1']);
      expect(fake.pulls, 1);
      await SyncRepository.syncNow(); // kuch nahi badla
      expect(fake.pulls, 1);
      fake.othersBumpOnPush = 1; // mere push ke saath doosre device ne bhi likha
      await q.enqueue(_e('mine2'));
      await SyncRepository.syncNow();
      expect(fake.pulls, 2);
      fake.othersBumpOnPush = 0;
      fake.n += 1; // sirf doosre device ka push
      await SyncRepository.syncNow();
      expect(fake.pulls, 3);
    });

    test('heartbeatOnlyOwnBump: sirf theek +1 par true', () {
      expect(heartbeatOnlyOwnBump('100|5', '200|6'), isTrue);
      expect(heartbeatOnlyOwnBump('100|5', '200|7'), isFalse);
      expect(heartbeatOnlyOwnBump('100|5', '100|5'), isFalse);
      expect(heartbeatOnlyOwnBump(null, '200|6'), isFalse);
      expect(heartbeatOnlyOwnBump('h1', 'h1x'), isFalse);
      expect(heartbeatOnlyOwnBump('100|5', ''), isFalse);
    });

    test('heartbeat: ghanta guzar jaye to wahi heartbeat hone par bhi poori pull', () async {
      final fake = HeartbeatFake(result: PullResult(serverTime: 9000));
      SyncRepository.backend = fake;
      await SyncRepository.syncNow();
      final t0 = SyncRepository.nowMs();
      SyncRepository.nowMs = () => t0 + SyncRepository.fullPullEveryMs + 1;
      await SyncRepository.syncNow();
      expect(fake.pulls, 2);
    });

    test('branch code nahi => pulledOk false, checkpoint/apply nahi, push phir bhi hua', () async {
      await q.enqueue(_e('a'));
      final fake = FakeBackend()..pullError = const BranchNotConfiguredException('no branch');
      SyncRepository.backend = fake;
      final r = await SyncRepository.syncNow();
      expect(r.pulledOk, isFalse);
      expect(r.error, 'no branch');
      expect(r.pushedCount, 1);
      expect(fake.applied, 0);
      expect(await SyncRepository.lastSyncTime(), 0);
      expect(r.summary(), 'Sync failed: no branch');
    });

    test('permission denied => backend ka insaani paighaam; doosri ghalti => uska text', () async {
      final fake = FakeBackend()..pullError = StateError('x');
      SyncRepository.backend = fake;
      expect((await SyncRepository.syncNow()).error, 'denied!');
      fake.pullError = Exception('no internet');
      expect((await SyncRepository.syncNow()).error, 'no internet');
    });

    test('purani (7 din+) synced rows saaf, taaza rahin; afterApply ka crash sync nahi rokta', () async {
      final now = 10 * 24 * 60 * 60 * 1000;
      await q.enqueue(_e('old', synced: now - 8 * 24 * 60 * 60 * 1000));
      await q.enqueue(_e('fresh', synced: now - 60 * 1000));
      SyncRepository.afterApply = (_) async => throw StateError('repair failed');
      SyncRepository.backend = FakeBackend();
      final r = await SyncRepository.syncNow();
      expect(r.pulledOk, isTrue);
      final ids = (await db.query('sync_queue')).map((e) => e['entityId']).toList();
      expect(ids, ['fresh']);
    });

    test('push ki asli ghalti lastError mein likhi jati hai ("push failed" nahi)', () async {
      await q.enqueue(_e('boom'));
      final fake = FakeBackend(throwIds: {'boom': Exception('Missing field: name')});
      SyncRepository.backend = fake;
      final r = await SyncRepository.syncNow();
      expect(r.failedCount, 1);
      final left = await q.pending();
      expect(left.single.retryCount, 1);
      expect(left.single.lastError, 'Missing field: name');
    });

    test('permission denied sab par (rules ghalat): 3 ke baad push ruk jata hai, retryCount nahi barhta, pull chalta hai', () async {
      for (var i = 1; i <= 5; i++) {
        await q.enqueue(_e('d$i', at: i));
      }
      final fake = FakeBackend(throwIds: {for (var i = 1; i <= 4; i++) 'd$i': const SyncPermissionDeniedException('rules say no')});
      SyncRepository.backend = fake;
      final r = await SyncRepository.syncNow();
      expect([r.pushedCount, r.failedCount], [0, 0]);
      expect(fake.pushed, isEmpty); // 'd5' bhi nahi bheji gayi
      expect(r.pulledOk, isTrue);
      expect(r.pushError, 'rules say no');
      expect(r.summary(), contains('Push blocked: rules say no'));
      expect((await q.pending()).map((e) => e.retryCount), [0, 0, 0, 0, 0]);
    });

    test('sirf ek entry is device ko mana: baqi sab cloud par jati hain, mana wali wajah ke saath dikhti hai', () async {
      await q.enqueue(_e('setting', at: 1));
      await q.enqueue(_e('sale1', at: 2));
      await q.enqueue(_e('sale2', at: 3));
      final fake = FakeBackend(throwIds: {'setting': const SyncPermissionDeniedException('rules say no')});
      SyncRepository.backend = fake;
      final r = await SyncRepository.syncNow();
      expect(fake.pushed, ['sale1', 'sale2']);
      expect([r.pushedCount, r.failedCount, r.pulledOk], [2, 1, true]);
      final left = (await q.pending()).single;
      expect([left.entityId, left.retryCount, left.lastError], ['setting', 1, 'rules say no']);
    });

    test('offline (SocketException jaisi ghalti): retryCount nahi barhta', () async {
      await q.enqueue(_e('a'));
      final fake = FakeBackend(throwIds: {'a': const SyncOfflineException('no net')});
      SyncRepository.backend = fake;
      await SyncRepository.syncNow();
      expect((await q.pending()).single.retryCount, 0);
    });

    test('summary: kuch nahi => Already up to date', () {
      expect(const SyncResult(pushedCount: 0, failedCount: 0, pulledOk: true).summary(), 'Already up to date');
    });
  });
}
