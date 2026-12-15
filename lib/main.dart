import 'dart:math' as math;
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

const String kAppVersion = '0.3.0';
const String kBuildTag = String.fromEnvironment(
  'BUILD_TAG',
  defaultValue: '261215a',
);
const String kSupabaseUrl = String.fromEnvironment(
  'SUPABASE_URL',
  defaultValue: 'DIN_SUPABASE_URL',
);
const String kSupabaseAnonKey = String.fromEnvironment(
  'SUPABASE_ANON_KEY',
  defaultValue: 'DIN_SUPABASE_ANON_KEY',
);

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  await Supabase.initialize(
    url: kSupabaseUrl,
    anonKey: kSupabaseAnonKey,
  );

  runApp(const TestWebApkApp());
}

class TestWebApkApp extends StatelessWidget {
  const TestWebApkApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'TestWebApk Lommeregner',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(
          seedColor: const Color(0xFF6B5368),
          brightness: Brightness.light,
        ),
        useMaterial3: true,
      ),
      builder: (context, child) {
        if (!kIsWeb) return child!;
        return ColoredBox(
          color: const Color(0xFFE5E6EB),
          child: Center(
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 8),
              child: ConstrainedBox(
                constraints: const BoxConstraints(
                  maxWidth: 420,
                  maxHeight: 880,
                ),
                child: AspectRatio(
                  aspectRatio: 9 / 19,
                  child: Container(
                    decoration: BoxDecoration(
                      color: const Color(0xFFF6F6F9),
                      borderRadius: BorderRadius.circular(32),
                      boxShadow: const [
                        BoxShadow(
                          color: Color(0x26000000),
                          blurRadius: 24,
                          offset: Offset(0, 10),
                        ),
                      ],
                    ),
                    clipBehavior: Clip.antiAlias,
                    child: child,
                  ),
                ),
              ),
            ),
          ),
        );
      },
      home: const LommeregnerSide(),
    );
  }
}

class BeregningPost {
  final String id;
  final String udtryk;
  final double resultat;
  final DateTime oprettetAt;

  BeregningPost({
    required this.id,
    required this.udtryk,
    required this.resultat,
    required this.oprettetAt,
  });

  factory BeregningPost.fromMap(Map<String, dynamic> map) {
    return BeregningPost(
      id: map['id'].toString(),
      udtryk: map['udtryk'] as String? ?? '',
      resultat: (map['resultat'] as num?)?.toDouble() ?? 0,
      oprettetAt:
          DateTime.tryParse(map['oprettet_at']?.toString() ?? '')?.toLocal() ??
              DateTime.now(),
    );
  }
}

class LommeregnerSide extends StatefulWidget {
  const LommeregnerSide({super.key});

  @override
  State<LommeregnerSide> createState() => _LommeregnerSideState();
}

class _LommeregnerSideState extends State<LommeregnerSide> {
  final SupabaseClient _db = Supabase.instance.client;

  String _udtryk = '';
  String _forhaandsResultat = '';
  bool _sidsteVarLigMed = false;

  bool _visVidenskabelig = true;
  bool _erDeg = true;
  bool _erInv = false;

  bool _gemmer = false;
  bool _henterHistorik = false;
  List<BeregningPost> _historik = [];

  @override
  void initState() {
    super.initState();
    _hentSenesteTi();
  }

  String _formaterTal(double tal) {
    if (tal.isNaN || tal.isInfinite) return 'Fejl';
    if (tal.abs() < 1e-12) tal = 0;
    if (tal == tal.roundToDouble() && tal.abs() < 1e15) {
      return tal.toInt().toString();
    }
    String tekst = tal.toStringAsPrecision(10);
    if (!tekst.contains('e') && !tekst.contains('E')) {
      tekst = tekst.replaceFirst(RegExp(r'\.?0+$'), '');
    }
    return tekst.replaceAll('.', ',');
  }

