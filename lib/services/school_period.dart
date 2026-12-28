/// Server-confirmed selection used by all admin screens.
class SchoolPeriod {
  static String? year;
  static String level = 'college';
  static int term = 1;
  static String today = '';
  static List<Map<String, dynamic>> years = [];
  static List<String> unconfigured = [];

  static void clear() {
    year = null;
    level = 'college';
    term = 1;
    today = '';
    years = [];
    unconfigured = [];
  }

  static void accept(Map<String, dynamic> response) {
    years = (response['years'] as List).cast<Map<String, dynamic>>();
    unconfigured = (response['unconfigured'] as List).cast<String>();
    today = response['today'] as String;
    year = response['year'] as String?;
    term = response['term'] as int? ?? 1;
    level = response['level'] as String? ?? 'college';
  }

  /// A school year may finish within its starting year.
  static bool validYear(String id) {
    if (!RegExp(r'^[1-9][0-9]{3}-[0-9]{4}$').hasMatch(id)) return false;
    final first = int.parse(id.substring(0, 4));
    final last = int.parse(id.substring(5));
    return last == first || last == first + 1;
  }

  static List<String> get options => <String>{
    for (final y in years) y['school_year'] as String,
    ...unconfigured,
  }.toList()..sort();

  static Map<String, dynamic>? dates(String? id) {
    for (final y in years) {
      if (y['school_year'] == id) return y;
    }
    return null;
  }

  static String field(bool shs, String key, int n) =>
      '${shs ? "shs_" : ""}$key$n';
  static bool scheduled(String? id, bool shs, int n) =>
      dates(id)?[field(shs, 'start', n)] != null;

  static bool reached(String date) => today.compareTo(date) >= 0;
  static bool lockedFor(bool shs) {
    final start = dates(year)?[field(shs, 'start', 1)];
    return start == null || reached(start);
  }

  static bool get locked => lockedFor(level == 'shs');

  static bool active(String? id, int? n, {bool? shs}) {
    final d = dates(id);
    final isShs = shs ?? level == 'shs';
    if (d == null || n == null || !scheduled(id, isShs, n)) return false;
    return reached(d[field(isShs, 'start', n)]) &&
        today.compareTo(d[field(isShs, 'end', n)]) <= 0;
  }

  /// Switching programs in a module must never give College a third term.
  static int forProgram(bool shs) {
    if (shs == (level == 'shs')) return term;
    final d = dates(year);
    if (d == null) return 1;
    var last = 1;
    for (int i = 1; i <= (shs ? 3 : 2); i++) {
      if (!scheduled(year, shs, i)) break;
      if (reached(d[field(shs, 'open', i)])) last = i;
    }
    if (!active(year, last, shs: shs) &&
        today.compareTo(d[field(shs, 'end', last)]) > 0 &&
        scheduled(year, shs, last + 1)) {
      return last + 1;
    }
    return last;
  }
}
