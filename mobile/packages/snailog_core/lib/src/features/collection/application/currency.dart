import 'dart:ui' show PlatformDispatcher;

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/storage/preferences.dart';
import '../../../i18n/tr.dart';

/// What a new purchase is paid with until somebody changes it: what they paid with last, or
/// else the money of where their phone is from.
class LastCurrency extends Notifier<String> {
  static const _key = 'currency';

  @override
  String build() =>
      ref.watch(preferencesProvider)?.getString(_key) ??
      currencyOf(PlatformDispatcher.instance.locale.countryCode);

  void paidWith(String currency) {
    final code = currency.trim().toUpperCase();
    if (code.isEmpty || code == state) return;
    state = code;
    ref.read(preferencesProvider)?.setString(_key, code);
  }
}

final currencyProvider = NotifierProvider<LastCurrency, String>(LastCurrency.new);

/// The money of a country. Many who speak Indonesian have a phone in American English.
String currencyOf(String? country) {
  if (appLanguage == AppLanguage.indonesian) return 'IDR';
  return _currencies[country] ??
      switch (appLanguage) {
        AppLanguage.malay => 'MYR',
        AppLanguage.japanese => 'JPY',
        AppLanguage.korean => 'KRW',
        AppLanguage.thai => 'THB',
        AppLanguage.polish => 'PLN',
        AppLanguage.chinese => 'TWD',
        AppLanguage.portuguese => 'BRL',
        AppLanguage.french || AppLanguage.german || AppLanguage.italian => 'EUR',
        _ => 'USD',
      };
}

const _currencies = {
  'AE': 'AED', 'AR': 'ARS', 'AT': 'EUR', 'AU': 'AUD', 'BD': 'BDT', 'BE': 'EUR', //
  'BG': 'EUR', 'BN': 'BND', 'BR': 'BRL', 'CA': 'CAD', 'CH': 'CHF', 'CL': 'CLP', //
  'CN': 'CNY', 'CO': 'COP', 'CY': 'EUR', 'CZ': 'CZK', 'DE': 'EUR', 'DK': 'DKK', //
  'EE': 'EUR', 'EG': 'EGP', 'ES': 'EUR', 'FI': 'EUR', 'FR': 'EUR', 'GB': 'GBP', //
  'GR': 'EUR', 'HK': 'HKD', 'HR': 'EUR', 'HU': 'HUF', 'ID': 'IDR', 'IE': 'EUR', //
  'IL': 'ILS', 'IN': 'INR', 'IT': 'EUR', 'JP': 'JPY', 'KE': 'KES', 'KH': 'KHR', //
  'KR': 'KRW', 'LK': 'LKR', 'LT': 'EUR', 'LU': 'EUR', 'LV': 'EUR', 'MA': 'MAD', //
  'MM': 'MMK', 'MO': 'MOP', 'MT': 'EUR', 'MX': 'MXN', 'MY': 'MYR', 'NG': 'NGN', //
  'NL': 'EUR', 'NO': 'NOK', 'NZ': 'NZD', 'PE': 'PEN', 'PH': 'PHP', 'PK': 'PKR', //
  'PL': 'PLN', 'PT': 'EUR', 'RO': 'RON', 'RS': 'RSD', 'RU': 'RUB', 'SA': 'SAR', //
  'SE': 'SEK', 'SG': 'SGD', 'SI': 'EUR', 'SK': 'EUR', 'TH': 'THB', 'TR': 'TRY', //
  'TW': 'TWD', 'UA': 'UAH', 'US': 'USD', 'VN': 'VND', 'ZA': 'ZAR', //
};
