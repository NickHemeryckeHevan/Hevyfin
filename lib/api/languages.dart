/// mpv language lists: "eng" also matches "en".
String mpvLangs(String iso3) => switch (iso3) {
  'eng' => 'eng,en',
  'dut' || 'nld' => 'dut,nld,nl',
  'fre' || 'fra' => 'fre,fra,fr',
  'ger' || 'deu' => 'ger,deu,de',
  'spa' => 'spa,es',
  'jpn' => 'jpn,ja',
  _ => iso3,
};

/// A track's language in words ("eng" is English); the code itself when it isn't a common one.
String languageName(String? code) {
  final c = (code ?? '').toLowerCase().split('-').first;
  if (c.isEmpty || c == 'und') return '';
  const names = {
    'English': ['eng', 'en'], 'Dutch': ['dut', 'nld', 'nl'], 'French': ['fre', 'fra', 'fr'], 'German': ['ger', 'deu', 'de'],
    'Spanish': ['spa', 'es'], 'Japanese': ['jpn', 'ja'], 'Italian': ['ita', 'it'], 'Portuguese': ['por', 'pt'],
    'Korean': ['kor', 'ko'], 'Chinese': ['chi', 'zho', 'zh'], 'Polish': ['pol', 'pl'], 'Russian': ['rus', 'ru'],
    'Swedish': ['swe', 'sv'], 'Danish': ['dan', 'da'], 'Norwegian': ['nor', 'nob', 'no', 'nb'], 'Finnish': ['fin', 'fi'],
    'Turkish': ['tur', 'tr'], 'Arabic': ['ara', 'ar'], 'Hindi': ['hin', 'hi'], 'Czech': ['cze', 'ces', 'cs'],
    'Greek': ['gre', 'ell', 'el'], 'Hungarian': ['hun', 'hu'], 'Romanian': ['rum', 'ron', 'ro'], 'Ukrainian': ['ukr', 'uk'],
    'Hebrew': ['heb', 'he'], 'Thai': ['tha', 'th'], 'Vietnamese': ['vie', 'vi'], 'Indonesian': ['ind', 'id'],
  };
  return names.entries.where((e) => e.value.contains(c)).firstOrNull?.key ?? c.toUpperCase();
}

bool langMatches(String? lang, String want) => lang != null && mpvLangs(want).split(',').contains(lang.toLowerCase().split('-').first);
