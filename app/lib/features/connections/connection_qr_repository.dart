import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../shared/network_timeout.dart';
import '../auth/auth_providers.dart';

const connectionQrPrefix = 'amicus:connect:';
final _connectionQrPattern = RegExp(
  '^$connectionQrPrefix'
  r'([0-9a-f]{32})$',
);

String? connectionCodeFromQr(String? payload) {
  return payload == null
      ? null
      : _connectionQrPattern.firstMatch(payload)?.group(1);
}

enum ConnectionQrStatus { pending, expired, connected }

class ConnectionQrRepository {
  ConnectionQrRepository(this._client);

  final SupabaseClient _client;

  Future<String> createCode() =>
      _client.rpc<String>('create_connection_qr').timeout(networkTimeout);

  Future<ConnectionQrStatus> getStatus(String code) async {
    final status = await _client
        .rpc<String>('get_connection_qr_status', params: {'p_code': code})
        .timeout(networkTimeout);
    return ConnectionQrStatus.values.byName(status);
  }

  Future<String> redeem(String code) => _client
      .rpc<String>('redeem_connection_qr', params: {'p_code': code})
      .timeout(networkTimeout);
}

final connectionQrRepositoryProvider = Provider<ConnectionQrRepository>((ref) {
  return ConnectionQrRepository(ref.watch(supabaseClientProvider));
});
