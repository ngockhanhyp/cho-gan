part of 'cloud_app.dart';

String groupMarketDigits(String digits) =>
    digits.replaceAllMapped(RegExp(r'\d(?=(\d{3})+$)'), (match) => '${match[0]}.');

int? parseMarketPrice(String value) => int.tryParse(value.replaceAll('.', ''));

class MarketPriceFormatter extends TextInputFormatter {
  const MarketPriceFormatter();

  @override
  TextEditingValue formatEditUpdate(TextEditingValue oldValue, TextEditingValue newValue) {
    if (!newValue.composing.isCollapsed) return newValue;
    final digits = newValue.text.replaceAll(RegExp(r'[^0-9]'), '');
    final text = groupMarketDigits(digits);
    final cursor = newValue.selection.extentOffset;
    if (cursor < 0 || cursor >= newValue.text.length) {
      return TextEditingValue(text: text, selection: TextSelection.collapsed(offset: text.length));
    }
    final digitsBefore = newValue.text.substring(0, cursor).replaceAll(RegExp(r'[^0-9]'), '').length;
    var offset = digitsBefore;
    for (var i = 0; i < offset && i < text.length; i++) {
      if (text[i] == '.') offset++;
    }
    return TextEditingValue(text: text, selection: TextSelection.collapsed(offset: offset));
  }
}
