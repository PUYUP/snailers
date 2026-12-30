import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart' show PlatformException;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:purchases_flutter/purchases_flutter.dart';

import '../../config/app_config.dart';
import '../../i18n/tr.dart';

enum ProPlan {
  yearly('Yearly', 'a year'),
  monthly('Monthly', 'a month');

  const ProPlan(this._label, this._each);

  final String _label;
  String get label => tr(_label);
  final String _each;
  String get each => tr(_each);
}

/// A plan as the store sells it to this person.
class ProOffer {
  const ProOffer({
    required this.plan,
    required this.price,
    required this.amount,
    this.trialDays = 0,
    this.source,
  });

  final ProPlan plan;

  /// In the store's words, currency and all.
  final String price;
  final double amount;

  /// Free to start with; none for who had it before.
  final int trialDays;

  /// What the store calls it.
  final Object? source;
}

/// Why buying didn't work, to tell them.
class ProStoreException implements Exception {
  const ProStoreException(this.message);

  final String message;
}

/// Where snailog PRO is bought. [customer] is who they are to it (`Pro.customer`).
abstract interface class ProStore {
  /// Finishes what was left unfinished, like a payment that came through later.
  Future<void> open(String customer);

  /// Of PRO, or of PRO + [sound].
  Future<List<ProOffer>> offers(String customer, {bool sound = false});

  /// In place of what they have, if they have something. False: they changed their mind.
  Future<bool> buy(String customer, ProOffer offer);

  Future<void> restore(String customer);
}

/// Null where it can't be bought: on the web, and in builds without a key.
final proStoreProvider = Provider<ProStore?>((ref) {
  if (kIsWeb) return null;
  final key = switch (defaultTargetPlatform) {
    TargetPlatform.android => AppConfig.revenueCatAndroidKey,
    TargetPlatform.iOS => AppConfig.revenueCatIosKey,
    _ => '',
  };
  return key.isEmpty ? null : RevenueCatStore(key);
});

typedef WhatIsSold = ({String customer, bool sound});

final proOffersProvider = FutureProvider.autoDispose.family<List<ProOffer>, WhatIsSold>(
  (ref, what) async =>
      await ref.watch(proStoreProvider)?.offers(what.customer, sound: what.sound) ?? const [],
  retry: (_, _) => null,
);

/// The app stores, through RevenueCat. It's told a random number, never a name or an email
/// address, and nothing at all before someone looks at snailog PRO.
class RevenueCatStore implements ProStore {
  RevenueCatStore(this._key);

  final String _key;
  Future<void>? _configuring;
  String? _customer;

  @override
  Future<void> open(String customer) async {
    if (_configuring == null) {
      _customer = customer;
      _configuring = Purchases.configure(
        PurchasesConfiguration(_key)
          ..appUserID = customer
          ..deviceIdentifierCollectionMode = DeviceIdentifierCollectionMode.manualOnly,
      );
    }
    try {
      await _configuring;
    } on Object {
      _configuring = null;
      rethrow;
    }
    if (_customer != customer) {
      await Purchases.logIn(customer);
      _customer = customer;
    }
  }

  @override
  Future<List<ProOffer>> offers(String customer, {bool sound = false}) => _telling(() async {
    await open(customer);
    final all = await Purchases.getOfferings();
    final offering = sound ? all.getOffering(_sound) : all.current;
    return [
      if (offering?.annual case final package?) _offer(ProPlan.yearly, package),
      if (offering?.monthly case final package?) _offer(ProPlan.monthly, package),
    ];
  });

  /// What RevenueCat calls the offering of PRO + Recording.
  static const _sound = 'rec';

  /// What they have by now, so the store replaces it and nobody pays twice. The App Store does
  /// that by itself.
  static Future<StoreProductChangeInfo?> _replaces(Package package) async {
    if (defaultTargetPlatform != TargetPlatform.android) return null;
    final has = (await Purchases.getCustomerInfo()).activeSubscriptions;
    final old = has.where((one) => one != package.storeProduct.identifier).firstOrNull;
    // What's left of the old one is counted as time of the new one.
    return old == null
        ? null
        : StoreProductChangeInfo(
            // Without the base plan: that's how Google Play knows it.
            old.split(':').first,
            replacementMode: StoreReplacementMode.withTimeProration,
          );
  }

  static ProOffer _offer(ProPlan plan, Package package) {
    final product = package.storeProduct;
    // What the store would sell by default: the longest trial they may still have.
    final option = product.defaultOption;
    final price = option?.fullPricePhase?.price;
    return ProOffer(
      plan: plan,
      price: price?.formatted ?? product.priceString,
      amount: price == null ? product.price : price.amountMicros / 1e6,
      trialDays: daysOf(option?.freePhase?.billingPeriod, DateTime.now()),
      source: package,
    );
  }

  @visibleForTesting
  static int daysOf(Period? period, DateTime from) {
    if (period == null) return 0;
    final start = DateTime.utc(from.year, from.month, from.day);
    final end = switch (period.unit) {
      PeriodUnit.day => start.add(Duration(days: period.value)),
      PeriodUnit.week => start.add(Duration(days: 7 * period.value)),
      PeriodUnit.month => DateTime.utc(from.year, from.month + period.value, from.day),
      PeriodUnit.year => DateTime.utc(from.year + period.value, from.month, from.day),
      PeriodUnit.unknown => start,
    };
    return end.difference(start).inDays;
  }

  @override
  Future<bool> buy(String customer, ProOffer offer) => _telling(() async {
    await open(customer);
    try {
      final package = offer.source! as Package;
      await Purchases.purchase(
        PurchaseParams.package(package, productChangeInfo: await _replaces(package)),
      );
      return true;
    } on PlatformException catch (error) {
      if (PurchasesErrorHelper.getErrorCode(error) == PurchasesErrorCode.purchaseCancelledError) {
        return false;
      }
      rethrow;
    }
  });

  @override
  Future<void> restore(String customer) => _telling(() async {
    await open(customer);
    await Purchases.restorePurchases();
  });

  static Future<T> _telling<T>(Future<T> Function() action) async {
    try {
      return await action();
    } on PlatformException catch (error) {
      debugPrint('The store refused: $error');
      throw ProStoreException(switch (PurchasesErrorHelper.getErrorCode(error)) {
        PurchasesErrorCode.paymentPendingError => tr(
          'Your payment is on its way. snailog PRO starts as soon as it has arrived.',
        ),
        PurchasesErrorCode.productAlreadyPurchasedError ||
        PurchasesErrorCode.receiptAlreadyInUseError ||
        PurchasesErrorCode.receiptInUseByOtherSubscriberError => tr(
          'You already have snailog PRO with this store account. Tap “Restore purchase”.',
        ),
        PurchasesErrorCode.networkError || PurchasesErrorCode.offlineConnectionError => tr(
          'No connection. Check your internet and try again.',
        ),
        PurchasesErrorCode.purchaseNotAllowedError => tr(
          'Buying isn’t allowed on this phone or with this store account.',
        ),
        _ => tr('The store didn’t answer as it should. Try again in a moment.'),
      });
    }
  }
}
