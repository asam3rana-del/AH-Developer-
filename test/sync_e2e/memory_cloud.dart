import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:ah_developer_kiryana_store/sync/sync_apply.dart';
import 'package:ah_developer_kiryana_store/sync/sync_pull_plan.dart';
import 'package:ah_developer_kiryana_store/sync/sync_push_plan.dart';
import 'package:ah_developer_kiryana_store/models/misc_entities.dart';
import 'package:ah_developer_kiryana_store/sync/sync_repository.dart';
import 'package:ah_developer_kiryana_store/sync/sync_seed_fields.dart';
import 'package:ah_developer_kiryana_store/sync/sync_types.dart';
import 'package:ah_developer_kiryana_store/sync/device_tag.dart';

/// Dec 26: Firestore ki jagah MEMORY mein ek "cloud" — do (ya zyada) devices ke sync tests ke liye.
/// Push ki har operation bilkul `SyncApi.push` jaisi (wahi PURE faisle: stampPayload / shouldApplyUpsert /
/// planIncrement / tombstone / canCreateIfAbsent), pull wahi query (updatedAt ya pushedAt > since − overlap)
/// aur apply asli `applyServerChangesToDb`. Sirf network / Firebase nahi.
class MemoryCloud implements SyncBackend {
  MemoryCloud({this.branch = 'test-branch'});
  final String branch;

  /// collection -> docId -> data
  final Map<String, Map<String, Map<String, Object?>>> docs = {};

  /// `false` => device offline (push / pull SyncOfflineException).
  bool online = true;

  int _last = 0;

  /// Har call par barhti hui ghadi (asli waqt, magar kabhi peeche / barabar nahi).
  int now() {
    final t = DateTime.now().millisecondsSinceEpoch;
    _last = t > _last ? t : _last + 1;
    return _last;
  }

  Map<String, Map<String, Object?>> col(String c) => docs.putIfAbsent(c, () => {});

  /// Zinda (tombstone nahi) docs.
  List<Map<String, Object?>> live(String c) => col(c).values.where((d) => d['_deleted'] != true).toList();

  @override
  Future<bool> push(SyncQueueEntry entry) async {
    if (!online) throw const SyncOfflineException('offline (test)');
    final collection = collectionFor(entry.entityType);
    if (collection == null) throw SyncPushException('Unknown entity type: ${entry.entityType}');
    final c = col(collection);
    final cur = c[entry.entityId];
    switch (entry.operation) {
      case 'delete':
        final at = now();
        if (shouldApplyDelete(at, asMillis(cur?['updatedAt']))) {
          c[entry.entityId] = {...?cur, ...tombstone(entry.entityId, at, branch), 'pushedAt': at};
        }
      case 'create_if_absent':
        final st = stampPayload(decodePayload(entry.payloadJson), branch, now());
        if (canCreateIfAbsent(exists: cur != null, data: cur)) {
          c[entry.entityId] = {...?cur, ...st.map, 'pushedAt': now()};
        }
      case 'increment_stock':
      case 'increment_balance':
        final map = decodePayload(entry.payloadJson);
        final ts = now();
        final seed = await loadSeedFields(await SyncRepository.openDb(), entityType: entry.entityType, entityId: entry.entityId);
        final plan = planIncrement(
          exists: cur != null,
          data: cur,
          operation: entry.operation,
          delta: (map['delta'] as num?)?.toDouble() ?? 0.0,
          updatedAtValue: ts,
          branchId: branch,
          opId: buildOpId(DeviceTag.current, entry.id, entry.createdAt),
          nowTs: ts,
          entityId: entry.entityId,
          seedFields: seed,
        );
        if (!plan.skip) {
          final raw = cur?[plan.incrementField];
          final v = (raw is num ? raw.toDouble() : 0.0) + plan.delta;
          final write = <String, Object?>{plan.incrementField: v, ...plan.otherFields, 'pushedAt': ts};
          // SetOptions(mergeFields): sirf ye fields likho, baaqi (cur) wese hi.
          final next = <String, Object?>{...?cur};
          for (final f in {...plan.mergeFields, plan.incrementField, 'pushedAt'}) {
            if (write.containsKey(f)) next[f] = write[f];
          }
          if (cur == null || cur['_deleted'] == true) next.addAll(write);
          c[entry.entityId] = next;
        }
      case 'set_stock':
        final ts = now();
        final seed = await loadSeedFields(await SyncRepository.openDb(), entityType: entry.entityType, entityId: entry.entityId);
        final isNew = cur == null || cur['_deleted'] == true;
        c[entry.entityId] = {
          ...?cur,
          'stock': (decodePayload(entry.payloadJson)['stock'] as num?)?.toDouble() ?? 0.0,
          'updatedAt': ts,
          'pushedAt': ts,
          'branchId': branch,
          if (isNew) ...{'serverId': entry.entityId, '_deleted': false, ...seed},
        };
      default:
        final st = stampPayload(decodePayload(entry.payloadJson), branch, now());
        if (shouldApplyUpsert(st.incomingUpdatedAt, upsertClock(cur))) {
          c[entry.entityId] = {...?cur, ...st.map, 'upsertAt': st.incomingUpdatedAt, 'pushedAt': now()};
        }
    }
    return true;
  }

  @override
  Future<PullResult> pull(int since) async {
    if (!online) throw const SyncOfflineException('offline (test)');
    final out = <String, List<SyncDoc>>{};
    for (final c in pullCollections) {
      final overlap = stockPullCollections.contains(c) ? stockPullOverlapMs : pullOverlapMs;
      final threshold = since > overlap ? since - overlap : 0;
      out[c] = [
        for (final d in col(c).values)
          if (d['branchId'] == branch &&
              ((asMillis(d['updatedAt']) ?? 0) > threshold || (asMillis(d['pushedAt']) ?? 0) > threshold))
            Map<String, Object?>.from(d),
      ];
    }
    return assemblePullResult(out, since, nowMs: now());
  }

  @override
  Future<void> applyServerChanges(Database db, PullResult changes) =>
      applyServerChangesToDb(db, changes, hashPassword: (s) async => 'h:$s', nowMs: now);

  @override
  bool isPermissionDenied(Object e) => false;

  @override
  String permissionDeniedMessage() => 'denied';
}
