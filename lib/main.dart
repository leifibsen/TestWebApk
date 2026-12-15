import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;

const String kAppVersion = 'v0.3.1 261215b';
const String kSupabaseUrl = String.fromEnvironment(
  'SUPABASE_URL',
  defaultValue: '',
);
const String kSupabaseAnonKey = String.fromEnvironment(
  'SUPABASE_ANON_KEY',
  defaultValue: '',
);

void main() {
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
        colorSchemeSeed: const Color(0xFF006A60),
        useMaterial3: true,
      ),
      home: const CalculatorPage(),
    );
  }
}

class CalculationRecord {
  final int? id;
  final String expression;
  final String result;
  final DateTime createdAt;

  CalculationRecord({
    this.id,
    required this.expression,
    required this.result,
    required this.createdAt,
  });

  factory CalculationRecord.fromJson(Map<String, dynamic> json) {
    return CalculationRecord(
      id: json['id'] as int?,
      expression: (json['udtryk'] ?? json['expression'] ?? '').toString(),
      result: (json['resultat'] ?? json['result'] ?? '').toString(),
      createdAt: DateTime.tryParse(
            (json['created_at'] ?? json['oprettet'] ?? '').toString(),
          )?.toLocal() ??
          DateTime.now(),
    );
  }
}

class CalculatorPage extends StatefulWidget {
  const CalculatorPage({super.key});

  @override
  State<CalculatorPage> createState() => _CalculatorPageState();
}

class _CalculatorPageState extends State<CalculatorPage> {
  String _expression = '';
  String _display = '0';
  bool _scientificExpanded = true;
  bool _isDegree = true;
  bool _isInverse = false;
  bool _isSaving = false;
  bool _isLoadingHistory = false;
  List<CalculationRecord> _history = [];

  bool get _hasSupabase =>
      kSupabaseUrl.isNotEmpty && kSupabaseAnonKey.isNotEmpty;

  @override
  void initState() {
    super.initState();
    if (_hasSupabase) {
      _loadHistory();
    }
  }

  Map<String, String> get _supabaseHeaders => {
        'apikey': kSupabaseAnonKey,
        'Authorization': 'Bearer $kSupabaseAnonKey',
        'Content-Type': 'application/json',
        'Prefer': 'return=representation',
      };

  Future<void> _loadHistory({VoidCallback? onUpdated}) async {
    if (!_hasSupabase) return;
    setState(() => _isLoadingHistory = true);
    onUpdated?.call();
    try {
      final uri = Uri.parse(
        '$kSupabaseUrl/rest/v1/testwebapk_beregninger?select=*&order=created_at.desc&limit=10',
      );
      final res = await http.get(uri, headers: _supabaseHeaders);
      if (res.statusCode >= 200 && res.statusCode < 300) {
        final List<dynamic> data = jsonDecode(res.body) as List<dynamic>;
        setState(() {
          _history = data
              .map((e) => CalculationRecord.fromJson(e as Map<String, dynamic>))
              .toList();
        });
      }
    } catch (_) {
      // Ignorer netværksfejl stille eller vis snackbar ved manuel opdatering
    } finally {
      if (mounted) {
        setState(() => _isLoadingHistory = false);
        onUpdated?.call();
      }
    }
  }

  Future<void> _saveToSupabase({VoidCallback? onUpdated}) async {
    if (!_hasSupabase) {
      _showMessage('Supabase er ikke konfigureret i dette byg.');
      return;
    }
    if (_isSaving) return;

    final exprToSave = _expression.isEmpty ? _display : _expression;
    final resToSave = _display;

    setState(() => _isSaving = true);
    onUpdated?.call();
    try {
      final uri = Uri.parse('$kSupabaseUrl/rest/v1/testwebapk_beregninger');
      final res = await http.post(
        uri,
        headers: _supabaseHeaders,
        body: jsonEncode({
          'udtryk': exprToSave,
          'resultat': resToSave,
        }),
      );
      if (res.statusCode >= 200 && res.statusCode < 300) {
        await _loadHistory(onUpdated: onUpdated);
        _showMessage('Gemt i Supabase');
      } else {
        _showMessage('Fejl ved gem (${res.statusCode})');
      }
    } catch (e) {
      _showMessage('Netværksfejl: $e');
    } finally {
      if (mounted) {
        setState(() => _isSaving = false);
        onUpdated?.call();
      }
    }
  }

