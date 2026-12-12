import 'package:xflow/core/client/account_provider.dart';
import 'package:xflow/core/database/entities.dart';

/// Synthetic account used only with overridden, in-memory clients.
class FakeSignedIn extends AccountNotifier {
  @override
  Account build() => Account(id: 'test', screenName: 'test', restId: '1',
      authHeader: '{"Cookie":"auth_token=fake; ct0=fake","x-csrf-token":"fake"}');
}
