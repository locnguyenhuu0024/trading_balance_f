import 'dart:math' as math;

import 'package:intl/intl.dart';

import '../../domain/dca_models.dart';

const dcaUnknown = '—';

final _money = NumberFormat('#,##0.00', 'en_US');
final _quantity = NumberFormat('#,##0.0000', 'en_US');
final _whole = NumberFormat('#,##0', 'en_US');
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

/// Short, for a comparison side by side.
String dcaRoi(double? value) => value == null
    ? dcaUnknown
    : '${value >= 0.5 ? '+' : ''}${_whole.format(value)}%';

/// As it stands in an input field.
String dcaInput(double? value) => value == null
    ? ''
    : (value.abs() < 0.001 ? _smallInput : _input).format(value);

String dcaDay(DateTime date) => DateFormat('dd/MM/yyyy').format(date);

String dcaMonthName(DateTime date) => 'T${date.month}/${date.year}';

/// [value] rounded up in what is shown, so that it still suffices.
double dcaRoundUp(double value, {bool isMoney = false}) {
  if (value <= 0) return 0;
  final digits = isMoney
      ? 2
      : value >= 1
      ? 4
      : 4 - (math.log(value) / math.ln10).floor();
  final factor = math.pow(10, digits);
  return (value * factor - 1e-6).ceil() / factor;
}

String dcaHandlingName(DcaHandling handling) => switch (handling) {
  DcaHandling.none => 'Không xử lý',
  DcaHandling.noLoan => 'Ngừng vay thêm',
  DcaHandling.protect => 'Tăng bảo vệ',
  DcaHandling.reduce => 'Giảm vị thế',
  DcaHandling.topUp => 'Nạp thêm tiền',
};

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
  String get _add => isShort ? 'bán khống' : 'mua';

  /// What [handling] does in a month that would end below the level.
  String handling(DcaHandling handling) => switch (handling) {
    DcaHandling.none => 'Vẫn $_add thêm như thường lệ.',
    DcaHandling.noLoan => 'Chỉ $_add thêm bằng tiền tự có.',
    DcaHandling.protect =>
      isPlainLong
          ? 'Dùng tiền tự có để trả nợ thay vì mua.'
          : 'Dùng tiền tự có làm ký quỹ, không $_add thêm.',
    DcaHandling.reduce => 'Tăng bảo vệ; còn thiếu thì đóng bớt vị thế.',
    DcaHandling.topUp =>
      'Tăng bảo vệ; còn thiếu thì nạp thêm từ khoản dự phòng.',
  };

  /// Money that brings the level back.
  String get protection => isPlainLong ? 'Trả bớt nợ' : 'Nạp thêm ký quỹ';

  String action(DcaAction action) => action.closed > 0
      ? 'Đóng ${dcaQuantity(action.closed)}'
      : action.added > 0
      ? 'Nạp thêm ${dcaMoney(action.added)}'
      : action.handling == DcaHandling.noLoan
      ? 'Không vay'
      : isPlainLong
      ? 'Trả nợ'
      : 'Thêm ký quỹ';
  String get added => '${isPlainLong ? 'Vay' : 'Đòn bẩy'} thêm ($quote)';
}
