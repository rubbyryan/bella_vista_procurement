import 'package:flutter_test/flutter_test.dart';
import 'package:bella_vista_procurement/core/password_rule.dart';

void main() {
  test('strong passwords pass', () {
    expect(passwordProblem('Bella#2026'), isNull);
    expect(passwordScore('Bella#2026'), 4);
  });

  test('weak passwords say what is missing', () {
    expect(passwordProblem('Ab1!efg'), 'At least 8 characters');
    expect(passwordProblem('bella#2026'), 'Add a capital letter');
    expect(passwordProblem('Bella#Vista'), 'Add a number');
    expect(passwordProblem('Bella2026'), startsWith('Add a special character'));
    expect(passwordProblem('Bella #2026'), 'No spaces');
  });
}
