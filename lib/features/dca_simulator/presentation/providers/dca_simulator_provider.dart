import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/security/secure_storage_helper.dart';
import '../../domain/dca_models.dart';
import '../../domain/dca_scenarios.dart';

final dcaClockProvider = Provider<DateTime Function()>((_) => DateTime.now);

/// Monthly terms and typed prices; null until they are read from the device.
class DcaTermsController extends StateNotifier<DcaTerms?> {
  DcaTermsController(this._storage) : super(null) {
    unawaited(_restore());
  }

  final SecureStorageHelper _storage;
  Future<void> _writes = Future<void>.value();

  Future<void> _restore() async {
    String? json;
    try {
      json = await _storage.getDcaSimulationJson();
    } catch (_) {
      debugPrint('DCA terms could not be read; using the defaults.');
    }
    if (mounted) state = DcaTerms.decode(json);
  }

  void update(DcaTerms terms) {
    state = terms;
    _writes = _writes
        .then((_) => _storage.saveDcaSimulationJson(terms.encode()))
        .catchError((Object _) {
          // The values still hold while the screen is open.
          debugPrint('DCA terms could not be saved.');
        });
  }

  void setPrice(String coin, DcaScenario scenario, int month, double price) {
    final terms = state;
    if (terms != null) update(terms.withPrice(coin, scenario, month, price));
  }

  void reset() => update(const DcaTerms());
}

final dcaTermsProvider =
    StateNotifierProvider.autoDispose<DcaTermsController, DcaTerms?>(
      (ref) => DcaTermsController(ref.watch(secureStorageProvider)),
    );
