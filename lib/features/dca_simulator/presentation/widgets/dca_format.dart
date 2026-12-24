import 'package:intl/intl.dart';

const dcaUnknown = '—';

final _money = NumberFormat('#,##0.00', 'en_US');
final _quantity = NumberFormat('#,##0.0000', 'en_US');
final _input = NumberFormat('0.########', 'en_US');

String dcaMoney(double? value) =>
    value == null ? dcaUnknown : _money.format(value);

String dcaQuantity(double value) => _quantity.format(value);

String dcaSigned(double? value) => value == null
    ? dcaUnknown
    : '${value >= 0.005 ? '+' : ''}${_money.format(value)}';

String dcaPercent(double? value, {bool signed = false}) => value == null
    ? dcaUnknown
    : '${signed ? dcaSigned(value) : _money.format(value)}%';

/// As it stands in an input field.
String dcaInput(double? value) => value == null ? '' : _input.format(value);

String dcaDay(DateTime date) => DateFormat('dd/MM/yyyy').format(date);

String dcaMonthName(DateTime date) => 'T${date.month}/${date.year}';