  void _showMessage(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(msg), duration: const Duration(seconds: 2)),
    );
  }

  void _onKey(String key) {
    setState(() {
      switch (key) {
        case 'AC':
          _expression = '';
          _display = '0';
          break;
        case 'DEL':
          if (_expression.isNotEmpty) {
            _expression = _expression.substring(0, _expression.length - 1);
            _display = _expression.isEmpty ? '0' : _expression;
          }
          break;
        case 'Deg':
        case 'Rad':
          _isDegree = !_isDegree;
          break;
        case 'Inv':
          _isInverse = !_isInverse;
          break;
        case '=':
          _evaluate();
          break;
        case 'sin':
        case 'cos':
        case 'tan':
        case 'ln':
        case 'log':
          final fn = _isInverse ? 'a$key(' : '$key(';
          _expression += fn;
          _display = _expression;
          break;
        case '√':
          _expression += '√(';
          _display = _expression;
          break;
        case ',':
          _expression += ',';
          _display = _expression;
          break;
        default:
          if (_display == '0' && RegExp(r'^[0-9]$').hasMatch(key)) {
            _expression = key;
          } else {
            _expression += key;
          }
          _display = _expression;
      }
    });
  }

  void _evaluate() {
    if (_expression.isEmpty) return;
    try {
      final normalized = _expression
          .replaceAll(',', '.')
          .replaceAll('×', '*')
          .replaceAll('÷', '/')
          .replaceAll('π', math.pi.toString())
          .replaceAll('e', math.e.toString());
      final val = _SimpleParser(normalized, isDegree: _isDegree).parse();
      if (val.isNaN || val.isInfinite) {
        _display = 'Fejl';
      } else {
        final formatted = _formatNumber(val);
        _display = formatted;
      }
    } catch (_) {
      _display = 'Fejl';
    }
  }

  String _formatNumber(double val) {
    if (val == val.roundToDouble() && val.abs() < 1e12) {
      return val.toInt().toString();
    }
    var s = val.toStringAsFixed(8);
    s = s.replaceFirst(RegExp(r'0+$'), '').replaceFirst(RegExp(r'\.$'), '');
    return s.replaceAll('.', ',');
  }

  String _formatTimestamp(DateTime dt) {
    final d = dt.day.toString().padLeft(2, '0');
    final m = dt.month.toString().padLeft(2, '0');
    final h = dt.hour.toString().padLeft(2, '0');
    final min = dt.minute.toString().padLeft(2, '0');
    return '$d/$m $h:$min';
  }

  void _openHistorySheet() {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) {
        return StatefulBuilder(
          builder: (ctx, setSheetState) {
            return SafeArea(
              child: ConstrainedBox(
                constraints: BoxConstraints(
                  maxHeight: MediaQuery.of(ctx).size.height * 0.72,
                ),
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Row(
                        children: [
                          const Expanded(
                            child: Text(
                              'Historik (Supabase)',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 17,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          FilledButton.tonalIcon(
                            onPressed: _isSaving
                                ? null
                                : () => _saveToSupabase(
                                      onUpdated: () => setSheetState(() {}),
                                    ),
                            icon: const Icon(Icons.cloud_upload_outlined, size: 18),
                            label: const Text('Gem nu'),
                            style: FilledButton.styleFrom(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 10,
                                vertical: 8,
                              ),
                              visualDensity: VisualDensity.compact,
                            ),
                          ),
                          const SizedBox(width: 2),
                          IconButton(
                            onPressed: _isLoadingHistory
                                ? null
                                : () => _loadHistory(
                                      onUpdated: () => setSheetState(() {}),
                                    ),
                            tooltip: 'Opdater',
                            visualDensity: VisualDensity.compact,
                            padding: EdgeInsets.zero,
                            constraints: const BoxConstraints(
                              minWidth: 36,
                              minHeight: 36,
                            ),
                            icon: _isLoadingHistory
                                ? const SizedBox(
                                    width: 18,
                                    height: 18,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2,
                                    ),
                                  )
                                : const Icon(Icons.refresh),
                          ),
                        ],
                      ),
                      const Divider(height: 16),
                      if (_history.isEmpty)
                        const Padding(
                          padding: EdgeInsets.symmetric(vertical: 24),
                          child: Text('Ingen gemte beregninger endnu.'),
                        )
                      else
                        Flexible(
                          child: ListView.separated(
                            shrinkWrap: true,
                            itemCount: _history.length,
                            separatorBuilder: (_, __) =>
                                const Divider(height: 1),
                            itemBuilder: (_, idx) {
                              final item = _history[idx];
                              return ListTile(
                                contentPadding: EdgeInsets.zero,
                                title: Text(
                                  item.expression,
                                  style: TextStyle(
                                    fontSize: 13,
                                    color: Theme.of(ctx)
                                        .colorScheme
                                        .onSurfaceVariant,
                                  ),
                                ),
                                subtitle: Text(
                                  '= ${item.result}  (${_formatTimestamp(item.createdAt)})',
                                  style: const TextStyle(
                                    fontSize: 15,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                                trailing: const Icon(Icons.north_west, size: 18),
                                onTap: () {
                                  setState(() {
                                    _expression = item.result;
                                    _display = item.result;
                                  });
                                  Navigator.of(ctx).pop();
                                },
                              );
                            },
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            );
          },
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Scaffold(
      backgroundColor: cs.surfaceContainerLowest,
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 420),
            child: Container(
              margin: const EdgeInsets.all(12),
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: cs.surfaceContainerLow,
                borderRadius: BorderRadius.circular(28),
              ),
              child: Column(
                children: [
                  Row(
                    children: [
                      IconButton(
                        onPressed: () {
                          _openHistorySheet();
                          _loadHistory();
                        },
                        icon: const Icon(Icons.history),
                        tooltip: 'Historik',
                      ),
                      Expanded(
                        child: Text(
                          kAppVersion,
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            fontSize: 12,
                            color: cs.onSurfaceVariant,
                          ),
                        ),
                      ),
                      PopupMenuButton<String>(
                        onSelected: (val) {
                          if (val == 'history') {
                            _openHistorySheet();
                            _loadHistory();
                          } else if (val == 'save') {
                            _saveToSupabase();
                          }
                        },
                        itemBuilder: (_) => const [
                          PopupMenuItem(
                            value: 'history',
                            child: Text('Vis historik'),
                          ),
                          PopupMenuItem(
                            value: 'save',
                            child: Text('Gem i Supabase'),
                          ),
                        ],
                      ),
                    ],
                  ),
                  const Spacer(),
                  Align(
                    alignment: Alignment.centerRight,
                    child: SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      reverse: true,
                      child: Text(
                        _display,
                        style: const TextStyle(
                          fontSize: 48,
                          fontWeight: FontWeight.w400,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      IconButton(
                        onPressed: () => setState(
                          () => _scientificExpanded = !_scientificExpanded,
                        ),
                        icon: Icon(
                          _scientificExpanded
                              ? Icons.unfold_less
                              : Icons.unfold_more,
                        ),
                        tooltip: 'Videnskabelige funktioner',
                      ),
                      const Spacer(),
                      TextButton.icon(
                        onPressed: _isSaving ? null : () => _saveToSupabase(),
                        icon: const Icon(Icons.cloud_upload_outlined, size: 18),
                        label: const Text('Gem i DB'),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  if (_scientificExpanded) ...[
                    _buildRow(['√', 'π', '^', '!'], isSci: true),
                    const SizedBox(height: 8),
                    _buildRow(
                      [_isDegree ? 'Deg' : 'Rad', 'sin', 'cos', 'tan'],
                      isSci: true,
                    ),
                    const SizedBox(height: 8),
                    _buildRow(['Inv', 'e', 'ln', 'log'], isSci: true),
                    const SizedBox(height: 8),
                  ],
                  _buildRow(['AC', '( )', '%', '÷']),
                  const SizedBox(height: 8),
                  _buildRow(['7', '8', '9', '×']),
                  const SizedBox(height: 8),
                  _buildRow(['4', '5', '6', '-']),
                  const SizedBox(height: 8),
                  _buildRow(['1', '2', '3', '+']),
                  const SizedBox(height: 8),
                  _buildRow(['0', ',', 'DEL', '=']),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildRow(List<String> keys, {bool isSci = false}) {
    final cs = Theme.of(context).colorScheme;
    return Row(
      children: keys.map((k) {
        final isEquals = k == '=';
        final isAc = k == 'AC';
        Color bg = cs.surfaceContainerHighest;
        Color fg = cs.onSurface;
        if (isEquals) {
          bg = cs.primary;
          fg = cs.onPrimary;
        } else if (isAc) {
          bg = cs.secondaryContainer;
          fg = cs.onSecondaryContainer;
        } else if (isSci) {
          bg = cs.surfaceContainer;
        }

        return Expanded(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4),
            child: SizedBox(
              height: isSci ? 44 : 52,
              child: FilledButton(
                style: FilledButton.styleFrom(
                  backgroundColor: bg,
                  foregroundColor: fg,
                  padding: EdgeInsets.zero,
                  shape: const StadiumBorder(),
                ),
                onPressed: () {
                  if (k == '( )') {
                    final openCount = '('.allMatches(_expression).length;
                    final closeCount = ')'.allMatches(_expression).length;
                    _onKey(openCount > closeCount ? ')' : '(');
                  } else {
                    _onKey(k);
                  }
                },
                child: k == 'DEL'
                    ? const Icon(Icons.backspace_outlined, size: 20)
                    : Text(
                        k,
                        style: TextStyle(
                          fontSize: isSci ? 15 : 20,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
              ),
            ),
          ),
        );
      }).toList(),
    );
  }
}

class _SimpleParser {
  final String input;
  final bool isDegree;
  int pos = 0;

  _SimpleParser(this.input, {required this.isDegree});

  double parse() {
    final v = _parseExpression();
    return v;
  }

  double _parseExpression() {
    var v = _parseTerm();
    while (pos < input.length) {
      final c = input[pos];
      if (c == '+') {
        pos++;
        v += _parseTerm();
      } else if (c == '-') {
        pos++;
        v -= _parseTerm();
      } else {
        break;
      }
    }
    return v;
  }

  double _parseTerm() {
    var v = _parsePower();
    while (pos < input.length) {
      final c = input[pos];
      if (c == '*') {
        pos++;
        v *= _parsePower();
      } else if (c == '/') {
        pos++;
        v /= _parsePower();
      } else if (c == '%') {
        pos++;
        v = v / 100.0;
      } else {
        break;
      }
    }
    return v;
  }

  double _parsePower() {
    var v = _parsePostfix();
    if (pos < input.length && input[pos] == '^') {
      pos++;
      v = math.pow(v, _parsePower()).toDouble();
    }
    return v;
  }

  double _parsePostfix() {
    var v = _parseUnary();
    while (pos < input.length && input[pos] == '!') {
      pos++;
      v = _factorial(v);
    }
    return v;
  }

  double _factorial(double n) {
    if (n < 0 || n != n.roundToDouble() || n > 170) return double.nan;
    double res = 1;
    for (int i = 2; i <= n.toInt(); i++) {
      res *= i;
    }
    return res;
  }

  double _parseUnary() {
    if (pos < input.length && input[pos] == '-') {
      pos++;
      return -_parseUnary();
    }
    return _parsePrimary();
  }

  double _parsePrimary() {
    if (pos >= input.length) return 0;

    if (input[pos] == '(') {
      pos++;
      final v = _parseExpression();
      if (pos < input.length && input[pos] == ')') pos++;
      return v;
    }

    for (final fn in [
      'asin',
      'acos',
      'atan',
      'sin',
      'cos',
      'tan',
      'ln',
      'log',
      '√',
    ]) {
      if (input.startsWith(fn, pos)) {
        pos += fn.length;
        final arg = _parsePrimary();
        final rad = isDegree ? arg * math.pi / 180.0 : arg;
        switch (fn) {
          case 'sin':
            return math.sin(rad);
          case 'cos':
            return math.cos(rad);
          case 'tan':
            return math.tan(rad);
          case 'asin':
            final a = math.asin(arg);
            return isDegree ? a * 180.0 / math.pi : a;
          case 'acos':
            final b = math.acos(arg);
            return isDegree ? b * 180.0 / math.pi : b;
          case 'atan':
            final c = math.atan(arg);
            return isDegree ? c * 180.0 / math.pi : c;
          case 'ln':
            return math.log(arg);
          case 'log':
            return math.log(arg) / math.ln10;
          case '√':
            return math.sqrt(arg);
        }
      }
    }

    final start = pos;
    while (pos < input.length &&
        (RegExp(r'[0-9.]').hasMatch(input[pos]))) {
      pos++;
    }
    if (pos > start) {
      return double.parse(input.substring(start, pos));
    }
    pos++;
    return 0;
  }
}
