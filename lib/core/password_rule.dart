/// The password rule, the same as the server's (PasswordPolicy): 8 to 72 characters with at least one
/// capital letter, one number and one special character, and no spaces.
const kPasswordRule = '8 to 72 characters, with a capital letter, a number and a special character (! @ # \$ %)';

/// What is wrong with [pw], or null when it meets the rule.
String? passwordProblem(String pw) {
  if (pw.length < 8) return 'At least 8 characters';
  if (pw.length > 72) return 'At most 72 characters';
  if (pw.contains(RegExp(r'\s'))) return 'No spaces';
  if (!pw.contains(RegExp(r'[A-Z]'))) return 'Add a capital letter';
  if (!pw.contains(RegExp(r'[0-9]'))) return 'Add a number';
  if (!pw.contains(RegExp(r'[^A-Za-z0-9]'))) return 'Add a special character, e.g. ! @ # \$ %';
  return null;
}

/// 0 to 4: how many of the four parts of the rule [pw] meets (length, capital, number, special).
int passwordScore(String pw) => [
      pw.length >= 8,
      pw.contains(RegExp(r'[A-Z]')),
      pw.contains(RegExp(r'[0-9]')),
      pw.contains(RegExp(r'[^A-Za-z0-9\s]')),
    ].where((x) => x).length;
