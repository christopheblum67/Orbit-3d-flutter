import 'package:orbit_3d_flutter/features/premium/premium_models.dart';

/// Erreur de saisie d'une carte (le libellé est choisi par l'interface).
enum CardFieldError {
  numberInvalid,
  holderMissing,
  expiryInvalid,
  expiryPast,
  cvcInvalid,
}

/// Saisie brute d'une carte bancaire dans le formulaire.
class CardInput {
  const CardInput({
    required this.number,
    required this.holder,
    required this.expiry,
    required this.cvc,
  });

  final String number;
  final String holder;
  final String expiry;
  final String cvc;
}

/// Contrôles de la saisie d'une carte (formulaire de simulation).
abstract final class CardValidator {
  static String digitsOf(String value) => value.replaceAll(RegExp(r'\D'), '');

  static CardBrand brandOf(String number) {
    final digits = digitsOf(number);
    if (digits.startsWith('4')) return CardBrand.visa;
    if (RegExp(r'^3[47]').hasMatch(digits)) return CardBrand.amex;
    final prefix2 = digits.length >= 2 ? int.tryParse(digits.substring(0, 2)) : null;
    final prefix4 = digits.length >= 4 ? int.tryParse(digits.substring(0, 4)) : null;
    if ((prefix2 != null && prefix2 >= 51 && prefix2 <= 55) ||
        (prefix4 != null && prefix4 >= 2221 && prefix4 <= 2720)) {
      return CardBrand.mastercard;
    }
    return CardBrand.unknown;
  }

  /// Algorithme de Luhn.
  static bool luhnValid(String digits) {
    if (digits.isEmpty) return false;
    var sum = 0;
    var alternate = false;
    for (var i = digits.length - 1; i >= 0; i--) {
      var n = digits.codeUnitAt(i) - 0x30;
      if (alternate) {
        n *= 2;
        if (n > 9) n -= 9;
      }
      sum += n;
      alternate = !alternate;
    }
    return sum % 10 == 0;
  }

  /// Numéro mis en forme par groupes (« 4242 4242 4242 4242 », Amex 4-6-5).
  static String formatNumber(String input) {
    final digits = digitsOf(input);
    final amex = brandOf(digits) == CardBrand.amex;
    final capped = digits.length > (amex ? 15 : 19)
        ? digits.substring(0, amex ? 15 : 19)
        : digits;
    final groups = amex ? const [4, 6, 5] : const [4, 4, 4, 4, 3];
    final out = StringBuffer();
    var index = 0;
    for (final size in groups) {
      if (index >= capped.length) break;
      if (index > 0) out.write(' ');
      final end = (index + size).clamp(0, capped.length);
      out.write(capped.substring(index, end));
      index = end;
    }
    return out.toString();
  }

  /// Échéance mise en forme « MM/AA ».
  static String formatExpiry(String input) {
    final digits = digitsOf(input);
    final capped = digits.length > 4 ? digits.substring(0, 4) : digits;
    if (capped.length <= 2) return capped;
    return '${capped.substring(0, 2)}/${capped.substring(2)}';
  }

  /// Mois et année (sur quatre chiffres) d'une échéance « MM/AA », ou `null`.
  static ({int month, int year})? parseExpiry(String input, DateTime now) {
    final match = RegExp(r'^(\d{2})\s*/?\s*(\d{2})$').firstMatch(input.trim());
    if (match == null) return null;
    final month = int.parse(match.group(1)!);
    if (month < 1 || month > 12) return null;
    final century = now.year - now.year % 100;
    return (month: month, year: century + int.parse(match.group(2)!));
  }

  /// Erreurs de la saisie ; vide si la carte est acceptable.
  static Map<String, CardFieldError> validate(CardInput input, DateTime now) {
    final errors = <String, CardFieldError>{};
    final digits = digitsOf(input.number);
    final brand = brandOf(digits);
    final lengthOk = brand == CardBrand.amex
        ? digits.length == 15
        : digits.length >= 13 && digits.length <= 19;
    if (!lengthOk || !luhnValid(digits)) {
      errors['number'] = CardFieldError.numberInvalid;
    }
    if (input.holder.trim().length < 2) {
      errors['holder'] = CardFieldError.holderMissing;
    }
    final expiry = parseExpiry(input.expiry, now);
    if (expiry == null) {
      errors['expiry'] = CardFieldError.expiryInvalid;
    } else if (!DateTime(expiry.year, expiry.month + 1).isAfter(now)) {
      // Une carte est valable jusqu'à la fin du mois d'échéance.
      errors['expiry'] = CardFieldError.expiryPast;
    }
    final cvcLength = brand == CardBrand.amex ? 4 : 3;
    if (digitsOf(input.cvc).length != cvcLength ||
        digitsOf(input.cvc) != input.cvc.trim()) {
      errors['cvc'] = CardFieldError.cvcInvalid;
    }
    return errors;
  }

  /// Moyen de paiement à conserver : ni numéro complet ni cryptogramme.
  static SavedPaymentMethod toSaved(CardInput input, DateTime now) {
    final digits = digitsOf(input.number);
    final expiry = parseExpiry(input.expiry, now)!;
    return SavedPaymentMethod(
      brand: brandOf(digits),
      last4: digits.substring(digits.length - 4),
      expMonth: expiry.month,
      expYear: expiry.year,
      holder: input.holder.trim(),
    );
  }
}
