import 'package:flutter_test/flutter_test.dart';
import 'package:ah_developer_kiryana_store/sync/device_approval_screen.dart';
import 'package:ah_developer_kiryana_store/sync/sync_api.dart';
import 'package:ah_developer_kiryana_store/sync/sync_api_rest.dart';
import 'package:ah_developer_kiryana_store/sync/sync_types.dart';

void main() {
  test('dono backends DeviceApproval dete hain (mobile + PC)', () {
    expect(SyncApi.instance, isA<DeviceApproval>());
    expect(RestSyncApi.instance, isA<DeviceApproval>());
  });

  test('permission denied ka saaf paighaam', () {
    expect(deviceApprovalError(Exception('[cloud_firestore/permission-denied] Missing')), contains('owner'));
    expect(deviceApprovalError(StateError('x')), 'x');
  });
}
