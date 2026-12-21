// ignore_for_file: implementation_imports, depend_on_referenced_packages
import 'package:flutter/cupertino.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_localizations/src/utils/date_localizations.dart' as dates;
import 'package:intl/intl.dart' as intl;

/// Material and Cupertino texts for the three languages Passy offers.
///
/// Flutter's own GlobalMaterialLocalizations.delegate and
/// GlobalCupertinoLocalizations.delegate carry the texts of every language
/// Flutter knows (about 400 KB of the web app). These delegates build the
/// same objects, the same way, but only for Vietnamese, English and Korean.
const passyLocalizationsDelegates = <LocalizationsDelegate<dynamic>>[
  _PassyMaterialLocalizations(),
  GlobalWidgetsLocalizations.delegate,
  _PassyCupertinoLocalizations(),
];

bool _supported(Locale locale) => const {'vi', 'en', 'ko'}.contains(locale.languageCode);

String _name(Locale locale) {
  final name = intl.Intl.canonicalizedLocale(locale.toString());
  return intl.DateFormat.localeExists(name) ? name : locale.languageCode;
}

class _PassyMaterialLocalizations extends LocalizationsDelegate<MaterialLocalizations> {
  const _PassyMaterialLocalizations();
  static final _loaded = <Locale, MaterialLocalizations>{};

  @override
  bool isSupported(Locale locale) => _supported(locale);

  @override
  Future<MaterialLocalizations> load(Locale locale) {
    return SynchronousFuture(_loaded.putIfAbsent(locale, () {
      dates.loadDateIntlDataIfNotLoaded();
      final n = _name(locale);
      final fullYear = intl.DateFormat.y(n);
      final compact = intl.DateFormat.yMd(n);
      final short = intl.DateFormat.yMMMd(n);
      final medium = intl.DateFormat.MMMEd(n);
      final long = intl.DateFormat.yMMMMEEEEd(n);
      final yearMonth = intl.DateFormat.yMMMM(n);
      final monthDay = intl.DateFormat.MMMd(n);
      final decimal = intl.NumberFormat.decimalPattern(n);
      final twoDigits = intl.NumberFormat('00', n);
      return switch (locale.languageCode) {
        'en' => MaterialLocalizationEn(localeName: n, fullYearFormat: fullYear, compactDateFormat: compact,
            shortDateFormat: short, mediumDateFormat: medium, longDateFormat: long, yearMonthFormat: yearMonth,
            shortMonthDayFormat: monthDay, decimalFormat: decimal, twoDigitZeroPaddedFormat: twoDigits),
        'ko' => MaterialLocalizationKo(localeName: n, fullYearFormat: fullYear, compactDateFormat: compact,
            shortDateFormat: short, mediumDateFormat: medium, longDateFormat: long, yearMonthFormat: yearMonth,
            shortMonthDayFormat: monthDay, decimalFormat: decimal, twoDigitZeroPaddedFormat: twoDigits),
        _ => MaterialLocalizationVi(localeName: n, fullYearFormat: fullYear, compactDateFormat: compact,
            shortDateFormat: short, mediumDateFormat: medium, longDateFormat: long, yearMonthFormat: yearMonth,
            shortMonthDayFormat: monthDay, decimalFormat: decimal, twoDigitZeroPaddedFormat: twoDigits),
      };
    }));
  }

  @override
  bool shouldReload(covariant LocalizationsDelegate<MaterialLocalizations> old) => false;
}

class _PassyCupertinoLocalizations extends LocalizationsDelegate<CupertinoLocalizations> {
  const _PassyCupertinoLocalizations();
  static final _loaded = <Locale, CupertinoLocalizations>{};

  @override
  bool isSupported(Locale locale) => _supported(locale);

  @override
  Future<CupertinoLocalizations> load(Locale locale) {
    return SynchronousFuture(_loaded.putIfAbsent(locale, () {
      dates.loadDateIntlDataIfNotLoaded();
      final n = _name(locale);
      final fullYear = intl.DateFormat.y(n);
      final day = intl.DateFormat.d(n);
      final weekday = intl.DateFormat.E(n);
      final medium = intl.DateFormat.MMMEd(n);
      final hour = intl.DateFormat('HH', n);
      final minute = intl.DateFormat.m(n);
      final twoMinute = intl.DateFormat('mm', n);
      final second = intl.DateFormat.s(n);
      final decimal = intl.NumberFormat.decimalPattern(n);
      return switch (locale.languageCode) {
        'en' => CupertinoLocalizationEn(localeName: n, fullYearFormat: fullYear, dayFormat: day,
            weekdayFormat: weekday, mediumDateFormat: medium, singleDigitHourFormat: hour,
            singleDigitMinuteFormat: minute, doubleDigitMinuteFormat: twoMinute,
            singleDigitSecondFormat: second, decimalFormat: decimal),
        'ko' => CupertinoLocalizationKo(localeName: n, fullYearFormat: fullYear, dayFormat: day,
            weekdayFormat: weekday, mediumDateFormat: medium, singleDigitHourFormat: hour,
            singleDigitMinuteFormat: minute, doubleDigitMinuteFormat: twoMinute,
            singleDigitSecondFormat: second, decimalFormat: decimal),
        _ => CupertinoLocalizationVi(localeName: n, fullYearFormat: fullYear, dayFormat: day,
            weekdayFormat: weekday, mediumDateFormat: medium, singleDigitHourFormat: hour,
            singleDigitMinuteFormat: minute, doubleDigitMinuteFormat: twoMinute,
            singleDigitSecondFormat: second, decimalFormat: decimal),
      };
    }));
  }

  @override
  bool shouldReload(covariant LocalizationsDelegate<CupertinoLocalizations> old) => false;
}
