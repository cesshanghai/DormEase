/// Keyword-based category suggestion (English + Tagalog).
/// A keyword matches at the START of a word, so "leak" also matches "leaking".
const Map<String, List<String>> _keywords = {
  'Plumbing': [
    'plumb', 'faucet', 'leak', 'drip', 'pipe', 'toilet', 'flush', 'clog', 'drain', 'shower', 'sink', 'bidet',
    'water', 'tap', 'heater', 'sewer', 'overflow', 'flood', 'gripo', 'tulo', 'barado', 'inidoro', 'tubig', 'lababo',
  ],
  'Electrical': [
    'electric', 'light', 'bulb', 'outlet', 'socket', 'switch', 'wiring', 'wire', 'power', 'breaker', 'fuse', 'spark',
    'short circuit', 'plug', 'extension', 'charger', 'aircon', 'air con', 'fan', 'blackout', 'brownout', 'voltage',
    'ilaw', 'kuryente', 'saksakan', 'kable', 'bentilador',
  ],
  'Furniture': [
    'furniture', 'bed', 'mattress', 'chair', 'table', 'desk', 'cabinet', 'closet', 'wardrobe', 'drawer', 'shelf',
    'door', 'window', 'lock', 'hinge', 'knob', 'handle', 'curtain', 'broken', 'kama', 'kutson', 'upuan', 'mesa',
    'aparador', 'kabinet', 'pinto', 'bintana', 'kandado',
  ],
  'Cleaning': [
    'clean', 'dirty', 'dirt', 'trash', 'garbage', 'rubbish', 'cockroach', 'roach', 'ant', 'rat', 'mice', 'mouse',
    'pest', 'insect', 'bug', 'mold', 'mould', 'smell', 'odor', 'odour', 'stink', 'stain', 'dust', 'sweep', 'mop',
    'basura', 'ipis', 'daga', 'langgam', 'surot', 'marumi', 'mabaho', 'amoy', 'linis', 'alikabok',
  ],
};

const List<String> maintenanceCategories = ['Plumbing', 'Electrical', 'Furniture', 'Cleaning'];

String? detectCategory(String text) {
  final lower = text.toLowerCase().trim();
  if (lower.isEmpty) return null;

  String? best;
  var bestScore = 0;
  for (final entry in _keywords.entries) {
    var score = 0;
    for (final w in entry.value) {
      if (RegExp('(^|[^a-z0-9])${RegExp.escape(w)}', caseSensitive: false).hasMatch(lower)) {
        score++;
      }
    }
    if (score > bestScore) {
      best = entry.key;
      bestScore = score;
    }
  }
  return best;
}
