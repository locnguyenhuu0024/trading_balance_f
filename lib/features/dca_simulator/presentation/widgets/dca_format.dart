import 'dart:math' as math;

import 'package:intl/intl.dart';

import '../../domain/dca_models.dart';

const dcaUnknown = '—';

final _money = NumberFormat('#,##0.00', 'en_US');
final _quantity = NumberFormat('#,##0.0000', 'en_US');
final _input = NumberFormat('0.########', 'en_US');
final _smallInput = NumberFormat('0.################', 'en_US');

String dcaMoney(double? value) =>
    value == null ? dcaUnknown : _money.format(value);

/// Two decimals from 10 up; below, about five digits that matter.
String dcaPrice(double? value) {
  if (value == null || value == 0 || !value.isFinite || value.abs() >= 10) {
    return dcaMoney(value);
  }
  final decimals = 4 - (math.log(value.abs()) / math.ln10).floor();
  return NumberFormat('0.00${'#' * (decimals - 2)}', 'en_US').format(value);
}

/// A liquidation price; a long with enough money of its own has none.
String dcaThreshold(double value) => value > 0 ? dcaPrice(value) : 'Không có';

String dcaQuantity(double value) => value > 0 && value < 1
    ? dcaPrice(value).padRight(6, '0')
    : _quantity.format(value);

String dcaSigned(double? value) => value == null
    ? dcaUnknown
    : '${value >= 0.005 ? '+' : ''}${_money.format(value)}';

String dcaPercent(double? value, {bool signed = false}) => value == null
    ? dcaUnknown
    : '${signed ? dcaSigned(value) : _money.format(value)}%';

/// As it stands in an input field.
String dcaInput(double? value) => value == null
    ? ''
    : (value.abs() < 0.001 ? _smallInput : _input).format(value);

String dcaDay(DateTime date) => DateFormat('dd/MM/yyyy').format(date);

String dcaMonthName(DateTime date) => 'T${date.month}/${date.year}';

/// What the figures of a position are called.
class DcaWords {
  const DcaWords({
    required this.coin,
    required this.quote,
    required this.kind,
    required this.isShort,
  });

  final String coin;
  final String quote;
  final DcaKind kind;
  final bool isShort;

  bool get isContract => kind == DcaKind.futures;
  bool get isPlainLong => !isContract && !isShort;

  String get side => isShort ? 'Bán khống' : 'Mua';
  String get quantity => isShort
      ? '$coin bán khống'
      : isContract
      ? '$coin đang mua'
      : '$coin đang giữ';
  String get entry => isPlainLong ? 'Giá vốn' : 'Giá vào';
  String get cost => isContract ? 'Phí funding' : 'Lãi vay';
  String get breakEven =>
      isContract ? 'Hòa vốn gồm funding' : 'Hòa vốn gồm lãi vay';
  String get rate => '${isContract ? 'Funding' : 'Lãi vay'} (%/năm)';
  String get added => '${isPlainLong ? 'Vay' : 'Đòn bẩy'} thêm ($quote)';
}
