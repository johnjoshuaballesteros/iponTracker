import 'package:flutter_test/flutter_test.dart';
import 'package:ipon_tracker/logic.dart';

void main() {
  test('money', () {
    expect(parseMoney('1,000.5'), 100050);
    expect(parseMoney('-5'), null);
    expect(parseMoney('1.005'), null);
  });
  test('month end and leap year', () {
    final d = dues(Freq.monthly, 31, DateTime.utc(2028, 1, 1)).take(3).map(key);
    expect(d, ['2028-01-31', '2028-02-29', '2028-03-31']);
  });
  test('spread keeps every centavo', () {
    expect([0, 1, 2].fold(0, (a, i) => a + cycleAmount(i, 0, 100, 3)), 100);
  });
  test('twice a month keeps dates apart and clamps short months', () {
    final d = dues(Freq.biweekly, 1530, DateTime.utc(2028, 1, 1)).take(4).map(key);
    expect(d, ['2028-01-15', '2028-01-30', '2028-02-15', '2028-02-29']);
  });
  test('money formatting and parsing', () {
    expect(money('₱', 123456), '₱1,234.56');
    expect(parseMoney('0.5'), 50);
    expect(parseMoney('abc'), null);
  });
}