  void _visBesked(String tekst, {bool erFejl = false}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(tekst),
        behavior: SnackBarBehavior.floating,
        backgroundColor: erFejl ? Theme.of(context).colorScheme.error : null,
      ),
    );
  }

  void _opdaterForhaandsResultat() {
    if (_udtryk.isEmpty) {
      _forhaandsResultat = '';
      return;
    }
    final res = _evaluerUdtryk(_udtryk);
    if (res == null || res.isNaN || res.isInfinite) {
      _forhaandsResultat = '';
    } else {
      final formateret = _formaterTal(res);
      _forhaandsResultat = (formateret == _udtryk) ? '' : formateret;
    }
  }

  void _tilfoejToken(String token, {bool erOperator = false}) {
    setState(() {
      if (_sidsteVarLigMed) {
        if (erOperator && _udtryk.isNotEmpty) {
          _sidsteVarLigMed = false;
        } else {
          _udtryk = '';
          _sidsteVarLigMed = false;
        }
      }

      if (token == ',') {
        final match = RegExp(r'[0-9,]+$').firstMatch(_udtryk);
        if (match != null && match.group(0)!.contains(',')) {
          return;
        }
        if (match == null) {
          _udtryk += '0,';
          _opdaterForhaandsResultat();
          return;
        }
      }

      _udtryk += token;
      _opdaterForhaandsResultat();
    });
  }

  void _trykParentes() {
    setState(() {
      if (_sidsteVarLigMed) {
        _udtryk = '';
        _sidsteVarLigMed = false;
      }
      final aabne = '('.allMatches(_udtryk).length;
      final lukkede = ')'.allMatches(_udtryk).length;
      if (_udtryk.isEmpty) {
        _udtryk += '(';
      } else {
        final sidste = _udtryk[_udtryk.length - 1];
        final kanLukke = aabne > lukkede &&
            (RegExp(r'[0-9)πe!%]').hasMatch(sidste));
        if (kanLukke) {
          _udtryk += ')';
        } else if (RegExp(r'[0-9)πe!%]').hasMatch(sidste)) {
          _udtryk += '×(';
        } else {
          _udtryk += '(';
        }
      }
      _opdaterForhaandsResultat();
    });
  }

  void _rydAlt() {
    setState(() {
      _udtryk = '';
      _forhaandsResultat = '';
      _sidsteVarLigMed = false;
    });
  }

  void _sletSidsteTegn() {
    setState(() {
      _sidsteVarLigMed = false;
      if (_udtryk.isEmpty) return;
      const funktioner = [
        'sin⁻¹(',
        'cos⁻¹(',
        'tan⁻¹(',
        'sin(',
        'cos(',
        'tan(',
        'ln(',
        'log(',
        '√(',
        '10^(',
        'e^(',
      ];
      for (final fn in funktioner) {
        if (_udtryk.endsWith(fn)) {
          _udtryk = _udtryk.substring(0, _udtryk.length - fn.length);
          _opdaterForhaandsResultat();
          return;
        }
      }
      _udtryk = _udtryk.substring(0, _udtryk.length - 1);
      _opdaterForhaandsResultat();
    });
  }

  void _beregnLigMed() {
    if (_udtryk.isEmpty) return;
    final res = _evaluerUdtryk(_udtryk);
    setState(() {
      if (res == null || res.isNaN || res.isInfinite) {
        _forhaandsResultat = 'Formatfejl';
      } else {
        _udtryk = _formaterTal(res);
        _forhaandsResultat = '';
        _sidsteVarLigMed = true;
      }
    });
  }

  Future<void> _gemResultatIDb() async {
    if (_gemmer) return;
    final udtrykDerGemmes = _udtryk.isEmpty ? '0' : _udtryk;
    final res = _evaluerUdtryk(udtrykDerGemmes);
    if (res == null || res.isNaN || res.isInfinite) {
      _visBesked('Der er ikke et gyldigt udtryk at gemme.', erFejl: true);
      return;
    }

    setState(() => _gemmer = true);
    try {
      await _db.from('testwebapk_beregninger').insert({
        'udtryk': udtrykDerGemmes,
        'resultat': res,
      });
      await _hentSenesteTi();
      _visBesked('Gemt i Supabase (${_formaterTal(res)}).');
    } catch (e) {
      _visBesked('Kunne ikke gemme: $e', erFejl: true);
    } finally {
      if (mounted) setState(() => _gemmer = false);
    }
  }

  Future<void> _hentSenesteTi() async {
    if (_henterHistorik) return;
    setState(() => _henterHistorik = true);
    try {
      final data = await _db
          .from('testwebapk_beregninger')
          .select('id, udtryk, resultat, oprettet_at')
          .order('oprettet_at', ascending: false)
          .limit(10);

      final liste = (data as List<dynamic>)
          .map((row) => BeregningPost.fromMap(row as Map<String, dynamic>))
          .toList();

      if (mounted) {
        setState(() => _historik = liste);
      }
    } catch (e) {
      _visBesked('Kunne ikke hente historik: $e', erFejl: true);
    } finally {
      if (mounted) setState(() => _henterHistorik = false);
    }
  }

  void _visHistorikSheet() {
    _hentSenesteTi();
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: const Color(0xFFF6F6F9),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (sheetContext) {
        return StatefulBuilder(
          builder: (context, setSheetState) {
            return DraggableScrollableSheet(
              expand: false,
              initialChildSize: 0.62,
              minChildSize: 0.4,
              maxChildSize: 0.9,
              builder: (context, scrollController) {
                return Padding(
                  padding: const EdgeInsets.fromLTRB(20, 12, 20, 20),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Center(
                        child: Container(
                          width: 40,
                          height: 4,
                          margin: const EdgeInsets.only(bottom: 12),
                          decoration: BoxDecoration(
                            color: Colors.grey.shade400,
                            borderRadius: BorderRadius.circular(2),
                          ),
                        ),
                      ),
                      Row(
                        children: [
                          const Expanded(
                            child: Text(
                              'Historik (Supabase)',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 18,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                          const SizedBox(width: 6),
                          FilledButton.tonalIcon(
                            onPressed: _gemmer
                                ? null
                                : () async {
                                    await _gemResultatIDb();
                                    if (context.mounted) {
                                      setSheetState(() {});
                                    }
                                  },
                            style: FilledButton.styleFrom(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 10,
                                vertical: 8,
                              ),
                              visualDensity: VisualDensity.compact,
                            ),
                            icon: const Icon(
                              Icons.cloud_upload_outlined,
                              size: 18,
                            ),
                            label: const Text('Gem nu'),
                          ),
                          const SizedBox(width: 2),
                          IconButton(
                            tooltip: 'Opdater',
                            visualDensity: VisualDensity.compact,
                            padding: EdgeInsets.zero,
                            constraints: const BoxConstraints(
                              minWidth: 36,
                              minHeight: 36,
                            ),
                            onPressed: () async {
                              await _hentSenesteTi();
                              if (context.mounted) {
                                setSheetState(() {});
                              }
                            },
                            icon: const Icon(Icons.refresh),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      Expanded(
                        child: _historik.isEmpty
                            ? const Center(
                                child: Text('Ingen gemte beregninger endnu.'),
                              )
                            : ListView.separated(
                                controller: scrollController,
                                itemCount: _historik.length,
                                separatorBuilder: (_, __) =>
                                    const Divider(height: 1),
                                itemBuilder: (context, index) {
                                  final post = _historik[index];
                                  final tidTekst =
                                      '${post.oprettetAt.day.toString().padLeft(2, '0')}/${post.oprettetAt.month.toString().padLeft(2, '0')} '
                                      '${post.oprettetAt.hour.toString().padLeft(2, '0')}:${post.oprettetAt.minute.toString().padLeft(2, '0')}';
                                  return ListTile(
                                    contentPadding: EdgeInsets.zero,
                                    title: Text(
                                      post.udtryk,
                                      style: const TextStyle(
                                        fontSize: 15,
                                        color: Color(0xFF49454F),
                                      ),
                                    ),
                                    subtitle: Text(
                                      '= ${_formaterTal(post.resultat)}  ($tidTekst)',
                                      style: const TextStyle(
                                        fontSize: 17,
                                        fontWeight: FontWeight.w600,
                                        color: Color(0xFF1D1B20),
                                      ),
                                    ),
                                    trailing:
                                        const Icon(Icons.north_west, size: 18),
                                    onTap: () {
                                      setState(() {
                                        _udtryk = _formaterTal(post.resultat);
                                        _forhaandsResultat = '';
                                        _sidsteVarLigMed = false;
                                      });
                                      Navigator.of(sheetContext).pop();
                                    },
                                  );
                                },
                              ),
                      ),
                    ],
                  ),
                );
              },
            );
          },
        );
      },
    );
  }

  void _visOmDialog() {
    showDialog<void>(
      context: context,
      builder: (dialogContext) {
        return AlertDialog(
          title: const Text('Om TestWebApk Lommeregner'),
          content: const Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Version: v$kAppVersion ($kBuildTag)',
                style: TextStyle(fontWeight: FontWeight.bold),
              ),
              SizedBox(height: 8),
              Text(
                  'Videnskabelig lommeregner med historik synkroniseret via Supabase.'),
              SizedBox(height: 8),
              Text('Tabel: public.testwebapk_beregninger'),
              Text('Format: Ens portrætformat på Web og Android APK'),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(),
              child: const Text('Luk'),
            ),
          ],
        );
      },
    );
  }

  double? _evaluerUdtryk(String raaInput) {
    try {
      String expr = raaInput
          .replaceAll(',', '.')
          .replaceAll(' ', '')
          .replaceAll('sin⁻¹', 'asin')
          .replaceAll('cos⁻¹', 'acos')
          .replaceAll('tan⁻¹', 'atan');

      if (expr.isEmpty) return null;

      final aabne = '('.allMatches(expr).length;
      final lukkede = ')'.allMatches(expr).length;
      if (aabne > lukkede) {
        expr += ')' * (aabne - lukkede);
      }

      final parser = _MatematikParser(expr, erDeg: _erDeg);
      return parser.parse();
    } catch (_) {
      return null;
    }
  }

  @override
  Widget build(BuildContext context) {
    const baggrund = Color(0xFFF6F6F9);
    const knapStandard = Color(0xFFE5E6EB);
    const knapTekst = Color(0xFF2B2D33);
    const acBagrund = Color(0xFFD5E2FA);
    const acTekst = Color(0xFF1D4ED8);
    const ligMedBaggrund = Color(0xFF6B5368);
    const aktivToggleBaggrund = Color(0xFFD8D6E4);

    return Scaffold(
      backgroundColor: baggrund,
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 8, 14, 14),
          child: Column(
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  IconButton(
                    onPressed: _visHistorikSheet,
                    tooltip: 'Historik',
                    icon: const Icon(
                      Icons.history,
                      color: Color(0xFF49454F),
                      size: 24,
                    ),
                  ),
                  Text(
                    'v$kAppVersion $kBuildTag',
                    style: const TextStyle(
                      fontSize: 12,
                      color: Color(0xFF79747E),
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                  PopupMenuButton<String>(
                    tooltip: 'Menu',
                    icon: const Icon(
                      Icons.more_vert,
                      color: Color(0xFF49454F),
                      size: 24,
                    ),
                    onSelected: (valg) {
                      if (valg == 'gem') {
                        _gemResultatIDb();
                      } else if (valg == 'historik') {
                        _visHistorikSheet();
                      } else if (valg == 'om') {
                        _visOmDialog();
                      }
                    },
                    itemBuilder: (context) => const [
                      PopupMenuItem(
                        value: 'gem',
                        child: ListTile(
                          dense: true,
                          contentPadding: EdgeInsets.zero,
                          leading: Icon(Icons.cloud_upload_outlined),
                          title: Text('Gem resultat i DB'),
                        ),
                      ),
                      PopupMenuItem(
                        value: 'historik',
                        child: ListTile(
                          dense: true,
                          contentPadding: EdgeInsets.zero,
                          leading: Icon(Icons.history),
                          title: Text('Historik (seneste 10)'),
                        ),
                      ),
                      PopupMenuItem(
                        value: 'om',
                        child: ListTile(
                          dense: true,
                          contentPadding: EdgeInsets.zero,
                          leading: Icon(Icons.info_outline),
                          title: Text('Om'),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
              Expanded(
                flex: _visVidenskabelig ? 3 : 4,
                child: Container(
                  width: double.infinity,
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.end,
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      SingleChildScrollView(
                        scrollDirection: Axis.horizontal,
                        reverse: true,
                        child: Text(
                          _udtryk.isEmpty ? ' ' : _udtryk,
                          style: const TextStyle(
                            fontSize: 44,
                            fontWeight: FontWeight.w400,
                            color: Color(0xFF1D1B20),
                            letterSpacing: -0.5,
                          ),
                        ),
                      ),
                      const SizedBox(height: 4),
                      SizedBox(
                        height: 32,
                        child: Text(
                          _forhaandsResultat,
                          style: TextStyle(
                            fontSize: 22,
                            color: _forhaandsResultat == 'Formatfejl'
                                ? Theme.of(context).colorScheme.error
                                : const Color(0xFF625B71),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  IconButton(
                    onPressed: () {
                      setState(() => _visVidenskabelig = !_visVidenskabelig);
                    },
                    tooltip: _visVidenskabelig
                        ? 'Skjul videnskabelige funktioner'
                        : 'Vis videnskabelige funktioner',
                    icon: Icon(
                      _visVidenskabelig
                          ? Icons.unfold_less
                          : Icons.unfold_more,
                      color: const Color(0xFF49454F),
                      size: 22,
                    ),
                  ),
                  TextButton.icon(
                    onPressed: _gemmer ? null : _gemResultatIDb,
                    style: TextButton.styleFrom(
                      foregroundColor: const Color(0xFF49454F),
                      padding: const EdgeInsets.symmetric(
                          horizontal: 10, vertical: 4),
                    ),
                    icon: _gemmer
                        ? const SizedBox(
                            width: 14,
                            height: 14,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.cloud_upload_outlined, size: 17),
                    label: Text(
                      _gemmer ? 'Gemmer...' : 'Gem i DB',
                      style: const TextStyle(fontSize: 12.5),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 4),
              Expanded(
                flex: _visVidenskabelig ? 7 : 6,
                child: Column(
                  children: [
                    if (_visVidenskabelig) ...[
                      _BygKnapRaekke([
                        _KnapSpec(
                          label: _erInv ? 'x²' : '√',
                          bg: knapStandard,
                          fg: knapTekst,
                          onTap: () => _tilfoejToken(_erInv ? '^2' : '√('),
                        ),
                        _KnapSpec(
                          label: 'π',
                          bg: knapStandard,
                          fg: knapTekst,
                          onTap: () => _tilfoejToken('π'),
                        ),
                        _KnapSpec(
                          label: '^',
                          bg: knapStandard,
                          fg: knapTekst,
                          onTap: () => _tilfoejToken('^', erOperator: true),
                        ),
                        _KnapSpec(
                          label: '!',
                          bg: knapStandard,
                          fg: knapTekst,
                          onTap: () => _tilfoejToken('!'),
                        ),
                      ]),
                      _BygKnapRaekke([
                        _KnapSpec(
                          label: _erDeg ? 'Deg' : 'Rad',
                          bg: _erDeg ? knapStandard : aktivToggleBaggrund,
                          fg: knapTekst,
                          fontSize: 18,
                          onTap: () {
                            setState(() {
                              _erDeg = !_erDeg;
                              _opdaterForhaandsResultat();
                            });
                          },
                        ),
                        _KnapSpec(
                          label: _erInv ? 'sin⁻¹' : 'sin',
                          bg: knapStandard,
                          fg: knapTekst,
                          fontSize: _erInv ? 16 : 19,
                          onTap: () =>
                              _tilfoejToken(_erInv ? 'sin⁻¹(' : 'sin('),
                        ),
                        _KnapSpec(
                          label: _erInv ? 'cos⁻¹' : 'cos',
                          bg: knapStandard,
                          fg: knapTekst,
                          fontSize: _erInv ? 16 : 19,
                          onTap: () =>
                              _tilfoejToken(_erInv ? 'cos⁻¹(' : 'cos('),
                        ),
                        _KnapSpec(
                          label: _erInv ? 'tan⁻¹' : 'tan',
                          bg: knapStandard,
                          fg: knapTekst,
                          fontSize: _erInv ? 16 : 19,
                          onTap: () =>
                              _tilfoejToken(_erInv ? 'tan⁻¹(' : 'tan('),
                        ),
                      ]),
                      _BygKnapRaekke([
                        _KnapSpec(
                          label: 'Inv',
                          bg: _erInv ? aktivToggleBaggrund : knapStandard,
                          fg: knapTekst,
                          fontSize: 18,
                          onTap: () => setState(() => _erInv = !_erInv),
                        ),
                        _KnapSpec(
                          label: 'e',
                          bg: knapStandard,
                          fg: knapTekst,
                          onTap: () => _tilfoejToken('e'),
                        ),
                        _KnapSpec(
                          label: _erInv ? 'eˣ' : 'ln',
                          bg: knapStandard,
                          fg: knapTekst,
                          fontSize: 18,
                          onTap: () => _tilfoejToken(_erInv ? 'e^(' : 'ln('),
                        ),
                        _KnapSpec(
                          label: _erInv ? '10ˣ' : 'log',
                          bg: knapStandard,
                          fg: knapTekst,
                          fontSize: 18,
                          onTap: () => _tilfoejToken(_erInv ? '10^(' : 'log('),
                        ),
                      ]),
                    ],
                    _BygKnapRaekke([
                      _KnapSpec(
                        label: 'AC',
                        bg: acBagrund,
                        fg: acTekst,
                        fontSize: 21,
                        onTap: _rydAlt,
                      ),
                      _KnapSpec(
                        label: '( )',
                        bg: knapStandard,
                        fg: knapTekst,
                        fontSize: 21,
                        onTap: _trykParentes,
                      ),
                      _KnapSpec(
                        label: '%',
                        bg: knapStandard,
                        fg: knapTekst,
                        fontSize: 22,
                        onTap: () => _tilfoejToken('%'),
                      ),
                      _KnapSpec(
                        label: '÷',
                        bg: knapStandard,
                        fg: knapTekst,
                        fontSize: 25,
                        onTap: () => _tilfoejToken('÷', erOperator: true),
                      ),
                    ]),
                    _BygKnapRaekke([
                      _KnapSpec(
                        label: '7',
                        bg: knapStandard,
                        fg: knapTekst,
                        fontSize: 24,
                        onTap: () => _tilfoejToken('7'),
                      ),
                      _KnapSpec(
                        label: '8',
                        bg: knapStandard,
                        fg: knapTekst,
                        fontSize: 24,
                        onTap: () => _tilfoejToken('8'),
                      ),
                      _KnapSpec(
                        label: '9',
                        bg: knapStandard,
                        fg: knapTekst,
                        fontSize: 24,
                        onTap: () => _tilfoejToken('9'),
                      ),
                      _KnapSpec(
                        label: '×',
                        bg: knapStandard,
                        fg: knapTekst,
                        fontSize: 24,
                        onTap: () => _tilfoejToken('×', erOperator: true),
                      ),
                    ]),
                    _BygKnapRaekke([
                      _KnapSpec(
                        label: '4',
                        bg: knapStandard,
                        fg: knapTekst,
                        fontSize: 24,
                        onTap: () => _tilfoejToken('4'),
                      ),
                      _KnapSpec(
                        label: '5',
                        bg: knapStandard,
                        fg: knapTekst,
                        fontSize: 24,
                        onTap: () => _tilfoejToken('5'),
                      ),
                      _KnapSpec(
                        label: '6',
                        bg: knapStandard,
                        fg: knapTekst,
                        fontSize: 24,
                        onTap: () => _tilfoejToken('6'),
                      ),
                      _KnapSpec(
                        label: '−',
                        bg: knapStandard,
                        fg: knapTekst,
                        fontSize: 25,
                        onTap: () => _tilfoejToken('-', erOperator: true),
                      ),
                    ]),
                    _BygKnapRaekke([
                      _KnapSpec(
                        label: '1',
                        bg: knapStandard,
                        fg: knapTekst,
                        fontSize: 24,
                        onTap: () => _tilfoejToken('1'),
                      ),
                      _KnapSpec(
                        label: '2',
                        bg: knapStandard,
                        fg: knapTekst,
                        fontSize: 24,
                        onTap: () => _tilfoejToken('2'),
                      ),
                      _KnapSpec(
                        label: '3',
                        bg: knapStandard,
                        fg: knapTekst,
                        fontSize: 24,
                        onTap: () => _tilfoejToken('3'),
                      ),
                      _KnapSpec(
                        label: '+',
                        bg: knapStandard,
                        fg: knapTekst,
                        fontSize: 25,
                        onTap: () => _tilfoejToken('+', erOperator: true),
                      ),
                    ]),
                    _BygKnapRaekke([
                      _KnapSpec(
                        label: '0',
                        bg: knapStandard,
                        fg: knapTekst,
                        fontSize: 24,
                        onTap: () => _tilfoejToken('0'),
                      ),
                      _KnapSpec(
                        label: ',',
                        bg: knapStandard,
                        fg: knapTekst,
                        fontSize: 24,
                        onTap: () => _tilfoejToken(','),
                      ),
                      _KnapSpec(
                        icon: Icons.backspace_outlined,
                        bg: knapStandard,
                        fg: knapTekst,
                        onTap: _sletSidsteTegn,
                      ),
                      _KnapSpec(
                        label: '=',
                        bg: ligMedBaggrund,
                        fg: Colors.white,
                        fontSize: 26,
                        onTap: _beregnLigMed,
                      ),
                    ]),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _KnapSpec {
  final String? label;
  final IconData? icon;
  final Color bg;
  final Color fg;
  final double fontSize;
  final VoidCallback onTap;

  const _KnapSpec({
    this.label,
    this.icon,
    required this.bg,
    required this.fg,
    this.fontSize = 20,
    required this.onTap,
  });
}

class _BygKnapRaekke extends StatelessWidget {
  final List<_KnapSpec> knapper;

  const _BygKnapRaekke(this.knapper);

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 3.5),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: knapper.map((knap) {
            return Expanded(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 4),
                child: Material(
                  color: knap.bg,
                  shape: const StadiumBorder(),
                  clipBehavior: Clip.antiAlias,
                  child: InkWell(
                    onTap: knap.onTap,
                    child: Center(
                      child: knap.icon != null
                          ? Icon(knap.icon, color: knap.fg, size: 22)
                          : Text(
                              knap.label ?? '',
                              style: TextStyle(
                                color: knap.fg,
                                fontSize: knap.fontSize,
                                fontWeight: FontWeight.w400,
                              ),
                            ),
                    ),
                  ),
                ),
              ),
            );
          }).toList(),
        ),
      ),
    );
  }
}

class _MatematikParser {
  final String input;
  final bool erDeg;
  int pos = 0;

  _MatematikParser(this.input, {required this.erDeg});

  double parse() {
    final res = _parseAddSub();
    if (pos < input.length) {
      throw const FormatException('Uventet tegn');
    }
    return res;
  }

  double _parseAddSub() {
    double left = _parseMulDiv();
    while (pos < input.length) {
      final ch = input[pos];
      if (ch == '+') {
        pos++;
        left += _parseMulDiv();
      } else if (ch == '-' || ch == '−') {
        pos++;
        left -= _parseMulDiv();
      } else {
        break;
      }
    }
    return left;
  }

  double _parseMulDiv() {
    double left = _parsePower();
    while (pos < input.length) {
      final ch = input[pos];
      if (ch == '×' || ch == '*') {
        pos++;
        left *= _parsePower();
      } else if (ch == '÷' || ch == '/') {
        pos++;
        final right = _parsePower();
        if (right == 0) throw const FormatException('Division med 0');
        left /= right;
      } else if (_starterImplicitGange()) {
        left *= _parsePower();
      } else {
        break;
      }
    }
    return left;
  }

  bool _starterImplicitGange() {
    if (pos >= input.length) return false;
    final ch = input[pos];
    return ch == '(' ||
        ch == 'π' ||
        ch == 'e' ||
        ch == '√' ||
        RegExp(r'[a-z]').hasMatch(ch);
  }

  double _parsePower() {
    double base = _parseUnary();
    if (pos < input.length && input[pos] == '^') {
      pos++;
      final exponent = _parsePower();
      base = math.pow(base, exponent).toDouble();
    }
    return base;
  }

  double _parseUnary() {
    if (pos < input.length) {
      final ch = input[pos];
      if (ch == '+') {
        pos++;
        return _parseUnary();
      }
      if (ch == '-' || ch == '−') {
        pos++;
        return -_parseUnary();
      }
      if (ch == '√') {
        pos++;
        final val = _parseUnary();
        if (val < 0) throw const FormatException('Negativ kvadratrod');
        return math.sqrt(val);
      }
    }
    return _parsePostfix();
  }

  double _parsePostfix() {
    double val = _parsePrimary();
    while (pos < input.length) {
      final ch = input[pos];
      if (ch == '!') {
        pos++;
        val = _fakultet(val);
      } else if (ch == '%') {
        pos++;
        val = val / 100.0;
      } else {
        break;
      }
    }
    return val;
  }

  double _fakultet(double n) {
    if (n < 0 || n != n.roundToDouble() || n > 170) {
      throw const FormatException('Ugyldig fakultet');
    }
    double r = 1;
    for (int i = 2; i <= n.toInt(); i++) {
      r *= i;
    }
    return r;
  }

  double _parsePrimary() {
    if (pos >= input.length) throw const FormatException('Ufuldstændigt udtryk');

    if (input[pos] == '(') {
      pos++;
      final val = _parseAddSub();
      if (pos >= input.length || input[pos] != ')') {
        throw const FormatException('Manglende slutparentes');
      }
      pos++;
      return val;
    }

    if (input[pos] == 'π') {
      pos++;
      return math.pi;
    }

    if (input[pos] == 'e' &&
        (pos + 1 >= input.length || !RegExp(r'[a-z]').hasMatch(input[pos + 1]))) {
      pos++;
      return math.e;
    }

    final fnMatch = RegExp(r'^(asin|acos|atan|sin|cos|tan|ln|log)')
        .firstMatch(input.substring(pos));
    if (fnMatch != null) {
      final fn = fnMatch.group(1)!;
      pos += fn.length;
      final arg = _parseUnary();
      return _kaldFunktion(fn, arg);
    }

    final numMatch =
        RegExp(r'^[0-9]+(\.[0-9]+)?').firstMatch(input.substring(pos));
    if (numMatch != null) {
      final numStr = numMatch.group(0)!;
      pos += numStr.length;
      return double.parse(numStr);
    }

    throw const FormatException('Ukendt udtryk');
  }

  double _kaldFunktion(String fn, double x) {
    final rad = erDeg ? (x * math.pi / 180.0) : x;
    switch (fn) {
      case 'sin':
        return math.sin(rad);
      case 'cos':
        return math.cos(rad);
      case 'tan':
        return math.tan(rad);
      case 'asin':
        final r = math.asin(x);
        return erDeg ? (r * 180.0 / math.pi) : r;
      case 'acos':
        final r = math.acos(x);
        return erDeg ? (r * 180.0 / math.pi) : r;
      case 'atan':
        final r = math.atan(x);
        return erDeg ? (r * 180.0 / math.pi) : r;
      case 'ln':
        if (x <= 0) throw const FormatException('ln <= 0');
        return math.log(x);
      case 'log':
        if (x <= 0) throw const FormatException('log <= 0');
        return math.log(x) / math.ln10;
      default:
        throw const FormatException('Ukendt funktion');
    }
  }
}
